args<-commandArgs(TRUE)
if(Sys.getenv("A5_PILOT_APPROVED")!="approved")stop("timing-only pilot not approved")
if(!length(args)%in%c(2L,3L) || !args[2]%in%c("s1a","s1c","s1d","s2_x1","s3_d05","m1_mech","s4_f51_null","s4_f51_sparse","s4_f68a_null","s4_f68b_sparse","s5_real")) stop("not an approved timing class")
if(args[2]=="s5_real" && (length(args)!=3L || Sys.getenv("A4_PRIVATE_S5_PILOT")!="approved")) stop("private S5 timing not authorized")
if(args[2]!="s5_real" && length(args)!=2L)stop("synthetic pilot refuses a participant cache")
root<-args[1];arm<-args[2]
source(file.path(root,"R","common.R"));source(file.path(root,"R","chunk-lib.R"))
suppressMessages(library(lmPerm))
if(as.character(getRversion())!="3.6.3"||as.character(packageVersion("lmPerm"))!="2.1.0"||
   !identical(RNGkind(),c("Mersenne-Twister","Inversion","Rejection"))) stop("wrong runtime")
# Full registered-width chunk 1, blinded replay. Return only wall time.
if(arm=="s5_real"){
  # Local private cache only; no input/output vectors written, no aggregate.
  measures<-read_measures(args[3])
  metrics<-NULL
  invisible(run_chunk_s5(arm,1,arm_row(arm)$chunk_reps,measures,
    timing_callback=function(x)metrics<<-x))
  if(is.null(metrics)||any(!is.finite(metrics)))stop("missing private S5 timing boundary")
  cat(sprintf("TIMING_ONLY s5_real paired_seconds=%.3f remainder_seconds=%.3f total_seconds=%.3f\n",
      metrics[["paired_s"]],metrics[["remainder_s"]],metrics[["total_s"]]))
} else {
  t0<-proc.time()[3]
  invisible(run_chunk(arm,1,arm_row(arm)$chunk_reps))
  cat(sprintf("TIMING_ONLY %s %.3f\n",arm,proc.time()[3]-t0))
}
