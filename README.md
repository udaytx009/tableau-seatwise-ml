# tableau-seatwise-ml
Find unused Tableau licences and unusual activity from usage logs. Rules first, ML where it helps.

# seatwise

Find unused Tableau licences and unusual activity from usage logs, using simple rules first and machine learning only where it helps.

> **Status: experimental.** The code has not been fully tested yet. Start with the fake data below, not a real server.

## What it does

| Question | Method |
|---|---|
| Which accounts look unused? | Rule: no login or view for 90 days |
| Who may stop using Tableau in the next 30 days? | Rule, logistic regression, LightGBM |
| Which activity looks unusual? | Isolation Forest, optional autoencoder |
| How will usage change? | Simple forecasts compared on past weeks |
| What kinds of users are there? | k-means |
| Which dashboards are similar? | Shared-viewer similarity |

It produces **review lists**. It never removes a licence, blocks an account or changes Tableau.

## How it works

```text
Usage logs (read-only) -> Python ETL -> feature tables -> R models -> review lists -> a person decides
```

## Try it with fake data

You need Python 3.10+ and R 4.2+. No server or database is needed.

```bash
python -m venv .venv
# Windows:      .venv\Scripts\activate
# macOS/Linux:  source .venv/bin/activate
pip install -r etl/requirements.txt

python etl/00_make_test_data.py --research-dir ./test_store
python etl/02_build_features.py --research-dir ./test_store
```

Then open `r/Tableau_Usage_ML_Full.R` in RStudio, set `RESEARCH_DIR` to the full path of `test_store`, and run it section by section. The fake data includes five planted anomalies, so you can check whether the model finds them.

## Use it with your own logs

1. Get written approval and read-only database access.
2. Run the inventory checks in `sql/` and confirm your table and column names.
3. Edit the extract queries to match your database.
4. Copy `etl/config.example.ini` to `etl/config.ini` and fill it in.
5. Set `TML_MYSQL_PASSWORD` and `TML_HASH_KEY` as environment variables. Add `TML_PG_PASSWORD` if you use PostgreSQL.
6. Run `etl/01_extract.py`, then `etl/02_build_features.py`, then the R script.

The extract queries expect usage logs that you have already loaded into MySQL. Tableau Server's PostgreSQL repository is an optional source for older history.

## What's inside

| Path | Purpose |
|---|---|
| `etl/` | Fake data, extraction and feature building |
| `sql/` | Inventory checks, read-only access and extract queries |
| `r/` | Models, tests, graphs and review lists |
| `ML_Use_Case_Playbook_Any_Dataset.md` | General guide for applying ML to other datasets |

## Design choices

- **Rules first.** A model is used only if it beats the simple rule on later data.
- **No peeking.** A 30-day gap separates training and test periods, because labels look 30 days ahead.
- **Read-only.** Source systems are never changed. Results go to a separate folder.
- **Pseudonymised.** Emails become keyed hashes. The lookup file stays in a restricted folder.

## Privacy

Usage logs describe real people.

- Get privacy approval first. Licence reviews and security monitoring may need separate approvals.
- Never commit `config.ini`, extracted data, review lists or the `restricted/` folder.
- An unusual activity flag is a reason to look, not proof of wrongdoing.

## Known limits

- Desktop and Prep use is not measured, so **do not downgrade a Creator based on these results alone**.
- The inactivity model needs roughly eight months of history to run in full mode.
- Job failure prediction is not included yet.

## Disclaimer

This is an independent project. It is not affiliated with or endorsed by Tableau or Salesforce. Tableau is a trademark of its owner.
