library(lmPerm)
N <- 391; group <- factor(c(rep("A",56), rep("B",335)))
t0 <- proc.time()[3]
for (r in 1:20) { set.seed(42+r); y <- rnorm(N); d <- data.frame(y=y, group=group)
  invisible(capture.output(f <- aovp(y ~ group, data=d, perm="Prob", maxIter=5000, Ca=0.001, nCycle=1000))) }
cat("Ca=0.001: 20 reps in", round(proc.time()[3]-t0,2), "s\n")
