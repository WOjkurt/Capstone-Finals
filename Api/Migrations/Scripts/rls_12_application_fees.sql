-- Lets the Accounting Office (role 7) tick a new applicant's enrollment fee before the applicant
-- has a student account, and lets the tick follow them onto the account when it is created.
--
--   psql -U dbtc_app -d dbtc_sis -f rls_12_application_fees.sql
--
-- Run it straight after add_application_fees.sql has created the table, and before the API is
-- deployed. Safe to run more than once. Needs rls_11, which lets Accounting see the applications.
--
-- WHY THIS EXISTS. Since 2026-12-15 the Registrar cannot approve an enrollment without the
-- enrollment fee or a written reason, and approving is what opens the login. So the fee has to be
-- recorded while there is no account, and "PaymentStatuses" is kept per account.
--
-- A NEW TABLE IS NOT PROTECTED BY DEFAULT: until this runs, every signed-in session, students
-- included, can read and write "ApplicationFees".

BEGIN;

ALTER TABLE "ApplicationFees" ENABLE ROW LEVEL SECURITY;

-- Read: the same offices that read payment status (1, 2, 6, 7). Not teachers, not students.
DROP POLICY IF EXISTS "ApplicationFees_read" ON "ApplicationFees";
CREATE POLICY "ApplicationFees_read" ON "ApplicationFees" FOR SELECT
  USING (app.is_registrar() OR app.is_accounting() OR app.role() = 6);

-- Write: Accounting alone, as for "PaymentStatuses".
DROP POLICY IF EXISTS "ApplicationFees_write" ON "ApplicationFees";
CREATE POLICY "ApplicationFees_write" ON "ApplicationFees" FOR ALL
  USING (app.is_accounting())
  WITH CHECK (app.is_accounting());

-- The Registrar creates the login, and that copies the tick to the student. This is the ONLY
-- payment row a Registrar can write: the fee, ticked, for a student and term whose application
-- Accounting has already ticked, under the name of whoever in Accounting ticked it, and nothing
-- else filled in. It cannot be used to mark anybody paid.
DROP POLICY IF EXISTS "PaymentStatuses_carry_over" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_carry_over" ON "PaymentStatuses" FOR INSERT
  WITH CHECK (
    app.is_registrar()
    AND "EnrollmentFeePaid"
    AND "PaymentForm" IS NULL AND "Plan" IS NULL AND "Note" IS NULL
    AND EXISTS (
      SELECT 1
      FROM "ApplicationFees" f
      JOIN "EnrollmentApplications" a ON a."ApplicationID" = f."ApplicationID"
      WHERE a."StudentUserID" = "PaymentStatuses"."UserID"
        AND a."TermID" = "PaymentStatuses"."TermID"
        AND f."RecordedByUserID" = "PaymentStatuses"."RecordedByUserID"
    )
  );

COMMIT;

-- Check: expect  t  and  2,  then one row for the carry-over policy.
SELECT rowsecurity, (SELECT count(*) FROM pg_policies WHERE tablename = 'ApplicationFees') AS policies
FROM pg_tables WHERE tablename = 'ApplicationFees';
SELECT policyname FROM pg_policies WHERE policyname = 'PaymentStatuses_carry_over';
