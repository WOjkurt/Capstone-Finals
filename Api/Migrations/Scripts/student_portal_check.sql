-- Why a student sees no past grades, or no payment statement. Reads only; changes nothing.
--
--   psql -U postgres -d dbtc_sis -f student_portal_check.sql
--
-- As a FILE, for the same reason as rls_09_check.sql: PowerShell strips the double quotes out of
-- a psql -c string.
--
-- A student sees a term's grades only when ALL of these hold:
--   1. the term is released          (AcademicTerms."GradesReleasedAt" is set)
--   2. they are cleared for the term (a GradeClearances row with "IsCleared" = true)
--   3. for the ACTIVE term only: no open unpaid-balance hold, when the school's switch is on
-- The Clearance screen shows (2) alone, so a term can read "Cleared" while (1) hides it.

-- 1. Every term that has grades in it. A row with released = NO hides every grade in that term
--    from every student, whatever the Clearance screen says. Fix: Registrar app, Grades screen,
--    pick the term, press "Release grades".
SELECT t."SchoolYear"                                   AS school_year,
       t."Semester"                                     AS sem,
       CASE WHEN t."IsActive" THEN 'active' ELSE '' END AS active,
       CASE WHEN t."GradesReleasedAt" IS NULL THEN 'NO' ELSE 'yes' END AS released,
       count(g.*)                                       AS grades,
       count(DISTINCT sl."UserID")                      AS students,
       count(DISTINCT sl."UserID") FILTER (
         WHERE NOT EXISTS (SELECT 1 FROM "GradeClearances" gc
                           WHERE gc."UserID" = sl."UserID" AND gc."TermID" = t."TermID"
                             AND gc."IsCleared"))      AS students_not_cleared
FROM "AcademicTerms" t
JOIN "Classes"    c  ON c."TermID" = t."TermID"
JOIN "StudyLoads" sl ON sl."ClassID" = c."ClassID"
JOIN "Grades"     g  ON g."StudyLoadID" = sl."StudyLoadID"
GROUP BY t."TermID", t."SchoolYear", t."Semester", t."IsActive", t."GradesReleasedAt"
ORDER BY t."SchoolYear" DESC, t."Semester" DESC;

-- 2. Terms where students are marked "Cleared" but have NO grades at all. If the tester's terms
--    are here, there is nothing to show: their marks were never imported for those terms.
SELECT t."SchoolYear" AS school_year, t."Semester" AS sem,
       count(*)        AS cleared_students_without_grades
FROM "GradeClearances" gc
JOIN "AcademicTerms" t ON t."TermID" = gc."TermID"
WHERE gc."IsCleared"
  AND NOT EXISTS (SELECT 1 FROM "StudyLoads" sl
                  JOIN "Classes" c ON c."ClassID" = sl."ClassID"
                  JOIN "Grades"  g ON g."StudyLoadID" = sl."StudyLoadID"
                  WHERE sl."UserID" = gc."UserID" AND c."TermID" = gc."TermID")
GROUP BY t."SchoolYear", t."Semester"
ORDER BY t."SchoolYear" DESC, t."Semester" DESC;

-- 3. The payment statement. students_with_rows = 0 means Accounting has recorded nothing yet,
--    so every student's statement is empty -- that is data, not a bug.
SELECT count(*) AS payment_rows, count(DISTINCT "UserID") AS students_with_rows
FROM "PaymentStatuses";

-- 4. Whether rls_09 is applied. student_branch must be 'yes'. 'NO' means students are still
--    kept out and every statement comes back empty: run rls_09_student_payment_read.sql.
--    No row at all means RLS was never set up on this database (rls_08 creates the policy).
SELECT CASE WHEN qual LIKE '%is_student()%' THEN 'yes' ELSE 'NO' END AS student_branch
FROM pg_policies
WHERE tablename = 'PaymentStatuses' AND policyname = 'PaymentStatuses_read';
