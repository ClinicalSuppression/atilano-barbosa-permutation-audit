args <- commandArgs(TRUE); if(length(args)!=1) stop("usage: preflight.R <root>")
root <- args[1]
for(f in c("common.R","chunk-lib.R","validate.R","provenance.R")) source(file.path(root,"R",f))
plan<-canonical_plan(root,paste(rep("0",32),collapse=""))
if (plan$total_reps[plan$id=="s5_real"]>0)
  invisible(read_measures(file.path(root,"work","measures.csv")))
cat("Canonical plan and enabled cache pass\n")
