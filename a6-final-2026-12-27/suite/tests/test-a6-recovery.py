"""Disposable cloud Linux fixture. No run_chunk call, pilot, or HCP data.
The stub is bound into a distinct manifest and never used in a scientific run.
"""
import hashlib,json,os,pathlib,re,shutil,subprocess,sys,time
src=pathlib.Path(__file__).resolve().parent.parent
out=pathlib.Path(sys.argv[1]).resolve()
toolchain=pathlib.Path(sys.argv[2]).resolve()
out.mkdir(parents=True,exist_ok=False)
pwsh=toolchain/"pwsh/pwsh"; rscript=toolchain/"r363/bin/Rscript"
env=os.environ.copy();env.update(A6_FIXTURE_ONLY="1",OPENBLAS_NUM_THREADS="1",OMP_NUM_THREADS="1",MKL_NUM_THREADS="1")
def call(root,script,*args,expect=0,label=None,mode="normal"):
    cmd=[str(pwsh),"-NoProfile","-File",str(root/script),*map(str,args)]
    p=subprocess.run(cmd,env={**env,"A6_FIXTURE_MODE":mode},capture_output=True,text=True,timeout=240,cwd=root)
    tag=label or script
    (out/(tag+".log")).write_text(p.stdout+p.stderr)
    if p.returncode!=expect:raise RuntimeError(f"{tag}: wanted {expect}, got {p.returncode}; see log")
    return p.stdout+p.stderr
def hash_file(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def chunks(root):return {p.name:hash_file(p) for p in (root/"work/chunks").glob("*.csv")}
def fixture(name):
    dst=out/name;shutil.copytree(src,dst,ignore=shutil.ignore_patterns("work","__pycache__"))
    cfg={"HcpPath":"SYNTHETIC_DISABLED","InstallRoot":str(toolchain),"RefreshSeconds":1,"RscriptPath":str(rscript),"S5Mode":"disabled","S5Replicates":1000000,"Workers":6}
    (dst/"config.json").write_text(json.dumps(cfg))
    worker=dst/"R/worker.R";code=worker.read_text()
    original="df <- run_chunk(sc, ch, reps, measures)"
    assert code.count(original)==1
    worker.write_text(code.replace(original,(src/"tests/a6-stub-body.R").read_text()))
    (dst/"work").mkdir();shutil.copyfile(out/"setup-template/work/setup-status.json",dst/"work/setup-status.json")
    return dst
def run(root,mode,expect,label):
    return call(root,"Run-Suite.ps1","-Workers",6,"-MaxChunksPerBatch",6,"-ApprovedA6",expect=expect,label=label,mode=mode)
def started_workers(root):
    return [p for p in (root/"work/logs").glob("worker-*.log") if re.fullmatch(r"worker-\d+\.log",p.name) and "START jobs=" in p.read_text()]
def jobs(root):
    import csv
    return {f"{r['scenario']}__c{int(r['chunk']):04d}.csv" for p in (root/"work/jobs").glob("worker-*.csv") for r in csv.DictReader(p.open())}
def check(ok,msg):
    if not ok:raise RuntimeError(msg)
    print("PASS:",msg,flush=True)

# Real setup smoke in isolated copy, bound into all test manifests.
setup=out/"setup-template";shutil.copytree(src,setup,ignore=shutil.ignore_patterns("work","__pycache__"))
(setup/"config.json").write_text(json.dumps({"HcpPath":"SYNTHETIC_DISABLED","InstallRoot":str(toolchain),"RefreshSeconds":1,"RscriptPath":str(rscript),"S5Mode":"disabled","S5Replicates":1000000,"Workers":6}))
call(setup,"Setup.ps1",label="setup")
print("PASS: pinned real setup smoke",flush=True)

normal=fixture("fixture-normal")
run(normal,"normal",2,"batch-one")
before=chunks(normal)
check(len(before)==6 and set(before)==jobs(normal),"actual six-worker batch publishes exactly six assigned sealed chunks")
check(not (normal/"work/active-run.txt").exists(),"normal exit clears owned marker")
archive=out/"synthetic-stub-checkpoint.zip"
call(normal,"Checkpoint.ps1","-Mode","Create","-Root",normal,"-Archive",archive,label="checkpoint")
expected=hash_file(archive)
# The archive is private fixture evidence, not a production checkpoint.
normal.rename(out/"fixture-original-offline")
restored=out/"fixture-restored"
call(setup,"Checkpoint.ps1","-Mode","Restore","-Root",restored,"-Archive",archive,"-ExpectedSha256",expected,"-Rscript",rscript,label="restore")
check(chunks(restored)==before,"restore retains exact first six byte hashes")
run(restored,"normal",2,"batch-two")
after=chunks(restored)
check(len(after)==12 and set(after)-set(before)==jobs(restored) and all(after[k]==v for k,v in before.items()),"resumed six-worker batch fills only missing assigned chunks")
# Prebatch orphan must block before launch. No tampering with previous chunks.
orphan=restored/"work/chunks/off_plan.csv.sha256";orphan.write_text("0"*64)
o=run(restored,"normal",1,"orphan-prelaunch")
check("Invalid existing chunk inventory" in o and chunks(restored)==after,"off-plan receipt blocks launch before any new chunk")
orphan.unlink()
# Separate silent drop: child exits zero without its assigned CSV.
drop=fixture("fixture-drop")
d=run(drop,"drop",1,"silent-drop")
check("actual completed chunk inventory differs" in d and len(chunks(drop))==5,"silent successful worker exit does not imply batch completion")
# Separate nonzero child.
failed=fixture("fixture-failed")
f=run(failed,"fail",1,"worker-failure")
check("worker(s) exited with errors" in f and len(chunks(failed))==5,"nonzero worker exit prevents completion")
# Six-worker controller interruption; all logic remains in disposable stub copy.
lost=fixture("fixture-controller-loss")
logs=out/"controller-loss.log"
with logs.open("w") as fd:
    p=subprocess.Popen([str(pwsh),"-NoProfile","-File",str(lost/"Run-Suite.ps1"),"-Workers","6","-MaxChunksPerBatch","6","-ApprovedA6"],cwd=lost,env={**env,"A6_FIXTURE_MODE":"delay"},stdout=fd,stderr=subprocess.STDOUT)
    try:
        deadline=time.monotonic()+60
        while time.monotonic()<deadline and p.poll() is None:
            if len(started_workers(lost))==6:break
            time.sleep(.15)
        check(p.poll() is None and len(started_workers(lost))==6,"all six fixture workers reached start before controller interruption")
        p.kill();p.wait(timeout=15)
    finally:
        if p.poll() is None:p.kill();p.wait()
# Workers independently verify the revoked controller after the injected delay.
deadline=time.monotonic()+40
def live_fixture_workers():
    return [x for x in pathlib.Path("/proc").glob("[0-9]*/cmdline") if _is_worker(x,lost)]
def _is_worker(path,root):
    try:
        data=path.read_bytes().split(b"\0")
        return str(root/"R/worker.R").encode() in data
    except (OSError,PermissionError):return False
while time.monotonic()<deadline and live_fixture_workers():time.sleep(.25)
check(not live_fixture_workers(),"interrupted controller's fixture workers all exited")
check(not chunks(lost) and (lost/"work/active-run.txt").exists(),"lost controller cannot publish and stale marker is retained")
stale=run(lost,"normal",1,"stale-marker")
check("Stale active-run marker" in stale and not chunks(lost),"stale marker blocks a new controller")
print("PASS: bounded synthetic recovery rehearsal complete; no scientific fit invoked",flush=True)
