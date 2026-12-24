-- STEP 5 (only if Gate 1 passes) - PostgreSQL extraction query.
-- Read by etl/01_extract.py; do not run by hand.
-- Written for the Tableau Server repository. CHECK every column against block C of
-- 02_postgres_inventory_checks.sql, because names can vary by Tableau version.
-- Event names are translated by etl/event_type_map.csv.

-- name: history
SELECT e.created_at AS event_time,
       s.name       AS site_id,
       u.email      AS email,
       u.name       AS user_id,
       t.name       AS event_subtype,
       v.repository_url AS content_id,
       w.repository_url AS parent_id
FROM public.historical_events e
JOIN public.historical_event_types t ON t.type_id = e.historical_event_type_id
LEFT JOIN public.hist_users     u ON u.id = e.hist_actor_user_id
LEFT JOIN public.hist_sites     s ON s.id = e.hist_actor_site_id
LEFT JOIN public.hist_views     v ON v.id = e.hist_view_id
LEFT JOIN public.hist_workbooks w ON w.id = e.hist_workbook_id
WHERE e.created_at >= %(start)s AND e.created_at < %(end)s;
