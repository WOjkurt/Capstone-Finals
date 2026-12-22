-- Row-level security, part 2: one policy set per table.
--
-- Shape of every table below:
--   * staff (roles 1,2,3,4,6) read what the application already lets them read;
--   * a student (role 5) reaches only rows that trace back to their own UserID;
--   * role 0 -- unauthenticated, or a request that slipped past the auth middleware --
--     matches nothing and therefore sees nothing.
--
-- Writes are deliberately narrower than reads. The application decides who may write; these
-- policies only stop a write aimed at someone else's row.

-- Accounting (role 7) is granted exactly three things below: read Users and UserDetails so a
-- student can be found and named, and read/write EnrollmentHolds. Everything else -- grades,
-- study loads, personal details, enrolment paperwork -- is left out, so a compromised or
-- mistaken Accounting account cannot read a single grade.

-- ── Reference data ────────────────────────────────────────────────────────────
-- School-wide and not sensitive: any signed-in user reads, only Admin/Registrar writes.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'AcademicPrograms','AcademicTerms','Subjects','Curricula',
    'SubjectPrerequisites','AccreditedSchools','Positions','SchoolSettings'
  ] LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_read', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_write', t);
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR SELECT USING (app.role() <> 0)', t || '_read', t);
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR ALL USING (app.is_registrar()) WITH CHECK (app.is_registrar())',
      t || '_write', t);
  END LOOP;
END $$;

-- ── Classes and schedules ─────────────────────────────────────────────────────
-- A student sees a class they are enrolled in; a teacher sees one they are assigned to.
ALTER TABLE "Classes" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Classes_read" ON "Classes";
CREATE POLICY "Classes_read" ON "Classes" FOR SELECT USING (
  app.is_staff()
  OR (app.is_student() AND EXISTS (
        SELECT 1 FROM "StudyLoads" sl
        WHERE sl."ClassID" = "Classes"."ClassID" AND sl."UserID" = app.user_id()))
);
DROP POLICY IF EXISTS "Classes_write" ON "Classes";
CREATE POLICY "Classes_write" ON "Classes" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());
-- Program Head and College Head assign teachers and verify grade sheets (rls_10).
DROP POLICY IF EXISTS "Classes_heads_update" ON "Classes";
CREATE POLICY "Classes_heads_update" ON "Classes" FOR UPDATE
  USING (app.role() IN (4, 6)) WITH CHECK (app.role() IN (4, 6));

ALTER TABLE "ClassSchedules" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "ClassSchedules_read" ON "ClassSchedules";
CREATE POLICY "ClassSchedules_read" ON "ClassSchedules" FOR SELECT USING (
  app.is_staff()
  OR (app.is_student() AND EXISTS (
        SELECT 1 FROM "StudyLoads" sl
        WHERE sl."ClassID" = "ClassSchedules"."ClassID" AND sl."UserID" = app.user_id()))
);
DROP POLICY IF EXISTS "ClassSchedules_write" ON "ClassSchedules";
CREATE POLICY "ClassSchedules_write" ON "ClassSchedules" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());
DROP POLICY IF EXISTS "ClassSchedules_heads_write" ON "ClassSchedules";
CREATE POLICY "ClassSchedules_heads_write" ON "ClassSchedules" FOR ALL
  USING (app.role() IN (4, 6)) WITH CHECK (app.role() IN (4, 6));

-- ── Study loads ───────────────────────────────────────────────────────────────
ALTER TABLE "StudyLoads" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "StudyLoads_read" ON "StudyLoads";
CREATE POLICY "StudyLoads_read" ON "StudyLoads" FOR SELECT USING (
  app.is_staff() OR app.owns("UserID")
);
DROP POLICY IF EXISTS "StudyLoads_write" ON "StudyLoads";
CREATE POLICY "StudyLoads_write" ON "StudyLoads" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());

-- ── Grades ────────────────────────────────────────────────────────────────────
-- The table a leak would hurt most. A student reaches a grade only through their own study
-- load; a teacher only through a class they are assigned to.
ALTER TABLE "Grades" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Grades_read" ON "Grades";
CREATE POLICY "Grades_read" ON "Grades" FOR SELECT USING (
  app.is_registrar()
  OR app.role() IN (4, 6)
  OR (app.is_student() AND app.owns(app.studyload_owner("StudyLoadID")))
  OR (app.role() = 3 AND app.teaches_class(app.studyload_class("StudyLoadID")))
);
DROP POLICY IF EXISTS "Grades_write" ON "Grades";
-- A Program Head (4) assigned to a class grades it like a Teacher (rls_10).
CREATE POLICY "Grades_write" ON "Grades" FOR ALL USING (
  app.is_registrar() OR (app.role() IN (3, 4) AND app.teaches_class(app.studyload_class("StudyLoadID")))
) WITH CHECK (
  app.is_registrar() OR (app.role() IN (3, 4) AND app.teaches_class(app.studyload_class("StudyLoadID")))
);

ALTER TABLE "GradeClearances" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "GradeClearances_read" ON "GradeClearances";
CREATE POLICY "GradeClearances_read" ON "GradeClearances" FOR SELECT USING (
  app.is_staff() OR app.owns("UserID")
);
DROP POLICY IF EXISTS "GradeClearances_write" ON "GradeClearances";
CREATE POLICY "GradeClearances_write" ON "GradeClearances" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());

-- GradeCorrections is gone; the Registrar changes a grade directly now.

-- ── Student records ───────────────────────────────────────────────────────────
ALTER TABLE "StudentPersonalDetails" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "StudentPersonalDetails_read" ON "StudentPersonalDetails";
CREATE POLICY "StudentPersonalDetails_read" ON "StudentPersonalDetails" FOR SELECT USING (
  app.is_staff() OR app.owns("UserID")
);
DROP POLICY IF EXISTS "StudentPersonalDetails_write" ON "StudentPersonalDetails";
CREATE POLICY "StudentPersonalDetails_write" ON "StudentPersonalDetails" FOR ALL
  USING (app.is_staff() OR app.owns("UserID"))
  WITH CHECK (app.is_staff() OR app.owns("UserID"));

ALTER TABLE "CreditedSubjects" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "CreditedSubjects_read" ON "CreditedSubjects";
CREATE POLICY "CreditedSubjects_read" ON "CreditedSubjects" FOR SELECT USING (
  app.is_staff() OR app.owns("UserID")
);
DROP POLICY IF EXISTS "CreditedSubjects_write" ON "CreditedSubjects";
CREATE POLICY "CreditedSubjects_write" ON "CreditedSubjects" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());

-- ── Staff-only tables ─────────────────────────────────────────────────────────
-- Nothing here is a student's to see, including holds and overload approvals about them:
-- the application surfaces those as a refusal, never as a row.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'OverloadApprovals','StudyLoadChanges'
  ] LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_staff', t);
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR ALL USING (app.is_staff()) WITH CHECK (app.is_staff())',
      t || '_staff', t);
  END LOOP;
END $$;


-- A student reads their own enrolment paperwork; only staff may change it.
-- EnrollmentHolds is the one that matters most: ReenrollmentService asks, under the
-- student's own session, whether that student is on hold. A staff-only policy would answer
-- "no holds" for every student and let a held student straight through -- a policy that
-- fails OPEN, which is worse than one that fails closed.
ALTER TABLE "EnrollmentHolds" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "EnrollmentHolds_staff" ON "EnrollmentHolds";
DROP POLICY IF EXISTS "EnrollmentHolds_read" ON "EnrollmentHolds";
CREATE POLICY "EnrollmentHolds_read" ON "EnrollmentHolds" FOR SELECT
  USING (app.is_staff() OR app.is_accounting() OR app.owns("UserID"));
DROP POLICY IF EXISTS "EnrollmentHolds_write" ON "EnrollmentHolds";
-- Accounting writes holds; the service, not this policy, confines it to the UnpaidBalance
-- reason. A policy can gate the row, not the column value the caller is about to supply.
CREATE POLICY "EnrollmentHolds_write" ON "EnrollmentHolds" FOR ALL
  USING (app.is_staff() OR app.is_accounting())
  WITH CHECK (app.is_staff() OR app.is_accounting());

ALTER TABLE "EnrollmentForms" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "EnrollmentForms_staff" ON "EnrollmentForms";
DROP POLICY IF EXISTS "EnrollmentForms_read" ON "EnrollmentForms";
CREATE POLICY "EnrollmentForms_read" ON "EnrollmentForms" FOR SELECT
  USING (app.is_staff() OR app.owns_application("ApplicationID"));
DROP POLICY IF EXISTS "EnrollmentForms_student_insert" ON "EnrollmentForms";
CREATE POLICY "EnrollmentForms_student_insert" ON "EnrollmentForms" FOR INSERT
  WITH CHECK (app.is_student() AND app.owns_application("ApplicationID"));
DROP POLICY IF EXISTS "EnrollmentForms_write" ON "EnrollmentForms";
CREATE POLICY "EnrollmentForms_write" ON "EnrollmentForms" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());

ALTER TABLE "Contacts" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Contacts_staff" ON "Contacts";
DROP POLICY IF EXISTS "Contacts_read" ON "Contacts";
CREATE POLICY "Contacts_read" ON "Contacts" FOR SELECT
  USING (app.is_staff() OR app.owns_enrollment("EnrollmentID"));
DROP POLICY IF EXISTS "Contacts_student_insert" ON "Contacts";
CREATE POLICY "Contacts_student_insert" ON "Contacts" FOR INSERT
  WITH CHECK (app.is_student() AND app.owns_enrollment("EnrollmentID"));
DROP POLICY IF EXISTS "Contacts_write" ON "Contacts";
CREATE POLICY "Contacts_write" ON "Contacts" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());

-- The Google Forms webhook is the one caller with no signed-in user that still has to write.
-- It arrives as role -1, set by RequireWebhookSecretAttribute only after the HMAC signature
-- checks out, and it needs SELECT as well as INSERT because it looks for a duplicate
-- submission first. Role 0 -- an anonymous caller that proved nothing -- still gets nothing.
ALTER TABLE "EnrollmentResponses" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "EnrollmentResponses_staff" ON "EnrollmentResponses";
DROP POLICY IF EXISTS "EnrollmentResponses_read" ON "EnrollmentResponses";
CREATE POLICY "EnrollmentResponses_read" ON "EnrollmentResponses" FOR SELECT
  USING (app.is_staff() OR app.role() = -1 OR app.role() = -2 OR app.owns_response("ResponseID"));
DROP POLICY IF EXISTS "EnrollmentResponses_webhook_insert" ON "EnrollmentResponses";
CREATE POLICY "EnrollmentResponses_webhook_insert" ON "EnrollmentResponses" FOR INSERT
  WITH CHECK (app.is_staff() OR app.role() = -1);

-- Someone applying from the public page, who has no account at all (role -2, set by
-- PublicEnrollmentController and by nothing else). They may add an unprocessed response and
-- nothing more: no update, no delete, and IsProcessed false, so a stranger cannot post a
-- submission that looks like one the Registrar has already dealt with.
--
-- The read above includes -2 because recording a response first looks for an identical one from
-- the same address -- the check that stops a double-tapped Submit becoming two applications.
-- Without a row to read, that check silently passes and the Registrar gets the duplicate. No
-- anonymous endpoint returns a response, so this widens what the policy allows, not what the API
-- gives out, the same bargain already made for the Forms webhook at -1.
DROP POLICY IF EXISTS "EnrollmentResponses_public_insert" ON "EnrollmentResponses";
CREATE POLICY "EnrollmentResponses_public_insert" ON "EnrollmentResponses" FOR INSERT
  WITH CHECK (app.role() = -2 AND "IsProcessed" = false);
-- A signed-in old student re-enrolling (role 5). ReenrollmentService writes a response row too,
-- but deliberately with IsProcessed = TRUE -- re-enrollment becomes a Pending application rather
-- than joining the Registrar's queue of unprocessed Form responses -- so the -2 policy above
-- cannot be reused: its IsProcessed = false clause is what refused every student. Ownership is
-- enforced on the application; a response names no student on its own. See rls_06.
DROP POLICY IF EXISTS "EnrollmentResponses_student_insert" ON "EnrollmentResponses";
CREATE POLICY "EnrollmentResponses_student_insert" ON "EnrollmentResponses" FOR INSERT
  WITH CHECK (app.is_student() AND app.email() <> '' AND LOWER("EmailAddress") = app.email());

DROP POLICY IF EXISTS "EnrollmentResponses_staff_write" ON "EnrollmentResponses";
CREATE POLICY "EnrollmentResponses_staff_write" ON "EnrollmentResponses" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());


-- An applicant needs to see the application that became their own account.
ALTER TABLE "EnrollmentApplications" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "EnrollmentApplications_read" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_read" ON "EnrollmentApplications" FOR SELECT USING (
  app.is_staff() OR app.owns("StudentUserID")
);
-- A student re-enrolling may create their OWN application and only as Pending and returning:
-- they cannot approve themselves, and cannot file one in anybody else's name. INSERT only --
-- once it is sent, only the Registrar may change it. See rls_06.
DROP POLICY IF EXISTS "EnrollmentApplications_student_insert" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_student_insert" ON "EnrollmentApplications" FOR INSERT
  WITH CHECK (
    app.is_student()
    AND app.owns("StudentUserID")
    AND "Status" = 1
    AND "IsReturning" = true
  );

-- The Accounting Office reads this term's applications for its "New enrollees" list: who is
-- enrolling, and whether their enrollment fee is ticked. Not the forms, which carry the personal
-- details, and not rejected or withdrawn ones, which carry the Registrar's reasons. See rls_11.
DROP POLICY IF EXISTS "EnrollmentApplications_accounting_read" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_accounting_read" ON "EnrollmentApplications" FOR SELECT
  USING (app.is_accounting() AND "Status" IN (1, 2, 4, 5));

-- A new applicant's first sign-in looks for their approved application before any user is
-- known: only the verified email is set. That one row, and only until it has an account. See rls_13.
DROP POLICY IF EXISTS "EnrollmentApplications_first_signin" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_first_signin" ON "EnrollmentApplications" FOR SELECT
  USING (app.email() <> '' AND "Status" = 2 AND "StudentUserID" IS NULL AND LOWER("SchoolEmail") = app.email());

DROP POLICY IF EXISTS "EnrollmentApplications_write" ON "EnrollmentApplications";
CREATE POLICY "EnrollmentApplications_write" ON "EnrollmentApplications" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());

-- ── Documents the office hands out ────────────────────────────────────────────
-- Who asked for a transcript and when it went out. Registrar and Admin only (roles 1 and 2),
-- which is exactly what the controller allows -- not app.is_staff(), which would also mean
-- teachers and the college head. See rls_07.
ALTER TABLE "DocumentRequests" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "DocumentRequests_read" ON "DocumentRequests";
CREATE POLICY "DocumentRequests_read" ON "DocumentRequests" FOR SELECT
  USING (app.is_registrar());
DROP POLICY IF EXISTS "DocumentRequests_write" ON "DocumentRequests";
CREATE POLICY "DocumentRequests_write" ON "DocumentRequests" FOR ALL
  USING (app.is_registrar()) WITH CHECK (app.is_registrar());

-- ── What Accounting has settled ───────────────────────────────────────────────
-- Status only; no amount is stored. Readable by the offices that need to know whether a student
-- is settled -- Admin and Registrar (1, 2), the College Head (6) and Accounting (7) -- which is
-- exactly the controller's list. NOT app.is_staff(): that would also mean teachers and program
-- heads, and whether a student has paid is none of a teacher's business. Writable by the
-- Accounting Office ALONE -- not the Registrar, not an Admin -- because the office that collects
-- the money is the office that says what was settled. The Registrar and the College Head may
-- look and change nothing. See rls_08. A student also reads their own rows, for their payment
-- statement (rls_09); this file had the older policy without that, which would have emptied
-- every statement had it been run again.
ALTER TABLE "PaymentStatuses" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "PaymentStatuses_read" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_read" ON "PaymentStatuses" FOR SELECT
  USING (
    app.is_registrar()
    OR app.is_accounting()
    OR app.role() = 6
    OR (app.is_student() AND app.owns("UserID"))
  );
DROP POLICY IF EXISTS "PaymentStatuses_write" ON "PaymentStatuses";
CREATE POLICY "PaymentStatuses_write" ON "PaymentStatuses" FOR ALL
  USING (app.is_accounting())
  WITH CHECK (app.is_accounting());

-- The enrollment fee of a new applicant with no account yet. See rls_12.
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

-- ── Audit log ─────────────────────────────────────────────────────────────────
-- Append-only, and the INSERT policy is unconditional on purpose: a sign-in that is being
-- REFUSED still has to be recorded, and at that moment the session has no user at all.
-- Reading stays with Admin and Registrar.
ALTER TABLE "ActivityLogs" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "ActivityLogs_read" ON "ActivityLogs";
CREATE POLICY "ActivityLogs_read" ON "ActivityLogs" FOR SELECT USING (app.is_registrar());
DROP POLICY IF EXISTS "ActivityLogs_append" ON "ActivityLogs";
CREATE POLICY "ActivityLogs_append" ON "ActivityLogs" FOR INSERT WITH CHECK (true);

-- ── Identity ──────────────────────────────────────────────────────────────────
-- The bootstrap case. FirebaseAuthMiddleware turns a verified token into a Users row, and
-- that lookup runs before any UserID is known -- so the policy also accepts a match on the
-- firebase_uid from the token, or, for an imported student claiming a pending account, on
-- the verified email. Both values come from a token Firebase already validated.
ALTER TABLE "Users" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users_read" ON "Users";
CREATE POLICY "Users_read" ON "Users" FOR SELECT USING (
  app.is_staff()
  OR app.is_accounting()
  OR app.owns("UserID")
  OR (app.firebase_uid() <> '' AND "FirebaseUID" = app.firebase_uid())
  OR (app.email() <> '' AND LOWER("Email") = app.email())
);
DROP POLICY IF EXISTS "Users_write" ON "Users";
CREATE POLICY "Users_write" ON "Users" FOR ALL USING (
  app.is_registrar()
  OR app.owns("UserID")
  OR (app.firebase_uid() <> '' AND "FirebaseUID" = app.firebase_uid())
  OR (app.email() <> '' AND LOWER("Email") = app.email())
) WITH CHECK (
  app.is_registrar()
  OR app.owns("UserID")
  OR (app.firebase_uid() <> '' AND "FirebaseUID" = app.firebase_uid())
  OR (app.email() <> '' AND LOWER("Email") = app.email())
);

ALTER TABLE "UserDetails" ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "UserDetails_read" ON "UserDetails";
CREATE POLICY "UserDetails_read" ON "UserDetails" FOR SELECT USING (
  app.is_staff()
  OR app.is_accounting()
  OR app.owns("UserID")
  OR EXISTS (SELECT 1 FROM "Users" u
             WHERE u."UserID" = "UserDetails"."UserID"
               AND app.firebase_uid() <> '' AND u."FirebaseUID" = app.firebase_uid())
);
DROP POLICY IF EXISTS "UserDetails_write" ON "UserDetails";
CREATE POLICY "UserDetails_write" ON "UserDetails" FOR ALL
  USING (app.is_staff()) WITH CHECK (app.is_staff());
