#!/usr/bin/env python3
"""Single-operator, private aggregate-only checkpoint. No participant cache in ZIP."""
import argparse, csv, hashlib, io, json, os, pathlib, re, shutil, subprocess, tempfile, zipfile
from datetime import datetime, timezone
P=pathlib.Path
HEX=re.compile(r"^[0-9a-f]{64}$")
SOURCE_TOP=set("VERSION REGISTRATION.md scenarios.json README.md Aggregate.ps1 Run-Suite.ps1 Setup.ps1 Show-Progress.ps1 SuiteCommon.psm1 RunIdentity.psm1 Verify-Run.ps1 Verify-Worker.ps1 Pilot.ps1 checkpoint.py Checkpoint.ps1 setup.sh run-suite.sh setup.bat run-suite.bat reference/bench-1000-counts.txt".split())
SOURCE_R={"R/"+n+".R" for n in "aggregate bench-smoke checkpoint-preflight chunk-lib common parse-fs pilot preflight prep-s5 provenance validate worker".split()}
CHUNK=re.compile(r"^[a-z0-9_]+__c[0-9]{4}\.csv$")
def sha(b): return hashlib.sha256(b).hexdigest()
def strict_json(b):
    def pairs(items):
        d={}
        for k,v in items:
            if k in d: raise ValueError("duplicate JSON key")
            d[k]=v
        return d
    return json.loads(b.decode("utf-8-sig"), object_pairs_hook=pairs)
def safe_name(n):
    if not isinstance(n,str) or not n or "\\" in n or n.startswith("/") or ":" in n or any(i in ("", ".", "..") for i in n.split("/")):
        raise ValueError("unsafe checkpoint path")
    return n
def load_file(root,n):
    p=root/safe_name(n)
    if p.is_symlink() or not p.is_file() or p.stat().st_size>10_000_000: raise ValueError("invalid checkpoint file")
    if not p.resolve().is_relative_to(root.resolve()): raise ValueError("file escapes run")
    return p.read_bytes()
def plan_names(raw):
    rows=list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))))
    return {f"{r['id']}__c{i:04d}.csv" for r in rows for i in range(1,int(r["total_reps"])//int(r["chunk_reps"])+1)}
def allowed(man, plan, chunks):
    science=man["identity"]
    source={safe_name(f["path"]) for f in science["files"]}
    if len(source)!=len(science["files"]) or source!=SOURCE_TOP|SOURCE_R: raise ValueError("unexpected source inventory")
    paths={"config.json","work/plan.csv","work/run-manifest.json","work/setup-status.json"}|source
    if science["s5_skip_sha256"]: paths.add("work/s5-skipped.txt")
    expected=plan_names(plan)
    for ch in chunks:
        if not CHUNK.fullmatch(ch) or ch not in expected: raise ValueError("chunk outside registered plan")
        paths.update(("work/chunks/"+ch,"work/chunks/"+ch+".sha256"))
    if any(n in paths for n in ("work/measures.csv","work/active-run.txt","work/logs","RESULTS-PC.md")):raise ValueError("forbidden private/transient file")
    return paths
def validate(root, rscript, pwsh):
    with tempfile.TemporaryDirectory() as d:
        result=P(d)/"inventory.csv"
        env=os.environ.copy();env["A4_PWSH"]=str(pwsh)
        receipt=strict_json(load_file(root,"work/setup-status.json"))
        env["R_LIBS"]=env["R_LIBS_USER"]=receipt["RLibPath"]
        p=subprocess.run([str(rscript),"--vanilla",str(root/"R/checkpoint-preflight.R"),str(root),str(result)],env=env,capture_output=True)
        if p.returncode: raise ValueError("checkpoint R validation failed (private diagnostic not exported)")
        with result.open(newline="") as f:
            rd=csv.DictReader(f)
            if rd.fieldnames!=["name","sha256"]: raise ValueError("invalid checkpoint inventory fields")
            rows=list(rd)
        inv={r["name"]:r["sha256"] for r in rows}
        if len(rows)!=len(inv) or any(not CHUNK.fullmatch(n) or not HEX.fullmatch(h) for n,h in inv.items()):raise ValueError("invalid inventory")
        return inv
def create(root, archive, rscript, pwsh):
    root=root.resolve()
    if (root/"work/active-run.txt").exists():raise ValueError("stop workers before checkpoint")
    inv=validate(root,rscript,pwsh)
    man_b=load_file(root,"work/run-manifest.json");man=strict_json(man_b)
    plan=load_file(root,"work/plan.csv")
    paths=allowed(man,plan,inv)
    files={n:load_file(root,n) for n in sorted(paths)}
    for name,h in inv.items():
        n="work/chunks/"+name
        if sha(files[n])!=h or files[n+".sha256"].decode("ascii").strip()!=h:raise ValueError("chunk changed after validation")
    if (root/"work/active-run.txt").exists() or validate(root,rscript,pwsh)!=inv:raise ValueError("run changed during checkpoint")
    if any(load_file(root,n)!=b for n,b in files.items()):raise ValueError("file inventory changed during checkpoint")
    metadata={"schema":1,"created_utc":datetime.now(timezone.utc).isoformat(),"run_id":man["run_id"],"manifest_sha256":sha(man_b),"files":{n:{"sha256":sha(b),"bytes":len(b)} for n,b in files.items()}}
    # No replacement; interrupted archive is not a checkpoint until validated and uploaded.
    with archive.open("xb") as f:
        with zipfile.ZipFile(f,"w",zipfile.ZIP_DEFLATED) as z:
            for n,b in files.items():z.writestr(n,b)
            z.writestr("checkpoint.json",json.dumps(metadata,sort_keys=True,separators=(",",":")))
    print("CHECKPOINT_SHA256",sha(archive.read_bytes()))
def restore(archive, expected_sha256, root, rscript, pwsh, private_cache=None):
    raw=archive.read_bytes()
    if not HEX.fullmatch(expected_sha256) or sha(raw)!=expected_sha256:raise ValueError("checkpoint differs from retained SHA-256")
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names=z.namelist()
        if len(names)!=len(set(names)) or any(safe_name(n)!=n for n in names):raise ValueError("invalid ZIP inventory")
        if len(names)>2000 or any(i.file_size>10_000_000 for i in z.infolist()) or sum(i.file_size for i in z.infolist())>100_000_000:raise ValueError("checkpoint too large")
        meta=strict_json(z.read("checkpoint.json"));files=meta["files"]
        if meta["schema"]!=1 or set(names)!=set(files)|{"checkpoint.json"}:raise ValueError("checkpoint inventory differs")
        payload={n:z.read(n) for n in files}
        for n,b in payload.items():
            if sha(b)!=files[n]["sha256"] or len(b)!=files[n]["bytes"]:raise ValueError("checkpoint member mismatch")
        man=strict_json(payload["work/run-manifest.json"])
        if man["run_id"]!=meta["run_id"] or sha(payload["work/run-manifest.json"])!=meta["manifest_sha256"]:raise ValueError("wrong run")
        chunks={n.removeprefix("work/chunks/") for n in files if n.startswith("work/chunks/") and n.endswith(".csv")}
        if set(files)!=allowed(man,payload["work/plan.csv"],chunks):raise ValueError("forbidden checkpoint member")
        expected_cache=man["identity"]["s5_input_sha256"]
        if bool(expected_cache)!=bool(private_cache):raise ValueError("private cache must be supplied only for enabled S5")
        if private_cache and sha(private_cache.read_bytes())!=expected_cache:raise ValueError("private S5 cache identity differs")
        if root.exists():raise ValueError("restore target must be fresh and nonexistent")
        root.mkdir(parents=True)
        for n,b in payload.items():
            p=root/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
        if private_cache:shutil.copyfile(private_cache,root/"work/measures.csv")
        inv=validate(root,rscript,pwsh)
        if set(inv)!=chunks:raise ValueError("restored chunk inventory differs")
        print("RESTORE_VERIFIED",meta["run_id"],len(chunks))
def main():
    p=argparse.ArgumentParser(); p.add_argument("operation",choices=("create","restore"));p.add_argument("--root",required=True,type=P);p.add_argument("--archive",required=True,type=P);p.add_argument("--rscript",required=True,type=P);p.add_argument("--pwsh",required=True,type=P);p.add_argument("--expected-sha256");p.add_argument("--private-cache",type=P)
    a=p.parse_args()
    if a.operation=="create":create(a.root,a.archive,a.rscript,a.pwsh)
    else:restore(a.archive,a.expected_sha256 or "",a.root,a.rscript,a.pwsh,a.private_cache)
if __name__=="__main__":main()
