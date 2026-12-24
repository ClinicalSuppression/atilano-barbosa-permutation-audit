# T4: income coding. Args: regime (2 or 3), chunk (1..10). 1,000 datasets each.
# Full model, three income codings. Output: chunks/t4-r<regime>-c<chunk>.csv.
args <- commandArgs(trailingOnly = TRUE)
regime <- as.integer(args[1]); chunk <- as.integer(args[2])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t4-r%d-c%02d.csv", regime, chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261225 + 1000 * regime + chunk)
rows <- vector("list", 1000 * 3); k <- 0
for (i in 1:1000) {
  d <- gen_covariates(); d$y <- gen_y(d, regime)
  d$inc_cont <- d$inc_mid / 10
  d$band3 <- factor(ifelse(d$band %in% 1:3, 1, ifelse(d$band %in% 4:6, 2, 3)))
  ra <- fit_g(y ~ g + age + fem + educ + band, d)
  rb <- fit_g(y ~ g + age + fem + educ + inc_cont, d)
  rc <- fit_g(y ~ g + age + fem + educ + band3, d)
  for (m in list(list("factor8", ra), list("continuous", rb), list("factor3", rc))) {
    k <- k + 1
    rows[[k]] <- data.frame(dataset = i, coding = m[[1]], est = m[[2]]["est"],
                            se = m[[2]]["se"], p = m[[2]]["p"])
  }
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
