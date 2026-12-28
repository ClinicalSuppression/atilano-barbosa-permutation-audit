# No scientific computation. Fabricated complete S4 evidence plus a missing arm.
args0 <- commandArgs(FALSE)
root <- normalizePath(file.path(dirname(sub("^--file=", "", args0[grepl("^--file=",args0)])), ".."))
source(file.path(root,"R","common.R"))
tmp <- tempfile("a6-report-"); dir.create(tmp); dir.create(file.path(tmp,"work","chunks"),recursive=TRUE)
dir.create(file.path(tmp,"R")); invisible(file.copy(list.files(file.path(root,"R"),full.names=TRUE),file.path(tmp,"R")))
p <- data.frame(id=c("s4_f51_null","s1a"),total_reps=c(500,10000),chunk_reps=c(250,10000))
write.csv(p,file.path(tmp,"plan.csv"),row.names=FALSE)
for(i in 1:2){
  d<-data.frame(scenario="s4_f51_null",chunk=i,rstart=(i-1)*250+1,reps=250,elapsed_s=1,
    suite_version=SUITE_VERSION,rho=rep(c(.3,.45,.6),each=2),procedure=rep(c("aovp","honest"),3),
    fwer_reps=2,false_holm_sum=2,planted_disc_sum=0,total_disc_sum=2,n_null=51,n_planted=0)
  write.csv(d,file.path(tmp,"work","chunks",sprintf("s4_f51_null__c%04d.csv",i)),row.names=FALSE)
}
out<-suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),c(shQuote(file.path(tmp,"R","aggregate.R")),shQuote(tmp),"--synthetic-fixture",shQuote(file.path(tmp,"plan.csv"))),stdout=TRUE,stderr=TRUE))
stopifnot(identical(attr(out,"status"),1L))
r<-paste(readLines(file.path(tmp,"RESULTS-FIXTURE.md")),collapse="\n")
stopifnot(grepl("INCOMPLETE",r,fixed=TRUE))
if(grepl("Wilson 95%",r,fixed=TRUE)||grepl("4/500",r,fixed=TRUE)||grepl("Primary-run reference",r,fixed=TRUE))stop("Complete-arm scientific tallies leaked during incomplete run")
stopifnot(grepl("s1a__c0001.csv",r,fixed=TRUE))
cat("PASS incomplete suite hides complete-arm statistics and names missing chunk\n")
