# Turning on row-level security

How to move the API from "policies exist but nothing enforces them" to "Postgres refuses the
rows". Written for whoever is at the server over RDP.

The whole switch is one line of config. Everything before it is preparation that changes
nothing, and everything after it is checking. Budget about 30 minutes, and do it when nobody
is using the system — not during a class or a demo.

## What you are switching

The API connects as `dbtc_app`, which **owns** the tables. Postgres exempts a table's owner
from that table's own policies, and this project deliberately does not use `FORCE ROW LEVEL
SECURITY`. So the policies are already in the database doing nothing.

Enforcement starts when the connection string names `dbtc_api` instead — a role that owns
nothing and therefore gets no exemption.

That also means **the rollback is changing that one line back**. No migration, no redeploy.

## Before you start

- A backup you have actually verified:
  `pg_dump -h localhost -U dbtc_app -d dbtc_sis -F c -f rls-pre.dump`
  then `pg_restore --list rls-pre.dump` and check you get roughly 200 entries and 27
  `TABLE DATA` lines. A truncated dump looks like a perfectly good file.
- The `postgres` superuser password. Step 2 needs it; `dbtc_app` cannot do that step.
- Everyone signed out. Sessions survive the pool recycle, but a request in flight during the
  switch can fail once.

## Step 1 — Deploy the code and apply the migration

The migration (`20261122061031_AddRowLevelSecurity`) only creates policies. Applying it
changes nothing observable, because `dbtc_app` is exempt. It is safe to do ahead of time.

Deploy the API the usual way, then apply migrations as `dbtc_app`:

```powershell
cd C:\dbtc\capstone\Api
dotnet ef database update --connection "Host=localhost;Database=dbtc_sis;Username=dbtc_app;Password=<dbtc_app password>"
```

Confirm the policies landed. Do not count them — a count goes stale the next time a table is
added or dropped, and a number that is one too low looks the same as a number that is right.
Ask instead which tables have row-level security **off**:

```powershell
psql -U dbtc_app -d dbtc_sis -c "SELECT tablename FROM pg_tables WHERE schemaname='public' AND NOT rowsecurity ORDER BY tablename"
```

The only row should be `__EFMigrationsHistory`. **Any other table named here is unprotected**,
and a table with RLS off is fully readable and writable by `dbtc_api` — the role that serves
every signed-in session, students included. A table usually appears here because it is new and
its script in step 3b has not been run yet.

## Step 2 — Create the runtime role

As the **postgres superuser**, not `dbtc_app` — creating a role needs `CREATEROLE`, which
`dbtc_app` does not have and should not be given.

```powershell
psql -U postgres -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_03_runtime_role.sql
psql -U postgres -d dbtc_sis -c "\password dbtc_api"
```

Use `\password`, which prompts without echoing. Do **not** put the password in
`ALTER ROLE ... PASSWORD '...'` on the command line: this VM is shared with another group
under the same `Administrator` login, and `ConsoleHost_history.txt` is readable by both.

The script refuses to finish if `dbtc_api` ends up with `SUPERUSER` or `BYPASSRLS`, either of
which would make every policy silently inert.

## Step 3 — Prove the policies actually bite

This is the step not to skip. RLS fails quietly: misconfigure it and every query still
returns everything, with no error to notice.

```powershell
psql -U postgres -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_04_verify.sql
```

It runs 20 assertions inside a transaction it rolls back, so it is safe against the live
database with real student records in it. Success prints one line:

```
NOTICE:  RLS verification passed.
```

Anything else — any line starting `RLS FAILED` — means **stop**. Do not continue to step 4.
The message names the assertion that failed.

## Step 3b — The nine scripts that are not in the migration

`rls_02_policies.sql` is the whole policy set, but nine groups of policies were added after the
first switch-on and are also kept as small scripts, so a live database can be brought forward
without re-running everything. **All nine are idempotent, and all nine are needed.**

Run them in this order. `rls_09` replaces a policy `rls_08` creates, so `rls_08` must not be run
after it — in this order that cannot happen.

```powershell
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_05_public_enrollment.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_06_reenrollment.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_07_document_requests.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_08_payment_status.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_09_student_payment_read.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_10_heads_class_writes.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_11_accounting_enrollees.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_12_application_fees.sql
psql -U dbtc_app -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_13_applicant_first_signin.sql
```

- **rls_05** lets a stranger with no account submit the public application form (role -2).
  Without it the Enroll button on the sign-in page fails at the moment of submitting.
- **rls_06** lets a signed-in old student send their own re-enrollment (role 5). Without it
  re-enrollment is broken: the submission writes four tables, all of which were staff-only, so
  Postgres refuses the first insert and nothing is saved.
- **rls_09** lets a student read their OWN payment status (role 5), for the statement on their
  Clearance screen. Without it the statement is silently EMPTY: the endpoint answers 200 with
  no rows, because the policy excludes them, so nothing on screen says anything is wrong.
- **rls_10** lets the Program Head and College Head (roles 4, 6) assign teachers, edit
  schedules and verify grade sheets, and lets a Program Head who is a class's assigned teacher
  submit its grades. Without it each of those is refused by Postgres, so a Program Head cannot
  even assign a class to themselves.
- **rls_11** lets the Accounting Office (role 7) read enrollment applications, for its
  "New enrollees" list on Student accounts. Without it the list is silently EMPTY -- it reads
  as "nobody is enrolling" -- and the office cannot see whose enrollment fee to tick. The
  forms behind the applications stay closed. Check it with
  `psql -U postgres -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_11_check.sql`:
  `applications` above 0, `rejected_or_withdrawn` 0, `forms` 0.
- **rls_12** switches row-level security **on** for `ApplicationFees` (the enrollment fee of a new
  applicant with no account yet): written by Accounting alone, read by the Registrar, Admin and
  College Head. It also lets the Registrar's session copy that tick to the student when the login
  is created, and nothing else. Run it straight after `add_application_fees.sql`. Without it the
  table is open to every signed-in session, and creating a login for a paid applicant is refused
  by Postgres.
- **rls_13** lets a brand-new applicant sign in for the first time. Their first sign-in looks for
  their approved application while only the verified email is known, and without this policy it
  finds nothing: every new applicant got "account not registered" (broken since 22 Nov; imported
  students were not affected). It opens only the approved application with that school email and
  no account yet. `rls_04_verify.sql` checks it.
- **rls_07** switches row-level security **on** for `DocumentRequests` and limits it to the
  Registrar and Admin. Run it after the `AddDocumentRequests` migration has created the table.
  Its failure is the opposite of the other two: nothing is refused and nothing looks wrong,
  because a new table starts with RLS off and is therefore open to every signed-in session.
  The log names students and says who asked about their records.
- **rls_08** switches row-level security **on** for `PaymentStatuses`. Readable by the
  Registrar, Admin, Accounting and the College Head; **writable by Accounting alone**.
  **Re-run it on any database that got the first version of this script**, where the write
  policy also allowed the Registrar and Admin — it was narrowed on 2026-12-03 and the
  rowsecurity-and-count check below cannot see the difference. Run it after the
  `AddPaymentStatus` migration has created the table. It fails the same silent way rls_07 does,
  and the table holds what the Accounting Office has settled for each student: without it any
  signed-in session, every student included, can read and rewrite the whole school's payment
  status.

**None of these four failures can be seen from outside.** The two enrollment ones are hidden
while the enrollment window is shut, because the window is checked before anything is written;
the rls_07 and rls_08 ones are hidden always, because an unprotected table answers every query
happily. No test can see them either, since the suites either have no policies at all or connect
as the table owner, which Postgres exempts. So confirm all four by hand.

First rls_05 and rls_06, as the API's own role:

```powershell
psql -U dbtc_app -d dbtc_sis -c "SELECT policyname FROM pg_policies WHERE policyname LIKE '%public_insert' OR policyname LIKE '%student_insert' ORDER BY policyname"
```

Expect five: one `EnrollmentResponses_public_insert` and four `..._student_insert`
(`Contacts`, `EnrollmentApplications`, `EnrollmentForms`, `EnrollmentResponses`). Anything
missing means that path is still refused.

Then rls_07, which is checked differently — the question is not whether a policy exists but
whether the table is switched on at all:

```powershell
psql -U dbtc_app -d dbtc_sis -c "SELECT rowsecurity, (SELECT count(*) FROM pg_policies WHERE tablename='DocumentRequests') AS policies FROM pg_tables WHERE tablename='DocumentRequests'"
```

Expect `t` and `2`. `f` means the table is open to everyone; no row at all means the
`AddDocumentRequests` migration has not been applied, so go back to step 1.

Then rls_08, the same question for `PaymentStatuses`:

```powershell
psql -U dbtc_app -d dbtc_sis -c "SELECT rowsecurity, (SELECT count(*) FROM pg_policies WHERE tablename='PaymentStatuses') AS policies FROM pg_tables WHERE tablename='PaymentStatuses'"
```

Expect `t` and `2`. `f` means every signed-in session can read and rewrite payment status; no row
at all means the `AddPaymentStatus` migration has not been applied, so go back to step 1.

The count cannot tell the versions of these policies apart, so check what they actually say:

```powershell
psql -U dbtc_app -d dbtc_sis -c "SELECT policyname, qual FROM pg_policies WHERE tablename='PaymentStatuses' ORDER BY policyname"
```

`PaymentStatuses_write` must read `is_accounting()` **alone**. If `is_registrar()` is still in
there, this database has the first version and the Registrar can still write payment status
however the API is configured — re-run `rls_08`.

`PaymentStatuses_read` must contain `is_student() AND owns("UserID")`. If it does not, this
database predates rls_09 and every student's payment statement will be empty — re-run `rls_09`.

Then prove the student branch actually bites, which is the half no test suite can see. Needs
`-U postgres`, because `dbtc_app` may not `SET ROLE`:

```powershell
psql -U postgres -d dbtc_sis -f C:\dbtc\capstone\Api\Migrations\Scripts\rls_09_check.sql
```

A file, not `psql -c`: the query needs double-quoted identifiers, and PowerShell strips them
out of a `-c` string. Postgres then folds `"PaymentStatuses"` to lowercase and answers
`relation "paymentstatuses" does not exist`, which looks like a broken database and is only a
broken command line. The script picks a student itself, so there is nothing to paste in.

`distinct_students` must be **1**, or **0** if Accounting has recorded nothing yet. A `2` or
higher means one student can read another's payment status and the policy is wrong.

## Step 4 — The switch

Edit `appsettings.Production.json` and change `Username` and `Password` in
`ConnectionStrings:DefaultConnection` from `dbtc_app` to `dbtc_api`. Leave everything else
alone. Use the JSON-object method, not Notepad and not a regex — see the note at the end.

```powershell
$pp = 'C:\dbtc\api\appsettings.Production.json'
Copy-Item $pp "$pp.bak-before-rls"
$j = Get-Content $pp -Raw | ConvertFrom-Json
$j.ConnectionStrings.DefaultConnection = 'Host=localhost;Database=dbtc_sis;Username=dbtc_api;Password=<the password from step 2>'
$j | ConvertTo-Json -Depth 10 | Set-Content $pp -Encoding UTF8
(Get-Content $pp -Raw | ConvertFrom-Json).PSObject.Properties.Name
Restart-WebAppPool -Name 'DbtcApi'
```

That last listing should still print `ConnectionStrings`, `Firebase`, `Webhook`, `Cors`. If a
section is missing, restore `.bak-before-rls` and try again.

## Step 5 — Smoke test, in this order

1. **The API is alive**: `https://app1.13-238-43-68.sslip.io/api/curricula` returns **401**,
   not 500. A 500 here means the connection string is wrong or `dbtc_api` lacks a grant —
   check `C:\dbtc\api\logs\`.
2. **Sign in as a student** on app5. If sign-in itself fails, the bootstrap policy on `Users`
   is the thing to look at: resolving a token into a user is a query that RLS applies to.
3. **A student sees their own grades, and only those.**
4. **Sign in as the registrar** on app2 and open a few students. Staff should see everything
   they saw before.
5. **A teacher** on app4 sees their own classes and can save a grade.
6. **Re-enrollment** for a student who has a hold — they should still be told about the hold.
   This one is specifically worth checking: before the fix in this commit, the hold was
   invisible to the student's own session and they would have been let through.

## If something is wrong

Change `Username`/`Password` back to `dbtc_app` and recycle the pool:

```powershell
$j = Get-Content $pp -Raw | ConvertFrom-Json
$j.ConnectionStrings.DefaultConnection = 'Host=localhost;Database=dbtc_sis;Username=dbtc_app;Password=<dbtc_app password>'
$j | ConvertTo-Json -Depth 10 | Set-Content $pp -Encoding UTF8
Restart-WebAppPool -Name 'DbtcApi'
```

RLS is inert again within seconds. The policies stay in the database, so you can fix the
policy and switch back without redeploying anything.

**Expect the failure to look like missing data, not an error.** A policy that is too narrow
shows up as an empty list, a blank page, or a count of zero — not an exception. If a page
that worked yesterday is suddenly empty for one role, suspect the policy for that table
before you suspect the UI.

To see what a given user can actually read, impersonate them in psql:

```sql
SET ROLE dbtc_api;
SELECT set_config('app.user_id', '<their UserID>', false),
       set_config('app.role', '5', false),          -- 1 Admin 2 Registrar 3 Teacher
       set_config('app.firebase_uid', '', false),   -- 4 Program Head 5 Student 6 College Head
       set_config('app.email', '', false);
SELECT count(*) FROM "Grades";
RESET ROLE;
```

## After a future migration adds a table

New tables arrive with **no policy and RLS disabled**, which means `dbtc_api` reads them
freely — the new table is simply unprotected, not broken. `ALTER DEFAULT PRIVILEGES` in
`rls_03` already handles the grants, so nothing fails; it just is not covered.

Add a policy to `rls_02_policies.sql`, put the same SQL in that migration, and re-run
`rls_04_verify.sql`.

## Notes

- **`appsettings.Production.json` overrides `appsettings.json`** and is not in the repo. The
  repo's values are inert on this server. Change this file, not the one in git.
- **Editing it**: Notepad can silently fail to save, and a regex replace of a block breaks
  when it is the file's last section. Read it with `ConvertFrom-Json`, assign the property,
  write it back with `ConvertTo-Json -Depth 10`. It reformats the whitespace and keeps every
  value.
- **Paste PowerShell `if`/`else` as one line.** Split across lines in the RDP console it runs
  the `if`, then errors on an orphaned `else`.
- **What this does not protect against.** The other capstone group shares this VM under the
  same `Administrator` login. They can read this config file, take the `dbtc_api` credentials,
  connect directly and set `app.user_id` to anything. RLS is a backstop against bugs in our
  own code, not isolation from a co-tenant with the same administrator rights.
