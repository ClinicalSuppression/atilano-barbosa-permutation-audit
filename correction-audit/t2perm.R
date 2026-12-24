# T2 permutation spot-check: the same 1,000 datasets as t2.R chunk 1 of the regime
# (identical seed stream; datasets are pre-generated BEFORE any aovp call so the
# permutation RNG cannot contaminate later datasets), M4 only, aovp with package
# defaults exactly as the paper's code calls it.
# Args: regime (1 or 2). Output: chunks/t2perm-r<regime>.csv (skip if exists).
args <- commandArgs(trailingOnly = TRUE)
regime <- as.integer(args[1])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t2perm-r%d.csv", regime)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
suppressMessages(library(lmPerm))
set.seed(20261223 + 1000 * regime + 1)
sets <- vector("list", 1000)
for (i in 1:1000) { d <- gen_covariates(); d$y <- gen_y(d, regime); sets[[i]] <- d }
ps <- numeric(1000)
for (i in 1:1000) {
  f <- aovp(y ~ g + age + fem + educ + band, data = sets[[i]], perm = "Prob")
  ps[i] <- f$perm$P[2, 1]  # race-term permutation p
}
write.csv(data.frame(dataset = 1:1000, p_aovp = ps), out, row.names = FALSE)
cat("wrote", out, "\n")
