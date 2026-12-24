library(lmPerm)
N <- 391; A <- 56
group <- factor(c(rep("A", A), rep("B", N - A)))
args <- commandArgs(trailingOnly = TRUE)
R <- as.integer(args[1]); seed0 <- as.integer(args[2])
cuts <- c(.05, .001, .05/51, .05/68)
counts <- integer(5)
t0 <- proc.time()[3]
for (r in seq_len(R)) {
  set.seed(seed0 + r)
  y <- rnorm(N)
  d <- data.frame(y = y, group = group)
  fit <- aovp(y ~ group, data = d, perm = "Prob", maxIter = 5000, Ca = 0.1, nCycle = 1000)
  p <- fit$perm$P[2, 1]
  for (j in seq_along(cuts)) if (p < cuts[j]) counts[j] <- counts[j] + 1L
  if (p == 0) counts[5] <- counts[5] + 1L
  if (r %% 500 == 0) cat("rep", r, "elapsed", round(proc.time()[3] - t0, 1), "s counts", paste(counts, collapse=","), "\n", flush.console())
}
cat("DONE R=", R, " elapsed=", round(proc.time()[3] - t0, 2), "s counts=", paste(counts, collapse=","), "\n", sep="")
