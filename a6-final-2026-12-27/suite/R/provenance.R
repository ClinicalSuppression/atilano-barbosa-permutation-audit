# Shared production entry gate. A PS verifier parses the manifest and
# independently hashes the live files; no regex JSON extraction.
verify_production_run <- function(root) {
  exe <- Sys.getenv("A4_PWSH",unset=unname(Sys.which("pwsh")))
  if (!nzchar(exe)) stop("production verification requires PowerShell 7")
  cmd <- c("-NoProfile","-File",shQuote(file.path(root,"Verify-Run.ps1")),
           "-SuiteRoot",shQuote(root))
  res <- suppressWarnings(system2(exe,cmd,stdout=TRUE,stderr=TRUE))
  if (!is.null(attr(res,"status")) || length(res)!=1 ||
      !grepl("^[0-9a-f]{32}$",res)) stop("production manifest verification failed: ",paste(res,collapse="; "))
  res
}
verify_runtime <- function(root) {
  exe<-Sys.getenv("A4_PWSH",unset=unname(Sys.which("pwsh")))
  if(!nzchar(exe))stop("verification requires PowerShell")
  args<-c("-NoProfile","-File",shQuote(file.path(root,"Verify-Run.ps1")),"-SuiteRoot",shQuote(root),"-RuntimeInfo")
  res<-suppressWarnings(system2(exe,args,stdout=TRUE,stderr=TRUE))
  if(!is.null(attr(res,"status"))||length(res)!=4L||!grepl("^[0-9a-f]{32}$",res[1]))stop("runtime receipt refused")
  if(!"lmPerm"%in%loadedNamespaces())library(lmPerm)
  engine<-if(.Platform$OS.type=="windows")file.path(R.home("bin"),"R.dll")else file.path(R.home(),"lib","libR.so")
  dll<-getLoadedDLLs()[["lmPerm"]][["path"]]
  if(as.character(getRversion())!="3.6.3"||as.character(packageVersion("lmPerm"))!="2.1.0"||
     !identical(RNGkind(),c("Mersenne-Twister","Inversion","Rejection"))||
     !identical(chunk_sha256(engine),res[2])||!identical(chunk_sha256(dll),res[3])||
     !identical(normalizePath(find.package("lmPerm")),normalizePath(file.path(res[4],"lmPerm"))))stop("executing engine/package differs from verified receipt")
  res[1]
}
canonical_plan <- function(root,run_id) {
  p <- read.csv(file.path(root,"work","plan.csv"),stringsAsFactors=FALSE,check.names=FALSE)
  want <- suite_plan()
  if (!identical(names(p),c("id","total_reps","chunk_reps")) ||
      anyNA(p)||anyDuplicated(p$id)||!setequal(p$id,want$id))
    stop("noncanonical production plan")
  p <- p[match(want$id,p$id),]
  for (nm in c("total_reps","chunk_reps"))
    if (!is.numeric(p[[nm]])||any(!is.finite(p[[nm]]))||any(p[[nm]]!=floor(p[[nm]])))
      stop("invalid registered plan integer")
  if (any(p$chunk_reps!=want$chunk_reps)||any(p$total_reps[p$id!="s5_real"]!=want$total_reps[want$id!="s5_real"])||
      any(p$total_reps<0)||any(p$total_reps%%p$chunk_reps!=0)||
      p$total_reps[p$id=="s5_real"]>1000000)
    stop("registered plan changed or has partial widths")
  p$suite <- want$suite
  p$run_id <- run_id
  if(p$total_reps[p$id=="s5_real"]>0) {
    cache<-read_measures(file.path(root,"work","measures.csv"))
    attr(p,"s5_pool_counts")<-vapply(cache[S5_MEASURES],function(v)sum(!is.na(v)),integer(1))
  }
  p
}
assert_worker_lease <- function(root,lease) {
  path <- file.path(root,"work","active-run.txt")
  if (!grepl("^[0-9a-f]{32}$",lease) || !file.exists(path) ||
      !identical(readLines(path,warn=FALSE),lease)) stop("missing or stale worker lease")
}
validate_jobs <- function(jobs,plan) {
  if (!identical(names(jobs),c("scenario","chunk","reps")) || !nrow(jobs) ||
      anyNA(jobs)||anyDuplicated(paste(jobs$scenario,jobs$chunk))) stop("invalid job list")
  for (i in seq_len(nrow(jobs))) {
    a<-jobs$scenario[i];ch<-jobs$chunk[i];n<-jobs$reps[i]
    if (!a %in% plan$id || !.is_count(ch,1,plan_n_chunks(plan,a)) ||
        !.is_count(n,1,.Machine$integer.max) || n!=plan_chunk_reps(plan,a,ch))
      stop("job is not authorized by active plan")
  }
  invisible(TRUE)
}

assert_live_worker <- function(root,lease,worker_id,jobs_csv) {
  assert_worker_lease(root,lease)
  exe<-Sys.getenv("A4_PWSH",unset=unname(Sys.which("pwsh")))
  if(!nzchar(exe))stop("worker verification requires PowerShell")
  out<-suppressWarnings(system2(exe,c("-NoProfile","-File",shQuote(file.path(root,"Verify-Worker.ps1")),
    "-Root",shQuote(root),"-Lease",lease,"-WorkerId",worker_id,"-JobsPath",shQuote(jobs_csv)),stdout=TRUE,stderr=TRUE))
  if(!is.null(attr(out,"status"))||!identical(out,lease))stop("worker generation or assignment not live")
}
