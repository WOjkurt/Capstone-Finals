-- Payment status: what the Accounting Office has settled for a student, per term.
--
-- Apply this after the AddPaymentStatus migration has created the table. Safe to run more than
-- once -- and it MUST be re-run on any database where an earlier version of this script was
-- applied, because the write policy was narrowed to Accounting alone on 2026-12-03.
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
--
-- Widened 2026-12-06: a student reads their OWN rows, for the Clearance screen that now shows
-- them. See rls_09_student_payment_read.sql, which is the same policy for a live database.
DROP POLICY IF EXISTS "PaymentStatuses_read" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_read" ON "PaymentStatuses" FOR SELECT
  USING (
    app.is_registrar()
    OR app.is_accounting()
    OR app.role() = 6
    OR (app.is_student() AND app.owns("UserID"))
  );

-- Write: the Accounting Office alone. Not the Registrar, and not an Admin.
--
-- The Registrar reads this table and changes nothing: the office that collects the money is the
-- office that says what was settled. This is narrower than it was -- the write policy used to
-- include app.is_registrar() (roles 1 and 2) as a fallback for when Accounting was out -- and the
-- controller was narrowed in the same change. The consequence is deliberate: with no active
-- Accounting account, nothing can write this table and no Admin can step in.
DROP POLICY IF EXISTS "PaymentStatuses_write" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_write" ON "PaymentStatuses" FOR ALL
  USING (app.is_accounting())
  WITH CHECK (app.is_accounting());

COMMIT;

-- The student reads their own row, as of 2026-12-06, and only because the screen that needs it
-- was built in the same change: GET /api/me/payment-statuses, [RequireStudent], taking no user
-- id. That was the condition this comment used to set out, and it has been met. The rule it was
-- protecting still holds for the next person: do not widen this policy ahead of an endpoint.
--
-- Checking it took, as the API's database role:
--
--   SET LOCAL ROLE dbtc_api;
--   SELECT set_config('app.role', '7', true);   -- Accounting
--   SELECT count(*) FROM "PaymentStatuses";     -- allowed
--   SELECT set_config('app.role', '5', true);   -- a student
--   SELECT count(*) FROM "PaymentStatuses";     -- their own rows only, never another student's
--   SELECT set_config('app.role', '3', true);   -- a teacher
--   SELECT count(*) FROM "PaymentStatuses";     -- 0 rows
