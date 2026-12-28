# Synthetic-only adversarial regression; no participant data.
ca <- commandArgs(FALSE); root <- normalizePath(file.path(dirname(sub("^--file=", "", ca[grepl("^--file=",ca)])), ".."))
source(file.path(root,"R/common.R")); source(file.path(root,"R/chunk-lib.R")); source(file.path(root,"R/validate.R")); source(file.path(root,"R/parse-fs.R"))
check <- function(x, label) { if (!isTRUE(x)) stop("FAIL: ",label); cat("PASS:",label,"\n") }
mk <- function(id,n) data.frame(scenario=id,chunk=1,rstart=1,reps=n,elapsed_s=1,suite_version=SUITE_VERSION,stringsAsFactors=FALSE)
valid <- function(d,id) validate_chunk_df(d,id,1)$ok
s4 <- cbind(mk("s4_f51_null",250)[rep(1,6),],data.frame(rho=rep(c(.3,.45,.6),each=2),procedure=rep(c("aovp","honest"),3),fwer_reps=250,false_holm_sum=0,planted_disc_sum=0,total_disc_sum=0,n_null=51,n_planted=0))
check(!valid(s4,"s4_f51_null"),"FWER cannot exceed false discoveries")
s4$false_holm_sum <- 250; s4$total_disc_sum <- 250
check(valid(s4,"s4_f51_null"),"feasible S4 accepted")
bad <- s4; bad$subject <- "SYNTHETIC_CANARY"; check(!valid(bad,"s4_f51_null"),"surplus column rejected")
bad <- s4; bad$elapsed_s <- Inf; check(!valid(bad,"s4_f51_null"),"nonfinite elapsed rejected")
bad <- s4; bad$rho[1]<-NA; check(!valid(bad,"s4_f51_null"),"missing numeric rejected")
m <- mk("m1_mech",10000)
for(p in c("a","b","c","e","f")) for(q in c("05","001","51","68","zero")) m[[paste0(p,q)]] <- 0L
for(q in c("05","001")) {m[[paste0("pb",q)]]<-0L;m[[paste0("pi",q)]]<-0L;m[[paste0("pv",q)]]<-0L;m[[paste0("pn",q)]]<-10000L}
check(valid(m,"m1_mech"),"feasible M1 accepted")
bad <- m; bad$pb05 <- -1; bad$pi05 <- bad$pv05 <- 1; bad$pn05 <- 9999
check(!valid(bad,"m1_mech"),"negative paired cells rejected")
bad <- m; for(q in c("05","001","51","68","zero")) bad[[paste0("e",q)]]<-1
for(q in c("05","001")) {bad[[paste0("pv",q)]]<-1;bad[[paste0("pn",q)]]<-9999}
check(!valid(bad,"m1_mech"),"impossible plus-one zero and shared-count identity")
s5 <- cbind(mk("s5_real",10000)[rep(1,8),],data.frame(measure=S5_MEASURES,n_subj=400,d05=0,d001=0,dzero=0,paired_n=0))
for(q in c("05","001")) for(k in c("both","aovp_only","ref_only","neither")) s5[[paste0("pr",q,"_",k)]]<-0L
check(!valid(s5,"s5_real"),"eligible S5 requires fixed paired subset")
s5$paired_n <- 1000; s5$pr05_neither <- s5$pr001_neither <- 1000
check(valid(s5,"s5_real"),"feasible S5 accepted")
bad<-s5;bad$d05<-bad$d001<-1;bad$pr001_aovp_only<-1;bad$pr001_neither<-999
check(!valid(bad,"s5_real"),"paired stricter cutoff subset")
bad<-s5;bad$dzero<--1;check(!valid(bad,"s5_real"),"negative literal-zero tally")
d<-tempfile();dir.create(d)
for(h in c("lh","rh")) writeLines(c("# Measure ThickAvg, test, sample, 2.7, mm","only 30 10 20 1.2"),file.path(d,paste0(h,".aparc.stats")))
v<-fs_subject_measures(d)
check(v[["mean_thickness"]]==2.7 && is.na(v[["total_area"]]),"preserve header, refuse partial atlas")
set.seed(735000002); invisible(sample.int(400,391)); old <- .Random.seed; expected <- sample.int(400,391)
.Random.seed <- old; invisible(with_reference_seed(881100001, sample.int(391,56))); check(identical(sample.int(400,391),expected),"reference RNG restores historical stream")
.Random.seed <- old; invisible(try(with_reference_seed(881100001, stop("fixture")),silent=TRUE));check(identical(.Random.seed,old),"reference RNG restores on error")
# Stronger sequence regression: stub historical fit consumes RNG and
# records assigned ordered synthetic values; compare exact arrays and tallies
# across no pairing, reduced pairing and full pairing, with two eligible pools.
saved_fit<-run_aovp
fake<-data.frame(subject=sprintf("fixture%03d",1:400),stringsAsFactors=FALSE)
for(mn in S5_MEASURES) fake[[mn]]<-rep(NA_real_,400)
fake[[S5_MEASURES[1]]]<-seq_len(400)/1000
fake[[S5_MEASURES[2]]]<-rev(seq_len(400))/1000
track<-list()
run_aovp<-function(formula,data,ca) {track[[length(track)+1L]]<<-data$y; runif(1)}
a<-run_chunk_s5("s5_real",1,3,fake,paired_per_chunk=0);aa<-track
track<-list();metrics<-NULL;b<-run_chunk_s5("s5_real",1,3,fake,paired_per_chunk=1,timing_callback=function(x)metrics<<-x);bb<-track
check(identical(names(metrics),c("paired_s","remainder_s","total_s"))&&all(is.finite(metrics))&&all(metrics>=0)&&abs(metrics[1]+metrics[2]-metrics[3])<1e-8,"timing callback separates pair block and remainder (stubbed fit)")
track<-list();c<-run_chunk_s5("s5_real",1,3,fake,paired_per_chunk=3);cc<-track
run_aovp<-saved_fit
check(identical(aa,bb)&&identical(aa,cc)&&identical(a[c("d05","d001","dzero")],b[c("d05","d001","dzero")])&&
  identical(a[c("d05","d001","dzero")],c[c("d05","d001","dzero")]),"S5 historical sequence/tallies invariant across pairing budgets (stubbed historical fit)")
set.seed(484551); y <- rnorm(391)+1e10
set.seed(8232); b <- perm_exceed_count(y,5000)
set.seed(8232); z <- y-y[1]; obs <- abs(391*sum(z[1:56])-56*sum(z))
b0<-sum(replicate(5000, abs(391*sum(z[sample.int(391,56)])-56*sum(z))>=obs))
check(b==b0,"centered independent statistic matches brute force")
# Full-sized impossible S4 fixture: no verdict, nonzero exit even if a
# complete miniature plan was deliberately fabricated.
d<-tempfile();dir.create(d);dir.create(file.path(d,"work","chunks"),recursive=TRUE)
pl<-data.frame(id="s4_f51_null",total_reps=10000,chunk_reps=250)
write.csv(pl,file.path(d,"fixture.csv"),row.names=FALSE)
for(i in 1:40){
  z<-s4;z$chunk<-i;z$rstart<-(i-1)*250+1;z$fwer_reps<-250
  z$false_holm_sum<-z$total_disc_sum<-0
  write.csv(z,file.path(d,"work","chunks",chunk_filename("s4_f51_null",i)),row.names=FALSE)
}
runagg<-function(extra=character()) suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),
  c("--vanilla",shQuote(file.path(root,"R","aggregate.R")),shQuote(d),extra),stdout=TRUE,stderr=TRUE))
a<-runagg(c("--synthetic-fixture",shQuote(file.path(d,"fixture.csv"))))
check(!is.null(attr(a,"status"))&&!any(grepl("Holm FAILS",readLines(file.path(d,"RESULTS-FIXTURE.md")),fixed=TRUE)),"complete impossible S4 fixture suppressed")
a<-runagg()
check(!is.null(attr(a,"status"))&&!file.exists(file.path(d,"RESULTS-PC.md"))&&any(grepl("INTEGRITY FAILURE",readLines(file.path(d,"AGGREGATION-STATUS.md")),fixed=TRUE)),"raw production aggregator without manifest fails closed")
# Hidden chunk detection and incomplete-index pooling.
d<-tempfile();dir.create(d)
p<-suite_plan();p<-p[p$id=="s4_f51_null",]; z<-s4; z$chunk<-2;z$rstart<-251
write.csv(z,file.path(d,"s4_f51_null__c0002.csv"),row.names=FALSE)
writeLines("canary",file.path(d,".hidden.csv"))
v<-validate_chunk_dir(d,p)
check(identical(v$unexpected,".hidden.csv")&&v$s4_f51_null$valid_chunks==1&&nrow(v$s4_f51_null$data)==6,"hidden file rejected and chunk 2 preserved")
cat("A4 regression checks complete\n")
