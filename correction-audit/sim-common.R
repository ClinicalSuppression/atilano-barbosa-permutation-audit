# Common data-generating process for the correction-audit simulations.
# All parameters frozen in REGISTRATION.md (from the paper's Table 1).
N_AA <- 56L; N_W <- 335L
INC_MID <- c(5, 15, 25, 35, 45, 62.5, 87.5, 125)
AA_INC <- c(7, 10, 9, 10, 5, 8, 1, 6); W_INC <- c(12, 22, 34, 32, 39, 76, 53, 67)
EDUC_MU <- 15.04; EDUC_SD <- 1.72; INC_MU <- 61.9; INC_SD <- 33.5
AGE_MU <- 29.14; AGE_SD <- 3.60

gen_covariates <- function() {
  n <- N_AA + N_W
  g <- c(rep(1L, N_AA), rep(0L, N_W)); i1 <- g == 1L
  age <- numeric(n); fem <- numeric(n); educ <- numeric(n); band <- integer(n)
  age[i1] <- rnorm(N_AA, 29.25, 3.62);  age[!i1] <- rnorm(N_W, 29.12, 3.60)
  fem[i1] <- rbinom(N_AA, 1, 0.589);    fem[!i1] <- rbinom(N_W, 1, 0.442)
  educ[i1] <- rnorm(N_AA, 14.41, 1.90); educ[!i1] <- rnorm(N_W, 15.15, 1.69)
  band[i1] <- sample(1:8, N_AA, replace = TRUE, prob = AA_INC)
  band[!i1] <- sample(1:8, N_W, replace = TRUE, prob = W_INC)
  inc_mid <- INC_MID[band]
  data.frame(g = g, age = age, fem = fem, educ = educ,
             band = factor(band, levels = 1:8), inc_mid = inc_mid,
             age_z = (age - AGE_MU) / AGE_SD,
             educ_z = (educ - EDUC_MU) / EDUC_SD,
             inc_z = (inc_mid - INC_MU) / INC_SD)
}

gen_y <- function(d, regime) {
  base <- 0.30 * d$age_z + 0.40 * d$fem
  if (regime == 1) return(base + 0.25 * d$educ_z + 0.25 * d$inc_z + rnorm(nrow(d), 0, 0.85))
  if (regime == 2) return(0.25 * d$g + base + 0.35 * d$educ_z + 0.35 * d$inc_z + rnorm(nrow(d), 0, 0.85))
  if (regime == 3) return(0.65 * d$g + base + 0.25 * d$educ_z + 0.25 * d$inc_z + rnorm(nrow(d), 0, 0.85))
  stop("bad regime")
}

fit_g <- function(formula, data) {
  s <- summary(lm(formula, data = data))$coefficients
  c(est = unname(s["g", 1]), se = unname(s["g", 2]), p = unname(s["g", 4]))
}
