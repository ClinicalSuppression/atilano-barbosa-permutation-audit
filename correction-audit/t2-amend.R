# POST-REGISTRATION AMENDMENT (labelled as such in RESULTS.md).
# Regime (ii-b): aligned mediation. Identical to T2 regime (ii) except the planted
# direct effect is -0.25, so the SES-mediated path (minority group lower on
# education/income, positive SES slopes) runs in the SAME direction as the direct
# effect -- the configuration of the paper's thickness/area families (minority
# group smaller). Planted total = -0.25 - 0.35(0.43) - 0.35(0.72) = -0.6525.
# Reason for the amendment: as coded, regime (ii)'s +0.25 direct effect made the
# mediated path oppose it (the volume-family configuration); the aligned case is
# the other half of PLAN T2's question and is run here, flagged, not hidden.
# Args: chunk (1..10). 1,000 datasets each. Seed = 20261223 + 500000 + chunk.
args <- commandArgs(trailingOnly = TRUE)
chunk <- as.integer(args[1])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t2b-c%02d.csv", chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261223 + 500000 + chunk)
forms <- list(M0 = y ~ g, M1 = y ~ g + age + fem, M2 = y ~ g + age + fem + educ,
              M3 = y ~ g + age + fem + band, M4 = y ~ g + age + fem + educ + band)
rows <- vector("list", 1000 * length(forms)); k <- 0
for (i in 1:1000) {
  d <- gen_covariates()
  d$y <- -0.25 * d$g + 0.30 * d$age_z + 0.40 * d$fem + 0.35 * d$educ_z + 0.35 * d$inc_z +
         rnorm(nrow(d), 0, 0.85)
  for (mn in names(forms)) {
    r <- fit_g(forms[[mn]], d); k <- k + 1
    rows[[k]] <- data.frame(dataset = i, model = mn, est = r["est"], p = r["p"])
  }
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
