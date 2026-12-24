# T2: leave-one-out covariate simulation. Args: regime (1..3), chunk (1..10).
# Each chunk = 1,000 datasets. Output: chunks/t2-r<regime>-c<chunk>.csv (skip if exists).
args <- commandArgs(trailingOnly = TRUE)
regime <- as.integer(args[1]); chunk <- as.integer(args[2])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t2-r%d-c%02d.csv", regime, chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261223 + 1000 * regime + chunk)
forms <- list(M0 = y ~ g,
              M1 = y ~ g + age + fem,
              M2 = y ~ g + age + fem + educ,
              M3 = y ~ g + age + fem + band,
              M4 = y ~ g + age + fem + educ + band)
rows <- vector("list", 1000 * length(forms)); k <- 0
for (i in 1:1000) {
  d <- gen_covariates(); d$y <- gen_y(d, regime)
  for (mn in names(forms)) {
    r <- fit_g(forms[[mn]], d); k <- k + 1
    rows[[k]] <- data.frame(dataset = i, model = mn, est = r["est"], p = r["p"])
  }
}
res <- do.call(rbind, rows)
write.csv(res, out, row.names = FALSE)
cat("wrote", out, nrow(res), "rows\n")
