-- Lets a student read their OWN payment status, and nobody else's.
--
--   psql "$DATABASE_URL" -f rls_09_student_payment_read.sql
--
-- Safe to run more than once. It replaces the "PaymentStatuses_read" policy that
-- rls_08_payment_status.sql created, so running rls_08 again AFTER this one would undo it --
-- rls_08 has been updated to the same policy, so either order ends in the same place, but a
-- database that has had both applied should not then be given an older copy of rls_08.
--
-- WHY THIS EXISTS. rls_08 deliberately kept students out, and said so:
--
--   "If such a screen is ever built, widen this policy in the same change as the controller --
--    widening one without the other is the failure this project has already had twice."
--
-- The screen now exists: students tap a term on Clearance and see what Accounting recorded for
-- it. GET /api/me/payment-statuses is the only endpoint that reads it, it takes no user id, and
-- it is marked [RequireStudent]. This policy is the second half of that same change.
--
-- The student sees STATUS, never a figure, because no figure is stored anywhere in this system
-- (see PaymentStatus.cs). Nothing here exposes a balance, because there is no balance to expose.

BEGIN;

-- Read: the offices that need to know whether a student is settled -- Admin and Registrar (1, 2),
-- the College Head (6) and Accounting (7) -- plus the student themselves, for their own rows only.
--
-- app.owns() narrows to one person's rows; app.is_student() keeps that branch from widening the
-- row set for anyone else. Still NOT app.is_staff(): a teacher has no business knowing which of
-- their class is behind on fees.
DROP POLICY IF EXISTS "PaymentStatuses_read" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_read" ON "PaymentStatuses" FOR SELECT
  USING (
    app.is_registrar()
    OR app.is_accounting()
    OR app.role() = 6
    OR (app.is_student() AND app.owns("UserID"))
  );

COMMIT;

-- Checking it took, as the API's database role. The student branch is the new part: a student
-- must see their own rows and must still see nothing of anybody else's.
--
--   SET LOCAL ROLE dbtc_api;
--   SELECT set_config('app.role', '5', true);
--   SELECT set_config('app.user_id', '<a student with a recorded term>', true);
--   SELECT count(*) FROM "PaymentStatuses";   -- their own terms only
--   SELECT count(DISTINCT "UserID") FROM "PaymentStatuses";  -- must be 1, never more
--   SELECT set_config('app.role', '3', true); -- a teacher
--   SELECT count(*) FROM "PaymentStatuses";   -- still 0 rows
