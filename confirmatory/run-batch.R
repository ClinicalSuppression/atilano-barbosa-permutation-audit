library(lmPerm)
args <- commandArgs(trailingOnly = TRUE)
batch <- as.integer(args[1]); seed0 <- as.numeric(args[2]); R <- as.integer(args[3])
N <- 391; A <- 56
group <- factor(c(rep("A", A), rep("B", N - A)))
cuts <- c(.05, .001, .05/51, .05/68)
tally <- function(p, acc) { for (j in seq_along(cuts)) if (p < cuts[j]) acc[j] <- acc[j] + 1L; if (p == 0) acc[5] <- acc[5] + 1L; acc }
c1 <- integer(5); c2 <- integer(5); c3 <- integer(5)
t0 <- proc.time()[3]
for (r in seq_len(R)) {
  set.seed(seed0 + r)
  y <- rnorm(N)
  d <- data.frame(y = y, group = group)
  invisible(capture.output(f1 <- aovp(y ~ group, data = d, perm = "Prob", maxIter = 5000, Ca = 0.1, nCycle = 1000)))
  invisible(capture.output(f2 <- aovp(y ~ group, data = d, perm = "Prob", maxIter = 5000, Ca = 0.001, nCycle = 1000)))
  pf <- summary(lm(y ~ group, data = d))$fstatistic
  p3 <- pf(pf[1], pf[2], pf[3], lower.tail = FALSE)
  c1 <- tally(f1$perm$P[2, 1], c1); c2 <- tally(f2$perm$P[2, 1], c2); c3 <- tally(p3, c3)
  if (r %% 5000 == 0) cat("batch", batch, "rep", r, "elapsed", round(proc.time()[3] - t0), "s\n", flush.console())
}
el <- round(proc.time()[3] - t0, 1)
row <- data.frame(batch = batch, seed = seed0, reps = R, elapsed_s = el,
  d05 = c1[1], d001 = c1[2], d51 = c1[3], d68 = c1[4], dzero = c1[5],
  t05 = c2[1], t001 = c2[2], t51 = c2[3], t68 = c2[4], tzero = c2[5],
  p05 = c3[1], p001 = c3[2], p51 = c3[3], p68 = c3[4], pzero = c3[5])
write.table(row, file = args[4], sep = ",", row.names = FALSE,
            col.names = !file.exists(args[4]), append = TRUE)
cat("BATCH", batch, "DONE elapsed", el, "s default:", paste(c1, collapse = ","), " tol.001:", paste(c2, collapse = ","), " param:", paste(c3, collapse = ","), "\n")
