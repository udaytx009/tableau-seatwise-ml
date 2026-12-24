"""STEP 4 - Make FAKE data so the whole kit can be tested with no server access.

    python etl/00_make_test_data.py --research-dir C:/temp/tableau_ml_test

Creates 400 invented users over 400 days. Some gradually stop using Tableau, and
five anomalies are planted. Never point this at the real research folder.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

ap = argparse.ArgumentParser()
ap.add_argument("--research-dir", required=True)
root = Path(ap.parse_args().research_dir)
if root.exists() and any(root.iterdir()):
    sys.exit("Folder is not empty. Choose a new folder so real data is never overwritten.")
(root / "events").mkdir(parents=True)

rng = np.random.default_rng(42)
DAYS, USERS = 400, 400
end = pd.Timestamp.now(tz="UTC").normalize().tz_localize(None)
start = end - pd.Timedelta(days=DAYS)
rows, planted = [], []


def add(day, user, cls, hour, content=None):
    ts = start + pd.Timedelta(days=int(day), hours=int(hour) % 24,
                              minutes=int(rng.integers(60)), seconds=int(rng.integers(60)))
    rows.append((ts, "mysql_cloud", f"site{user % 3}", f"user{user:04d}", cls, cls,
                 None if content is None else f"view{content}",
                 None if content is None else f"wb{content // 4}"))


for u in range(USERS):
    rate = rng.beta(2, 3)                                  # chance of use on a weekday
    joined = int(rng.integers(0, 150))
    leaves = int(rng.integers(100, 500))                   # after DAYS = never leaves
    favourites = rng.integers(0, 200, 8)
    for d in range(joined, min(leaves, DAYS)):
        p = rate * (0.15 if (start + pd.Timedelta(days=d)).dayofweek >= 5 else 1.0)
        p *= min(1.0, max(0.05, (leaves - d) / 45))        # fades before leaving
        if rng.random() < p:
            add(d, u, "login", rng.integers(14, 23))       # working hours in UTC
            for _ in range(rng.poisson(2)):
                add(d, u, "view", rng.integers(14, 23), int(rng.choice(favourites)))
            if u % 10 == 0:
                add(d, u, "remote_datasource", rng.integers(14, 23))

for i in range(5):                                         # planted anomalies
    d, u = DAYS - 2 - i, 5 + i
    for _ in range(60):
        add(d, u, "remote_datasource", 8)
        add(d, u, "pat_login", 8)
    planted.append((str((start + pd.Timedelta(days=d)).date()), f"site{u % 3}|user{u:04d}"))

cols = ["event_time", "source", "site_key", "user_key", "event_class",
        "event_subtype", "content_key", "parent_key"]
pd.DataFrame(rows, columns=cols).to_parquet(root / "events" / "test_events.parquet", index=False)
pd.DataFrame({"user_key": [f"user{u:04d}" for u in range(USERS)],
              "site_key": [f"site{u % 3}" for u in range(USERS)],
              "site_role": rng.choice(["Creator", "Explorer", "Viewer"], USERS)}
             ).to_parquet(root / "users_current.parquet", index=False)
(root / "meta.json").write_text(json.dumps({
    "start_utc": str(start.date()), "end_utc": str(end.date()),
    "cutover_utc": str(start.date()), "postgres": False, "display_tz": "America/New_York",
    "features": {"horizon_days": "30", "at_risk_days": "28", "onboarding_days": "28"}},
    indent=2), encoding="utf-8")
print(f"{len(rows):,} fake events written to {root}")
print("Planted anomalies (the R anomaly list should contain these):")
for p in planted:
    print("  ", *p)
