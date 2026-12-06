-- Proves the student branch of "PaymentStatuses_read" actually bites.
--
--   psql -U postgres -d dbtc_sis -f rls_09_check.sql
--
-- As a FILE, not psql -c: the query needs double-quoted identifiers, and a -c one-liner loses
-- them to PowerShell's own quoting -- Postgres then folds "PaymentStatuses" to paymentstatuses
-- and reports that the relation does not exist. Nothing is wrong with the database when that
-- happens; the quotes simply never arrived.
--
-- Must be postgres, not dbtc_app: it does SET LOCAL ROLE to become the API's role, and dbtc_app
-- may not become another role. It picks a real student itself, so there is nothing to paste in.
--
-- Everything runs inside one transaction and ends in ROLLBACK. set_config(..., true) is
-- transaction-local, so outside a transaction each statement would discard the setting the
-- previous one made and the probe would silently test nothing.

BEGIN;

-- Grab a student who has a recorded term, while still unrestricted. Falls back to a uuid that
-- matches nobody, so an empty table reads as "no rows" rather than failing on a null cast.
SELECT set_config(
    'probe.user',
    coalesce(
        (SELECT "UserID"::text FROM "PaymentStatuses" ORDER BY "RecordedAt" LIMIT 1),
        '00000000-0000-0000-0000-000000000000'),
    true) AS probing_student;

SET LOCAL ROLE dbtc_api;

SELECT set_config('app.role', '5', true) AS as_role;
SELECT set_config('app.user_id', current_setting('probe.user'), true) AS as_user;

-- distinct_students MUST be 1 (or 0 if Accounting has recorded nothing at all).
-- Anything higher means one student can read another's payment status.
SELECT count(*) AS rows_visible,
       count(DISTINCT "UserID") AS distinct_students
FROM "PaymentStatuses";

ROLLBACK;
