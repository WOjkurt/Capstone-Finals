-- UAT-005: keep the reason for a rejected application on the application itself.
-- Run in one go on the server database, after a backup. Safe to run twice.
-- Then deploy the API: the new API refuses a rejection without a reason.

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261210005557_AddApplicationRejectionReason') THEN
    ALTER TABLE "EnrollmentApplications" ADD "RejectedAt" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261210005557_AddApplicationRejectionReason') THEN
    ALTER TABLE "EnrollmentApplications" ADD "RejectionReason" character varying(1000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM "__EFMigrationsHistory" WHERE "MigrationId" = '20261210005557_AddApplicationRejectionReason') THEN
    INSERT INTO "__EFMigrationsHistory" ("MigrationId", "ProductVersion")
    VALUES ('20261210005557_AddApplicationRejectionReason', '10.0.12');
    END IF;
END $EF$;
COMMIT;

-- Older rejections: their reason (if one was typed) is only in the Activity Log.
-- Copy it onto the application. Rows logged as "no reason given" stay empty.
UPDATE "EnrollmentApplications" ea
SET "RejectedAt" = l."OccurredAt",
    "RejectionReason" = NULLIF(substr(l."Summary",
        length('Rejected enrollment application ' || ea."ApplicationID"::text || ': ') + 1), 'no reason given')
FROM (
    SELECT DISTINCT ON ("Summary") "Summary", "OccurredAt"
    FROM "ActivityLogs"
    WHERE "Action" = 'APPLICATION_REJECTED'
    ORDER BY "Summary", "OccurredAt" DESC
) l
WHERE ea."Status" = 3
  AND ea."RejectedAt" IS NULL
  AND l."Summary" LIKE 'Rejected enrollment application ' || ea."ApplicationID"::text || ': %';

-- Check: every rejected application, with what it now says.
SELECT "ApplicationID", "RejectedAt", "RejectionReason"
FROM "EnrollmentApplications"
WHERE "Status" = 3
ORDER BY "RejectedAt" DESC NULLS LAST;
