# Smoke test / fidelity benchmark for the HCP secondary suite.
# Ideal null, N=391, groups 56/335, aovp defaults only. seed0 = 991001;
# replicate r uses seed 991001 + r, so the 1,000-replicate run executes
# seeds 991002..992001 (comment clarified by amendment A3; code unchanged).
# Usage: Rscript bench-smoke.R [reps]   (default 1000)
# Prints one line: COUNTS <d05>,<d001>,<d51>,<d68>,<dzero>
# Setup.ps1 compares the 1000-replicate counts EXACTLY against
# reference/bench-1000-counts.txt (generated on the reference VM, R 3.6.3 +
# lmPerm 2.1.0, identical script). Any mismatch = wrong environment; the
# suite must not run.
suppressMessages(library(lmPerm))
args <- commandArgs(trailingOnly = TRUE)
R <- if (length(args) >= 1) as.integer(args[1]) else 1000L
seed0 <- 991001
N <- 391; A <- 56
group <- factor(c(rep("A", A), rep("B", N - A)))
cuts <- c(.05, .001, .05/51, .05/68)
counts <- integer(5)
for (r in seq_len(R)) {
  set.seed(seed0 + r)
  y <- rnorm(N)
  d <- data.frame(y = y, group = group)
  invisible(capture.output(
    fit <- aovp(y ~ group, data = d, perm = "Prob", maxIter = 5000,
                Ca = 0.1, nCycle = 1000)))
  p <- fit$perm$P[2, 1]
  for (j in seq_along(cuts)) if (p < cuts[j]) counts[j] <- counts[j] + 1L
  if (p == 0) counts[5] <- counts[5] + 1L
}
cat("COUNTS ", paste(counts, collapse = ","), "\n", sep = "")
