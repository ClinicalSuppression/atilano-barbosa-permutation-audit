# T3: ICV handling, four-way comparison. Args: scenario (1..4), chunk (1..10).
# Output: chunks/t3-s<scenario>-c<chunk>.csv (skip if exists).
args <- commandArgs(trailingOnly = TRUE)
sc <- as.integer(args[1]); chunk <- as.integer(args[2])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t3-s%d-c%02d.csv", sc, chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261224 + 1000 * sc + chunk)
rows <- vector("list", 1000 * 4); k <- 0
for (i in 1:1000) {
  d <- gen_covariates()
  icv <- ifelse(d$fem == 1, rnorm(nrow(d), 1240, 105), rnorm(nrow(d), 1420, 115))
  if (sc >= 3) icv <- icv - 45 * d$g
  eps <- rnorm(nrow(d), 0, 60)
  V <- switch(sc,
              200 + 0.55 * icv + eps,          # S1 null with intercept
              0.55 * icv + 45 * d$g + eps,     # S2 direct effect only
              0.55 * icv + eps,                # S3 ICV mediator only
              0.55 * icv + 45 * d$g + eps)     # S4 both
  d$icv <- icv; d$V <- V; d$ratio <- V / icv
  ra <- fit_g(ratio ~ g + age + fem, d)
  rb <- fit_g(V ~ g + icv + age + fem, d)
  resid_v <- residuals(lm(V ~ icv, data = d))
  rc <- fit_g(resid_v ~ g + age + fem, transform(d, resid_v = resid_v))
  rd <- fit_g(V ~ g + age + fem, d)
  for (m in list(list("ratio", ra), list("covariate", rb), list("residual", rc), list("raw", rd))) {
    k <- k + 1
    rows[[k]] <- data.frame(dataset = i, method = m[[1]], est = m[[2]]["est"], p = m[[2]]["p"])
  }
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
