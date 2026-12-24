# T6 desk arm: power arithmetic for the paper's matched subsample (n = 56 vs 56),
# using the 17 surface-area rows' raw |d| from the T1 table.
d <- read.csv("t1-t5a-results.csv", stringsAsFactors = FALSE)
a <- d[d$modality == "Area", ]
pow <- function(dv, alpha, n1 = 56, n2 = 56) {
  ncp <- dv / sqrt(1 / n1 + 1 / n2)
  zc <- qnorm(1 - alpha / 2)
  pnorm(ncp - zc) + pnorm(-ncp - zc)
}
mde <- (qnorm(0.975) + qnorm(0.80)) * sqrt(2 / 56)
cat(sprintf("MDE (alpha=.05, 80%% power, 56/56): d = %.3f\n", mde))
for (al in c(0.05, 0.05 / 68)) {
  pw <- pow(abs(a$cohens_d), al)
  cat(sprintf("alpha=%.5f: mean power %.3f ; expected survivors of 17 = %.1f ; P(0 survivors, independence) = %.3g\n",
              al, mean(pw), sum(pw), prod(1 - pw)))
}
# At the median raw area |d| = 0.71:
cat(sprintf("power at d=0.65: alpha .05 -> %.3f ; Bonferroni .05/68 -> %.3f\n", pow(0.65, 0.05), pow(0.65, 0.05 / 68)))
