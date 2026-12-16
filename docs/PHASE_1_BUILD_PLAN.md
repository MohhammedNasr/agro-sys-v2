# Agronova Phase 1 build plan

## Delivery outcome

An authorized company administrator can open Agronova on a laptop, create a company, add employees and select their permissions, then register an installation contract. The contract file holds the details, goals and dated historical entries supplied by the business. Administrators and managers can return to that file and update it. Each employee sees only the companies to which they belong. Delivery includes a runnable Flutter application for web, Android and iOS, the Supabase schema, setup instructions and repeatable checks.

This phase establishes the records that Phase 2 will use for assignments, site visits, inspections, approvals and field synchronization. The installation file is ready for user entry. Registering a contract or adding a history entry does not create an installation, visit or progress KPI. Production starts with the operator’s own records. The November workbook and recording inform vocabulary. Migration of historical Excel rows requires a separate mapping and reconciliation decision.

## Scope and product decisions

1. Treat a company as an operating workspace and security boundary. A person can have independent memberships and roles in multiple companies. Store the contracting customer as a named party on the agreement in this initial release.
2. Use a permanent UUID for every company, employee membership, contract, goal and history entry. An auth identity and employment record have different lifecycles. An administrator can register a colleague before their first sign-in.
3. Provide an overview with real counts, company switching and three work areas for company details, the employee roster and the contract register. Include a read-only permission guide. Prioritize keyboard and mouse on laptops and stacked, scrollable forms on small screens.
4. Ship installation as the first selectable contract type. Keep a type field in the database so future releases can introduce other types. Store scope, contract reference, counterparty, dates and the contract’s administrative status. Allow the administrator to save a draft with only its reference and title. Require client and scope when activating or closing it. The user supplies the real terms, goals and historical records.
5. Present goals as titled outcomes with optional due dates and context. Present old history as a dated, sourced record of what happened. Show history chronologically, with entry date distinct from the time it was recorded. Support adding entries independently so simultaneous additions survive.
6. Use online authenticated administration in this phase. Phase 2 will define field work, employee and manager execution screens, device caches, approvals and dispatch. Contract registration works independently of future installation workflow decisions.

## Roles and access

| Operation | Admin | Manager | Employee | Viewer |
| --- | --- | --- | --- | --- |
| Open own active companies and contract files | Yes | Yes | Yes | Yes |
| View permission guide and own membership | Yes | Yes | Yes | Yes |
| Read company employee directory | Yes | Yes | Own entry | Own entry |
| Add a separate company and become its administrator | Yes |  |  |  |
| Edit company details | Yes |  |  |  |
| Add employees, change roles and activate or deactivate access | Yes |  |  |  |
| Register and edit contracts, add goals and dated history | Yes | Yes |  |  |

Employee and viewer share read access during setup. Phase 2 can give the employee role field actions. Keep at least one active admin per company, including during simultaneous admin changes. Revoked memberships must stop authorizing database queries immediately. Use membership checks on the server for all writes, even when the Flutter control is hidden. Offer a trusted one-time operator bootstrap for the first admin. An unrostered sign-in has no workspace access.

## Data and concurrency contract

| Public table | Required fields and business rules |
| --- | --- |
| companies | id, name, code, version, created_at. Nonblank values. Globally unique normalized company code. |
| employees | id, company_id, user_id nullable, name, email, role, active, version, created_at. Unique normalized email per company and unique linked identity per company. Roles admin, manager, employee, viewer. Claim a pending row only against the signed-in user’s verified Auth email. |
| contracts | id, company_id, reference, title, client, kind, status, scope, start_date nullable, end_date nullable, version, created_at. Unique normalized reference per company. Kind installation. Administrative status draft, active or closed. Reject reversed date ranges. |
| contract_goals | id, company_id, contract_id, title, notes, due_date nullable, created_at. |
| contract_history | id, company_id, contract_id, title, notes, event_date, source, created_at. Source is a user-entered reference such as a certificate number. |
 
Use composite foreign keys to keep child records in their parent company. Use unique checks, role checks and row-level security in Postgres. A save to a changed version reports a conflict and leaves the unsaved form values visible. Atomic writes must not silently overwrite a colleague’s work. All client creates carry a stable UUID per form submission. A retry with the same ID and content should return the existing result or reload it, and a changed payload must not overwrite it. Enforce business keys separately for independent duplicate company, employee and contract submissions. UI actions expose busy, success, empty and error states. Avoid hard deletes in this release.

## Server and client interface

Reads use Supabase PostgREST with the signed-in user’s JWT and a public publishable key. Membership is determined inside Postgres using the signed-in identity. Use these write functions, returning void or the target UUID. All functions are in public with explicit execute privileges. Prefix individual parameters with p_.

| Function | Ordered named parameters after the p_ prefix |
| --- | --- |
| claim_employees | none |
| create_company | id, name, code |
| update_company | id, version, name, code |
| create_employee | id, company_id, name, email, role |
| update_employee | id, version, name, role, active |
| create_contract | id, company_id, reference, title, client, kind, status, scope, start_date, end_date |
| update_contract | id, version, reference, title, client, status, scope, start_date, end_date |
| add_contract_goal | id, contract_id, title, notes, due_date |
| add_contract_history | id, contract_id, title, notes, event_date, source |

Create operations and stale writes must be checked on the backend. Use the same server contract from every platform. Capture the operating company at form open. On company changes replace the workspace subtree so a prior company’s results cannot appear under the new heading. Load goal/history detail for the selected contract. Deterministically paginate database reads past the Supabase default row limit. Use an index for company membership and company contract queries. Sign-in uses Supabase Auth. Only the server operator configures or creates Auth credentials.

## Agent implementation packages

All three implementation agents use GPT-6.2 Sol. The primary agent owns the typed client interface, integration and acceptance. Work inside the named desktop folder. Restrict changes to the assigned files to avoid parallel write conflicts.

| Owner | Files | Deliverables |
| --- | --- | --- |
| Sol database | supabase/migrations/, supabase/tests/, supabase/bootstrap.sql | Schema, authorization, tenant-scoped storage, unique business keys, guarded RPCs, trusted bootstrap and reproducible PostgreSQL checks. |
| Sol company and people | lib/features/organization.dart, test/organization_test.dart if needed | Company editor and creator, searchable roster, member editor and role guide. Confirm role and deactivation changes. Access restrictions and last-admin errors remain visible. |
| Sol contracts | lib/features/contracts.dart, test/contracts_test.dart if needed | Contract register with search, responsive contract file, create/edit forms, goals and historical entries. Put required fields, error and conflict states beside the entry being edited. |
| Primary | Flutter scaffold, lib/core/, lib/main.dart, shell, platform configuration, local environment, README, verification | Authentication, workspace selection, responsive navigation, repository, shared design, persistence, full-stack checks, run commands and integration fixes. |

### Shared Flutter interface

Import ../core/workspace.dart from feature libraries. Public widgets receive WorkspaceController controller. Organization widgets are CompanyPage, EmployeesPage, PermissionsPage. Contracts widget is ContractsPage. Widgets obtain current data using controller.company (Company), controller.companies (List<Company>), controller.employees (List<Employee>), controller.contracts (List<ContractRecord>), controller.role (String), controller.canAdmin and controller.canManage (bool). The shell rebuilds on controller notifications. All IDs are String. Versions are int. Model properties use camelCase. Date fields are nullable DateTime except eventDate. ContractFile holds goals (List<ContractGoal>) and history (List<HistoryEntry>).

Controller methods use named parameters and return Future<void>, except loadContractFile(String contractId) returns Future<ContractFile>. Follow the SQL parameter list with Dart camelCase field names, omitting companyId because the controller supplies the selected company. Use String id for edits and creates, int version for edits, nullable DateTime fields for dates. createContract always sets kind to installation internally and omits the kind argument. Use controller.newId() once per create form. Expose controller.refresh(), controller.selectCompany(String id) and controller.errorText(Object error). The UI can use Flutter Material 3 inherited theme, Dialog, FilledButton and standard form widgets. Use Navigator for dialogs and contract drill-down. Keep form drafts when validation or server writes fail.

## Implementation order

1. Save this plan in the project folder before writing implementation code. Establish the package name agronova, public field names, SQL names and role matrix.
2. Start the three Sol packages in parallel. Scaffold Flutter web, iOS and Android, pin resolved dependencies in the lockfile and provide separate development and production configuration.
3. Wire authentication, authorized workspace loading, role-aware navigation and clean sign-out. Implement repository writes and shared conflict feedback. Validate tenant selection and reloads.
4. Integrate company administration and membership claims. Connect contract creation, editing, goals and historical entries. Leave unknown business data empty.
5. Exercise the database in an isolated local environment. Exercise the Flutter screens in narrow and wide layouts. Build the release web bundle, run static analysis and focused tests. Attempt native builds with available SDKs. Record the exact results.
6. Deliver instructions for creating the first verified Auth identity, granting the first workspace, registering another employee and starting an installation file. Keep local-only credentials and hosted credentials separate.

## Acceptance walkthrough

- Sign in as the bootstrapped administrator. Create a second company, switch between the two and verify that records do not move across workspaces.
- Create a manager, employee and viewer. Existing roles determine directory visibility and whether create/edit actions appear. A disabled member loses workspace access. All membership mutations must be enforced in SQL.
- Create an installation contract with an internal reference and an optional end date. Submit a duplicate reference in the same company and an independent reference in another. Confirm scoped uniqueness. Change the title from two sessions and confirm the stale form retains its text for review.
- Add one dated goal and one historical milestone with source. Reopen the contract to verify data survives a reload. Concurrent additions should both appear. An empty file must not imply historical installations have been completed.
- Confirm unauthenticated and unrostered sessions cannot read business records. Confirm a manager can maintain a contract but cannot award employee permissions. Verify the last active administrator cannot be disabled or demoted.
- Test a laptop viewport and a phone viewport, long text, empty lists and a failed save. Verify that sign-out clears the previous workspace. Record which database, web and native checks actually ran.

## Handoff to Phase 2

Bring the signed contract reference, client name, scope and dates, first measurable goals and a dated sample of old history with its source. The next design session will agree site and pivot identifiers, approval authority, inspection order, exceptions and what managers and employees must do offline. Those decisions can extend existing contracts without changing their IDs.
