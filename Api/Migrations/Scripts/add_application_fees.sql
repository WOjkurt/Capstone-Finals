-- Accounting records a new applicant's enrollment fee before there is a student account, and an
-- enrollment approved without the fee keeps the reason.
--
--   psql -U dbtc_app -d dbtc_sis -f add_application_fees.sql
--
-- Back up first. Run it as dbtc_app: the API's role is granted what dbtc_app creates. Safe to run
-- twice. Then run rls_12_application_fees.sql AT ONCE (the new table is open until it has), and
-- only then deploy the API.

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    ALTER TABLE "EnrollmentApplications" ADD "ApplicantFirstname" character varying(100);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    ALTER TABLE "EnrollmentApplications" ADD "ApplicantLastname" character varying(100);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    ALTER TABLE "EnrollmentApplications" ADD "UnpaidFeeReason" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    CREATE TABLE "ApplicationFees" (
        "ApplicationID" uuid NOT NULL,
        "RecordedByUserID" uuid NOT NULL,
        "RecordedAt" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_ApplicationFees" PRIMARY KEY ("ApplicationID"),
        CONSTRAINT "FK_ApplicationFees_EnrollmentApplications_ApplicationID" FOREIGN KEY ("ApplicationID") REFERENCES "EnrollmentApplications" ("ApplicationID") ON DELETE CASCADE,
        CONSTRAINT "FK_ApplicationFees_Users_RecordedByUserID" FOREIGN KEY ("RecordedByUserID") REFERENCES "Users" ("UserID") ON DELETE RESTRICT
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    CREATE INDEX "IX_ApplicationFees_RecordedByUserID" ON "ApplicationFees" ("RecordedByUserID");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    UPDATE "EnrollmentApplications" ea
    SET "ApplicantFirstname" = left(f."FirstName", 100), "ApplicantLastname" = left(f."LastName", 100)
    FROM "EnrollmentForms" f
    WHERE f."ApplicationID" = ea."ApplicationID"
      AND ea."StudentUserID" IS NULL
      AND ea."ApplicantLastname" IS NULL;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261215063354_AddApplicationFees') THEN
    INSERT INTO "__EFMigrationsHistory" ("MigrationId", "ProductVersion")
    VALUES ('20261215063354_AddApplicationFees', '10.0.12');
    END IF;
END $EF$;
COMMIT;

-- Check: applicants with no account yet. "no_name" should be 0.
SELECT count(*) AS applicants, count(*) FILTER (WHERE "ApplicantLastname" IS NULL) AS no_name
FROM "EnrollmentApplications" WHERE "StudentUserID" IS NULL;
