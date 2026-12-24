-- STEP 5 - MySQL extraction queries. Read by etl/01_extract.py; do not run by hand.
-- Rules: keep the "-- name:" lines, keep the output aliases, SELECT only.
-- If a source column has another name, change the left side of AS.
-- The start and end placeholders are filled in month by month by the ETL.

-- name: login
-- Columns confirmed by the v1 notes.
SELECT event_time, site_luid AS site_id, actor_user_luid AS user_id,
       event_type AS event_subtype, NULL AS content_id, NULL AS parent_id
FROM events.login
WHERE event_time >= %(start)s AND event_time < %(end)s;

-- name: view
-- Columns confirmed by the v1 notes.
SELECT event_time, site_luid AS site_id, actor_user_luid AS user_id,
       'access_view' AS event_subtype, view_luid AS content_id, workbook_luid AS parent_id
FROM events.access_view
WHERE event_time >= %(start)s AND event_time < %(end)s;

-- name: datasource
-- CHECK all column names against cap-01.
SELECT event_time, site_luid AS site_id, actor_user_luid AS user_id,
       event_type AS event_subtype, NULL AS content_id, NULL AS parent_id
FROM events.access_datasource
WHERE event_time >= %(start)s AND event_time < %(end)s;

-- name: permission
-- CHECK all column names against cap-01.
SELECT event_time, site_luid AS site_id, actor_user_luid AS user_id,
       event_type AS event_subtype, NULL AS content_id, NULL AS parent_id
FROM events.permissions_change
WHERE event_time >= %(start)s AND event_time < %(end)s;

-- name: users
-- Current snapshot. CHECK luid, site_luid, email and site_role against cap-01.
SELECT luid AS user_id, site_luid AS site_id, email, site_role
FROM wg.users;
