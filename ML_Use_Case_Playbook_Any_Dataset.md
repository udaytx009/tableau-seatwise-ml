# ML Use Case Playbook for Any Dataset

A reusable guide for taking a dataset from raw file to a decision someone can act on. It names the techniques and models to use, when to use them, and how to prove they work.

**How to use it**

1. Fill in the intake card (Section 1).
2. Find your problem type (Section 2).
3. Work through the pipeline (Sections 3 to 9).
4. Run the starter code (Section 10) with your settings.
5. Give Section 12 to an AI builder if you want help coding it.

Numeric limits marked *(rule of thumb)* are starting points, not laws.

---

## 1. Dataset intake card

Copy and complete this before choosing a model.

```yaml
use_case:
  name:
  user:                     # who reads the output
  decision:                 # what they will do differently
  action_available:         # what they can actually change
  cost_of_false_alarm:
  cost_of_miss:
  current_method:           # the rule or judgement used today

data:
  files:
  one_row_is:               # e.g. one customer per month
  rows:
  columns:
  target:                   # column to predict, or "none"
  id_columns:               # never used as features
  group_column:             # entity that repeats across rows, if any
  time_column:              # if any
  known_at_prediction_time: # only these columns may be features
  missing_value_codes:      # e.g. "", NULL, Not Available, -99
  sensitive_columns:

success:
  primary_metric:
  minimum_useful_result:    # agreed before modelling
  baseline_to_beat:
```

**Do not continue until you can answer these three:**

- What does one row represent?
- What decision changes because of the output?
- Would every feature be known at the moment of prediction?

### Do you need machine learning?

| Situation | Use |
|---|---|
| The outcome is calculated by a known formula | The formula |
| You need to rank gaps against peers | Z-scores and a transparent score |
| A few clear rules already work | Rules, then measure them |
| Many factors combine in unknown ways, with past outcomes available | Supervised ML |
| No outcome column, and you want structure | Clustering or anomaly detection |
| You want to know whether an action *causes* a change | Experiment or causal inference |

---

## 2. Match the problem to techniques and models

| Question | Problem type | Baseline | First model | Stronger models | Primary metric |
|---|---|---|---|---|---|
| How much? | Regression | Mean or median | Ridge, Elastic Net | Random Forest, XGBoost, LightGBM, CatBoost, MLP | RMSE or MAE |
| Yes or no? | Binary classification | Most common class, base rate | Logistic Regression | Gradient boosting, Random Forest, MLP | PR-AUC, recall at a chosen precision |
| Which category? | Multiclass | Most common class | Multinomial Logistic Regression | Gradient boosting, MLP with softmax | Macro F1 |
| Which level, in order? (1 to 5) | Ordinal | Median level | Proportional-odds logistic regression | Boosting regression with learned cut points, CORAL network | Quadratic weighted kappa, MAE |
| How many events? | Count | Mean rate | Poisson regression | Negative Binomial, boosting with Poisson loss | Poisson deviance |
| When will it happen? | Survival | Kaplan-Meier | Cox proportional hazards | Random Survival Forest, DeepSurv | Concordance index, Brier score |
| What comes next? | Forecasting | Seasonal naive | ETS, ARIMA | LightGBM on lags, N-BEATS, N-HiTS, TFT | MASE, WAPE |
| What groups exist? | Clustering | One group | K-means | Gaussian Mixture, HDBSCAN | Silhouette, stability, usefulness |
| What is unusual? | Anomaly detection | Z-score or IQR rule | Isolation Forest | Local Outlier Factor, One-Class SVM, autoencoder | Precision in top K |
| What order to show? | Ranking | Popularity | Pointwise scoring | LambdaMART | NDCG@K |
| What does the text say? | Text classification | Keyword rules | TF-IDF + Logistic Regression | Embeddings + classifier, fine-tuned transformer | Macro F1 |
| What is in the image? | Image classification | Most common class | Pretrained CNN, frozen | Fine-tuned ResNet, EfficientNet, ViT | Macro F1, recall |
| Who benefits from an action? | Uplift | Treat all or none | T-learner | X-learner, causal forest | Qini, uplift at K |

### Choosing by data size *(rule of thumb, tabular data)*

| Rows | Start with | Neural network? |
|---|---|---|
| Under 500 | Regularized linear model, shallow tree, repeated CV | Rarely worth it |
| 500 to 10,000 | Linear model, Random Forest, gradient boosting | Small MLP as a challenger |
| 10,000 to 100,000 | Gradient boosting | MLP is worth testing |
| Over 100,000 | Gradient boosting and neural networks | Yes, especially with text, images or many categories |

For classification, the count of the **rarest class** matters more than total rows.

---

## 3. Data audit and cleaning

| Check | Technique | Pass condition |
|---|---|---|
| Grain | Count rows per key | One row per declared unit |
| Duplicates | Exact and key-based duplicate checks | 0, or explained |
| IDs | Read as text, restore leading zeros | Join match rate reviewed |
| Joins | Row counts before and after | No unexplained growth or loss |
| Missing codes | Convert text codes to true missing | No text left in numeric columns |
| Ranges | Valid minimum and maximum | 0 impossible values |
| Units | Data dictionary | Every numeric column has a unit |
| Time | Check release and period | Periods are not mixed by accident |
| Target | Distribution and class counts | Rarest class is large enough to test |

### Missing values

| Type | Meaning | Treatment |
|---|---|---|
| MCAR | Missing at random, unrelated to anything | Median or mode imputation |
| MAR | Explained by other columns | Iterative imputation (MICE), KNN imputation |
| MNAR | Missing because of the value or situation | Missing indicator plus domain review |

- Never replace missing with 0 unless 0 is the true value.
- Add a missing indicator when absence itself carries meaning.
- For reports and rankings, show "not reported" instead of an imputed value.

### Leakage checklist

Leakage means the model sees information it would not have in real use.

- [ ] No feature was recorded after the outcome.
- [ ] No feature is used to calculate the target, unless rebuilding the target is the goal.
- [ ] Imputation, scaling, encoding and feature selection are fitted on training data only.
- [ ] The same entity does not appear in both training and test data.
- [ ] Future rows never help predict earlier rows.
- [ ] Resampling such as SMOTE happens inside training folds only.

A result that looks too good is usually leakage. Check the top feature first.

---

## 4. Feature engineering

| Data | Techniques |
|---|---|
| Numeric | StandardScaler (z-score), RobustScaler (outliers), log1p or Yeo-Johnson (skew), splines |
| Low-cardinality category | One-hot encoding |
| High-cardinality category | Cross-fitted target encoding, CatBoost native handling, neural embeddings |
| Ordered category | Ordinal encoding |
| Date | Month, weekday, time since event, cyclical sine/cosine |
| Time series | Lags, rolling mean and SD, change from last period (past values only) |
| Text | TF-IDF, sentence embeddings |
| Peers | Difference from peer median, percentile within peer group |
| Rates | Numerator, denominator, empirical Bayes shrinkage for small counts |
| Many correlated columns | PCA, or keep one per concept |

**Selection techniques:** Lasso (L1), mutual information, recursive feature elimination, permutation importance. Check variance inflation factor (VIF) before interpreting linear coefficients.

**Who needs scaling?** Linear models with regularization, SVM, KNN, K-means, PCA and neural networks do. Decision trees, Random Forest and gradient boosting do not.

---

## 5. Splitting and validation

| Data structure | Final test set | Cross-validation |
|---|---|---|
| Independent rows, numeric target | Random holdout | K-fold |
| Independent rows, class target | Stratified holdout | Stratified K-fold |
| Repeated entities | Hold out whole entities | Group K-fold |
| Time order matters | Most recent period | Rolling or expanding window |
| Small dataset | Small holdout, or nested CV | Repeated K-fold |

**Procedure**

1. Set aside the test set and leave it alone.
2. Compare and tune models with cross-validation on the training set.
3. Choose one model.
4. Score it once on the test set.
5. Report that result, even if it disappoints.

**Tuning:** random search is a good default. Use Bayesian optimization (for example, Optuna) for expensive models. Use nested cross-validation when data is small and tuning is heavy.

---

## 6. Model catalogue

### Classical models

| Model | How it works | Strengths | Watch for | Tune first |
|---|---|---|---|---|
| Ridge (L2) | Linear, shrinks coefficients | Stable, explainable | Misses curves | `alpha` |
| Lasso / Elastic Net | Linear, can remove features | Built-in selection | Unstable with correlated inputs | `alpha`, `l1_ratio` |
| Logistic Regression | Linear in log-odds | Good probabilities, explainable | Needs engineered interactions | `C` |
| GAM | Sum of smooth curves | Shows non-linear shapes | Few interactions | Smoothness |
| Decision Tree (CART) | If/then splits | Easy to explain | Unstable, overfits | `max_depth`, `min_samples_leaf` |
| Random Forest | Averages many trees | Strong with little tuning | Cannot extrapolate | `max_features`, `min_samples_leaf` |
| XGBoost / LightGBM / HistGradientBoosting | Trees correct earlier trees | Often strongest on tabular data | Overfits if untuned | Learning rate, trees, leaves |
| CatBoost | Boosting with category handling | Many categorical columns | Slower on some data | Depth, learning rate |
| SVM | Maximum-margin boundary | Small, wide data | Slow on many rows | `C`, `gamma` |
| KNN | Uses similar rows | Simple | Needs scaling, slow at scale | `n_neighbors` |
| Explainable Boosting Machine | Boosted additive model | Accurate and readable | Slower training | Interactions |

### Neural network models

| Model | Best for | Notes |
|---|---|---|
| MLP (feed-forward network) | Tabular data | Standard first neural network |
| MLP with entity embeddings | Many high-cardinality categories | Learns a vector per category |
| ResNet-style MLP | Larger tabular data | Skip connections help deeper networks |
| FT-Transformer | Larger tabular data | Attention across features; costlier |
| TabPFN | Small tabular data | Pretrained; check current size limits and licence |
| CNN | Images, local patterns in signals | Usually start from a pretrained model |
| LSTM / GRU | Sequences | Useful for moderate-length sequences |
| TCN | Sequences | Convolutional alternative to LSTM |
| Transformer | Text, long sequences | Fine-tune instead of training from scratch |
| Autoencoder | Anomaly detection, compression | Flags high reconstruction error |
| CORAL / CORN | Ordered classes | Respects level order |
| DeepSurv | Time-to-event | Neural version of the Cox model |

---

## 7. Neural network approach in detail

### 7.1 Architecture

```text
Input features (scaled numbers, encoded or embedded categories)
      |
Dense layer -> Batch or layer normalization -> ReLU/GELU -> Dropout
      |
Dense layer -> Normalization -> ReLU/GELU -> Dropout
      |
Output layer matched to the problem
```

### 7.2 Match output and loss to the problem

| Problem | Output units | Output activation | Loss |
|---|---|---|---|
| Regression | 1 | None (linear) | MSE, or Huber with outliers |
| Binary | 1 | Sigmoid | Binary cross-entropy |
| Multiclass | One per class | Softmax | Categorical cross-entropy |
| Multilabel | One per label | Sigmoid on each | Binary cross-entropy |
| Ordinal | Levels minus 1 | Sigmoid on each | CORAL or CORN loss |
| Count | 1 | Exponential | Poisson negative log-likelihood |
| Prediction interval | One per quantile | None | Quantile (pinball) loss |

In PyTorch, `BCEWithLogitsLoss` and `CrossEntropyLoss` apply the sigmoid or softmax internally. Give them raw outputs.

### 7.3 Starting settings *(rule of thumb, tabular data)*

| Setting | Start | Search |
|---|---|---|
| Hidden layers | 1 or 2 | 1 to 4 |
| Units per layer | 32 to 64 | 16 to 512 |
| Activation | ReLU | ReLU, GELU, SiLU |
| Optimizer | AdamW | AdamW, SGD with momentum |
| Learning rate | 0.001 | 0.0001 to 0.01, log scale |
| Weight decay | 0.0001 | 0.000001 to 0.01, log scale |
| Dropout | 0.1 | 0 to 0.5 |
| Batch size | 64 | 32 to 1024 |
| Maximum epochs | 200 | Let early stopping decide |
| Early stopping patience | 15 | 10 to 30 |

### 7.4 Training procedure

1. Fit the preprocessing on training rows only.
2. Create a validation set inside the training data.
3. Check that the network can overfit about 50 rows. If it cannot, look for a bug.
4. Train with early stopping and restore the best weights.
5. Plot training and validation loss.
6. Repeat with 5 random seeds. Report the mean and spread.
7. Compare with a linear model and gradient boosting on **identical folds**.

### 7.5 Reading the loss curves

| Pattern | Meaning | Try |
|---|---|---|
| Both losses high | Underfitting | More units, better features, longer training |
| Training falls, validation rises | Overfitting | Dropout, weight decay, smaller network, more data |
| Loss jumps around | Learning rate too high | Lower it, clip gradients |
| Loss becomes NaN | Bad inputs or exploding gradients | Check missing values and scaling |
| Predictions all near the average | Weak signal or underfitting | Compare with baseline, revisit features |
| Results vary by seed | Unstable training | Average several seeds |

### 7.6 When to keep the neural network

Keep it only if it beats the simpler model by a margin that matters, across folds and seeds, and the gain justifies harder explanation and maintenance.

---

## 8. Metrics and evidence

### Prediction metrics

| Problem | Report | Meaning |
|---|---|---|
| Regression | MAE, RMSE, R-squared | Typical error, error that punishes big misses, variance explained |
| Classification | Precision, recall, F1 | Trust in alarms, share of cases caught, balance |
| Imbalanced classes | PR-AUC, balanced accuracy | Quality on the rare class |
| Probabilities | Brier score, log loss, calibration plot | Does 70% mean about 70%? |
| Ordinal | Quadratic weighted kappa, within-one accuracy | Distance from the correct level |
| Forecast | MASE, WAPE, bias | Better than naive? Systematically high or low? |
| Clustering | Silhouette, adjusted Rand index across resamples | Separation and stability |

**Accuracy alone misleads.** If 95% of cases are negative, always saying "negative" scores 95%.

**Improvement over baseline**

```text
Error reduction % = (baseline error - model error) / baseline error x 100
```

### Is the improvement real?

| Need | Technique |
|---|---|
| Uncertainty around a score | Bootstrap confidence interval |
| Compare errors on the same rows | Paired bootstrap or Wilcoxon signed-rank test |
| Compare two classifiers | McNemar's test |
| Compare models across folds | Corrected resampled t-test |
| Test many hypotheses | Benjamini-Hochberg correction |

Report effect size with every p-value. A tiny gain can be statistically significant and still useless.

### Decision threshold

Do not default to 0.50. Choose the threshold on validation data using one of these:

- Lowest expected cost: `false alarms x alarm cost + misses x miss cost`
- Highest recall at the minimum precision users accept
- Team capacity, such as "we can review 50 cases per week"

### Class imbalance

Try in this order: a better metric, threshold tuning, class weights, then resampling (undersampling or SMOTE). Recalibrate probabilities after weighting or resampling.

---

## 9. From model to action

### Explain it

| Question | Technique |
|---|---|
| Which features matter overall? | Permutation importance |
| Why this prediction? | SHAP values |
| What shape is the relationship? | Partial dependence, accumulated local effects (ALE) |
| What would change the result? | Counterfactual explanation |
| Where does it fail? | Error analysis by segment |

ALE is safer than partial dependence when features are correlated. None of these techniques proves cause.

### Turn output into priorities

```text
Priority = 35% size of gap
         + 25% number of cases affected
         + 20% certainty
         + 10% financial or service impact
         + 10% ability to act
```

Scale each part 0 to 100 first. The weights are placeholders, so agree them with users, then change each by 10% to see whether the top items stay the same.

### Estimate causes, if the decision needs it

| Situation | Technique |
|---|---|
| You can randomize | A/B test |
| Rollout happened at different times | Difference-in-differences |
| A cutoff decides who gets it | Regression discontinuity |
| Only observational data | Propensity scores, doubly robust estimation, double ML |

### Deploy and monitor

| Watch | Technique | Response |
|---|---|---|
| Data quality | Schema, range and missing-rate checks | Stop the run |
| Input drift | PSI, Kolmogorov-Smirnov test | Investigate above PSI 0.2 *(rule of thumb)* |
| Performance | Primary metric on new outcomes | Retrain or roll back |
| Calibration | Calibration plot by period | Recalibrate |
| Fairness | Recall and error by group | Review before continuing |
| Use | Share of outputs leading to action | Improve the output or retire it |

Save the data version, code version, settings, seed, metrics and model file for every run. MLflow is one option.

---

## 10. Starter code (Python)

It works on a tabular CSV for regression or classification. It compares a baseline, linear model, Random Forest, gradient boosting and neural network on the same folds, then scores the chosen one once.

```bash
pip install pandas numpy scikit-learn
```

```python
import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.dummy import DummyClassifier, DummyRegressor
from sklearn.ensemble import (
    HistGradientBoostingClassifier, HistGradientBoostingRegressor,
    RandomForestClassifier, RandomForestRegressor)
from sklearn.impute import SimpleImputer
from sklearn.inspection import permutation_importance
from sklearn.linear_model import LogisticRegression, Ridge
from sklearn.metrics import balanced_accuracy_score, classification_report, root_mean_squared_error
from sklearn.model_selection import (
    GroupKFold, GroupShuffleSplit, KFold, StratifiedKFold,
    TimeSeriesSplit, cross_val_score, train_test_split)
from sklearn.neural_network import MLPClassifier, MLPRegressor
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import LabelEncoder, OneHotEncoder, StandardScaler

# ---------------- 1. SETTINGS: change only this block ----------------
FILE = "your_data.csv"
TARGET = "target"
TASK = "regression"            # "regression" or "classification"
ID_COLS = []                   # e.g. ["customer_id"]
DROP_COLS = []                 # leaky or unusable columns
GROUP_COL = None               # entity that repeats, e.g. "customer_id"
TIME_COL = None                # e.g. "date"
MISSING_CODES = ["", "NULL", "Not Available", "N/A"]
TEST_SHARE, FOLDS, SEED = 0.20, 5, 42

# ---------------- 2. LOAD ----------------
if GROUP_COL and TIME_COL:
    raise ValueError("Group AND time needs a custom split. Set one to None.")

text_cols = {c: str for c in ID_COLS + ([GROUP_COL] if GROUP_COL else [])}
df = pd.read_csv(FILE, na_values=MISSING_CODES, dtype=text_cols)
print("Shape:", df.shape, "| exact duplicate rows:", df.duplicated().sum())
df = df.drop_duplicates().dropna(subset=[TARGET])

if TIME_COL:
    df[TIME_COL] = pd.to_datetime(df[TIME_COL])
    df = df.dropna(subset=[TIME_COL]).sort_values(TIME_COL)
if GROUP_COL:
    df = df.dropna(subset=[GROUP_COL])
df = df.reset_index(drop=True)

not_features = set(ID_COLS + DROP_COLS + [TARGET])
not_features |= {c for c in (GROUP_COL, TIME_COL) if c}
X = df.drop(columns=list(not_features))
X = X.dropna(axis=1, how="all")
num_cols = X.select_dtypes(include="number").columns.tolist()
cat_cols = [c for c in X.columns if c not in num_cols]
for c in cat_cols:             # consistent text, missing values become a category
    X[c] = X[c].astype(object).where(X[c].notna(), "missing").astype(str)

is_clf = TASK == "classification"
if is_clf:
    encoder = LabelEncoder()
    y = encoder.fit_transform(df[TARGET].astype(str))
else:
    y = df[TARGET].astype(float).to_numpy()
groups = df[GROUP_COL].to_numpy() if GROUP_COL else None

# ---------------- 3. SPLIT ----------------
rows = np.arange(len(X))
if TIME_COL:
    cut = int(len(X) * (1 - TEST_SHARE))
    tr, te = rows[:cut], rows[cut:]
    cv = TimeSeriesSplit(n_splits=FOLDS)
elif GROUP_COL:
    splitter = GroupShuffleSplit(n_splits=1, test_size=TEST_SHARE, random_state=SEED)
    tr, te = next(splitter.split(X, y, groups))
    cv = GroupKFold(n_splits=FOLDS)
else:
    tr, te = train_test_split(rows, test_size=TEST_SHARE, random_state=SEED,
                              stratify=y if is_clf else None)
    cv = (StratifiedKFold if is_clf else KFold)(FOLDS, shuffle=True, random_state=SEED)

X_tr, X_te, y_tr, y_te = X.iloc[tr], X.iloc[te], y[tr], y[te]
g_tr = groups[tr] if groups is not None else None

# ---------------- 4. PREPROCESS (fitted inside each fold) ----------------
def preprocess():
    return ColumnTransformer([
        ("num", make_pipeline(SimpleImputer(strategy="median", add_indicator=True),
                              StandardScaler()), num_cols),
        ("cat", OneHotEncoder(handle_unknown="infrequent_if_exist",
                              min_frequency=10, sparse_output=False), cat_cols),
    ])

# ---------------- 5. MODELS: ordered simplest to most complex ----------------
if is_clf:
    models = {
        "baseline": DummyClassifier(strategy="most_frequent"),
        "logistic_regression": LogisticRegression(max_iter=2000, class_weight="balanced"),
        "random_forest": RandomForestClassifier(400, min_samples_leaf=5, n_jobs=-1,
                                                class_weight="balanced", random_state=SEED),
        "gradient_boosting": HistGradientBoostingClassifier(
            learning_rate=0.05, class_weight="balanced", random_state=SEED),
        "neural_network_mlp": MLPClassifier((64, 32), alpha=1e-3, early_stopping=True,
                                            max_iter=500, random_state=SEED),
    }
    scoring = "balanced_accuracy"
else:
    models = {
        "baseline": DummyRegressor(strategy="mean"),
        "ridge": Ridge(alpha=1.0),
        "random_forest": RandomForestRegressor(400, min_samples_leaf=5, n_jobs=-1,
                                               random_state=SEED),
        "gradient_boosting": HistGradientBoostingRegressor(
            learning_rate=0.05, random_state=SEED),
        "neural_network_mlp": MLPRegressor((64, 32), alpha=1e-3, early_stopping=True,
                                           max_iter=500, random_state=SEED),
    }
    scoring = "neg_root_mean_squared_error"

# ---------------- 6. COMPARE ON THE SAME FOLDS ----------------
results = []
for name, model in models.items():
    s = cross_val_score(make_pipeline(preprocess(), model), X_tr, y_tr,
                        cv=cv, groups=g_tr, scoring=scoring)
    results.append({"model": name, "cv_mean": s.mean(),
                    "cv_se": s.std(ddof=1) / np.sqrt(len(s))})
table = pd.DataFrame(results)
print("\nCross-validation (higher is better; RMSE is shown as negative):")
print(table.round(4).to_string(index=False))

# One-standard-error rule: simplest model close enough to the best
cand = table[table.model != "baseline"]
best = cand.loc[cand.cv_mean.idxmax()]
chosen = cand[cand.cv_mean >= best.cv_mean - best.cv_se].iloc[0]["model"]
print("\nBest score:", best.model, "| chosen:", chosen)

# ---------------- 7. ONE FINAL TEST ----------------
final = make_pipeline(preprocess(), models[chosen]).fit(X_tr, y_tr)
base = make_pipeline(preprocess(), models["baseline"]).fit(X_tr, y_tr)
pred, base_pred = final.predict(X_te), base.predict(X_te)

def gain(i):                   # positive = better than the baseline
    if is_clf:
        return (balanced_accuracy_score(y_te[i], pred[i])
                - balanced_accuracy_score(y_te[i], base_pred[i]))
    return (root_mean_squared_error(y_te[i], base_pred[i])
            - root_mean_squared_error(y_te[i], pred[i]))

# Paired bootstrap; resamples whole entities when GROUP_COL is set
rng = np.random.default_rng(SEED)
units = groups[te] if groups is not None else np.arange(len(te))
members = [np.flatnonzero(units == u) for u in pd.unique(units)]
boot = []
for _ in range(1000):
    pick = rng.integers(0, len(members), len(members))
    boot.append(gain(np.concatenate([members[k] for k in pick])))
low, high = np.percentile(boot, [2.5, 97.5])
print(f"\nTest gain over baseline: {gain(np.arange(len(te))):.4f} "
      f"(95% interval {low:.4f} to {high:.4f})")
if is_clf:
    print(classification_report(y_te, pred, labels=np.arange(len(encoder.classes_)),
                                target_names=encoder.classes_, zero_division=0))
else:
    print("Test RMSE:", round(root_mean_squared_error(y_te, pred), 4))

# ---------------- 8. WHAT DRIVES IT ----------------
imp = permutation_importance(final, X_te, y_te, scoring=scoring,
                             n_repeats=10, random_state=SEED)
print("\nTop features (association, not cause):")
print(pd.Series(imp.importances_mean, index=X.columns)
        .sort_values(ascending=False).head(15).round(4))
```

**Limits of this code**

- Needs scikit-learn 1.4 or newer.
- For time data, the bootstrap interval is optimistic because nearby rows are related.
- The MLP's early stopping uses a random internal split. With grouped or time data, use a custom training loop.
- It does not tune settings. Add `RandomizedSearchCV` once the basic comparison works.
- Ordinal, survival, forecasting and clustering problems need the models in Section 2.

### R equivalents

| Task | R package |
|---|---|
| Full workflow | `tidymodels` or `mlr3` |
| Regularized linear models | `glmnet` |
| Ordinal regression | `MASS::polr`, `ordinal` |
| Random Forest | `ranger` |
| Gradient boosting | `xgboost`, `lightgbm` |
| Simple neural network | `nnet`, `neuralnet` |
| Deep learning | `torch` |
| Explanation | `DALEX`, `iml` |

---

## 11. Worked mapping: the hospital data

This shows how one real dataset fills in the playbook.

| Playbook item | Hospital example |
|---|---|
| One row is | One hospital |
| Target | Overall star rating, 1 to 5 |
| True problem type | Ordinal; it was treated as regression |
| Features | 7 quality measures per model |
| Missing values | Median imputation learned from training rows |
| Scaling | Z-scores learned from training rows |
| Split | 90% training, 10% test |
| Neural network | MLP, 7 inputs, 10 hidden units, 1 output (91 weights), resilient backpropagation |
| Comparison models | Mean baseline, linear regression, CART tree |

| Test RMSE | Mortality data | Readmissions data |
|---|---|---|
| Baseline | 1.119 | 1.105 |
| Neural network | 1.028 | 0.945 |
| CART tree | 1.029 | 0.980 |
| **Linear regression** | **0.980** | **0.923** |

**Lessons that carry over**

1. The simplest real model had the lowest error, so always include one.
2. The network rarely predicted 1 or 5 stars. Check the extremes, not only the average.
3. The target is calculated partly from similar measures. That makes gap analysis more useful than prediction.
4. One small test set can mislead. Repeated cross-validation is the next improvement.
5. An ordinal model is the natural next model to try.

### Adapting to other data

| Dataset | One row | Target | Problem type | Action |
|---|---|---|---|---|
| Customer churn | Customer per month | Left within 60 days | Binary | Retention contact |
| Sales | Product per store per week | Units sold | Forecasting | Stock order |
| Loans | Application | Default | Binary, calibrated | Manual review |
| Machines | Machine per day | Failure within 7 days | Binary or survival | Maintenance |
| Support tickets | Ticket | Category | Text classification | Routing |
| Students | Student per term | Did not complete | Binary | Advisor outreach |
| Transactions | Transaction | None, or few labels | Anomaly detection | Investigation |

---

## 12. Prompt for an AI builder

```text
You are building a machine learning use case. Follow this order and do not
skip ahead to modelling.

INTAKE CARD:
[paste the completed card from Section 1]

DATA SAMPLE AND COLUMN DESCRIPTIONS:
[paste headers, 5 non-sensitive rows, and definitions]

DO THIS:
1. State what one row represents, the problem type and the prediction moment.
2. List leakage risks and data quality problems. Ask me about anything unclear.
3. Say whether ML is needed or whether rules or a formula would do.
4. Propose the split and explain why it matches real use.
5. Build a baseline, a regularized linear model, gradient boosting and a
   small MLP. Use identical folds and fit preprocessing inside each fold.
6. Report the primary metric with uncertainty and results by segment.
7. Pick the simplest model within one standard error of the best.
8. Score the untouched test set once.
9. Explain the main drivers without claiming cause.
10. Turn the output into a ranked action list for the named user.

RULES: never invent numbers; never replace missing with zero without a reason;
never tune on the test set; say plainly if the model does not beat the baseline.
```

---

## 13. Final checklist

**Before modelling**
- [ ] User, decision and action are named
- [ ] Row grain is confirmed and duplicates are resolved
- [ ] Leakage checklist is complete
- [ ] Primary metric and minimum useful result are agreed

**Before trusting the result**
- [ ] It beats the baseline and the current method
- [ ] Linear, boosted and neural models used the same folds
- [ ] The test set was used once
- [ ] Uncertainty is reported
- [ ] Errors were checked by segment and at the extremes

**Before release**
- [ ] The threshold matches real costs or capacity
- [ ] Users tested the output and could act on it
- [ ] Monitoring, an owner and a rollback plan exist
- [ ] Limits are written in plain language

---

## 14. Glossary

| Term | Meaning |
|---|---|
| Baseline | The simplest prediction a model must beat |
| Backpropagation | How a network works out which weights caused the error |
| Calibration | Whether predicted probabilities match reality |
| Dropout | Randomly switching off units in training to reduce overfitting |
| Early stopping | Ending training when validation results stop improving |
| Embedding | A learned list of numbers that represents a category or text |
| Epoch | One pass through the training data |
| Gradient boosting | Trees added one at a time to fix earlier errors |
| Hyperparameter | A setting chosen before training |
| Leakage | Using information unavailable in real use |
| MLP | Multilayer perceptron, the basic feed-forward neural network |
| Overfitting | Learning noise that does not repeat in new data |
| Regularization | A penalty that keeps a model simpler |
| SHAP | A method that splits one prediction into feature contributions |
