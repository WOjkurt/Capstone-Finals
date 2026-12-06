-- Students who have actually signed up to the student portal, with the terms they are cleared
-- for. Reads only.
--
--   psql -U postgres -d dbtc_sis -f find_portal_students.sql
--
-- For finding a tester when only their screen is to hand: match the cleared terms to what their
-- Clearance tab shows, then give their student ID to student_grades_check.sql as "who".
-- Imported students who have not signed up yet (no email, or a "pending:" sign-in) are left
-- out, because they cannot open the portal at all.

SELECT d."StudentID"                       AS student_id,
       d."Lastname"                        AS last_name,
       d."Firstname"                       AS first_name,
       count(gc.*) FILTER (WHERE gc."IsCleared") AS cleared_terms,
       string_agg(t."SchoolYear" || ' ' ||
                  CASE t."Semester" WHEN 1 THEN '1st' WHEN 2 THEN '2nd' ELSE 'Sum' END,
                  ', ' ORDER BY t."SchoolYear", t."Semester")
         FILTER (WHERE gc."IsCleared")     AS terms
FROM "Users" u
JOIN "UserDetails" d ON d."UserID" = u."UserID"
LEFT JOIN "GradeClearances" gc ON gc."UserID" = u."UserID"
LEFT JOIN "AcademicTerms"   t  ON t."TermID" = gc."TermID"
WHERE u."Role" = 5
  AND u."Email" <> ''
  AND u."FirebaseUID" NOT LIKE 'pending:%'
GROUP BY u."UserID", d."StudentID", d."Lastname", d."Firstname"
ORDER BY cleared_terms DESC, d."Lastname", d."Firstname";
