# AgroNova PPM implementation and recovery

Costing is enabled in the main application. See [the project costing quick guide](PROJECT_COSTS_QUICKSTART.md) for day-to-day use. Run the development and recovery exercises below only in an isolated test database.

Read [the bilingual operating guide](PPM_OPERATIONS.md) and [the capability matrix](PPM_IMPLEMENTATION_STATUS.md). This checkout contains local changes in both tracked and untracked files. Use the whole checkout when reviewing. No historical SQL migration was rewritten.

## Local target and prerequisites

The Windows exercise uses a disposable PostgreSQL 19 development cluster at 127.0.0.1 port 55563 with a local database creator named pgdev. The cluster has the local roles anon, authenticated and service_role. A separate lab folder contains the Node pg dependency and a local .dev-password file readable only to the developer. Never put that file inside the project. Use the installed lab on this PC. An independent lab must create those three roles and a local database creator able to set the authenticated role, install pg in its own working directory and configure the same loopback address. No Supabase URL, environment file, email service or browser sign-in is needed. The native harness checks the host, database, port and user before running migrations. It creates new random databases and retains them for inspection.

On this PC, start PowerShell in the checkout containing pubspec.yaml. The following is the equivalent of the commands run across the verification passes. The Flutter SDK and package cache were already present. Node must be on PATH for the Flutter subprocess.

```powershell
$root = (Get-Location).Path
$work = (Resolve-Path ../../work).Path
$env:Path = "$work\flutter\bin;$env:Path"
$env:PUB_CACHE = "$work\pub-cache"
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:AGR_PROJECT_SANDBOX = "$work\pg-projects"
flutter --no-version-check analyze --no-pub --no-fatal-infos
flutter --no-version-check test --no-pub --concurrency=3 -r expanded
Push-Location $env:AGR_PROJECT_SANDBOX
node "$root\supabase\tests\projects_regression.cjs"
node "$root\supabase\tests\projects_concurrency.cjs"
Pop-Location
flutter --no-version-check test --no-pub --concurrency=3 -r expanded tool/projects_flow_test.dart
flutter --no-version-check build web --no-pub --no-web-resources-cdn --target=tool/projects_demo.dart --output=../../work/ppm-web
Push-Location $env:AGR_PROJECT_SANDBOX
node "$root\supabase\tests\ppm_demo.cjs"
node "$root\supabase\tests\projects_demo.cjs" --ppm
```

Open [the local demo](http://127.0.0.1:55565/). Stop only this demo process when finished. The pre-existing demo on port 55564 is separate. A new end-to-end run changes captures/example.json to the new test database. Restart the demo after that run. For a repeatable reset use a fresh run, without deleting the previous database. Keep all synthetic identifiers local. The demo bridge impersonates a synthetic administrator on loopback. Never expose it on a network. Use the seed once after a successful flow. It adds project P2, supplier Test, the TEST corporate book, two AP invoices, and test-only policy gates in the generated database. The sample import file is captures/field-import.json. The seed verifies the synthetic project and the example-costs request, then skips already seeded databases.

The isolated PGlite development check used Node with ../../work/sqltest/projects.mjs ppm project_finance. The native suite is authoritative. On Unix, supabase/tests/local.sh starts its own temporary PostgreSQL cluster for rollback suites. The Unix script was updated but was not run here.

From a second PowerShell window in the lab folder, run `node ../../outputs/agro-sys-v2/supabase/tests/ppm_demo_smoke.cjs` before changing either demo invoice. The test previews the two AP distributions and verifies that their balances, journal statuses and cost history remain unchanged.

## Installation checklist

1. Verify the checkout and the exact database identity in a separate nonproduction environment. Record counts and fingerprints of the existing contracts, pivots, customers, proposals, AR sources, journals, distributions and FA records. Capture a tested backup and restore point before any approved migration.
2. Rehearse migrations in sequence. The existing Projects, Finance and draft link migrations through 20261217001600 must already be present. The standalone 20261218000000 migration adds task plans. Skip it if task planning is already installed. The subsequent 20261218 PPM migrations are ordered 00100 through 00700, followed by 00800 for portfolio reporting with task plans. They install the private event register, budget and purchasing controls, field costs, funding and revenue, capitalization and reports, monthly review and source guards. Each file is transactional. Do not reapply historical files to an existing company. Never use a synthetic fixture against that company.
3. Verify company membership and assigned managers. Only authenticated managers and administrators can load PPM. Managers submit eligible requests on assigned projects. Administrators approve, reject and process. Private tables and helpers have no client grants. The company lock is shared with Finance. A request key is stable for a retry of an identical payload. An approved source reference also has an independent uniqueness check.
4. Approve the seven-segment detail values and BU, ledger, precision, open periods and cutover. Check the project segment on expenses, a separate receipt accrual from the supplier payable, tax accounts, and the clearing account per FA book. Test nonproject transactions and access denial. No new budget, project cost, customer or proposal is seeded by migrations.
5. The private ppm_features table starts empty. Production use of trade, methods, asset or cip requires a separately reviewed database release per company with documented approval. No client grant enables these switches. For contract assets, also set a per-line policy and use a different named administrator for the revenue rule. The original rollback-only sandbox path remains for regression compatibility. The demo bridge does not set it.
6. Confirm workload, row-level access and audit retention with a realistic staging volume. Retest both languages and the optional workflows with the company chart, FX convention and approval matrix. Verify AR and FA controls and resolve all unmatched balances before considering release. User approval for deployment is still required.

## Recovery

If an isolated test fails, keep its database and log, correct the source, then repeat with a fresh database. For a failed upgrade, keep application writes paused. A failed file rolls back its own statements. Verify which earlier files committed. Restore the backup to a separate environment and compare fingerprints before deciding whether to restore or roll forward. Do not drop PPM objects or replay completed source documents. For a live implementation after the first financial write, an application rollback alone leaves database triggers and policies in force. Preserve all ledger and source records, reconcile movements to GL accounts and repair through approved linked reversals or a reviewed forward migration. The AP reverse action reclassifies expense. Resolve supplier credits in the owning payables process.

## Decisions for the implementation team

- Approve the company chart and posting combinations, release gates, project access boundaries and whether ordinary journal approval requires a second person.
- Decide how to handle multi-month purchasing, split receipt matching, unmatched stock purchases, supplier credits, inventory valuation, the payroll feed and variance account. Field entries currently use the configured offset and an external stock or payroll reference.
- Confirm contract ownership, changing shares after a reservation, recognition basis, margin scope, time-phased baselines, forecast inclusion of commitments, and resource calendars. The current baseline is the first approved amount for each period, task, category and plan type. ETC includes commitments by entry convention. Available funds include outstanding commitments once. Project profit expenses posted field costs as incurred and excludes capital expenditure.
- Confirm customer tax and retention bases, release schedule, credit policy, approved transaction and contract currencies, exchange-rate version and precision. The extended invoice path requires an unused line and recognizes revenue immediately. The ordinary proposal path remains separate. The ledger and billing currency currently use the same minor-unit scale.
- Confirm FA book clearing and in-service policy. Direct AP capital charges must be distinguishable from PO asset receipts. Reconcile invoice and receipt references before enabling real transfers.
- Run a staging sign-off in both languages with independent manager, reviewer and finance users. Test attachments, downloads, permission boundaries, closed periods, retry after a lost response, and rollback recovery before scheduling any production work.

## Changed-file inventory

|Area|Paths relative to the checkout|
|---|---|
|Workspace and contracts|lib/core/design.dart, lib/core/workspace.dart, lib/features/contracts.dart, lib/features/installations.dart, lib/features/installation_reports.dart, lib/features/shell.dart, lib/features/workspace_header.dart, lib/features/site_workforce.dart|
|Money and project navigation|lib/core/finance.dart, lib/core/grouped_amount.dart, lib/features/projects.dart, lib/features/project_fields.dart, lib/features/project_editor.dart, lib/features/project_work.dart, lib/features/project_register.dart, lib/features/project_finance_rules.dart|
|Project controls|lib/features/project_ppm.dart, lib/features/project_ppm_entry.dart|
|Database|supabase/migrations/20261218000100_ppm_register.sql, 20261218000200_ppm_funds.sql, 20261218000300_ppm_field.sql, 20261218000400_ppm_funding.sql, 20261218000500_ppm_portfolio.sql, 20261218000600_ppm_review.sql, 20261218000700_ppm_source_controls.sql|
|SQL fixtures and tests|supabase/tests/ppm.sql, project_fixture.sql, project_finance.sql, projects_regression.cjs, projects_concurrency.cjs, local.sh|
|Flutter verification|test/ppm_test.dart, test/projects_test.dart, test/shell_test.dart, tool/projects_flow_test.dart|
|Local demo|tool/projects_demo.dart, supabase/tests/projects_bridge.cjs, supabase/tests/projects_demo.cjs, supabase/tests/ppm_demo.cjs, supabase/tests/ppm_demo_smoke.cjs|
|Documentation|docs/PPM_IMPLEMENTATION_STATUS.md, docs/PPM_OPERATIONS.md, docs/PPM_SETUP.md, docs/ppm-portfolio.png, docs/ppm-costs.png|

## ملخص التنفيذ والاستعادة

يعمل العرض على قاعدة اختبار محلية ببيانات مصطنعة. لا تستخدم ملف اتصال الشركة. شغّل اختبارات الترحيل والتزامن والتطبيق ثم جهّز بيانات العرض. تظل سياسات الضرائب والصرف والإيراد والرسملة مغلقة افتراضياً حتى اعتمادها بشكل مستقل. تحقق من الصلاحيات والحسابات والفترات المفتوحة والرصيد قبل أي إصدار. عند فشل الترقية أوقف الكتابة وحدد آخر ملف مكتمل، واختبر الاستعادة في بيئة منفصلة. احتفظ بالقيود والمصادر واستخدم العكس المرتبط بدلاً من حذف السجل. لم يتم نشر هذه التغييرات على نظام الشركة.
