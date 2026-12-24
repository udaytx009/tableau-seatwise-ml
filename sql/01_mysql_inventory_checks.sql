-- STEP 1 - MySQL inventory and health check                     [cap-01 to cap-04]
-- READ-ONLY: only SELECT and SHOW. It cannot change the warehouse.
-- Run outside the 4 AM ETL window (sample time: use your own schedule). Run one block at a time.
-- Columns confirmed by the v1 notes: events.login and events.access_view
-- (site_luid, actor_user_luid, event_time, event_type, view_luid, workbook_luid).
-- Every other column name must be confirmed with block A before the ETL runs.

-- A. Column names of every table the ETL needs                          [cap-01]
SELECT table_schema, table_name, ordinal_position, column_name, data_type
FROM information_schema.columns
WHERE (table_schema = 'events' AND table_name IN
        ('login','access_view','access_datasource','background_job',
         'permissions_change','delete_workbook'))
   OR (table_schema = 'wg' AND table_name = 'users')
ORDER BY table_schema, table_name, ordinal_position;

-- B. Is event_time indexed? If not, ask the DBA about timing before Step 5.
SHOW INDEX FROM events.login;
SHOW INDEX FROM events.access_view;
SHOW INDEX FROM events.access_datasource;
SHOW INDEX FROM events.permissions_change;

-- C. Server clock and time zone. Compare one event with Tableau itself:
--    if event_time matches UTC, keep source_tz = UTC in the ETL config.
SELECT NOW() AS server_time, UTC_TIMESTAMP() AS utc_time,
       @@global.time_zone AS global_tz, @@session.time_zone AS session_tz;

-- D. Coverage. Sample output, yours will differ: login 271,430 / access_view 69,185 /
--    access_datasource 226,570 / permissions_change 213,640                [cap-02]
SELECT 'login' AS event_table, COUNT(*) AS row_count, MIN(event_time) AS first_event,
       MAX(event_time) AS last_event, COUNT(DISTINCT DATE(event_time)) AS days_with_data,
       COUNT(DISTINCT actor_user_luid) AS users
FROM events.login
UNION ALL
SELECT 'access_view', COUNT(*), MIN(event_time), MAX(event_time),
       COUNT(DISTINCT DATE(event_time)), COUNT(DISTINCT actor_user_luid)
FROM events.access_view
UNION ALL
SELECT 'access_datasource', COUNT(*), MIN(event_time), MAX(event_time),
       COUNT(DISTINCT DATE(event_time)), COUNT(DISTINCT actor_user_luid)
FROM events.access_datasource
UNION ALL
SELECT 'permissions_change', COUNT(*), MIN(event_time), MAX(event_time),
       COUNT(DISTINCT DATE(event_time)), COUNT(DISTINCT actor_user_luid)
FROM events.permissions_change;

-- E. Logins by type and month.                                            [cap-03]
--    Why (sample figures): logins rise from 63,410 (Oct) to 116,380 (Nov) while users
--    fall from 1,318 to 1,265. That is about 48 -> 92 logins per user. Find out whether
--    PAT/automation or one site caused it before training anything.
SELECT DATE_FORMAT(event_time, '%Y-%m') AS month, event_type,
       COUNT(*) AS events, COUNT(DISTINCT actor_user_luid) AS users
FROM events.login
GROUP BY DATE_FORMAT(event_time, '%Y-%m'), event_type
ORDER BY month, event_type;

-- E2. Heaviest login accounts since November (likely service accounts)
SELECT site_luid, actor_user_luid, event_type, COUNT(*) AS events,
       COUNT(DISTINCT DATE(event_time)) AS active_days
FROM events.login
WHERE event_time >= '2026-11-01'
GROUP BY site_luid, actor_user_luid, event_type
ORDER BY events DESC
LIMIT 25;

-- F. Daily volume. Days that are absent here are logging gaps.
SELECT DATE(event_time) AS event_day, COUNT(*) AS logins,
       COUNT(DISTINCT actor_user_luid) AS users
FROM events.login
GROUP BY DATE(event_time)
ORDER BY event_day;

-- G. Missing keys (should be 0)                                           [cap-04]
SELECT SUM(event_time IS NULL) AS no_time, SUM(site_luid IS NULL) AS no_site,
       SUM(actor_user_luid IS NULL) AS no_user
FROM events.login;

-- H. Possible duplicate logins (same user, second and type). Some can be real.
SELECT COUNT(*) AS repeated_groups, COALESCE(SUM(n - 1), 0) AS extra_rows
FROM (SELECT COUNT(*) AS n FROM events.login
      GROUP BY site_luid, actor_user_luid, event_time, event_type
      HAVING COUNT(*) > 1) AS x;

-- I. Do accounts repeat across sites?
SELECT sites_per_user, COUNT(*) AS users
FROM (SELECT actor_user_luid, COUNT(DISTINCT site_luid) AS sites_per_user
      FROM events.login GROUP BY actor_user_luid) AS x
GROUP BY sites_per_user;
