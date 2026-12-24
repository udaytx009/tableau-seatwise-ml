-- STEP 2 - PostgreSQL history check: do 2-3 years really exist?  [cap-05, cap-06]
-- READ-ONLY. Run in pgAdmin or psql, one block at a time.
-- WHY THIS IS THE FIRST GATE: if this database is the Tableau Server repository
-- ("workgroup"), Tableau keeps hist_ tables for 183 days by default
-- (tsm option wgserver.audit_history_expiration_days). Two to three years exist
-- only if that setting was raised, or someone archived the data elsewhere.

-- A. What is this database?
SELECT current_database() AS db, current_user AS connected_as, version() AS pg_version,
       current_setting('TimeZone') AS session_tz;

-- B. Candidate event tables and approximate size                          [cap-05]
SELECT n.nspname AS schema_name, c.relname AS table_name,
       c.reltuples::bigint AS approx_rows,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r','p')
  AND n.nspname NOT IN ('pg_catalog','information_schema')
  AND (c.relname LIKE 'hist%' OR c.relname LIKE '%event%'
       OR c.relname LIKE '%login%' OR c.relname LIKE '%access%'
       OR c.relname LIKE '%request%' OR c.relname LIKE '%job%')
ORDER BY c.reltuples DESC;

-- If B lists historical_events, continue with C to G.
-- If it does not, this is a custom archive: export its column list (block C with
-- your table names) and rewrite 05_extract_postgres.sql to match.

-- C. Confirm column names used by 05_extract_postgres.sql
SELECT table_name, ordinal_position, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('historical_events','historical_event_types','hist_users',
                     'hist_sites','hist_views','hist_workbooks')
ORDER BY table_name, ordinal_position;

-- D. THE GATE: real date range                                            [cap-06]
SELECT MIN(created_at) AS first_event, MAX(created_at) AS last_event,
       COUNT(*) AS row_count, COUNT(DISTINCT created_at::date) AS days_with_data
FROM public.historical_events;

-- E. Events per month: look for cliffs, gaps and the migration date
SELECT date_trunc('month', created_at)::date AS month, COUNT(*) AS events,
       COUNT(DISTINCT hist_actor_user_id) AS actor_versions
FROM public.historical_events
GROUP BY 1 ORDER BY 1;

-- F. Exact event names. Copy the ones you need into etl/event_type_map.csv
SELECT t.type_id, t.name, COUNT(*) AS events,
       MIN(e.created_at) AS first_event, MAX(e.created_at) AS last_event
FROM public.historical_events e
JOIN public.historical_event_types t ON t.type_id = e.historical_event_type_id
GROUP BY t.type_id, t.name
ORDER BY events DESC;

-- G. Can users be matched by email? Low coverage means identity work first.
SELECT COUNT(*) AS user_versions,
       COUNT(NULLIF(TRIM(email), '')) AS with_email,
       COUNT(DISTINCT LOWER(NULLIF(TRIM(email), ''))) AS distinct_emails
FROM public.hist_users;
