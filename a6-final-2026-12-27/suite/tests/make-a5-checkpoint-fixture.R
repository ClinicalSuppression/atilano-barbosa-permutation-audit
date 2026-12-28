# Bounded deterministic synthetic fixture only. No actual simulation.
args<-commandArgs(TRUE);root<-args[1];mode<-args[2]
for(f in c("common.R","chunk-lib.R","validate.R","provenance.R"))source(file.path(root,"R",f))
id<-verify_runtime(root);p<-canonical_plan(root,id)
a<-"s4_f51_null"
mk<-function(i) data.frame(scenario=a,chunk=i,rstart=(i-1L)*250L+1L,
 reps=250L,elapsed_s=1,suite_version=SUITE_VERSION,rho=rep(c(.3,.45,.6),each=2),
 procedure=rep(c("aovp","honest"),3),fwer_reps=i,false_holm_sum=i,
 planted_disc_sum=0,total_disc_sum=i,n_null=51,n_planted=0,run_id=id,stringsAsFactors=FALSE)
d<-file.path(root,"work","chunks")
if(mode=="initial") {for(i in c(1L,3L))publish_chunk_csv(mk(i),file.path(d,chunk_filename(a,i)),a,i,p)} else if(mode=="finish"){
 v<-validate_chunk_dir(d,p);stopifnot(v[[a]]$status=="incomplete",v[[a]]$valid_chunks==2L)
 for(i in 1:3){
  f<-file.path(d,chunk_filename(a,i))
  if(file.exists(f))stopifnot(validate_chunk_file(f,a,i,p)$ok)
  else publish_chunk_csv(mk(i),f,a,i,p)
 }
 v<-validate_chunk_dir(d,p);stopifnot(v[[a]]$status=="incomplete",v[[a]]$valid_chunks==3L)
 stopifnot(identical(as.integer(v[[a]]$data$fwer_reps),rep(1:3,each=6)))
 cat("PASS restored nonadjacent chunks and completed only missing deterministic fixture job\n")
}else stop("invalid fixture mode")
