# Aggregation for the correction-audit simulations. Applies PLAN.md decision rules.
wilson <- function(x, n, z = 1.959964) {
  p <- x / n; den <- 1 + z^2 / n
  ctr <- (p + z^2 / (2 * n)) / den
  half <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / den
  c(lo = ctr - half, hi = ctr + half)
}
summ <- function(est, p, planted = NA) {
  n <- length(p); rej <- mean(p < 0.05); w <- wilson(sum(p < 0.05), n)
  out <- data.frame(n = n, mean_est = mean(est), rej = rej, rej_lo = w[1], rej_hi = w[2])
  if (!is.na(planted) && planted != 0) out$pct_removed <- 100 * (1 - mean(est) / planted)
  out
}
load_chunks <- function(pat) {
  fs <- list.files("chunks", pattern = pat, full.names = TRUE)
  if (!length(fs)) return(NULL)
  do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE))
}

cat("================ T2 ================\n")
planted <- c(`1` = 0, `2` = 0.6525, `3` = 0.65)
t2all <- NULL
for (r in 1:3) {
  fs <- list.files("chunks", pattern = sprintf("^t2-r%d-c", r), full.names = TRUE)
  x <- do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE)); x$regime <- r
  t2all <- rbind(t2all, x)
}
for (r in 1:3) for (m in c("M0", "M1", "M2", "M3", "M4")) {
  x <- t2all[t2all$regime == r & t2all$model == m, ]
  s <- summ(x$est, x$p, planted[as.character(r)])
  cat(sprintf("regime %d %s: n=%d mean_est=%.4f rej=%.4f [%.4f, %.4f]%s\n",
              r, m, s$n, s$mean_est, s$rej, s$rej_lo, s$rej_hi,
              if ("pct_removed" %in% names(s)) sprintf("  removed=%.1f%% of planted", s$pct_removed) else ""))
}
cat("\n-- T2 permutation spot-check (M4, chunk-1 datasets) --\n")
for (r in 1:2) {
  xp <- read.csv(sprintf("chunks/t2perm-r%d.csv", r), stringsAsFactors = FALSE)
  xl <- read.csv(sprintf("chunks/t2-r%d-c01.csv", r), stringsAsFactors = FALSE)
  xl <- xl[xl$model == "M4", ]; xl <- xl[order(xl$dataset), ]
  cat(sprintf("regime %d: aovp rej=%.4f ; parametric rej (same datasets)=%.4f\n",
              r, mean(xp$p_aovp < 0.05), mean(xl$p < 0.05)))
}

cat("\n================ T3 ================\n")
for (sc in 1:4) {
  fs <- list.files("chunks", pattern = sprintf("^t3-s%d-c", sc), full.names = TRUE)
  x <- do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE))
  for (m in c("ratio", "covariate", "residual", "raw")) {
    xm <- x[x$method == m, ]
    s <- summ(xm$est, xm$p)
    flip <- if (sc %in% c(2, 4)) mean(xm$est < 0) else NA
    cat(sprintf("S%d %-9s: n=%d mean_est=%.5f rej=%.4f [%.4f, %.4f]%s\n",
                sc, m, s$n, s$mean_est, s$rej, s$rej_lo, s$rej_hi,
                if (!is.na(flip)) sprintf("  signflip=%.4f", flip) else ""))
  }
}
cat("\n-- T3b surface area (null) --\n")
fs <- list.files("chunks", pattern = "^t3b-c", full.names = TRUE)
x <- do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE))
for (m in c("paper_no_icv", "with_icv")) {
  xm <- x[x$method == m, ]; s <- summ(xm$est, xm$p)
  cat(sprintf("%-12s: n=%d mean_est=%.1f rej=%.4f [%.4f, %.4f]\n", m, s$n, s$mean_est, s$rej, s$rej_lo, s$rej_hi))
}

cat("\n================ T4 ================\n")
for (r in 2:3) {
  fs <- list.files("chunks", pattern = sprintf("^t4-r%d-c", r), full.names = TRUE)
  x <- do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE))
  for (cd in c("factor8", "continuous", "factor3")) {
    xm <- x[x$coding == cd, ]; s <- summ(xm$est, xm$p, planted[as.character(r)])
    cat(sprintf("regime %d %-10s: n=%d mean_est=%.4f sd_est=%.4f mean_se=%.4f rej=%.4f%s\n",
                r, cd, s$n, s$mean_est, sd(xm$est), mean(xm$se), s$rej,
                sprintf("  removed=%.1f%%", s$pct_removed)))
  }
}
tb <- read.csv("chunks/t4boot.csv", stringsAsFactors = FALSE)
cat(sprintf("bootstrap arm: %d parent datasets ; mean flip rate=%.3f ; mean |dest|>0.1 rate=%.3f ; mean AA-band7-cell absent rate=%.3f (analytic 0.368)\n",
            nrow(tb), mean(tb$flip_rate), mean(tb$bigshift_rate), mean(tb$cell_absent_rate)))

cat("\n================ T6 ================\n")
fs <- list.files("chunks", pattern = "^t6-c", full.names = TRUE)
x <- do.call(rbind, lapply(fs, read.csv, stringsAsFactors = FALSE))
for (m in c("matched_unadj", "matched_ancova", "full_ancova")) {
  xm <- x[x$method == m, ]; s <- summ(xm$est, xm$p, 0.6525)
  cat(sprintf("%-14s: n=%d mean_pairs=%.1f mean_est=%.4f rej=%.4f  removed=%.1f%% of planted total\n",
              m, s$n, mean(xm$npairs), s$mean_est, s$rej, s$pct_removed))
}
