-- Proves rls_11 took: Accounting reads enrollment applications, and still not the forms.
--
--   psql -U postgres -d dbtc_sis -f rls_11_check.sql
--
-- Read only, inside a transaction that rolls back. A file rather than psql -c, because
-- PowerShell strips the double quotes from a -c string and Postgres then cannot find the table.

BEGIN;
SET LOCAL ROLE dbtc_api;
SELECT set_config('app.role', '7', true), set_config('app.user_id', '', true);

SELECT
  (SELECT count(*) FROM "EnrollmentApplications") AS applications,  -- above 0 once anyone applied
  (SELECT count(*) FROM "EnrollmentApplications" WHERE "Status" IN (3, 6)) AS rejected_or_withdrawn,  -- must be 0
  (SELECT count(*) FROM "EnrollmentForms") AS forms;               -- must be 0

ROLLBACK;
