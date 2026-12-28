ca<-commandArgs(FALSE); root<-normalizePath(file.path(dirname(sub('^--file=','',ca[grepl('^--file=',ca)])),'..'))
for(f in c('common.R','chunk-lib.R','validate.R')) source(file.path(root,'R',f))
ck<-function(x,label){if(!isTRUE(x))stop('FAIL: ',label);cat('PASS: ',label,'\n',sep='')}
a<-'s4_f51_null';p<-suite_plan();p<-p[p$id==a,];p$total_reps<-10000L
mk<-function(i)data.frame(scenario=a,chunk=i,rstart=(i-1L)*250L+1L,reps=250L,elapsed_s=1,suite_version=SUITE_VERSION,rho=rep(c(.3,.45,.6),each=2),procedure=rep(c('aovp','honest'),3),fwer_reps=0,false_holm_sum=0,planted_disc_sum=0,total_disc_sum=0,n_null=51,n_planted=0,stringsAsFactors=FALSE)
x<-mk(1);ck(validate_chunk_df(x,a,1,p)$ok,'canonical cells accepted')
x$rho[1]<-0.3000000000000001;stopifnot(x$rho[1]!=.3);ck(!validate_chunk_df(x,a,1,p)$ok,'near-equal rho rejected')
y<-mk(1);y$procedure[1]<-'honest';ck(!validate_chunk_df(y,a,1,p)$ok,'duplicate canonical cell rejected')
d<-tempfile();dir.create(d)
for(i in 1:40)write.csv(mk(i),file.path(d,chunk_filename(a,i)),row.names=FALSE)
v<-validate_chunk_dir(d,p);ck(v[[a]]$status=='complete'&&v[[a]]$valid_reps==10000,'complete canonical arm')
f<-file.path(d,chunk_filename(a,1));z<-readLines(f);z[2]<-sub(',0.3,',',0.3000000000000001,',z[2],fixed=TRUE);writeLines(z,f)
v<-validate_chunk_dir(d,p);ck(v[[a]]$status=='invalid','one noncanonical cell invalidates complete arm')
