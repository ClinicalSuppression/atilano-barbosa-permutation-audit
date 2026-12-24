suppressMessages(library(lmPerm))
for (fn in c("lmp", "aovp")) {
  b <- deparse(body(get(fn)))
  hits <- grep("5000|1000|0[.]1|maxIter|Ca", b, value = TRUE)
  cat("==", fn, "==\n"); cat(hits, sep = "\n"); cat("\n")
}
set.seed(42); y <- rnorm(391); g <- factor(c(rep(1, 56), rep(0, 335)))
f <- aovp(y ~ g, perm = "Prob")
cat("perm names:", paste(names(f$perm), collapse = ","), "\n")
cat("Iter used on a null draw:", f$perm$Iter, "\n")
