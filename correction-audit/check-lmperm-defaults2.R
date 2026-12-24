suppressMessages(library(lmPerm))
set.seed(7)
g <- factor(c(rep(1, 56), rep(0, 335)))
y <- rnorm(391) + 1.2 * (g == "1")   # strong effect, tiny true p
f <- aovp(y ~ g, perm = "Prob")      # NO control arguments, exactly as the paper's code calls it
s <- capture.output(summary(f))
cat(grep("Iteration|Pr\\(Prob\\)", s, value = TRUE), sep = "\n")
