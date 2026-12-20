# AgroNova PPM implementation status

Project costing is enabled in the main application with the eight PPM migrations and `20261219000100_project_costs.sql`. The [bilingual quick guide](PROJECT_COSTS_QUICKSTART.md) covers the current workflow, posted expense links and reporting by contract and device. The main database retains its existing contract, invoice and tasks. No training data was added.

## Original local evaluation

Local work only on main at 119573a with pre-existing modified and untracked files preserved. Do not run against the live app or use .env. The disposable pgdev server is restricted to 127.0.0.1 port 55563. No deployment or notifications.

**Last verified** — 39 ordered migrations, all 15 native PostgreSQL suites, two upgrade rehearsals, 159 Flutter tests, the separate Flutter-to-PostgreSQL flow, concurrent writers and the local web smoke check passed. The demo on 127.0.0.1 port 55565 still has both AP distributions available.

**Next check** — Company UAT only after policy sign-off. In a fresh isolated database test month boundaries, opening corrections, role separation and bulk volume. See [setup and recovery](PPM_SETUP.md) and [the bilingual operating guide](PPM_OPERATIONS.md).

|Capability|Current evidence|Gap and planned change|Acceptance test|Result|Remaining blocker|
|---|---|---|---|---|---|
|Contract register & value|Blue shell, project amount uses minor()|Olive headers, bilingual routes and exact grouped input|47 baseline widget tests passed. Verify grouped 1,000,000.50|159 tests passed overall. Grouped money, RTL at 360px, 200% and keyboard passed|Selected visual review only|
|Installation evidence|01400 events, 01500 proposals|Keep signature, 6/4/7 devices and billing guards|Baseline project_finance passed|Passed project_finance including duplicate and incremental acceptance, local Flutter bridge confirms 6/4 and GL|Single commercial owner|
|Shared funding|One project_contracts owner per contract|Approved effective allocations across tasks, single source line|60/40, reject excess|60/40 and excess rejection passed, implicit whole legacy share retained. Shared projects are searchable.|The original project controls draft links, evidence and proposals. One effective window per line, no reassignment after reservation.|
|AP project distributions|AP invoice includes net lines and journal|Allocate net once to eligible tasks after AP approval. Trace and reverse|6k + 4k, retry and reverse|Passed split, retry, analytic reversal and GL reconciliation. Demo smoke verified 6k/4k preview without posting.|AP liability remains until Finance records a supplier correction.|
|Cost register|GL segment only|Typed direct cost, transfers, dates, burden and source|Match original journal, preserve history|AP, transfer, field costs, source links and rollback passed|Manual reconciliation for external equivalents|
|Budget controls|No project baseline|Revisions, controls, transfers, exceptions|75k budget, concurrent 8k|Block race admitted 1 of 2, budget transfer, stale revisions, advisory alert and baseline passed.|Enforcement at approval. Override policy and carry-forward require sign-off.|
|Procurement|finance_items PR, PO and receipt|Track predecessor and match to AP|20k order, 8k received, 12k cancelled|Passed 75k/20k/8k, 55k after match and 67k after cancellation. Separate variance and return passed.|Same-month service chain. One full receipt per match. No supplier credit automation.|
|Labor|Attendance and workforce, no payroll ledger|Effective rates, hours, overtime, approvals, reconciliation|12k labor and restricted rates|Labor with overtime, stale approval, hidden rates, rounding 151.5 to 152 and a payroll variance of 8 passed.|Manual or JSON field import. No automatic payroll or timesheet feed.|
|Materials and field expenses|No inventory subledger|Issue, return, equipment, transport, external import|8k net, 5k and 4k|10 issues less 2 returns and field costs passed|No external inventory connector|
|Overheads|No rates|Effective nonrecursive burden|25% on labor|25% labor burden passed|Review rounding of partial returns|
|Additional financial methods|Existing milestone and quantity policies|Cost-based targets, independent billing and recognition|Cap, reservations, zero basis|Verified 8 hours at 150 versus cost 100, 1200 invoiced and 800 recognized via proposals, AR and GL. Separate cap, spent, completion, markup and denominator tests passed.|One eligible commercial line per task for cost methods. Match rule setup before activation.|
|Tax & retention|One AR distribution per document|Mapped linked documents, split and release|10k, 1k, 500, 10.5k|Passed tax, two partial releases, repeated release rejection and full credit case|Separate immediate recognition, no partial credit schedule|
|Exchange rates|01100 monthly history|Snapshot and settle|1k USD at 50 then 51|USD invoice and full settlement, GL difference, reversal and credit passed|One billing currency per policy, equal minor-unit scale|
|Contract assets|01500 sandbox and partial settlement|Additional authorization and correction controls|30k then 20k and 10k|Passed separate authorization, independent approver, 30k/20k/10k and GL guard|Owner activation required. Existing downward correction review remains manual|
|CIP|FA books and receipt guard|Eligible slices to active books|50k spend, 18k + 12k, 20k remaining|Two posted FA additions, GL tie-out, remaining 20k and rejection of a second asset receipt route passed.|Uses book clearing, requires consistent source reference and separate owner activation.|
|Resources|WBS and attendance only|Capacity, dated assignments, conflicts, reassignments|40h vs 32h + 16h|32 + 16 versus 40 hours, reassign passed|Capacity window, no optimization engine|
|Forecasts & earned value|Physical progress and accounting|Versioned ETC, EAC, PV and EV|70k EAC, -2k CV, -7.5k SV|EAC 70k, CV -2k, SV -7.5k passed|Baseline monthly phasing and accepted progress|
|Profitability & portfolio|pf_load and GL|Scoped, filtered exports and reconciliation|8k profit, 20%, 43k available|SQL and full Flutter flow confirmed monthly and cumulative 8k profit, 20%, 43k and 70k EAC|Native file picker, historical collections and site reports need additional UAT|
|Migration and recovery|32 migrations, native isolated PostgreSQL 19|Extend synthetic regression, bridge, smoke tests|Historical fingerprints unchanged|Before/after checksums, 11 populated project tables, 15 suites, compiled demo and isolated local HTTP checks passed.|No deployment. Repeat with independently authorized staging backup.|

## Baseline

Existing modules use one authoritative installation contract and one AR line owner. Project segment codes are not task identities. Preserve the issuing contract and its obligations. Assign amounts to receiving project/task pairs using a separate distribution ledger. Never clone pivots or AP/AR journals. Keep tax, FX, account and revenue policies off until explicitly approved.

Ran Flutter contracts, shell, installations and Projects suites after contract styling. 47 passed. Native projects_regression.cjs passed 14 suites and rehearsal with 32 migrations. Initial sandbox attempts blocked localhost. Reruns used the isolated test connection. No live posting or data change.

## Verification record

|Check|Evidence and outcome|
|---|---|
|Native suites|projects_regression.cjs passed contract_register, installations, installation_reports, installation_digest, finance, asset_books, asset_integrity, projects, project_draft_links, project_finance, ppm, phase_1, workspace_pages, site_workforce and caravan_register. The server was PostgreSQL 19 on loopback.|
|Concurrent clients|projects_concurrency.cjs checked two sessions queued at the company lock. A single 8,000 reservation succeeded, leaving 2,000. Duplicate signatures, reservations, AR creation and duplicate installation evidence retained one source.|
|Flutter|Full suite passed 159 tests. The separate tool/projects_flow_test.dart generated a new company fixture, executed the application through AR and GL, entered the budget in Flutter and posted a replay-safe field batch through the local bridge. One extra integration test passed.|
|Analysis|Initial dart analyze reported three asynchronous return warnings and style findings. Scoped pagination retries were awaited. The final flutter analyze --no-pub --no-fatal-infos exited 0 with 60 informational diagnostics, including Material import deprecations.|
|Local build|The isolated web target built with local CanvasKit. The first address was already occupied. The final build uses a second loopback port. ppm_demo_smoke.cjs confirmed HTML, JavaScript, CanvasKit, both rollback previews and no changes to the sample invoices, costs or history.|
|Failures resolved|A draft GL line required an explicit note, the receipt accrual could not reuse the supplier liability, and a synthetic receipt lacked the required book. Corrected the journal builder and chart, then exercised real purchasing APIs. SQL alias and Flutter syntax errors were fixed before reruns. Initial local connections were blocked in the sandbox. Local-only reruns used the verified development server.|
|Implemented with limited verification|Site and period filters, JSON file selection, downloadable row errors, CSV export, manual screen paths for optional policies, material overhead returns and resource dependencies need production-like user testing. No external payroll or inventory API was connected.|

## Remaining scope

- One commercial owner, one effective allocation window, task-based analytical funding. Historical single-owner documents are intact. Shared amounts roll up from the original document. A new draft link still belongs to a single owner. A receiving project cannot independently issue the same invoice.
- The budget check runs at approval. No automatic carry-forward across months. A requisition and its controlled successors use one task and month. Returns are full, unmatched receipts. All corrections to supplier balances still belong to Finance.
- Cost-based methods use approved billable direct amounts. The separate immediate-revenue invoice path supports full credit, retention with partial release after a single release date and equal-scale foreign currency processing. Combining it with a deferred or cost-method proposal, independent contract and billing currencies, partial credit notes, multiple retention dates and automated downward unbilled adjustments remain open.
- Resource capacity applies to a date window. Dates, work calendars and dependencies are stored, with reassignment history and predecessor checks. Daily leveling, automatic WBS rescheduling, payroll and warehouse connectors are outside the verified cycle.
- Portfolio profit assumes costs are recognized as incurred. The monthly report groups by calendar month. Unreleased CIP stays separate. ETC is entered inclusive of commitments. Historical reporting uses current approved plan revisions and current applications for legacy collections. A frozen historical close, alternative progress bases, high-volume reconciliation and segregation-of-duties testing remain prerequisites for production use.
