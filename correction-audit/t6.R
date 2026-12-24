# T6: matching simulation on regime (ii). Args: chunk (1..4), 500 datasets each.
# Exact on sex; greedy NN without replacement on Mahalanobis (age, educ, inc_mid).
args <- commandArgs(trailingOnly = TRUE)
chunk <- as.integer(args[1])
dir.create("chunks", showWarnings = FALSE)
out <- sprintf("chunks/t6-c%d.csv", chunk)
if (file.exists(out)) { cat("skip", out, "\n"); quit(status = 0) }
source("sim-common.R")
set.seed(20261226 + chunk)
rows <- vector("list", 500 * 3); k <- 0
for (i in 1:500) {
  d <- gen_covariates(); d$y <- gen_y(d, 2)
  X <- cbind(d$age, d$educ, d$inc_mid); S <- cov(X)
  aa <- which(d$g == 1); w <- which(d$g == 0)
  avail <- w; picked <- integer(0)
  for (a in aa[sample(length(aa))]) {
    cand <- avail[d$fem[avail] == d$fem[a]]
    if (length(cand) == 0) next
    dm <- mahalanobis(X[cand, , drop = FALSE], X[a, ], S)
    pick <- cand[which.min(dm)]
    picked <- c(picked, pick); avail <- setdiff(avail, pick)
  }
  dm_data <- d[c(aa, picked), ]
  ra <- fit_g(y ~ g, dm_data)
  rb <- fit_g(y ~ g + age + fem + educ + band, dm_data)
  rc <- fit_g(y ~ g + age + fem + educ + band, d)
  for (m in list(list("matched_unadj", ra), list("matched_ancova", rb), list("full_ancova", rc))) {
    k <- k + 1
    rows[[k]] <- data.frame(dataset = i, method = m[[1]], npairs = length(picked),
                            est = m[[2]]["est"], p = m[[2]]["p"])
  }
}
write.csv(do.call(rbind, rows), out, row.names = FALSE)
cat("wrote", out, "\n")
