-- Lets the Accounting Office (role 7) read this term's enrollment applications, for its
-- "New enrollees" list. Read only, and only the applications that are still going somewhere.
--
--   psql -U dbtc_app -d dbtc_sis -f rls_11_accounting_enrollees.sql
--
-- Safe to run more than once.
--
-- WHY THIS EXISTS. Since 2026-12-11 the Registrar cannot Confirm an enrollment until Accounting
-- ticks "Enrollment fee paid". But Accounting could only find a student by searching all
-- students, alphabetically, fifty at a time -- it had no way to see who was enrolling this term.
-- GET /api/payment-status/term/{termId}/enrollees is that list. It runs under Accounting's own
-- session, and "EnrollmentApplications" was readable by is_staff() only, which deliberately
-- leaves out role 7. Without this policy the list answers 200 with NO ROWS: it looks like
-- nobody is enrolling, not like an error.
--
-- WHAT IT DOES NOT OPEN. The application row holds the program, the term, the status, whether
-- the student is returning, and which account it belongs to. Names, addresses, parents and the
-- rest of the form live in "EnrollmentForms", "Contacts" and "StudentPersonalDetails", and all
-- three stay closed to Accounting. The name on the list comes from "UserDetails", which
-- Accounting could already read.
--
-- Rejected (3) and withdrawn (6) applications are left out. There is no fee to collect for
-- either, and those are the rows that carry the Registrar's written reasons.

BEGIN;

DROP POLICY IF EXISTS "EnrollmentApplications_accounting_read" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_accounting_read" ON "EnrollmentApplications" FOR SELECT
  USING (app.is_accounting() AND "Status" IN (1, 2, 4, 5));

COMMIT;

-- Checking it took. Needs -U postgres, because dbtc_app may not SET ROLE:
--
--   psql -U postgres -d dbtc_sis -f rls_11_check.sql
--
-- It prints two numbers, both read as Accounting. "applications" should be above 0 if anyone has
-- applied this year; "forms" must be 0.
