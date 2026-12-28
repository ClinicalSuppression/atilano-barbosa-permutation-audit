ca<-commandArgs(FALSE);root<-normalizePath(file.path(dirname(sub('^--file=','',ca[grepl('^--file=',ca)])),'..'))
for(f in c('common.R','chunk-lib.R','validate.R','provenance.R'))source(file.path(root,'R',f))
ck<-function(x,label){if(!isTRUE(x))stop('FAIL: ',label);cat('PASS: ',label,'\n',sep='')}
p<-suite_plan();p<-p[p$id=='s5_real',];p$total_reps<-10000L;p$run_id<-paste(rep('a',32),collapse='')
counts<-setNames(c(400L,0L,rep(390L,6)),S5_MEASURES);attr(p,'s5_pool_counts')<-counts
d<-data.frame(scenario='s5_real',chunk=1L,rstart=1L,reps=10000L,elapsed_s=1,suite_version=SUITE_VERSION,measure=S5_MEASURES,n_subj=counts,d05=0,d001=0,dzero=0,paired_n=c(1000L,rep(0L,7)),run_id=p$run_id,stringsAsFactors=FALSE)
for(q in c('05','001'))for(k in c('both','aovp_only','ref_only','neither'))d[[paste0('pr',q,'_',k)]]<-if(k=='neither')d$paired_n else 0L
ck(validate_chunk_df(d,'s5_real',1,p)$ok,'matching mixed eligible/ineligible counts')
x<-d;x$n_subj[1]<-0;x$paired_n[1]<-0;x$pr05_neither[1]<-x$pr001_neither[1]<-0
ck(!validate_chunk_df(x,'s5_real',1,p)$ok,'forged empty eligible measure rejected')
x<-d;x$n_subj[2]<-400;x$paired_n[2]<-1000;x$pr05_neither[2]<-x$pr001_neither[2]<-1000
ck(!validate_chunk_df(x,'s5_real',1,p)$ok,'forged eligibility rejected')
attr(p,'s5_pool_counts')<-NULL;ck(!validate_chunk_df(d,'s5_real',1,p)$ok,'production S5 missing binding rejected')
