-- Lets a brand-new applicant sign in for the first time.
--
--   psql -U dbtc_app -d dbtc_sis -f rls_13_applicant_first_signin.sql
--
-- Safe to run more than once. Check it with rls_04_verify.sql (as postgres).
--
-- WHY THIS EXISTS. The first time a new applicant signs in, they have no Users row yet.
-- FirebaseAuthMiddleware creates one only if an APPROVED application carries their school email
-- and has no account linked. That check runs before the API knows who they are, so the session
-- has no user and no role, only the verified email from their Firebase token. And
-- "EnrollmentApplications" was readable by staff and by the application's owner only, so the
-- check found nothing and every new applicant got 403 account_not_registered. Imported students
-- were not affected (their pending account is found through "Users"). Broken since RLS went
-- live on 22 Nov.
--
-- WHAT IT OPENS. To a session whose verified email is X: the approved application (status 2)
-- whose school email is X and that has no account yet. Nothing else. Once the Registrar creates
-- the login the row has an owner and this policy no longer matches it; the owner policy does.

BEGIN;

DROP POLICY IF EXISTS "EnrollmentApplications_first_signin" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_first_signin" ON "EnrollmentApplications" FOR SELECT
  USING (
    app.email() <> ''
    AND "Status" = 2
    AND "StudentUserID" IS NULL
    AND LOWER("SchoolEmail") = app.email()
  );

COMMIT;

-- Check: expect one row.
SELECT policyname FROM pg_policies WHERE policyname = 'EnrollmentApplications_first_signin';
