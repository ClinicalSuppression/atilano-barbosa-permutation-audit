# Injected only into disposable synthetic worker copy by test-a6-recovery.py.
# Preserve the actual controller/manifest/assignment/publication path.
if (Sys.getenv("A6_FIXTURE_ONLY")!="1") stop("fixture guard missing")
if (Sys.getenv("A6_FIXTURE_MODE")=="drop" && worker_id=="2") quit(status=0)
if (Sys.getenv("A6_FIXTURE_MODE")=="fail" && worker_id=="2") quit(status=17)
if (Sys.getenv("A6_FIXTURE_MODE")=="delay") Sys.sleep(20)
prof<-arm_profile(sc)
if(prof=="s4cells" && sc=="s4_f51_null"){
  df<-data.frame(scenario=sc,chunk=ch,rstart=(ch-1L)*250L+1L,reps=reps,elapsed_s=0,suite_version=SUITE_VERSION,
    rho=rep(c(.3,.45,.6),each=2),procedure=rep(c("aovp","honest"),3),fwer_reps=0,false_holm_sum=0,planted_disc_sum=0,total_disc_sum=0,n_null=51,n_planted=0,stringsAsFactors=FALSE)
}else{
  if(!prof %in% c("tally5x5","tally5x5_oracle"))stop("fixture supports only the initial batches")
  df<-data.frame(scenario=sc,chunk=ch,rstart=(ch-1L)*10000L+1L,reps=reps,elapsed_s=0,suite_version=SUITE_VERSION,stringsAsFactors=FALSE)
  for(n in setdiff(chunk_columns(prof),names(df)))df[[n]]<-0L
}
