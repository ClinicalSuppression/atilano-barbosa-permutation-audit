args<-commandArgs(trailingOnly=TRUE); root<-args[1]
source(file.path(root,'R/common.R'));source(file.path(root,'R/chunk-lib.R'));source(file.path(root,'R/validate.R'))
plan<-load_run_plan(root);plan$run_id<-'a2880c9fdb454851af783069f4682fca'
attr(plan,'s5_pool_counts')<-setNames(rep(1113L,length(S5_MEASURES)),S5_MEASURES)
stopifnot(identical(as.character(plan$id),MANIFEST$id),identical(as.numeric(plan$total_reps),as.numeric(MANIFEST$total_reps)),identical(as.numeric(plan$chunk_reps),as.numeric(MANIFEST$chunk_reps)))
rows<-list();k<-0L
for(arm in plan$id)for(ch in seq_len(plan_n_chunks(plan,arm))) {
 f<-file.path(root,'work','chunks',chunk_filename(arm,ch))
 df<-read.csv(f,stringsAsFactors=FALSE,check.names=FALSE)
 v<-validate_chunk_df(df,arm,ch,plan)
 if(!v$ok)stop(f,': ',paste(v$errors,collapse='; '))
 k<-k+1L;rows[[k]]<-df
}
stopifnot(k==460L)
cat('R original validate_chunk_df: all ',k,' chunks passed. Total plan outer replicates ',sum(plan$total_reps),'\n',sep='')
pairbound<-function(u,v,n) {a<-binom.test(u,n,conf.level=.975)$conf.int;b<-binom.test(v,n,conf.level=.975)$conf.int;c(100*(u-v)/n,100*(a[1]-b[2]),100*(a[2]-b[1]))}
out<-list();i<-0L
for(arm in plan$id){
 d<-do.call(rbind,rows[vapply(rows,function(d)d$scenario[1]==arm,logical(1))])
 if(startsWith(arm,'s4_')) {
 stopifnot(s4_pooled_ok(d,plan_row(plan,arm)$total_reps,plan_n_chunks(plan,arm)))
 for(rho in c(.3,.45,.6))for(pr in c('aovp','honest')) {
  m<-d[d$rho==rho & d$procedure==pr,]
  i<-i+1;out[[i]]<-data.frame(group=paste(arm,rho,pr,sep='|'),reps=sum(m$reps),d05=NA,d001=NA,dzero=NA,fwer=sum(m$fwer_reps),delta=NA,lower=NA,upper=NA)
 }
 }else if(arm=='s5_real'){
 for(meas in S5_MEASURES){
  m<-d[d$measure==meas,];stopifnot(sum(m$reps)==1000000,sum(m$paired_n)==100000)
  b<-pairbound(sum(m$pr05_aovp_only),sum(m$pr05_ref_only),sum(m$paired_n))
  i<-i+1;out[[i]]<-data.frame(group=paste(arm,meas,sep='|'),reps=sum(m$reps),d05=sum(m$d05),d001=sum(m$d001),dzero=sum(m$dzero),fwer=NA,delta=b[1],lower=b[2],upper=b[3])
  cat(meas,' .05 bound ',paste(round(b,6),collapse=', '),' .001 bound ',paste(round(pairbound(sum(m$pr001_aovp_only),sum(m$pr001_ref_only),sum(m$paired_n)),6),collapse=', '),'\n')
 }
 }else if(arm=='m1_mech'){
 b<-pairbound(sum(d$pi05),sum(d$pv05),sum(d$reps))
 i<-i+1;out[[i]]<-data.frame(group=arm,reps=sum(d$reps),d05=sum(d$a05),d001=sum(d$a001),dzero=sum(d$azero),fwer=NA,delta=b[1],lower=b[2],upper=b[3])
 cat('M1 .05 bound ',paste(round(b,6),collapse=', '),' .001 bound ',paste(round(pairbound(sum(d$pi001),sum(d$pv001),sum(d$reps)),6),collapse=', '),'\n')
 }else{
 i<-i+1;out[[i]]<-data.frame(group=arm,reps=sum(d$reps),d05=sum(d$d05),d001=sum(d$d001),dzero=sum(d$dzero),fwer=NA,delta=NA,lower=NA,upper=NA)
 }
}
write.csv(do.call(rbind,out),file.path(dirname(root),'R-independent-aggregate.csv'),row.names=FALSE)
cat('R pooled groups:',length(out),'\n')

