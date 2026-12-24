# Tableau Usage ML: What to Run and What to Capture

**What this builds:** a separate, read-only research system that uses Tableau activity logs to produce review lists. A person makes every licence and security decision.

**What it never touches:** the existing ETL, the MySQL warehouse contents, PostgreSQL contents, or the 4 AM task (sample time: use your own ETL schedule).

**Status of the code:** written but not yet run. Step 4 tests it on fake data before it goes near your server.

---

## 1. Read this first: three findings that change the plan

**1. The 2–3 years of PostgreSQL history is not guaranteed.**
If that database is the Tableau Server repository, Tableau keeps `hist_` tables for only 183 days by default. Longer history exists only if someone raised the setting (`wgserver.audit_history_expiration_days`) or archived the data. Step 2 answers this in minutes.

**2. MySQL alone is not enough yet for a trustworthy inactivity model.**
A 30-day label looks 30 days ahead, so training, validation and test periods need 30-day gaps between them. The split in v2 has no gaps, which would leak answers. With gaps, MySQL-only history reaches full mode around **late April 2027**. Until then the R script runs in PILOT mode.

**3. The v2 rule baseline would flag nobody.**
v2 predicts for users *active in week W* but uses the rule "no login in 60 days". An active user can never meet that rule. This kit instead scores accounts active in the last 28 days and compares the model with days since last use, plus a 21-day rule.

**What you can deliver now:** the dormant-account list and the anomaly review list. Neither needs years of history.

---

## 2. What is required

| # | Requirement | Owner | Needed for |
|---|---|---|---|
| 1 | Written approval for licence optimisation | Privacy / HR | Step 5 |
| 2 | Separate written approval for security monitoring | Privacy / Security | Anomaly list |
| 3 | Read-only MySQL login | DBA | Step 5 |
| 4 | PostgreSQL read access, owner and purpose | Tableau admin | Step 2 |
| 5 | A folder outside the ETL, restricted to the project team | Server admin | Step 5 |
| 6 | Python 3.10+ in its own virtual environment | You | Step 4 |
| 7 | R 4.2+ and RStudio | You | Step 4 |
| 8 | Named reviewers for each list | Licence owner, Security | Step 8 |

**Hardware (estimates):** 4 CPU cores, 16 GB RAM, 20 GB free disk. No GPU.

**Network:** the machine must reach MySQL, and PostgreSQL if used. Package installs need internet or an internal mirror.

**Where to run it:** preferably not on the ETL host (CVWAPPXRxxxxx). If you must, avoid the hours around 4 AM.

---

## 3. Files

| File | What it does | Changes a server? |
|---|---|---|
| `sql/01_mysql_inventory_checks.sql` | Checks columns, volumes, gaps and login spike | No |
| `sql/02_postgres_inventory_checks.sql` | Checks how much history exists | No |
| `sql/03_readonly_access_FOR_DBA.sql` | Creates the read-only login | **Yes, DBA only** |
| `sql/04_extract_mysql.sql` | Queries used by the ETL | No |
| `sql/05_extract_postgres.sql` | History query, used only if Gate 1 passes | No |
| `etl/config.example.ini` | Settings, no passwords | No |
| `etl/event_type_map.csv` | Translates Tableau Server event names | No |
| `etl/00_make_test_data.py` | Makes fake data for testing | No |
| `etl/01_extract.py` | Extracts, pseudonymises and unifies events | No, reads only |
| `etl/02_build_features.py` | Builds model tables and data checks | No |
| `r/Tableau_Usage_ML_Full.R` | Models, tests, review lists, graphs | No |

```text
MySQL (read-only) ----\
                       >-- 01_extract.py --> research store --> 02_build_features.py --> R script --> review lists --> people decide
PostgreSQL (optional) -/
```

---

## 4. Steps

Save captures in a folder named `captures` inside your restricted research folder. **Never capture emails, passwords or keys.**

### Step 1: Check MySQL (cap-01 to cap-04)

1. Open `sql/01_mysql_inventory_checks.sql` in MySQL Workbench, using your current login.
2. Run one block at a time, outside the 4 AM window.
3. Compare the column names in block A with `sql/04_extract_mysql.sql`. The login and view columns come from your v1 notes. **The data source, permission and `wg.users` names are my assumptions**, so correct any that differ.
4. In block E, find out why logins per user nearly doubled from October (48) to November (92). These are sample figures, so use your own output.

**Done when:** every column is confirmed, the time zone is known and the November jump is explained.

### Step 2: Check PostgreSQL, Gate 1 (cap-05, cap-06)

1. Run `sql/02_postgres_inventory_checks.sql`, blocks A and B.
2. If `historical_events` is listed, run C to G.

| Block D shows | Decision |
|---|---|
| 12+ months, few gaps, emails on most users | **Pass.** Enable PostgreSQL in Step 5 |
| 3 to 12 months | **Partial.** Use it if user matching is good |
| Under 3 months, or users cannot be matched | **Fail.** Use MySQL only and keep collecting |

If the data is near its retention limit, ask the Tableau admin about raising it **today**, because expired rows cannot be recovered.

### Step 3: Get access and approval (cap-07)

1. Send `sql/03_readonly_access_FOR_DBA.sql` to the DBA.
2. Get both approvals in writing.

**Done when:** `SHOW GRANTS` lists only SELECT permissions.

### Step 4: Test everything on fake data (cap-08)

In PowerShell, from the `Tableau_Usage_ML` folder on your laptop:

```powershell
python -m venv .venv_ml
.\.venv_ml\Scripts\Activate.ps1
pip install -r etl\requirements.txt
python etl\00_make_test_data.py --research-dir C:/temp/tableau_ml_test
python etl\02_build_features.py --research-dir C:/temp/tableau_ml_test
```

Then open `r/Tableau_Usage_ML_Full.R`. It already points to the test folder. Run it section by section.

**Done when:**
- The feature script prints `FEATURES COMPLETE`.
- R prints `MODE: FULL` and reaches the summary.
- Most of the five planted anomalies are in `anomaly_review_list.csv`.

**Do not continue until this passes.** Send me any error text and I'll fix the script.

### Step 5: Extract real data (cap-09)

1. Copy the kit to the ML machine and repeat the virtual environment setup.
2. Copy `etl/config.example.ini` to `etl/config.ini` and fill it in.
3. Create the hash key **once**, and store it in your password vault:

```powershell
python -c "import secrets; print(secrets.token_hex(32))"
```

4. Set the secrets for this session. This form keeps them out of the command history:

```powershell
$env:TML_HASH_KEY = [System.Net.NetworkCredential]::new('', (Read-Host 'Hash key' -AsSecureString)).Password
$env:TML_MYSQL_PASSWORD = [System.Net.NetworkCredential]::new('', (Read-Host 'MySQL password' -AsSecureString)).Password
python etl\01_extract.py
```

5. **Only if Gate 1 passed:** set `enabled = yes`, set `TML_PG_PASSWORD` the same way, correct `event_type_map.csv` from Step 2 block F, and create `etl/site_map.csv`:

```text
source,site_id,site_key
postgres,Finance,finance
mysql,<finance site_luid>,finance
```

Set `start_date` to the first good PostgreSQL day and `cutover_date` to the first day MySQL is reliable. Then run with `--refresh`.

**Done when:** monthly rows match Step 1, and only the project team can open the `restricted` folder.

> If the hash key changes, every user looks new. Keep the same key.

### Step 6: Build features, Gate 2 (cap-10)

```powershell
python etl\02_build_features.py --research-dir D:/tableau_ml_research
```

**Gate 2:** every check says PASS, or you can explain each REVIEW. "Labelled weekly snapshots" will say REVIEW until there are 24, which is expected with MySQL only.

### Step 7: Run the models in R (cap-10 to cap-23)

1. Change `RESEARCH_DIR` in Section 0 to `D:/tableau_ml_research`.
2. Run the sections in order.

| Section | What it does | Capture | What to look for |
|---|---|---|---|
| 0 | Settings and packages | cap-10 | No errors |
| 1 | Import and checks | cap-11 | Inactivity rate stable across weeks |
| 2 | Usage graphs | cap-12 | Cliffs, gaps, sudden growth |
| 3 | **Dormant accounts, rules only** | cap-13 | Size of immediate saving |
| 4 | Time split with 30-day gaps | cap-14 | FULL or PILOT |
| 5 | Rule, logistic, LightGBM | cap-15 | Validation PR-AUC |
| 6 | Final test, **Gate 3**, calibration | cap-16, cap-17 | PASS or FAIL |
| 7 | Score current accounts | cap-18 | Review list created |
| 8–9 | Isolation Forest, optional autoencoder | cap-19 | Do the reasons make sense? |
| 10 | Usage forecast | cap-20 | What beats the 4-week average |
| 11 | User segments | cap-21 | Silhouette above 0.25 |
| 12 | Similar dashboards | cap-22 | Do the pairs make sense? |
| 13 | Summary | cap-23 | REPORT VALUES block |

**Gate 3:** use the inactivity model only if it prints `PASS`. If it prints `FAIL`, keep the rule. That is a valid result.

**Optional autoencoder:** run `install.packages("torch"); torch::install_torch()`, then set `USE_AUTOENCODER <- TRUE`. Add it only after reviewers have judged the Isolation Forest list for 2 weeks.

### Step 8: Human review

| Output | Reviewer | Check before acting |
|---|---|---|
| `dormant_review_list.csv` | Licence owner | Leave, PAT or remote use, content ownership, Desktop use |
| `inactivity_review_list.csv` | Licence owner | Same, and only if Gate 3 passed |
| `anomaly_review_list.csv` | Security or governance | Service account, planned work, new role |
| `similar_dashboards.csv` | Content owners | Access rights and relevance |

1. Lists contain keys, not emails. One authorised person looks up names in `restricted/identity_map.csv`.
2. Fill in the reviewer columns and save a dated copy, because each run overwrites the lists.
3. Those answers become the labels that improve the next version.

---

## 5. Success measures

The targets are proposals to agree with the reviewers.

| Use | Measure | Target |
|---|---|---|
| Dormant list | Accounts confirmed reclaimable | 70%+ |
| Dormant list | Wrongly removed licences | Under 2%, restored the same day |
| Inactivity model | Gain over the rule | 95% interval above zero |
| Anomalies | Flags worth reviewing | 30%+ after 4 weeks |
| Anomalies | Time to review | Under 30 minutes a day |
| Forecast | Error against 4-week average | At least 10% lower |

**Savings =** licences reclaimed × yearly price per tier. Count a saving only when the licence is not renewed or avoids a new purchase.

---

## 6. Design choices that differ from v2

| v2 | This kit | Why |
|---|---|---|
| Split 70/15/15 by time | Adds a 30-day gap | Labels look 30 days ahead |
| Alert only when both models agree | Agreement goes first, but the top Isolation Forest rows also show | Requiring both hides real cases |
| Threshold per user | Compares each user with their own past, then one threshold | A per-user percentile flags everyone sometimes |
| Site role as a feature | Used in reports only | `wg` holds only today's role, so past roles are unknown |
| Hashed email | Keyed hash (HMAC) | Plain email hashes can be guessed |
| Class weights | None | They distort risk percentages; ranking and top-K handle imbalance |

**Start now:** every run of `01_extract.py` saves a dated copy of users and roles. `wg` is overwritten daily, so this history is lost until extraction begins.

---

## 7. Not included yet

| Item | Waiting for |
|---|---|
| Job failure model | Column names of `events.background_job` from Step 1, block A |
| Item2Vec | A useful result from the simpler method in Section 12 |
| LightGBM forecast with yearly patterns | 104+ weeks of consistent history |
| 60 and 90-day predictions | More history. Then change `horizon_days` |
| Monthly schedule and drift checks | A successful pilot |

---

## 8. If something goes wrong

| Message or symptom | Fix |
|---|---|
| `Unknown column` | Correct the left side of `AS` in the extract SQL |
| `Environment variable ... is not set` | Set it again. It lasts only for that window |
| `Config not found` | Copy `config.example.ini` to `config.ini` |
| Everyone goes inactive at one date | Logging gap, or sites or emails not matched at cut-over |
| `Not enough history` | Use Section 3 only and keep extracting |
| R output has stopped | Run `sink()` once and restart at Section 0 |
| `torch` will not install | Leave `USE_AUTOENCODER <- FALSE` |
| Scores look too good | Suspect leakage. Check the top feature |

---

## 9. What to send back

1. Column list from Step 1, block A
2. PostgreSQL blocks B, D and F
3. Test result or error text from Step 4
4. Later, the REPORT VALUES block

Remove names, emails, server addresses and passwords first.

---

**Sources:** the 16 Dec 2026 v1 and v2 notes; Tableau Help, [Create Custom Administrative Views](https://help.tableau.com/current/server/en-us/adminview_postgres.htm) (retention) and [Collect Data with the Tableau Server Repository](https://help.tableau.com/current/server-linux/en-us/perf_collect_server_repo.htm) (do not modify).
