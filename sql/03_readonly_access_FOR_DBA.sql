-- STEP 3 - Read-only access. FOR THE DBA TO REVIEW AND RUN.
-- This is the only file in the kit that changes a server: it creates one login.
-- Replace <ML_HOST> and <STRONG_PASSWORD>. Do not save the real password here.

-- ===== MySQL =====
CREATE USER 'tableau_ml_ro'@'<ML_HOST>' IDENTIFIED BY '<STRONG_PASSWORD>'
    WITH MAX_USER_CONNECTIONS 2;
GRANT SELECT ON events.* TO 'tableau_ml_ro'@'<ML_HOST>';
GRANT SELECT ON wg.users TO 'tableau_ml_ro'@'<ML_HOST>';
SHOW GRANTS FOR 'tableau_ml_ro'@'<ML_HOST>';
-- Expected: USAGE plus the two SELECT grants, nothing else.

-- To remove access later:
-- DROP USER 'tableau_ml_ro'@'<ML_HOST>';

-- ===== PostgreSQL =====
-- Case 1: it is the Tableau Server repository.
--   Do NOT create roles or tables inside it. Tableau warns against modifying the
--   repository. Ask the Tableau Server admin for the built-in "readonly" user.
-- Case 2: it is a separate archive database. The DBA can run:
--   CREATE ROLE tableau_ml_ro LOGIN PASSWORD '<STRONG_PASSWORD>' CONNECTION LIMIT 2;
--   GRANT CONNECT ON DATABASE <ARCHIVE_DB> TO tableau_ml_ro;
--   GRANT USAGE ON SCHEMA public TO tableau_ml_ro;
--   GRANT SELECT ON <ONLY_THE_TABLES_NEEDED> TO tableau_ml_ro;
--   ALTER ROLE tableau_ml_ro SET default_transaction_read_only = on;
