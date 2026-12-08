-- Lets the Program Head and the College Head do the class work the application already lets
-- them do, and lets a Program Head who teaches a class grade it.
--
--   psql -U dbtc_app -d dbtc_sis -f rls_10_heads_class_writes.sql
--
-- Safe to run more than once.
--
-- WHY THIS EXISTS. rls_02 made "Classes" and "ClassSchedules" writable by Admin and Registrar
-- only, and "Grades" writable by the Registrar or a Teacher (role 3) assigned to the class. The
-- application has always let more people than that write:
--
--   * PATCH /api/classes/{id}/teacher          Program Head (own programme's majors), College Head
--   * POST/PUT/DELETE class schedules          Program Head (majors), College Head (minors)
--   * PATCH /api/classes/{id}/verification     Program Head (own programme), College Head
--   * POST /api/grades/submit[-batch]          the class's assigned teacher -- and a Program
--                                              Head can be that teacher
--
-- Since row-level security went live on 2026-11-22 every one of those has been refused by
-- Postgres for roles 4 and 6, so a Program Head could not even assign a class to themselves.
-- Nothing in the InMemory test suite can see this.
--
-- Scope stays where it was: the application decides WHICH class a head may touch (their own
-- programme, majors vs minors). These policies are the backstop, so they let roles 4 and 6
-- update a class and edit its schedule, and no more -- they still cannot create or delete a
-- class. Grades are narrower: a Program Head writes a grade only for a class they are the
-- assigned teacher of, exactly like a Teacher.

BEGIN;

-- Classes: UPDATE only (teacher, verification). INSERT/DELETE stay with the Registrar.
DROP POLICY IF EXISTS "Classes_heads_update" ON "Classes";
CREATE POLICY "Classes_heads_update" ON "Classes" FOR UPDATE
  USING (app.role() IN (4, 6))
  WITH CHECK (app.role() IN (4, 6));

-- Schedules: heads add, change and remove the meeting times of classes they look after.
DROP POLICY IF EXISTS "ClassSchedules_heads_write" ON "ClassSchedules";
CREATE POLICY "ClassSchedules_heads_write" ON "ClassSchedules" FOR ALL
  USING (app.role() IN (4, 6))
  WITH CHECK (app.role() IN (4, 6));

-- Grades: the assigned teacher of the class may write, whether a Teacher or a Program Head.
DROP POLICY IF EXISTS "Grades_write" ON "Grades";
CREATE POLICY "Grades_write" ON "Grades" FOR ALL USING (
  app.is_registrar() OR (app.role() IN (3, 4) AND app.teaches_class(app.studyload_class("StudyLoadID")))
) WITH CHECK (
  app.is_registrar() OR (app.role() IN (3, 4) AND app.teaches_class(app.studyload_class("StudyLoadID")))
);

COMMIT;

-- Checking it took (as postgres, because dbtc_app may not SET ROLE):
--
--   SELECT polname, polcmd FROM pg_policy
--   WHERE polrelid IN ('"Classes"'::regclass, '"ClassSchedules"'::regclass, '"Grades"'::regclass)
--   ORDER BY 1;
--
-- Expect Classes_heads_update (w), ClassSchedules_heads_write (*) and Grades_write (*) among them.
