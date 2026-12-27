# Produces only names and SHA-256s of validated aggregate chunks, never measurements.
args<-commandArgs(TRUE);if(length(args)!=2L)stop("usage: checkpoint-preflight.R <run_root> <inventory.csv>")
root<-normalizePath(args[1]);out<-args[2]
for(f in c("common.R","chunk-lib.R","validate.R","provenance.R"))source(file.path(root,"R",f))
id<-verify_runtime(root);plan<-canonical_plan(root,id)
d<-file.path(root,"work","chunks");val<-validate_chunk_dir(d,plan)
if(length(val$unexpected)||any(vapply(plan$id,function(a)val[[a]]$status=="invalid",logical(1))))stop("invalid chunk set; cannot checkpoint")
if(!verify_chunk_inventory(d,val$inventory)||verify_production_run(root)!=id)stop("inventory changed during checkpoint validation")
write.csv(data.frame(name=as.character(names(val$inventory)),sha256=unname(val$inventory)),out,row.names=FALSE)
