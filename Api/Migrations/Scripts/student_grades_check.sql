-- What ONE student's My Grades should show, read the way the API reads it: as the API's own
-- database role, with that student's row-level security on. Reads only; ends in ROLLBACK.
--
--   psql -U postgres -d dbtc_sis -v who=delacruz -f student_grades_check.sql
--
-- "who" is part of the student's email, their student ID, or their last name. The first table
-- lists every student it matches. The check runs only when exactly ONE matches; with more,
-- run it again with something narrower, such as the full email.
--
-- Must be postgres: it does SET LOCAL ROLE to become dbtc_api. As a FILE because PowerShell
-- strips double quotes out of a psql -c string.
--
-- Reading the result: one row per term the student has grades in.
--   visible_grades > 0, released = yes, cleared = yes  ->  the database lets the student read them.
--     (Before 2026-12-06 the API still lost them: it also joined each grade to the account of
--     whoever submitted it, which a student cannot read. This check does not make that join.)
--   visible_grades = 0 while all_grades > 0           ->  row-level security is hiding them.
--   released = NO or cleared = NO                     ->  the API withholds that term on purpose.

BEGIN;

-- Look the student up while still unrestricted.
CREATE TEMP TABLE probe_match ON COMMIT DROP AS
SELECT u."UserID", u."Email", d."StudentID", d."Lastname", d."Firstname"
FROM "Users" u
LEFT JOIN "UserDetails" d ON d."UserID" = u."UserID"
WHERE u."Role" = 5
  AND (lower(u."Email") = lower(:'who')
       OR u."Email" ILIKE '%' || :'who' || '%'
       OR d."StudentID" = :'who'
       OR d."Lastname" ILIKE :'who');

-- Who it found. Exactly one row is needed; none means nothing matched what was typed.
SELECT "Email" AS email, "StudentID" AS student_id, "Lastname" AS last_name, "Firstname" AS first_name
FROM probe_match ORDER BY "Lastname", "Firstname" LIMIT 20;

-- A uuid matching nobody unless exactly one student matched, so an unclear search reads as
-- "no rows" below rather than checking the wrong person.
SELECT set_config(
    'probe.user',
    CASE WHEN (SELECT count(*) FROM probe_match) = 1
         THEN (SELECT "UserID"::text FROM probe_match)
         ELSE '00000000-0000-0000-0000-000000000000' END,
    true) AS student_user_id;

-- Every grade the student has, counted before any security applies, to compare against.
CREATE TEMP TABLE probe_all ON COMMIT DROP AS
SELECT c."TermID", count(*) AS all_grades
FROM "StudyLoads" sl
JOIN "Classes" c ON c."ClassID" = sl."ClassID"
JOIN "Grades"  g ON g."StudyLoadID" = sl."StudyLoadID"
WHERE sl."UserID" = current_setting('probe.user')::uuid
GROUP BY c."TermID";
GRANT SELECT ON probe_all TO dbtc_api;

SET LOCAL ROLE dbtc_api;
SELECT set_config('app.role', '5', true)                              AS as_role;
SELECT set_config('app.user_id', current_setting('probe.user'), true) AS as_user;

-- The same joins GradeService.GetByStudentIdAsync makes, under the student's security.
SELECT t."SchoolYear"                                                   AS school_year,
       t."Semester"                                                     AS sem,
       pa.all_grades,
       count(g.*)                                                       AS visible_grades,
       CASE WHEN t."GradesReleasedAt" IS NULL THEN 'NO' ELSE 'yes' END  AS released,
       CASE WHEN EXISTS (SELECT 1 FROM "GradeClearances" gc
                         WHERE gc."UserID" = current_setting('probe.user')::uuid
                           AND gc."TermID" = t."TermID" AND gc."IsCleared")
            THEN 'yes' ELSE 'NO' END                                    AS cleared
FROM probe_all pa
JOIN "AcademicTerms" t ON t."TermID" = pa."TermID"
LEFT JOIN "Classes"    c  ON c."TermID" = t."TermID"
LEFT JOIN "StudyLoads" sl ON sl."ClassID" = c."ClassID"
                         AND sl."UserID" = current_setting('probe.user')::uuid
LEFT JOIN "Grades"     g  ON g."StudyLoadID" = sl."StudyLoadID"
GROUP BY t."TermID", t."SchoolYear", t."Semester", t."GradesReleasedAt", pa.all_grades
ORDER BY t."SchoolYear" DESC, t."Semester" DESC;

ROLLBACK;
