# T1 attenuation audit + T5(a) Holm recalculation under the plus-one floor.
# Input: paper-tables-2-4.csv (transcribed from PMC10773238 Tables 2-4, 2026-12-23).
# n: AA = 56, White = 335 (analysis sample per the tables' headers).
d <- read.csv("paper-tables-2-4.csv", stringsAsFactors = FALSE)
n1 <- 56; n2 <- 335

# --- T1: raw Cohen's d (AA - White), pooled SD; raw Welch t and p for reference ---
sp <- sqrt(((n1 - 1) * d$sd_aa^2 + (n2 - 1) * d$sd_w^2) / (n1 + n2 - 2))
d$cohens_d <- (d$mean_aa - d$mean_w) / sp
se_welch <- sqrt(d$sd_aa^2 / n1 + d$sd_w^2 / n2)
t_welch <- (d$mean_aa - d$mean_w) / se_welch
df_welch <- se_welch^4 / ((d$sd_aa^2 / n1)^2 / (n1 - 1) + (d$sd_w^2 / n2)^2 / (n2 - 1))
d$welch_p <- 2 * pt(-abs(t_welch), df_welch)

# --- T5(a): replace sub-floor raw p with the plus-one floor 1/5001, Holm within family ---
floor_p <- 1 / 5001
d$raw_p_floor <- ifelse(d$raw_p_printed < floor_p, floor_p, d$raw_p_printed)
d$holm_floor <- ave(d$raw_p_floor, d$modality, FUN = function(p) p.adjust(p, method = "holm"))
# NOTE: Holm within a family must use ALL family p-values. Only the significant rows are
# printed. Because Holm adjusted p for the smallest k p-values depends only on their ranks
# and the family size m (when the remaining p-values are all larger), and every printed row
# was significant after Holm in the paper (so all printed rows rank above every unprinted
# row), p.adjust on the printed subset with n = family_n reproduces the family Holm values
# for these rows. p.adjust's n argument does exactly this:
d$holm_floor <- ave(seq_len(nrow(d)), d$modality, FUN = function(i) i) # placeholder
d$holm_floor <- unsplit(lapply(split(d, d$modality), function(x) {
  p.adjust(x$raw_p_floor, method = "holm", n = x$family_n[1])
}), d$modality)

d$sig_05  <- d$holm_floor < 0.05
d$sig_01  <- d$holm_floor < 0.01
d$sig_001 <- d$holm_floor < 0.001

write.csv(d, "t1-t5a-results.csv", row.names = FALSE)

for (m in c("Volume", "Thickness", "Area")) {
  x <- d[d$modality == m, ]
  cat(sprintf("\n== %s (family n=%d, printed rows=%d) ==\n", m, x$family_n[1], nrow(x)))
  cat(sprintf("raw |d|: min %.2f median %.2f max %.2f ; positive d: %d, negative d: %d\n",
              min(abs(x$cohens_d)), median(abs(x$cohens_d)), max(abs(x$cohens_d)),
              sum(x$cohens_d > 0), sum(x$cohens_d < 0)))
  cat(sprintf("raw Welch p < 0.05 unadjusted: %d of %d ; < 0.001: %d\n",
              sum(x$welch_p < 0.05), nrow(x), sum(x$welch_p < 0.001)))
  cat(sprintf("T5a Holm(floor): sig .05: %d ; sig .01: %d ; sig .001: %d ; min adj %.4f max adj %.4f\n",
              sum(x$sig_05), sum(x$sig_01), sum(x$sig_001), min(x$holm_floor), max(x$holm_floor)))
}
cat(sprintf("\nTOTAL: rows %d ; floor rows (printed 2e-16): %d\n", nrow(d), sum(d$raw_p_printed < floor_p)))
cat(sprintf("T5a overall: sig .05: %d/49 ; sig .01: %d/49 ; sig .001: %d/49\n",
            sum(d$sig_05), sum(d$sig_01), sum(d$sig_001)))
# consistency check: the three non-floor rows should reproduce the paper's printed adjusted p
chk <- d[d$raw_p_printed >= floor_p, ]
print(chk[, c("modality", "measure", "raw_p_printed", "adj_p_printed", "holm_floor")])
