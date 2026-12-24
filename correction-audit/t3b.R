# T3b: surface-area arm. No group effect; paper's handling (no head-size term)
# vs the same model + ICV covariate. Args: chunk (1..10). 1,000 datasets each.
args <- commandArgs(trailingOnly = TRUE)
chunk <- as.integer(args[1])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t3b-c%02d.csv", chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261224 + 9000 + chunk)
rows <- vector("list", 1000 * 2); k <- 0
for (i in 1:1000) {
  d <- gen_covariates()
  icv <- ifelse(d$fem == 1, rnorm(nrow(d), 1240, 105), rnorm(nrow(d), 1420, 115))
  d$icv <- icv
  d$A <- 148000 + 95 * (icv - 1340) + rnorm(nrow(d), 0, 4500)
  r1 <- fit_g(A ~ g + age + fem + educ + band, d)          # paper's handling
  r2 <- fit_g(A ~ g + age + fem + educ + band + icv, d)    # + head-size term
  k <- k + 1; rows[[k]] <- data.frame(dataset = i, method = "paper_no_icv", est = r1["est"], p = r1["p"])
  k <- k + 1; rows[[k]] <- data.frame(dataset = i, method = "with_icv", est = r2["est"], p = r2["p"])
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
