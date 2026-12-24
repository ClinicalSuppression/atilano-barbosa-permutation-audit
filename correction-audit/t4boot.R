# T4 bootstrap arm: 200 regime-(ii) datasets x 200 bootstrap resamples, coding (a)
# 8-level factor. Records significance flips, |delta est| > 0.1, and absence of the
# single AA $75-100k participant (band 7, g=1) from the resample.
dir.create("chunks", showWarnings = FALSE)
out <- "chunks/t4boot.csv"
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261225 + 777)
rows <- vector("list", 200); 
for (j in 1:200) {
  d <- gen_covariates(); d$y <- gen_y(d, 2)
  parent <- fit_g(y ~ g + age + fem + educ + band, d)
  flips <- 0; big <- 0; absent <- 0; ok <- 0
  for (b in 1:200) {
    idx <- sample(nrow(d), replace = TRUE)
    db <- d[idx, ]
    if (!any(db$g == 1 & db$band == 7)) absent <- absent + 1
    rb <- tryCatch(fit_g(y ~ g + age + fem + educ + band, db), error = function(e) NULL)
    if (is.null(rb)) next
    ok <- ok + 1
    if ((rb["p"] < 0.05) != (parent["p"] < 0.05)) flips <- flips + 1
    if (abs(rb["est"] - parent["est"]) > 0.1) big <- big + 1
  }
  rows[[j]] <- data.frame(dataset = j, parent_est = parent["est"], parent_p = parent["p"],
                          ok = ok, flip_rate = flips / ok, bigshift_rate = big / ok,
                          cell_absent_rate = absent / 200)
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
