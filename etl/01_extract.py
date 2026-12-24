"""STEP 5 - Extract events into the separate research store (read-only on sources).

    python etl/01_extract.py                 normal run, picks up new days
    python etl/01_extract.py --refresh       re-extract every month
                                             (use after changing SQL, key or config)

Writes to research_dir:
    events/<source>_<block>_<YYYY-MM>.parquet   unified events, pseudonymised
    users_current.parquet                       today's licensed users
    snapshots/users_<date>.parquet              daily role history (wg is overwritten)
    restricted/identity_map.csv                 user_key -> email. RESTRICT ACCESS.
    meta.json                                   date range used by the next steps
Raw emails are written only to restricted/identity_map.csv.
"""
import argparse
import configparser
import hashlib
import hmac
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import pandas as pd

KIT = Path(__file__).resolve().parent.parent
COLUMNS = ["event_time", "source", "site_key", "user_key", "event_class",
           "event_subtype", "content_key", "parent_key"]


def secret(name):
    value = os.environ.get(name, "")
    if not value:
        sys.exit(f"Environment variable {name} is not set.")
    return value


def load_blocks(path):
    """Split a .sql file into {name: query} using its '-- name:' lines."""
    parts = re.split(r"(?m)^--\s*name:\s*(\w+)\s*$", path.read_text(encoding="utf-8"))
    blocks = {}
    for name, body in zip(parts[1::2], parts[2::2]):
        lines = [x for x in body.splitlines() if not x.strip().startswith("--")]
        sql = "\n".join(lines).strip().rstrip(";")
        if not sql.lower().startswith("select"):
            sys.exit(f"{path.name} / {name}: only SELECT statements are allowed.")
        blocks[name] = sql
    return blocks


def fetch(conn, sql, params=None):
    cur = conn.cursor()
    try:
        if params:
            cur.execute(sql, params)
        else:
            cur.execute(sql)
        names = [d[0] for d in cur.description]
        return pd.DataFrame(cur.fetchall(), columns=names)
    finally:
        cur.close()
        conn.rollback()        # end the read transaction, nothing to commit


def make_key(value, key):
    """Keyed hash. A plain hash of an email can be reversed by guessing."""
    text = str(value).strip().lower().encode("utf-8")
    return hmac.new(key, text, hashlib.sha256).hexdigest()[:20]


def to_utc(series, source_tz):
    ts = pd.to_datetime(series)
    if ts.dt.tz is None:
        if source_tz.upper() == "UTC":
            ts = ts.dt.tz_localize("UTC")
        else:
            ts = ts.dt.tz_localize(source_tz, ambiguous=np.zeros(len(ts), dtype=bool),
                                   nonexistent="shift_forward")
    return ts.dt.tz_convert("UTC").dt.tz_localize(None)


def month_windows(start, end):
    """Yield (label, window start, window end, true month end)."""
    cur = start
    while cur < end:
        month_end = (cur.replace(day=1) + pd.offsets.MonthBegin(1)).normalize()
        yield cur.strftime("%Y-%m"), cur, min(month_end, end), month_end
        cur = month_end


def is_final(path, month_end):
    """A month is final if its file was written 3+ days after the month closed."""
    if not path.exists():
        return False
    written = pd.Timestamp(datetime.fromtimestamp(path.stat().st_mtime, timezone.utc))
    return written.tz_localize(None) >= month_end + pd.Timedelta(days=3)


def save_parquet(df, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    df.to_parquet(tmp, index=False)
    os.replace(tmp, path)


def classify_mysql(block, subtype):
    s = subtype.fillna("").str.lower()
    if block == "view":
        return pd.Series("view", index=s.index)
    if block == "permission":
        return pd.Series("permission_change", index=s.index)
    if block == "datasource":
        return pd.Series(np.where(s.str.contains("remote"), "remote_datasource",
                                  "datasource_access"), index=s.index)
    if block == "login":
        return pd.Series(np.select([s.str.contains("logout"), s.str.contains("pat")],
                                   ["logout", "pat_login"], "login"), index=s.index)
    sys.exit(f"Unknown block name in 04_extract_mysql.sql: {block}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=str(KIT / "etl" / "config.ini"))
    ap.add_argument("--refresh", action="store_true")
    args = ap.parse_args()

    cfg = configparser.ConfigParser()
    if not cfg.read(args.config, encoding="utf-8"):
        sys.exit(f"Config not found: {args.config}. Copy config.example.ini first.")
    out = Path(cfg["paths"]["research_dir"])
    hash_key = secret("TML_HASH_KEY").encode("utf-8")
    if len(hash_key) < 32:
        sys.exit("TML_HASH_KEY must have at least 32 characters.")

    use_pg = cfg["postgres"].getboolean("enabled")
    start = pd.Timestamp(cfg["time"]["start_date"])
    end = pd.Timestamp(datetime.now(timezone.utc).date())     # complete UTC days only
    cutover = pd.Timestamp(cfg["time"]["cutover_date"]) if use_pg else start

    # Site names must line up across systems, or everyone seems to leave at cut-over
    site_map = {}
    map_file = KIT / "etl" / "site_map.csv"                   # source,site_id,site_key
    if map_file.exists():
        sm = pd.read_csv(map_file, dtype=str)
        site_map = {(r.source, r.site_id): r.site_key for r in sm.itertuples()}
    elif use_pg:
        sys.exit("PostgreSQL is enabled but etl/site_map.csv is missing.")

    def site_key(series, source):
        return series.fillna("unknown").astype(str).map(
            lambda s: site_map.get((source, s), s))

    # ---------------------------------------------------------------- MySQL
    import mysql.connector
    my = cfg["mysql"]
    conn = mysql.connector.connect(
        host=my["host"], port=my.getint("port"), user=my["user"],
        password=secret("TML_MYSQL_PASSWORD"), connection_timeout=20)
    cur = conn.cursor()
    cur.execute("SET SESSION TRANSACTION READ ONLY")
    cur.close()
    blocks = load_blocks(KIT / "sql" / "04_extract_mysql.sql")

    users = fetch(conn, blocks.pop("users"))
    users["user_id"] = users["user_id"].astype(str)
    email = users["email"].fillna("").astype(str).str.strip()
    person = email.where(email != "", users["user_id"])
    users["user_key"] = [make_key(p, hash_key) for p in person]
    users["site_key"] = site_key(users["site_id"], "mysql")
    id_to_key = dict(zip(users["user_id"], users["user_key"]))
    print(f"Users now: {len(users):,} | without email: {(email == '').sum():,}")

    identity = [pd.DataFrame({"user_key": users["user_key"], "identity": person})]
    clean = users[["user_key", "site_key", "site_role"]].drop_duplicates()
    clean = clean.astype("string")
    save_parquet(clean, out / "users_current.parquet")
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    save_parquet(clean, out / "snapshots" / f"users_{today}.parquet")

    log, unmatched, total = [], 0, 0
    for name, sql in blocks.items():
        for label, w0, w1, m_end in month_windows(cutover, end):
            path = out / "events" / f"mysql_{name}_{label}.parquet"
            if is_final(path, m_end) and not args.refresh:
                continue
            tz = my["source_tz"]
            bounds = {k: t.tz_localize("UTC").tz_convert(tz).tz_localize(None).to_pydatetime()
                      for k, t in (("start", w0), ("end", w1))}
            df = fetch(conn, sql, bounds)
            log.append(("mysql", name, label, len(df)))
            if df.empty:
                continue
            uid = df["user_id"].fillna("unknown").astype(str)
            total += len(df)
            unmatched += (~uid.isin(id_to_key)).sum()
            fallback = {u: make_key(u, hash_key) for u in uid.unique() if u not in id_to_key}
            res = pd.DataFrame({
                "event_time": to_utc(df["event_time"], tz),
                "source": "mysql_cloud",
                "site_key": site_key(df["site_id"], "mysql"),
                "user_key": uid.map({**fallback, **id_to_key}),
                "event_class": classify_mysql(name, df["event_subtype"]),
                "event_subtype": df["event_subtype"],
                "content_key": df["content_id"],
                "parent_key": df["parent_id"]})[COLUMNS]
            for c in COLUMNS[1:]:
                res[c] = res[c].astype("string")
            save_parquet(res, path)
    conn.close()
    if total:
        print(f"MySQL events whose user is not in wg.users (deleted users): "
              f"{unmatched:,} of {total:,} ({unmatched / total:.1%})")

    # ----------------------------------------------------------- PostgreSQL
    if use_pg:
        import psycopg2
        pg = cfg["postgres"]
        conn = psycopg2.connect(host=pg["host"], port=pg.getint("port"),
                                dbname=pg["dbname"], user=pg["user"],
                                password=secret("TML_PG_PASSWORD"), connect_timeout=20)
        conn.set_session(readonly=True)
        types = pd.read_csv(KIT / "etl" / "event_type_map.csv")
        type_map = dict(zip(types["source_name"].str.lower(), types["event_class"]))
        sql = load_blocks(KIT / "sql" / "05_extract_postgres.sql")["history"]
        skipped, no_email, seen_sites = {}, 0, set()
        for label, w0, w1, m_end in month_windows(start, cutover):
            path = out / "events" / f"pg_history_{label}.parquet"
            if is_final(path, m_end) and not args.refresh:
                continue
            tz = pg["source_tz"]
            bounds = {k: t.tz_localize("UTC").tz_convert(tz).tz_localize(None).to_pydatetime()
                      for k, t in (("start", w0), ("end", w1))}
            df = fetch(conn, sql, bounds)
            log.append(("postgres", "history", label, len(df)))
            if df.empty:
                continue
            cls = df["event_subtype"].fillna("").str.lower().map(type_map)
            for k, v in df.loc[cls.isna(), "event_subtype"].value_counts().items():
                skipped[k] = skipped.get(k, 0) + int(v)
            df, cls = df[cls.notna()], cls[cls.notna()]
            if df.empty:
                continue
            seen_sites |= set(df["site_id"].dropna().astype(str))
            em = df["email"].fillna("").astype(str).str.strip()
            no_email += (em == "").sum()
            who = em.where(em != "", df["user_id"].fillna("unknown").astype(str))
            keys = {p: make_key(p, hash_key) for p in who.unique()}
            identity.append(pd.DataFrame({"user_key": list(keys.values()),
                                          "identity": list(keys.keys())}))
            res = pd.DataFrame({
                "event_time": to_utc(df["event_time"], tz), "source": "pg_server",
                "site_key": site_key(df["site_id"], "postgres"),
                "user_key": who.map(keys), "event_class": cls,
                "event_subtype": df["event_subtype"], "content_key": df["content_id"],
                "parent_key": df["parent_id"]})[COLUMNS]
            for c in COLUMNS[1:]:
                res[c] = res[c].astype("string")
            save_parquet(res, path)
        conn.close()
        missing = [s for s in seen_sites if ("postgres", s) not in site_map]
        print("PostgreSQL events without email:", f"{no_email:,}")
        print("PostgreSQL sites missing from site_map.csv:", missing or "none")
        print("Event types ignored (add to event_type_map.csv if needed):")
        for k, v in sorted(skipped.items(), key=lambda x: -x[1])[:20]:
            print(f"   {v:>10,}  {k}")

    # ------------------------------------------------------- identity + meta
    id_file = out / "restricted" / "identity_map.csv"
    id_file.parent.mkdir(parents=True, exist_ok=True)
    if id_file.exists():
        identity.insert(0, pd.read_csv(id_file, dtype=str))
    pd.concat(identity).drop_duplicates("user_key", keep="last").to_csv(id_file, index=False)

    meta = {"start_utc": str(start.date()), "end_utc": str(end.date()),
            "cutover_utc": str(cutover.date()), "postgres": use_pg,
            "display_tz": cfg["time"]["display_tz"],
            "features": dict(cfg["features"]), "extracted_at_utc": str(datetime.now(timezone.utc))}
    (out / "meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")

    print("\nRows extracted in this run (compare with Step 1, block D):")
    if log:
        t = pd.DataFrame(log, columns=["source", "block", "month", "rows"])
        print(t.pivot_table(index="month", columns=["source", "block"], values="rows",
                            aggfunc="sum", fill_value=0, margins=True).to_string())
    print("\nEXTRACT COMPLETE ->", out)


if __name__ == "__main__":
    main()
