-- Payment status: what the Accounting Office has settled for a student, per term.
--
-- Apply this after the AddPaymentStatus migration has created the table. Safe to run more than
-- once.
--
--   psql "$DATABASE_URL" -f rls_08_payment_status.sql
--
-- A NEW TABLE IS NOT PROTECTED BY DEFAULT. Row-level security is off until it is switched on per
-- table, and a table with RLS off is fully readable and writable by dbtc_api -- the role every
-- signed-in session runs as, students included. So without this, any student could read and
-- rewrite the whole school's payment status.
--
-- The table needs no GRANT of its own: rls_03_runtime_role.sql set ALTER DEFAULT PRIVILEGES for
-- dbtc_app in schema public, so a table a migration creates is already reachable.

BEGIN;

ALTER TABLE "PaymentStatuses" ENABLE ROW LEVEL SECURITY;

-- Read: the offices that need to know whether a student is settled -- Admin and Registrar (1, 2),
-- the College Head (6) and Accounting (7). That is exactly the controller's list.
--
-- NOT app.is_staff(): that also means teachers (3) and program heads (4), and whether a student
-- has paid is none of a teacher's business. A teacher knowing which of their class is behind on
-- fees is precisely the kind of thing this system should not make easy.
DROP POLICY IF EXISTS "PaymentStatuses_read" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_read" ON "PaymentStatuses" FOR SELECT
  USING (app.is_registrar() OR app.is_accounting() OR app.role() = 6);

-- Write: Accounting and the Registrar only. The College Head may see it and change nothing.
DROP POLICY IF EXISTS "PaymentStatuses_write" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_write" ON "PaymentStatuses" FOR ALL
  USING (app.is_registrar() OR app.is_accounting())
  WITH CHECK (app.is_registrar() OR app.is_accounting());

COMMIT;

-- The student does NOT read their own row here, deliberately. There is no student-facing payment
-- screen, and app.owns("UserID") added "just in case" is how a policy drifts wider than the
-- endpoint it is meant to match. If such a screen is ever built, widen this policy in the same
-- change as the controller -- widening one without the other is the failure this project has
-- already had twice.
--
-- Checking it took, as the API's database role:
--
--   SET LOCAL ROLE dbtc_api;
--   SELECT set_config('app.role', '7', true);   -- Accounting
--   SELECT count(*) FROM "PaymentStatuses";     -- allowed
--   SELECT set_config('app.role', '5', true);   -- a student
--   SELECT count(*) FROM "PaymentStatuses";     -- 0 rows, whatever is in the table
--   SELECT set_config('app.role', '3', true);   -- a teacher
--   SELECT count(*) FROM "PaymentStatuses";     -- 0 rows
