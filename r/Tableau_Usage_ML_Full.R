# =====================================================================
# Tableau Usage ML - analysis and models (STEP 7)
#
# Input : research_dir/features/*.csv, made by etl/02_build_features.py
# Output: research_dir/output/  results text, review lists, graphs
# It never connects to MySQL, PostgreSQL or Tableau.
#
# HOW TO RUN: open in RStudio, highlight one SECTION at a time, Ctrl+Enter.
# "[cap-xx]" tags match the capture list in the run guide.
# If the script stops with an error: run sink() once, fix, restart at Section 0.
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 0 - Settings, packages, helpers                       [cap-10]
# ---------------------------------------------------------------------
RESEARCH_DIR    <- "C:/temp/tableau_ml_test"   # test first, then the real folder
TOP_K           <- 100      # accounts reviewers can check per week
RULE_DAYS       <- 21       # rule: flag if no login or view for this many days
DORMANT_DAYS    <- 90       # already inactive: no ML needed
DAILY_ALERTS    <- 20       # anomaly review capacity per day
USE_AUTOENCODER <- FALSE    # TRUE needs the torch package (see run guide)
SEED            <- 2026

FEAT <- file.path(RESEARCH_DIR, "features")
OUT  <- file.path(RESEARCH_DIR, "output")
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
while (sink.number() > 0) sink()
sink(file.path(OUT, "Tableau_ML_results.txt"), split = TRUE)
cat("Run:", format(Sys.time()), "|", R.version.string, "|", RESEARCH_DIR, "\n")

for (p in c("data.table", "lightgbm", "isotree", "cluster", "Matrix"))
  if (!requireNamespace(p, quietly = TRUE)) install.packages(p)
library(data.table)
RV <- list()                                   # headline values for the summary

snap_png <- function(name, plot_code, w = 1100, h = 700) {
  force(name)
  png(file.path(OUT, name), width = w, height = h, res = 110)
  tryCatch(plot_code(), finally = dev.off())
  plot_code()                                  # also show it in the Plots pane
}
# Average precision (PR-AUC). Tied scores are treated as one group.
avg_prec <- function(s, y) {
  if (sum(y) == 0) return(NA_real_)
  d <- data.table(s = s, y = y)[, .(tp = sum(y), n = .N), by = s][order(-s)]
  d[, `:=`(ctp = cumsum(tp), cn = cumsum(n))]
  sum(d$tp * d$ctp / d$cn) / sum(y)
}
# Precision and recall for the K highest-risk accounts, averaged over snapshots
top_k <- function(t, s, y, k = TOP_K) {
  d <- data.table(t = t, s = s, y = y)
  r <- d[order(-s), {
    kk <- min(k, ceiling(0.10 * .N))           # at most 10% of accounts
    .(p = mean(y[seq_len(kk)]), r = sum(y[seq_len(kk)]) / max(sum(y), 1), k = kk)
  }, by = t]
  c(precision_k = mean(r$p), recall_k = mean(r$r), k = round(mean(r$k)))
}

# ---------------------------------------------------------------------
# SECTION 1 - Import and check                                  [cap-11]
# ---------------------------------------------------------------------
meta   <- fread(file.path(FEAT, "feature_meta.csv"), colClasses = "character")
mval   <- function(k) meta$value[meta$key == k]
H      <- as.integer(mval("horizon"))
checks <- fread(file.path(FEAT, "data_checks.csv"))
uw     <- fread(file.path(FEAT, "user_week.csv"))
ud     <- fread(file.path(FEAT, "user_day.csv"))
ws     <- fread(file.path(FEAT, "weekly_usage.csv"))
dorm   <- fread(file.path(FEAT, "dormant.csv"), colClasses = list(
  character = c("last_interactive", "last_pat", "last_remote_ds")))
ac     <- fread(file.path(FEAT, "account_content.csv"))
ud[, date := as.Date(date)]; ws[, week := as.Date(week)]
cat("\n================ DATA CHECKS ================\n"); print(checks)
lab   <- uw[is_score == 0]
score <- uw[is_score == 1]
cat("\nLabelled rows:", nrow(lab), "| snapshots:", uniqueN(lab$t),
    "| accounts to score today:", nrow(score), "\n")
if (nrow(lab) == 0) stop("No labelled rows yet: more history is needed.")
by_snap <- lab[, .(accounts = .N, went_inactive = sum(label),
                   rate = round(mean(label), 3)), by = snapshot_date]
print(by_snap)

# ---------------------------------------------------------------------
# SECTION 2 - Usage over time: gaps, growth, seasonality        [cap-12]
# ---------------------------------------------------------------------
tot <- ws[site_key == "ALL"][order(week)]
snap_png("G1_weekly_usage.png", function() {
  op <- par(mfrow = c(1, 3)); on.exit(par(op))
  plot(tot$week, tot$views, type = "o", pch = 16, xlab = "", ylab = "Views", main = "Views per week")
  plot(tot$week, tot$logins, type = "o", pch = 16, xlab = "", ylab = "Logins", main = "Logins per week")
  plot(tot$week, tot$active_users, type = "o", pch = 16, xlab = "", ylab = "Users", main = "Active users")
})

# ---------------------------------------------------------------------
# SECTION 3 - Already dormant accounts: RULES ONLY              [cap-13]
# Usually the quickest licence saving, and it needs no model.
# ---------------------------------------------------------------------
n_days <- as.integer(mval("n_days"))
dorm[, keep_reason := fifelse(!is.na(last_remote_ds) & last_remote_ds != "", "remote data source use",
                      fifelse(!is.na(last_pat) & last_pat != "", "PAT use", ""))]
dl <- dorm[days_inactive >= DORMANT_DAYS][order(-days_inactive)]
cat("\nLicensed accounts:", nrow(dorm), "| inactive", DORMANT_DAYS, "+ days:", nrow(dl),
    "| of which with PAT or remote use:", sum(dl$keep_reason != ""), "\n")
print(dl[, .N, by = .(site_role, never_seen)])
cat("'never_seen' means not seen in", n_days, "days of data, not necessarily never.\n")
fwrite(dl, file.path(OUT, "dormant_review_list.csv"))
RV$dormant <- nrow(dl)

# =====================================================================
#            MODEL 1 - WHO WILL GO INACTIVE IN THE NEXT 30 DAYS?
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 4 - Split by time, with a gap                         [cap-14]
# Each label looks H days ahead. Without an H-day gap between the sets, training
# labels would overlap the test period and leak the answer.
# ---------------------------------------------------------------------
snaps <- sort(unique(lab$t)); n_s <- length(snaps); k_s <- ceiling(0.15 * n_s)
test_t  <- tail(snaps, k_s)
before  <- snaps[snaps + H <= min(test_t)]
valid_t <- tail(before, k_s)
train_t <- if (length(valid_t)) snaps[snaps + H <= min(valid_t)] else integer(0)
FULL <- length(train_t) >= 8 && length(valid_t) >= 2
if (!FULL) { train_t <- before; valid_t <- integer(0) }
if (!length(train_t)) stop("Not enough history for a leak-free test. Use Section 3 and wait.")
tr <- lab[t %in% train_t]; va <- lab[t %in% valid_t]; te <- lab[t %in% test_t]
cat("\nMODE:", if (FULL) "FULL" else "PILOT (short history: results are NOT decision-grade)", "\n")
print(data.table(set = c("train", "validate", "test"),
                 snapshots = c(length(train_t), length(valid_t), length(test_t)),
                 rows = c(nrow(tr), nrow(va), nrow(te)),
                 went_inactive = c(sum(tr$label), sum(va$label), sum(te$label))))
if (sum(tr$label) < 50 || sum(te$label) < 20 || uniqueN(tr$label) < 2)
  cat("WARNING: very few inactive cases. Treat every score below as unstable.\n")

# ---------------------------------------------------------------------
# SECTION 5 - Rule, logistic regression, LightGBM               [cap-15]
# ---------------------------------------------------------------------
not_x <- c("acct", "t", "snapshot_date", "is_score", "label")
xvars <- setdiff(names(lab), not_x)
xvars <- xvars[vapply(xvars, function(v) sd(tr[[v]]) > 0, logical(1))]
cat("\nFeatures:", paste(xvars, collapse = ", "), "\n")
raw_x <- function(d) as.matrix(d[, ..xvars])

fit_logit <- function(d) {                      # log scale, then z-scores from training
  X <- log1p(raw_x(d)); mu <- colMeans(X); s <- apply(X, 2, sd); s[s == 0] <- 1
  df <- data.frame(y = d$label, scale(X, mu, s), check.names = FALSE)
  list(m = suppressWarnings(glm(y ~ ., data = df, family = binomial())), mu = mu, s = s)
}
pred_logit <- function(f, d) suppressWarnings(as.numeric(predict(
  f$m, data.frame(scale(log1p(raw_x(d)), f$mu, f$s), check.names = FALSE), type = "response")))

lgb_par <- list(objective = "binary", metric = "binary_logloss", learning_rate = 0.03,
                num_leaves = 15, min_data_in_leaf = 50, feature_fraction = 0.8,
                bagging_fraction = 0.8, bagging_freq = 1, lambda_l2 = 5,
                seed = SEED, verbose = -1)
chosen <- "logistic"; best_iter <- NA
m_log <- fit_logit(tr)
if (FULL) {
  dtr <- lightgbm::lgb.Dataset(raw_x(tr), label = tr$label)
  dva <- lightgbm::lgb.Dataset.create.valid(dtr, raw_x(va), label = va$label)
  m_lgb <- lightgbm::lgb.train(lgb_par, dtr, nrounds = 1000, valids = list(valid = dva),
                               early_stopping_rounds = 50)
  best_iter <- max(1, m_lgb$best_iter)
  ap_v <- c(rule     = avg_prec(va$days_since_interactive, va$label),
            logistic = avg_prec(pred_logit(m_log, va), va$label),
            lightgbm = avg_prec(predict(m_lgb, raw_x(va)), va$label))
  cat("\nValidation PR-AUC (used to choose the model):\n"); print(round(ap_v, 3))
  if (ap_v["lightgbm"] > ap_v["logistic"] + 0.01) chosen <- "lightgbm"
} else cat("\nPILOT mode: LightGBM skipped, only the rule and logistic regression run.\n")
cat("Chosen model:", chosen, "\n")

# ---------------------------------------------------------------------
# SECTION 6 - One final test against the rule                   [cap-16, cap-17]
# ---------------------------------------------------------------------
p_te <- if (chosen == "lightgbm") predict(m_lgb, raw_x(te)) else pred_logit(m_log, te)
row_of <- function(s) c(pr_auc = avg_prec(s, te$label), top_k(te$t, s, te$label))
res <- rbind(rule_recency = row_of(te$days_since_interactive), model = row_of(p_te))
rownames(res)[2] <- chosen
cat("\nTEST period. Share that went inactive:", round(mean(te$label), 3), "\n")
print(round(res, 3))
rule_flag <- te$days_since_interactive >= RULE_DAYS
cat(sprintf("Yes/no rule (%d+ days): flagged %d | precision %.3f | recall %.3f\n", RULE_DAYS,
            sum(rule_flag), if (any(rule_flag)) mean(te$label[rule_flag]) else NA,
            sum(te$label[rule_flag]) / max(1, sum(te$label))))

# Uncertainty: resample whole accounts, because one account has several rows
set.seed(SEED)
idx <- split(seq_len(nrow(te)), te$acct)
boot <- replicate(500, {
  i <- unlist(idx[sample.int(length(idx), replace = TRUE)], use.names = FALSE)
  avg_prec(p_te[i], te$label[i]) - avg_prec(te$days_since_interactive[i], te$label[i])
})
ci <- quantile(boot, c(.025, .975), na.rm = TRUE)
cat(sprintf("PR-AUC gain over the rule: %.3f (95%% interval %.3f to %.3f)\n",
            res[2, "pr_auc"] - res[1, "pr_auc"], ci[1], ci[2]))
gate <- if (!FULL) "PILOT ONLY - do not act on the model" else
  if (ci[1] > 0 && res[2, "precision_k"] >= res[1, "precision_k"]) "PASS - model beats the rule" else
  "FAIL - keep using the rule"
cat("GATE 3:", gate, "\n")

# Calibration: does 30% risk mean about 30%?
cal <- data.table(p = p_te, y = te$label)
cal[, bin := pmin(9, floor(frank(p, ties.method = "first") / .N * 10))]
cal <- cal[, .(predicted = mean(p), actual = mean(y), n = .N), by = bin][order(bin)]
print(round(cal, 3)); cat("Brier score:", round(mean((p_te - te$label)^2), 4), "\n")
snap_png("G2_calibration.png", function() {
  lim <- c(0, max(cal$predicted, cal$actual, 0.05))
  plot(cal$predicted, cal$actual, pch = 16, xlim = lim, ylim = lim, xlab = "Predicted risk",
       ylab = "Actual share inactive", main = "Calibration, test period")
  abline(0, 1, col = "red", lty = 2)
}, 700, 700)
if (chosen == "lightgbm") {
  print(head(lightgbm::lgb.importance(m_lgb), 12))
} else print(round(summary(m_log$m)$coefficients, 3))

cat("\n20 worst mistakes: check these by hand, they often reveal data problems\n")
err <- te[, .(acct = substr(acct, 1, 24), snapshot_date, label, days_since_interactive,
              active_days_28, trend = round(trend_14_vs_28, 2))][, p := round(p_te, 3)]
print(err[order(-abs(label - p))][1:min(20, .N)])
RV <- c(RV, list(mode = if (FULL) "FULL" else "PILOT", model = chosen,
                 rule_pr_auc = round(res[1, "pr_auc"], 3), model_pr_auc = round(res[2, "pr_auc"], 3),
                 rule_prec_k = round(res[1, "precision_k"], 3),
                 model_prec_k = round(res[2, "precision_k"], 3), gate3 = gate))

# ---------------------------------------------------------------------
# SECTION 7 - Score today's accounts                            [cap-18]
# ---------------------------------------------------------------------
if (nrow(score) > 0) {
  if (chosen == "lightgbm") {
    m_final <- lightgbm::lgb.train(lgb_par, lightgbm::lgb.Dataset(raw_x(lab), label = lab$label),
                                   nrounds = best_iter)
    score[, risk := predict(m_final, raw_x(score))]
  } else { m_final <- fit_logit(lab); score[, risk := pred_logit(m_final, score)] }
  rv_list <- merge(score[, .(acct, snapshot_date, risk = round(risk, 3), days_since_interactive,
                             active_days_28, trend_14_vs_28 = round(trend_14_vs_28, 2),
                             pat_share_28, remote_ds_28)],
                   unique(dorm[, .(acct, site_role)], by = "acct"), by = "acct", all.x = TRUE)
  rv_list[, `:=`(result_status = gate, reviewer_decision = "", reviewer_note = "")]
  setorder(rv_list, -risk)
  fwrite(head(rv_list, TOP_K), file.path(OUT, "inactivity_review_list.csv"))
  cat("\nTop accounts written to inactivity_review_list.csv\n")
  if (score$holiday_days_ahead[1] > 0) cat("NOTE: the next", H, "days include",
      score$holiday_days_ahead[1], "holiday-period days, so risk may be misjudged.\n")
}

# =====================================================================
#            MODEL 2 - UNUSUAL LOGIN, ACCESS AND PERMISSION DAYS
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 8 - Isolation Forest (run Sections 8 and 9 together)  [cap-19]
# Trained on earlier days, used to score the latest 14 days.
# ---------------------------------------------------------------------
dev_cols <- grep("^dev_", names(ud), value = TRUE)
cnt_cols <- sub("^dev_", "", dev_cols)
A <- copy(ud)[history_days >= 10]               # needs a personal baseline first
for (v in cnt_cols) A[, (v) := log1p(get(v))]
A[, days_since_prev := log1p(days_since_prev)]
a_x <- c(cnt_cols, dev_cols, "days_since_prev", "weekend")
cut_d <- max(A$date) - 14
A_tr <- A[date <= cut_d]; A_new <- A[date > cut_d]
cat("\nAnomaly rows: train", nrow(A_tr), "| scored", nrow(A_new), "\n")
if (nrow(A_tr) < 1000 || nrow(A_new) == 0) {
  cat("Not enough account-days for anomaly detection yet.\n")
} else {
  iso <- isotree::isolation.forest(as.data.frame(A_tr[, ..a_x]), ntrees = 300,
                                   sample_size = 256, ndim = 1, seed = SEED, nthreads = 1)
  A_new[, iso_score := predict(iso, as.data.frame(A_new[, ..a_x]))]
  A_new[, ae_score := NA_real_][, ae_flag := NA]

  # -------------------------------------------------------------------
  # SECTION 9 (optional) - Small autoencoder as a second opinion
  # -------------------------------------------------------------------
  if (USE_AUTOENCODER) {
    library(torch); torch_manual_seed(SEED); set.seed(SEED)
    Z  <- as.matrix(A_tr[, ..a_x]); mu <- colMeans(Z); s <- apply(Z, 2, sd); s[s == 0] <- 1
    zs <- function(d) pmax(-10, pmin(10, scale(as.matrix(d[, ..a_x]), mu, s)))
    is_v <- A_tr$date > cut_d - 14                       # latest training days validate
    x_t <- torch_tensor(zs(A_tr[!is_v]), dtype = torch_float())
    x_v <- torch_tensor(zs(A_tr[is_v]),  dtype = torch_float())
    p <- length(a_x)
    net <- nn_sequential(nn_linear(p, 16), nn_relu(), nn_linear(16, 6), nn_relu(),
                         nn_linear(6, 16), nn_relu(), nn_linear(16, p))
    opt <- optim_adam(net$parameters, lr = 0.001, weight_decay = 1e-5)
    best <- Inf; wait <- 0; keep_w <- NULL
    for (ep in 1:200) {
      net$train(); ord <- sample.int(x_t$shape[1])
      for (b in split(ord, ceiling(seq_along(ord) / 256))) {
        opt$zero_grad(); xb <- x_t[b, , drop = FALSE]
        loss <- nnf_mse_loss(net(xb), xb); loss$backward(); opt$step()
      }
      net$eval(); vl <- with_no_grad(nnf_mse_loss(net(x_v), x_v)$item())
      if (vl < best - 1e-4) { best <- vl; wait <- 0
        keep_w <- lapply(net$state_dict(), function(w) w$clone()) } else wait <- wait + 1
      if (wait >= 10) break
    }
    net$load_state_dict(keep_w); cat("Autoencoder epochs:", ep, "| validation loss:", round(best, 4), "\n")
    rec <- function(x) with_no_grad(as.numeric(torch_mean((net(x) - x)^2, dim = 2)))
    limit <- quantile(rec(x_v), 0.99)                    # top 1% of validation errors
    A_new[, ae_score := rec(torch_tensor(zs(A_new), dtype = torch_float()))]
    A_new[, ae_flag := ae_score > limit]
  }

  # Review queue: both-agree first, then highest Isolation Forest score
  dv <- as.matrix(A_new[, ..dev_cols]); top <- max.col(abs(dv), ties.method = "first")
  A_new[, biggest_change := paste0(cnt_cols[top], ifelse(dv[cbind(seq_along(top), top)] > 0,
                                                         " above usual", " below usual"))]
  A_new[, both := fifelse(is.na(ae_flag), 0L, as.integer(ae_flag))]
  setorder(A_new, date, -both, -iso_score)
  q <- A_new[, head(.SD, DAILY_ALERTS), by = date]
  ql <- merge(q[, .(acct, date, iso_score = round(iso_score, 3), ae_flag, biggest_change, history_days)],
              ud[, c("acct", "date", cnt_cols), with = FALSE], by = c("acct", "date"))
  ql[, `:=`(reviewer_verdict = "", reviewer_note = "")]
  setorder(ql, -date, -iso_score)
  fwrite(ql, file.path(OUT, "anomaly_review_list.csv"))
  cat("Review rows, last 14 days:", nrow(ql), "\n")
  print(head(ql[, .(acct = substr(acct, 1, 24), date, iso_score, ae_flag, biggest_change)], 15))
  RV$anomaly_rows <- nrow(ql)
}

# =====================================================================
#            MODEL 3 - WEEKLY USAGE FORECAST
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 10 - Can anything beat the 4-week average?            [cap-20]
# Forecasts 4 weeks ahead from many past dates. LightGBM and yearly seasonality
# wait until at least 104 weeks of consistent history exist.
# ---------------------------------------------------------------------
v <- tot$views; n_w <- length(v)
if (n_w >= 16) {
  origins <- seq(max(12, floor(n_w / 2)), n_w - 4)
  fc <- rbindlist(lapply(origins, function(o) {
    h <- v[1:o]
    ses <- tryCatch(as.numeric(predict(HoltWinters(ts(h), beta = FALSE, gamma = FALSE), 4)),
                    error = function(e) rep(mean(tail(h, 4)), 4))
    d <- data.frame(y = tail(h, 12), x = 1:12)
    trend <- pmax(0, as.numeric(predict(lm(y ~ x, d), data.frame(x = 13:16))))
    data.table(actual = v[(o + 1):(o + 4)], last_week = tail(h, 1),
               avg_4_weeks = mean(tail(h, 4)), smoothing = ses, trend_12_weeks = trend)
  }))
  m_fc <- setdiff(names(fc), "actual")
  wape <- sapply(m_fc, function(m) sum(abs(fc[[m]] - fc$actual)) / sum(fc$actual))
  cat("\nForecast error (WAPE, lower is better):\n"); print(round(sort(wape), 3))
  RV$best_forecast <- names(which.min(wape))
} else cat("\nForecast skipped: needs 16+ complete weeks, found", n_w, "\n")

# =====================================================================
#            MODEL 4 - USER SEGMENTS
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 11 - k-means on current behaviour                     [cap-21]
# ---------------------------------------------------------------------
seg_x <- intersect(c("logins_28", "views_28", "active_days_28", "workbooks_30",
                     "pat_share_28", "remote_ds_28"), names(score))
seg_x <- seg_x[vapply(seg_x, function(z) isTRUE(sd(score[[z]]) > 0), logical(1))]
if (nrow(score) >= 100 && length(seg_x) >= 2) {
  S <- scale(log1p(as.matrix(score[, ..seg_x]))); set.seed(SEED)
  sub <- sample.int(nrow(S), min(2000, nrow(S))); D <- dist(S[sub, ])
  sil <- sapply(3:6, function(k)
    mean(cluster::silhouette(kmeans(S[sub, ], k, nstart = 25, iter.max = 50)$cluster, D)[, 3]))
  k_best <- (3:6)[which.max(sil)]
  score[, segment := kmeans(S, k_best, nstart = 50, iter.max = 50)$cluster]
  cat("\nSegments:", k_best, "| silhouette:", round(max(sil), 3), "(under 0.25 = weak grouping)\n")
  print(score[, c(list(accounts = .N), lapply(.SD, function(z) round(as.numeric(median(z)), 2))),
              by = segment, .SDcols = seg_x][order(segment)])
  sr <- merge(score[, .(acct, segment)], unique(dorm[, .(acct, site_role)], by = "acct"), by = "acct")
  if (nrow(sr)) print(table(segment = sr$segment, role = sr$site_role))
  fwrite(sr, file.path(OUT, "segments.csv"))
} else cat("\nSegments skipped: needs 100+ current accounts.\n")

# =====================================================================
#            MODEL 5 - SIMILAR DASHBOARDS (baseline for Item2Vec)
# =====================================================================

# ---------------------------------------------------------------------
# SECTION 12 - "People who viewed this also viewed"             [cap-22]
# ---------------------------------------------------------------------
pop <- ac[, .(users = uniqueN(acct)), by = content_key][users >= 5]
if (nrow(pop) >= 10) {
  a2 <- ac[content_key %in% pop$content_key]
  ua <- unique(a2$acct); uc <- unique(a2$content_key)
  M <- Matrix::sparseMatrix(i = match(a2$acct, ua), j = match(a2$content_key, uc), x = 1,
                            dims = c(length(ua), length(uc)))
  both_n <- as(Matrix::crossprod(M), "TsparseMatrix"); n_c <- Matrix::colSums(M)
  sim <- data.table(i = both_n@i + 1L, j = both_n@j + 1L, together = both_n@x)
  # symmetric storage keeps one half only, so add the mirror image
  sim <- unique(rbind(sim, sim[, .(i = j, j = i, together)]))[i != j & together >= 3]
  sim[, similarity := together / sqrt(n_c[i] * n_c[j])]
  sim <- sim[order(i, -similarity), head(.SD, 5), by = i]
  fwrite(sim[, .(view = uc[i], similar_view = uc[j], shared_users = together,
                 similarity = round(similarity, 3))], file.path(OUT, "similar_dashboards.csv"))
  cat("\nSimilar-dashboard pairs:", nrow(sim), "for", uniqueN(sim$i), "views\n")
} else cat("\nSimilar dashboards skipped: too few views with 5+ users.\n")

# ---------------------------------------------------------------------
# SECTION 13 - Summary                                          [cap-23]
# ---------------------------------------------------------------------
cat("\n================ REPORT VALUES ================\n")
for (k in names(RV)) cat(k, "=", as.character(RV[[k]]), "\n")
cat("===============================================\nFiles are in", OUT, "\n")
while (sink.number() > 0) sink()
