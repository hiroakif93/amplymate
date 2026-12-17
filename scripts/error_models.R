# Models 1-4 from dada2#1307, using the highest observed Q instead of fixed Q40.
# The high-Q floor is the issue's correction, not a strict monotonic constraint.
make_loess_errfun <- function(span = 0.75, degree = 2, log_weights = FALSE) {
  function(trans) {
    bases <- c("A", "C", "G", "T")
    q <- as.numeric(colnames(trans))
    highest_q <- max(which(colSums(trans) > 0))
    err <- matrix(0, nrow(trans), ncol(trans), dimnames = dimnames(trans))
    for (from in bases) {
      total <- colSums(trans[paste0(from, "2", bases), ])
      substitutions <- paste0(from, "2", setdiff(bases, from))
      for (substitution in substitutions) {
        log_rate <- log10((trans[substitution, ] + 1) / total)
        log_rate[is.infinite(log_rate)] <- NA
        fit <- loess(log_rate ~ q,
          weights = if (log_weights) log10(total) else total,
          span = span, degree = degree
        )
        pred <- predict(fit, q)
        observed <- which(!is.na(pred))
        pred[seq_along(pred) < min(observed)] <- pred[min(observed)]
        pred[seq_along(pred) > max(observed)] <- pred[max(observed)]
        rate <- pmin(0.25, pmax(1e-7, 10^pred))
        err[substitution, ] <- pmax(rate, rate[highest_q])
      }
      err[paste0(from, "2", from), ] <- 1 - colSums(err[substitutions, ])
    }
    err
  }
}

loessErrfun_mod1 <- make_loess_errfun(span = 2, log_weights = TRUE)
loessErrfun_mod2 <- make_loess_errfun()
loessErrfun_mod3 <- make_loess_errfun(log_weights = TRUE)
loessErrfun_mod4 <- make_loess_errfun(span = 0.95, degree = 1, log_weights = TRUE)
