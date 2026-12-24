"""STEP 6 - Turn research-store events into model-ready tables.

    python etl/02_build_features.py --research-dir D:/tableau_ml_research

Reads only the research store. Writes to research_dir/features:
    user_week.csv        one row per account per Monday: features + 30-day label
    user_day.csv         one row per account per active day, compared with own past
    weekly_usage.csv     weekly totals per site
    account_content.csv  who viewed which view (last 365 days)
    dormant.csv          licensed accounts and their last activity (rules, no ML)
    data_checks.csv      pass / review list
    feature_meta.csv     settings used, read by the R script

An "account" = one person on one site. "Interactive" = a normal login or a view.
Time rule: features use days BEFORE the snapshot, labels use days from it onward.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--research-dir", required=True)
    root = Path(ap.parse_args().research_dir)
    meta = json.loads((root / "meta.json").read_text(encoding="utf-8"))
    out = root / "features"
    out.mkdir(exist_ok=True)
    H = int(meta["features"]["horizon_days"])
    AT_RISK = int(meta["features"]["at_risk_days"])
    ONBOARD = int(meta["features"]["onboarding_days"])

    files = sorted((root / "events").glob("*.parquet"))
    if not files:
        sys.exit("No event files. Run 01_extract.py first.")
    ev = pd.concat([pd.read_parquet(f) for f in files], ignore_index=True)
    n_bad = int(ev[["event_time", "user_key", "site_key"]].isna().any(axis=1).sum())
    ev = ev.dropna(subset=["event_time", "user_key", "site_key"])

    end = pd.Timestamp(meta["end_utc"])                    # exclusive
    ev = ev[ev["event_time"] < end]
    day0 = ev["event_time"].min().normalize()
    nd = (end - day0).days
    ev["d"] = (ev["event_time"].dt.normalize() - day0).dt.days.astype(int)
    ev["acct"] = (ev["site_key"].astype(str) + "|" + ev["user_key"].astype(str))
    ev["acct"] = ev["acct"].astype("category")
    ev["a"] = ev["acct"].cat.codes.astype(int)
    accts = ev["acct"].cat.categories.to_numpy()
    na = len(accts)
    print(f"{len(ev):,} events | {na:,} accounts | {nd} days from {day0.date()}")

    # ---------------------------------------------------- daily count matrices
    def daily(*classes):
        m = ev["event_class"].isin(classes).to_numpy()
        grid = np.zeros((na, nd), dtype=np.int32)
        np.add.at(grid, (ev["a"].to_numpy()[m], ev["d"].to_numpy()[m]), 1)
        return grid

    def cum(grid):                                         # cum[:, t] = sum of days < t
        return np.concatenate([np.zeros((na, 1), np.int64), grid.cumsum(axis=1)], axis=1)

    def window(c, t, w):
        return c[:, t] - c[:, max(t - w, 0)]

    logins, views, pat, remote = (daily("login"), daily("view"),
                                  daily("pat_login"), daily("remote_datasource"))
    inter = logins + views
    active = inter > 0
    c_log, c_view, c_pat = cum(logins), cum(views), cum(pat)
    c_rem, c_int, c_act = cum(remote), cum(inter), cum(active.astype(np.int32))
    last_seen = np.maximum.accumulate(np.where(active, np.arange(nd), -1), axis=1)
    first_seen = ev.groupby("a")["d"].min().reindex(range(na)).to_numpy()

    # A day with no events from anyone is a logging gap, not mass inactivity
    gap = np.bincount(ev["d"], minlength=nd) == 0
    c_gap = np.concatenate([[0], gap.cumsum()])

    # ------------------------------------------------- account-week modelling table
    long_history = nd >= 365
    widths = [7, 28] + ([90] if long_history else [])
    first_t = max(ONBOARD, AT_RISK, 42, max(widths))
    mondays = [t for t in range(first_t, nd)
               if (day0 + pd.Timedelta(days=t)).dayofweek == 0]
    vw = ev.loc[ev["event_class"] == "view", ["a", "d", "parent_key"]]
    frames, skipped = [], 0
    for t in mondays + [nd]:                               # nd = score "today"
        score_row = t == nd
        labelled = t + H <= nd
        if not score_row and not labelled:
            continue
        if not score_row and (c_gap[t + H] - c_gap[t] > 2 or c_gap[t] - c_gap[t - 28] > 2):
            skipped += 1                                   # logging gap: do not trust
            continue
        keep = (first_seen <= t - ONBOARD) & (window(c_int, t, AT_RISK) > 0)
        date = day0 + pd.Timedelta(days=t)
        f = {"acct": accts, "t": t, "snapshot_date": date.strftime("%Y-%m-%d"),
             "is_score": int(score_row)}
        f["label"] = (np.full(na, np.nan) if score_row
                      else ((c_int[:, t + H] - c_int[:, t]) == 0).astype(float))
        f["days_since_interactive"] = t - last_seen[:, t - 1]
        for w in widths:
            f[f"logins_{w}"] = window(c_log, t, w)
            f[f"views_{w}"] = window(c_view, t, w)
        last14 = window(c_int, t, 14)
        prior28 = c_int[:, t - 14] - c_int[:, t - 42]
        f["trend_14_vs_28"] = (last14 + 1) / (prior28 / 2 + 1)
        f["active_days_28"] = window(c_act, t, 28)
        near = vw[(vw["d"] >= t - 30) & (vw["d"] < t)]
        f["workbooks_30"] = (near.groupby("a")["parent_key"].nunique()
                             .reindex(range(na), fill_value=0).to_numpy())
        p28, l28 = window(c_pat, t, 28), window(c_log, t, 28)
        f["pat_share_28"] = p28 / np.maximum(p28 + l28, 1)
        f["remote_ds_28"] = window(c_rem, t, 28)
        f["weeks_observed"] = (t - first_seen) / 7
        f["quarter_end"] = int(date.month in (3, 6, 9, 12))
        days_ahead = pd.date_range(date, periods=H)
        f["holiday_days_ahead"] = int(sum((d.month == 12 and d.day >= 20) or
                                          (d.month == 1 and d.day <= 3) for d in days_ahead))
        frames.append(pd.DataFrame(f)[keep])
    uw = pd.concat(frames, ignore_index=True)
    uw.to_csv(out / "user_week.csv", index=False)
    lab = uw[uw["is_score"] == 0]
    n_snap = lab["t"].nunique()

    # -------------------------------------------- account-day table for anomalies
    ev = ev.sort_values("event_time")
    local = (ev["event_time"].dt.tz_localize("UTC").dt.tz_convert(meta["display_tz"]))
    ev["off_hours"] = ((local.dt.hour < 6) | (local.dt.hour >= 20)).astype(int)
    ev["new_workbook"] = ((ev["event_class"] == "view") & ev["parent_key"].notna()
                          & ~ev.duplicated(["a", "event_class", "parent_key"])).astype(int)
    use = ev[ev["event_class"] != "logout"].copy()
    for name, cls in [("logins", "login"), ("pat_logins", "pat_login"), ("views", "view"),
                      ("remote_ds", "remote_datasource"), ("ds_access", "datasource_access"),
                      ("perm_changes", "permission_change")]:
        use[name] = (use["event_class"] == cls).astype(int)
    counts = ["logins", "pat_logins", "views", "remote_ds", "ds_access",
              "perm_changes", "new_workbook", "off_hours"]
    ud = use.groupby(["a", "d"], as_index=False)[counts].sum()
    ud = ud.rename(columns={"new_workbook": "new_workbooks", "off_hours": "off_hour_events"})
    ud = ud.sort_values(["a", "d"]).reset_index(drop=True)
    g = ud.groupby("a")
    ud["history_days"] = g.cumcount()
    ud["days_since_prev"] = g["d"].diff().fillna(0)
    for c in [x for x in ud.columns if x not in ("a", "d", "history_days", "days_since_prev")]:
        ud["_l"] = np.log1p(ud[c])
        usual = ud.groupby("a")["_l"].transform(       # shift(1): never include today
            lambda s: s.shift(1).rolling(28, min_periods=5).mean())
        ud["dev_" + c] = (ud["_l"] - usual).fillna(0)
    ud = ud.drop(columns="_l")
    dates = day0 + pd.to_timedelta(ud["d"], unit="D")
    ud.insert(0, "acct", accts[ud["a"].to_numpy()])
    ud.insert(1, "date", dates.dt.strftime("%Y-%m-%d"))
    ud["weekend"] = (dates.dt.dayofweek >= 5).astype(int)
    ud.drop(columns=["a", "d"]).to_csv(out / "user_day.csv", index=False)

    # ---------------------------------------------------------- weekly totals
    wk = ev[ev["event_class"].isin(["login", "view"])].copy()
    wk["week"] = wk["event_time"].dt.normalize() - pd.to_timedelta(
        wk["event_time"].dt.dayofweek, unit="D")
    wk = wk[(wk["week"] >= day0) & (wk["week"] + pd.Timedelta(days=7) <= end)]  # full weeks
    wk["is_view"] = (wk["event_class"] == "view").astype(int)
    everything = wk.assign(site_key="ALL")
    both = pd.concat([wk.assign(site_key=wk["site_key"].astype(str)), everything])
    ws = both.groupby(["site_key", "week"], as_index=False).agg(
        events=("is_view", "size"), views=("is_view", "sum"),
        active_users=("user_key", "nunique"))
    ws["logins"] = ws["events"] - ws["views"]
    ws.drop(columns="events").to_csv(out / "weekly_usage.csv", index=False)

    # -------------------------------------------------- content + dormant accounts
    recent = ev[(ev["event_class"] == "view") & (ev["d"] >= nd - 365)
                & ev["content_key"].notna()]
    ac = recent.groupby(["a", "content_key"], as_index=False).size()
    ac["acct"] = accts[ac["a"].to_numpy()]
    ac[["acct", "content_key", "size"]].rename(columns={"size": "views"}).to_csv(
        out / "account_content.csv", index=False)

    users = pd.read_parquet(root / "users_current.parquet")
    users["acct"] = users["site_key"].astype(str) + "|" + users["user_key"].astype(str)

    def last_date(*classes):
        s = ev[ev["event_class"].isin(classes)].groupby("acct", observed=True)["event_time"].max()
        s.index = s.index.astype(str)
        return users["acct"].map(s)
    users["last_interactive"] = last_date("login", "view")
    users["last_pat"] = last_date("pat_login")
    users["last_remote_ds"] = last_date("remote_datasource")
    users["never_seen"] = users["last_interactive"].isna().astype(int)
    users["days_inactive"] = (end - users["last_interactive"]).dt.days.fillna(nd).astype(int)
    users.drop(columns=["user_key", "site_key"]).to_csv(out / "dormant.csv", index=False)

    # ----------------------------------------------------------------- checks
    rate = lab["label"].mean() if len(lab) else float("nan")
    matched = users["acct"].isin(set(accts)).mean()
    checks = [
        ("Events dropped for missing keys", n_bad, n_bad == 0),
        ("Days with no events from anyone", int(gap.sum()), gap.sum() == 0),
        ("Snapshots skipped because of gaps", skipped, skipped == 0),
        ("One row per account and snapshot", int(uw.duplicated(["acct", "t"]).sum()),
         not uw.duplicated(["acct", "t"]).any()),
        ("Labelled weekly snapshots", n_snap, n_snap >= 24),
        ("Labelled rows", len(lab), len(lab) >= 5000),
        ("Share that went inactive", round(rate, 4), 0.01 <= rate <= 0.5),
        ("Licensed accounts with any event", round(matched, 4), matched >= 0.7),
    ]
    chk = pd.DataFrame(checks, columns=["check", "value", "ok"])
    chk["ok"] = np.where(chk["ok"], "PASS", "REVIEW")
    chk.to_csv(out / "data_checks.csv", index=False)
    pd.DataFrame({"key": ["horizon", "n_days", "day0", "end", "cutover_t"],
                  "value": [H, nd, day0.date(), end.date(),
                            (pd.Timestamp(meta["cutover_utc"]) - day0).days]}
                 ).to_csv(out / "feature_meta.csv", index=False)
    print(chk.to_string(index=False))
    print("\nFEATURES COMPLETE ->", out)


if __name__ == "__main__":
    main()
