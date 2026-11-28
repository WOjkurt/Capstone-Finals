-- Document requests: the log of what the office was asked for and what it handed out.
--
-- Apply this after the AddDocumentRequests migration has created the table. It is the same two
-- policies rls_02_policies.sql now carries, pulled out so a live database can be brought forward
-- without re-running every policy. Safe to run more than once.
--
--   psql "$DATABASE_URL" -f rls_07_document_requests.sql
--
-- A NEW TABLE IS NOT PROTECTED BY DEFAULT. Row-level security is off until it is switched on per
-- table, and a table with RLS off is fully readable and writable by dbtc_api -- the role that
-- serves every signed-in session, students included. So the risk with a new table is the
-- opposite of the one rls_06 fixed: not a refusal, but a table nobody is keeping out of. This
-- log names students and says who asked about them, so it gets policies like everything else.
--
-- The table does not need its own GRANT: rls_03_runtime_role.sql set ALTER DEFAULT PRIVILEGES
-- for dbtc_app in schema public, so a table created by a migration is already reachable.

BEGIN;

ALTER TABLE "DocumentRequests" ENABLE ROW LEVEL SECURITY;

-- Registrar and Admin only -- roles 1 and 2, which is exactly what the controller allows. Not
-- app.is_staff(): that also means teachers, program heads and the college head, and none of them
-- have any business reading who asked for a student's transcript. Accounting is excluded for the
-- same reason; its remit is holds and status, not documents.
DROP POLICY IF EXISTS "DocumentRequests_read" ON "DocumentRequests";
CREATE POLICY "DocumentRequests_read" ON "DocumentRequests" FOR SELECT
  USING (app.is_registrar());

DROP POLICY IF EXISTS "DocumentRequests_write" ON "DocumentRequests";
CREATE POLICY "DocumentRequests_write" ON "DocumentRequests" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());

COMMIT;

-- If a student-facing list of their own documents is ever added, the read policy is what has to
-- change -- adding app.owns("StudentUserID") -- and not just the controller. Widening the
-- endpoint without widening the policy is the failure this project has already had twice.
--
-- Checking it took, as the API's database role:
--
--   SET LOCAL ROLE dbtc_api;
--   SELECT set_config('app.role', '2', true);   -- Registrar
--   SELECT count(*) FROM "DocumentRequests";    -- allowed
--   SELECT set_config('app.role', '5', true);   -- a student
--   SELECT count(*) FROM "DocumentRequests";    -- 0 rows, whatever is in the table
--   SELECT set_config('app.role', '3', true);   -- a teacher
--   SELECT count(*) FROM "DocumentRequests";    -- 0 rows
