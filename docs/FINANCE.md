# AgroNova Finance

Use **English / العربية** on the home page or sign-in screen to change language on this device. Company worklist counts are grouped by workflow. Select **Review** to open the related work area. **Show more** opens additional shortcuts. The home photograph shows center-pivot irrigation in Idaho, photographed by [Bob Heims, U.S. Army Corps of Engineers](https://commons.wikimedia.org/wiki/File:Center_pivot_irrigation_Idaho.jpg), public domain.

## Corporate books and additions

Apply migrations in order, including [corporate books](../supabase/migrations/20261217001200_finance_asset_books.sql), [asset controls](../supabase/migrations/20261217001300_finance_asset_integrity.sql) and the [shared asset register](../supabase/migrations/20261230000700_unified_assets.sql). [Assets](FIXED_ASSETS.md) describes the API, accounting controls and tests.

1. After GL setup, an administrator can open **Assets → Corporate books**. Enter a unique code, business unit and start date, then choose **Save draft**. The calendar, currency and ledger come from GL. No period opens when you save or activate a book.
2. Choose **Edit draft** to finish setup. Enter a description. Select three distinct seven-segment Asset combinations for cost, clearing and accumulated depreciation, and an Expense combination for depreciation. Review any minimum cost and unit limits before choosing **Activate book**. This locks the settings. Open **Asset categories** and enter a default useful life in years for each category. Receipt clearing follows the original book. Manage periods separately on **Accounting periods**. Receipt accounting uses GL, asset transactions use FA, and bank activity uses CM.
3. For individual equipment, the warehouse manager records the asset and purchase price in **Assets → Asset register**. Choose **Accounting** on that row to complete its financial details. No second entry or manual link is needed. The manager’s price access excludes books, depreciation, posting and financial reports. For a bulk load of new records choose **Add assets in Excel → Download Excel template**. Use the Assets tab, ISO dates stored as text, amounts in the ledger currency and optional unique asset numbers. Leave the number blank for automatic numbering. Preview and import up to 200 rows at once. A rejected row rolls back the entire file. Leave **Life Years** blank for the category default or enter a value such as 5 or 2.5 for that row.
4. For purchasing, choose **Procurement → Purchase requisitions**. Each requisition describes one asset or service line. Convert it to a purchase order with a supplier and accrual account. Receive all or part of the order. Each receipt creates a draft journal debiting asset clearing or service expense and crediting receipt accrual.
5. Open **Receipt accounting** and review the linked journal. An administrator must final-post the receipt journal before **Transfer to Mass Additions** becomes available. Each eligible receipt transfers once. Service lines cannot transfer.
6. Open **Assets → Prepare source lines** for transferred receipts or **Assets → Pending additions** for the current book. Check the units and cost against the purchase documents. Complete the category, assignment, useful life in years and in-service date. Set **Ready to post** and save. **Post asset** enters it into the book and creates a draft FA journal debiting cost and crediting clearing. Review and final-post the journal in **Capitalized assets**. Bulk confirmations cover the displayed eligible records in the selected book, up to 200.
7. After final posting, use the other tiles for cost adjustments, reassignment, monthly straight-line depreciation or full retirement without proceeds. Depreciation begins in the in-service month, uses the remaining depreciable value and life, and must run in order. Financial events post immediately on administrator confirmation. Reassignment updates the employee, location and future expense distribution.

## Monthly exchange rates

Apply the [exchange rates migration](../supabase/migrations/20261217001100_finance_exchange_rates.sql) after the finance setup. Open **GL → Show more → Exchange Rates** or **CM → Bank Statement and Reconciliation → Accounting → Exchange Rates**. On a phone, open **Tasks** to find Accounting.

Choose the calendar year and month. An administrator can select **Add rate**, enter the three-letter foreign currency code, enter the value of one unit in the ledger currency and optionally record the source. Check the displayed conversion direction before saving. Use a positive decimal with up to 12 fractional digits. Arabic digits and the Arabic decimal separator are supported.

Each company has one current rate per month and currency pair. Use **Edit rate** to save a correction and **Show revision history** to review previous entries. Managers have read-only access. You can prepare rates before opening a period. Rates are stored for reference. Saving them does not open periods, revalue balances or convert journal amounts.

## Cash Management

Install the [Cash Management migration](../supabase/migrations/20261217001000_cash_management.sql) after the operations migration. CM has two home icons in both languages. Administrators can also open financial setup from their account menu under **الإعدادات → المالية**.

1. **Bank Creation / إنشاء البنوك**. An administrator creates a bank, a bank branch and a bank account in that order. Use a unique code at each level and a distinct seven-segment Asset combination for each bank account. Enter only the last four account digits. Use **Assign branch** for accounts created before this change. **Account settings** lets you assign a branch, an optional group and a target balance without changing the GL link or account history.
2. **Bank Statement and Reconciliation / كشوف البنك والمطابقة البنكية**. Select the account for actions before creating a statement manually or importing the Excel template. The template accepts up to 1,000 signed lines. Use positive inflows and negative outflows. Opening plus activity must equal closing. If you leave the end date empty, the latest transaction date is used. Open a statement to inspect its lines. **Auto-match** considers all the selected account’s open lines and requires one unique pair with equal account, signed amount, reference and date. Missing or ambiguous matches appear in the warnings section. Administrators may manually match equal signed amounts on that account or undo a match. **Process Monitor** lists successful imports and reconciliation requests since this migration.

Under **Bank Statement and Reconciliation**, select **Cash Balances / الأرصدة النقدية**. The latest statement by end date supplies each closing balance. For equal dates, the most recently imported statement wins. Variance is closing balance minus the target, which defaults to zero. Totals reflect filters and exclude accounts with no statement. Choose an account name to select it for actions or a statement to open its lines. **View cash position** uses only posted journal lines.

The task list also includes accounting periods, journal review and cash transactions. On small screens expand **Tasks**. Payments, deposits, transfers within a business unit, fees and interest create draft journals. The app does not send bank instructions or retrieve live bank balances.

Select a module tab on **الرئيسية** or **المالية** and open a task from the icons underneath. The selected module stays active when you return. On small screens, swipe the tabs or use the arrows. **الرئيسية** also links to projects, site operations and company administration.

The app uses the active company and its existing membership. Admins can import setup, prepare drafts and post final entries. Managers can review and export accounting, see the trial balance and prepare or edit drafts. Employee and viewer roles have no finance access.

## First implementation

1. Open **GL → الهيكل المالي واستيراد Excel → تنزيل قالب Excel**. Keep a copy of the completed [template](../assets/finance/AgroNova-GL.xlsx) for subsequent additions.
2. Enter a ledger name, currency, decimal places and the calendar month when the fiscal year starts. One base currency applies to the workspace. Journal dates use the Gregorian calendar.
3. Review the digit widths in **Segments**. Keep the order Company, Business Line, Natural Account, Cost Center, Project, Future1, Future2. Change the default widths to match your actual codes before the first import.
4. Enter Company values in **Legal Entities** with name, unique identifier, country and address. Add at least one business unit for each Company. Each journal belongs to one unit, which determines the Company segment on every line.
5. Enter the remaining six segments in **Segment Values**. Supply at least two Detail natural accounts. Store numeric codes as text, including leading zeros, matching the digit width for that segment. Create an unassigned Detail for any unused segment. Add a Company Detail with the same code as its Legal Entities row to give the company a separate description or parent. Otherwise the legal name serves as its description.
6. Save as XLSX with literal input values. Choose **اختيار ملف للمعاينة** for a local preview. The file limit is 5 MB. You can also enter or edit data on the enterprise, ledger, chart and segment values pages. **حفظ المسودة** saves a working copy for your account and company. **تصدير Excel** downloads the five input worksheets and a hierarchy review report.
7. Check **بناء التسلسل الهرمي** for each segment. Review suggestions, resolve errors, and give each unassigned item a parent or mark it as independent. Use **المراجعة والاعتماد** to validate the full setup, check the review box and confirm **اعتماد المسودة**. Reopening the draft for editing cancels its approval.
8. Confirm **تفعيل النسخة المعتمدة** separately to use this exact snapshot. The first activation fixes the ledger and widths. Keep the complete workbook for future additions. Retained codes keep their descriptions, roles and assigned parent links. A top-level code can be assigned its first parent.

### Removing or disabling a segment value

Use **GL → الهيكل المالي واستيراد Excel → قيم المقاطع**. Select the segment and search for a code. Before the company has any journals, **إزالة** removes a value from the setup draft. Resolve dependent rows, including any linked business units, supplier accounts, invoices and child links, before activating it. Removing a Company detail also requires removing its Legal Entities row. Each segment still needs its required detail values.

Once a journal exists in any module, even a draft, all activated segment values in that company are protected from deletion. This applies to complete workbook replacements too. Use **تعطيل** or **إعادة تفعيل**, review the changes in **المراجعة والاعتماد**, approve and activate. Disabled details disappear from new account selections. Replace or re-enable disabled codes before posting older drafts. Disabling a parent prevents new links to it. Existing children keep their own status. Historical entries and report rollups remain available.

## Segment hierarchies

Use **Value Type** for each code. A **Parent** groups balances for reporting. A **Detail** can be used in journals. **Allow Posting** displays the result automatically for the first 1,000 input rows. The system checks the type independently of this display.

When links or roles are missing, the builder can suggest a hierarchy using numeric prefixes, Arabic and English description matches, or both. Each segment can also be managed manually. For example, a Detail code 210101 can be linked to 210100, then 210000, then 200000. Suggestions use local rules and examples in this workbook. Review all suggested links. Drag an item onto a compatible Parent or choose a parent with the button beside the item.

**Parent Code** links a row to its immediate Parent in the same segment. Leave it blank at the top level. The order of rows is flexible. Each code must be unique within its segment. The system checks for cycles and supports up to 64 levels. Only Natural Account uses **Account Type**, which must be consistent down each branch. Company parents belong only in Segment Values. Business units link to Company details through Legal Entities.

| Segment | Code | Description | Account Type | Parent Code | Value Type | Allow Posting |
|---|---|---|---|---|---|---|
| Natural Account | 100000 | Assets | Asset | | Parent | No |
| Natural Account | 110000 | Current assets | Asset | 100000 | Parent | No |
| Natural Account | 111001 | Cash on hand | Asset | 110000 | Detail | Yes |

The **Examples** worksheet contains a longer example and is skipped on upload. To see subtotals, open **GL → ميزان المراجعة → التجميع حسب** and choose a segment. **عرض التفاصيل** opens one level at a time. The totals include only final postings within the selected dates. The overall totals use the original lines so the same amount never counts twice.

## Accounting periods and manual entry

After activation, select any module tab and open **الفترات المحاسبية**. Its calendar is selected automatically. Select the calendar year and month to compare GL, AR, AP, FA and CM. For each module an administrator chooses **فتح أول فترة** once and confirms the company, module and month. This fixes the earliest open month for that module. Later months can be opened individually with **فتح فترة**. Existing calendars use their earliest open month. Managers have read-only access. Fiscal period 1 starts in the month configured on the ledger.

### Opening balance upload

1. Select the module on the periods page. Once its first period is open, choose **تنزيل قالب الأرصدة**. The template includes its ledger, currency, module and first month. Use the Units and Enabled Codes tabs to look up codes. Keep the Opening Period tab unchanged.
2. Enter literal values on Opening Balances. Keep leading zeros. Repeat the same unique reference, business unit, and party or asset on each line of an entry. The party is optional for GL. Enter the seven segments and exactly one positive debit or credit per line. Use ledger precision. Each reference must balance. Each file accepts up to 100 entries with 2–200 lines per entry.
3. Choose **رفع الأرصدة للمعاينة** and inspect totals and lines. **حفظ المسودات** saves the entire file as draft journals dated on the first day of that module’s first open month. A duplicate reference or invalid entry rejects the entire file. Review and post separately through the journal register.

These uploads create accounting entries only. Invoice records, open customer items, assets and bank transactions require their own workflows. Avoid importing the same balances in GL and a subledger.

Each opening is specific to the company, module and month. For example, opening AP for December leaves the GL, AR, FA and CM calendars unchanged. Manual and recurring journals use GL. Posting an AP draft from the GL register still checks AP. Drafts are allowed for any valid date. Existing shared openings carry over with their original timestamp and administrator for all five modules.

**GL → إنشاء قيد يدوي** opens the batch, journal and line sections in sequence. Use **عرض المزيد** for batch status or legal entity details. Choose a business unit to set the Company segment. Changing the accounting date selects that month. Choosing another open period sets the date to its first day. Only the separate periods page can open a month.

For each line, use **اختيار الحساب** to search by segment or **إدخال الحساب كاملاً** to paste seven codes separated by hyphens. Keep leading zeros. The Company must match the business unit. Every code must be an enabled detail. **موافق** applies the choice to the current line. **إلغاء** leaves that line unchanged.

**توسيع الجدول** hides the headers while you enter lines. **عرض القيد** restores them and retains your entries. Copying a line copies its account and description and leaves amounts empty. The projected balance uses posted amounts for the selected combination plus all matching lines from this entry. The panel stays on the right on wide screens and follows the grid on smaller screens. Reopen the journal to refresh posted activity.

**حفظ كمسودة** saves a balanced draft. **إكمال** validates and marks the saved draft complete. Only **ترحيل نهائي** affects balances. The batch name defaults to the reference and belongs to this journal.

## Journals

**GL → إنشاء قيود متكررة** uses the same batch, journal, seven-segment account picker and lines as manual entry. Under **جدول التكرار**, choose the first date, a monthly, quarterly or annual frequency, and 2–60 entries including the first. **معاينة المواعيد** lists dates, references and open periods without saving. Shorter months use the last available day. The next occurrence uses the original day when available. Projected balances show the impact of the first entry only.

**إنشاء المسودات** creates the series as individual drafts. Open the journal register to review and post each one separately. Editing one occurrence keeps its original reference, date and schedule, and leaves the other drafts unchanged. No background job posts entries.

**AR** and **AP** have document workflows below. Independent AR journals are available under **قيود محاسبية مستقلة** and only affect accounting. **FA** records acquisition, depreciation and disposal journals by asset. **CM** records bank or cash deposits, withdrawals and transfers. Journal actions never initiate payments, calculate depreciation or reconcile bank statements.

Choose the accounts and enter amounts on 2–200 lines. Each line takes a debit or credit. Both drafts and final entries must balance. Manual drafts remain editable and have no effect on balances. A final posting locks the journal. For a correction, create a separate offsetting journal and reference the original.

**GL → مراجعة قيود الدفاتر المساعدة والأستاذ العام** searches all sources. Filter by source, status, date range, reference, party, description or code combination. CSV includes every matching line, including those beyond the visible page. Import code columns as text in Excel. **ميزان المراجعة** shows posted debit and credit movements and the net by combination for the selected dates.

## AR customers, billing, receipts and revenue

Open **المالية → AR**. The work areas use the current ledger currency. Filter by business unit or select a count to narrow the table. **توسيع الجدول** hides the side panels. On narrow screens use **المهام** for the task list.

1. **العملاء وأرصدتهم → إنشاء عميل** saves a customer with a unique code, a business unit, one or more billing sites, terms in days and a seven-segment asset account for receivables. A nonzero credit limit triggers a warning. The unit and control account are fixed after the first transaction. Select the customer code for the balance, overdue amount, unapplied credit and activity.
2. **الفوترة → إنشاء معاملة** starts an invoice. Debit and credit memos are available in the tasks list. Set the date, amount, site and revenue account. Due dates default to the customer’s terms. Each document supports a single distribution at ledger precision. Select **حفظ مسودة المعاملة** and check the accounting preview. Managers can prepare and edit drafts. Only admins can complete, apply, reverse, recognize or post.
3. **إكمال المعاملة** locks the document, updates the customer statement and creates a linked draft journal. Invoices and debit memos debit receivables. Credits reverse the direction. Closed periods still allow drafts. Only final posting affects the GL trial balance. The customer statement excludes opening balance uploads and independent journals.
4. **المتحصلات → إنشاء تحصيل** records cash, cheque, bank or electronic collections. Use a different asset account for cash or bank and an optional receipt batch reference for grouping. After completion, open a receipt or credit memo and choose **تطبيق على فاتورة**. Apply part or all of the available amount to an open invoice or debit memo for that customer. Repeat for other invoices. Unused amounts remain on account. Applying a receipt does not generate a second GL entry. **عكس التحصيل** reverses the full receipt with a separate journal and restores the amounts applied to invoices, retaining history.
5. **إدارة الإيرادات** shows conditional revenue. Choose **تأجيل لحين تحقق شرط** on an invoice and supply the condition and a liability account. Completion credits that account. When the condition is satisfied, open the invoice, select **إثبات الإيراد** and enter the amount, reason and dated reference. Each release debits deferred revenue and credits revenue. Recognitions and receipt reversals must post after the original or in the same ordered batch.
6. **الترحيل إلى دفتر الأستاذ العام** provides the same preview, draft transfer and final posting options as AP, scoped to AR journals, AR periods and AR history. Use **مراجعة قيود العملاء** for individual journals and CSV export. AR does not transmit receipts to banks, perform automated imports, generate tax invoices or run background revenue schedules.

## AP suppliers and invoices

Open **المالية → AP**. Use **الموردون ومواقعهم**, **الفواتير** or **المدفوعات** to open the corresponding work area. The invoice cards filter the table by creation time, workflow state or posting. A posted invoice is also approved. Use the task list on the right or **المهام** on a narrow screen.

1. Choose **إنشاء مورد**. Enter a unique supplier code, name, at least one site, payment terms, method and a Detail liability account. The bank field is for the bank name only. Open the supplier code in **إدارة الموردين** to edit the profile or mark it inactive.
2. Choose **إنشاء فاتورة**. Select an active supplier, site and business unit. Enter the supplier invoice number, gross amount and description. The due date defaults to invoice date plus payment terms in days. The optional purchase order reference is searchable. Matching to orders or receipts is outside this version.
3. Use **اختيار الحساب** for each distribution. Enter the net amount and any tax percentage. Pick a tax account when charging tax. Tax rounds per line at ledger precision. The server requires the gross amount to match and blocks duplicate numbers for the same supplier.
4. Choose **حفظ مسودة الفاتورة** and review the accounting preview. **إرسال للاعتماد** locks editing. An admin can return the invoice for corrections or approve it. If the supplier has changed, review and save the draft again before submitting.
5. **اعتماد الفاتورة** creates one linked AP draft journal. Its lines are locked. An admin can post it separately through **مراجعة قيود الموردين** after opening the AP month for the accounting date. Alternatively, include it in a bulk request.

**نظرة عامة على المدفوعات** lists draft and posted payment journals, approved invoices by due date and inactive suppliers’ sites. The due list shows gross invoice values. For USD settlements see the linked payment history on each invoice. Standalone payment journals remain manual. Bank files and payment processing requests are outside this version.

### USD supplier payments in an EGP ledger

Apply `20261219000700_ap_fx_settlement.sql` before enabling linked payments. Use active detail codes 430001 (Revenue, realized gain) and 540001 (Expense, realized loss). Monthly rates remain reference data.

1. On a new AP invoice, turn on **Supplier invoice in USD**. Enter the gross USD and the rate used to recognize the liability in EGP per USD. Distribute the resulting total in EGP. Approve and post the invoice journal.
2. Open **AP → Pay USD invoice** (سداد فاتورة بالدولار), choose a posted invoice, and select **Apply or review USD payments**. For an older invoice the original USD amount and rate must reproduce the posted EGP total. Use this workflow only for ordinary USD liabilities with no unlinked payments or outstanding manual revaluation adjustments. It does not recognize those manual entries.
3. Enter the USD being settled, the payment date, the actual EGP per USD and the EGP bank account. Exclude separate bank fees. Review the calculated amounts. A payment above the released liability debits 540001. A smaller payment credits 430001. Equal values produce no FX line. The PO estimate has no effect.
4. Confirm to save a linked AP draft. No bank instruction is sent. The invoice screen can update the same draft until an administrator posts it in an open AP period. Only posted payments reduce the linked outstanding balance. Separate payments preserve each liability distribution and its other segment values.

The payment history covers this workflow only. Do not enter a second manual AP or CM journal for the same payment. Use appropriate separate accounting for USD bank balances, advances or revaluations.

## Post to General Ledger

1. Open **المالية → AP → الترحيل إلى دفتر الأستاذ العام**. The active company supplies the ledger and currency. Choose the AP category, business unit and inclusive accounting end date. Only existing drafts qualify. Unapproved invoices have no journal yet.
2. Choose **مسودة** to transfer eligible journals into a GL draft batch without changing balances. A previously transferred version is excluded. Editing an unlocked draft makes the changed version eligible for a fresh transfer.
3. To post a reviewed batch, an admin selects **نهائي → المسودات المنقولة** and enters the previous batch name. The default event selection in final mode includes new and transferred drafts. Final posting requires the AP period to be open for every journal. The mode and final posting flag stay synchronized. Turning off transfer saves a report only.
4. Optionally name the output batch, enter notes, include supplier and invoice identifiers, and request an in-app completion notification. **معاينة القيود** reads the matching journals. Review totals, expand details and resolve any blocked items before **تقديم الطلب**. Confirm to run immediately. Changes to selected versions or eligibility require a fresh preview. A failed transfer leaves the entire selection unchanged.
5. **سجل الطلبات** shows the last 20 requests and saved reports. Search the journal register by GL batch or request number and export the results as CSV. Each journal retains its ID from AP draft through final posting.

## Development

Apply [AR receivables](../supabase/migrations/20261217000800_ar_receivables.sql) after AP bulk posting. It extends the existing batch RPC to keep one versioned journal register with separate source histories. The SQL tests in `supabase/tests/finance.sql` run inside a rolled-back fixture.

Apply [AP suppliers and invoices](../supabase/migrations/20261217000500_ap_invoices.sql) after the module calendars migration below, then [first periods and segment controls](../supabase/migrations/20261217000600_openings_and_segments.sql) and [AP bulk posting](../supabase/migrations/20261217000700_ap_gl_requests.sql).

Apply the [finance](../supabase/migrations/20261216000100_finance.sql), [hierarchy](../supabase/migrations/20261217000100_finance_hierarchies.sql), [approval](../supabase/migrations/20261217000200_finance_implementation.sql), [period](../supabase/migrations/20261217000300_finance_periods.sql) and [module calendars](../supabase/migrations/20261217000400_finance_module_periods.sql) migrations in order after the existing project migrations. Check migration history before using the CLI if SQL was applied through the dashboard. Run `flutter test test/finance_test.dart` for workbook, reporting and journal workflows. The disposable database tests cover setup validation and server-side journal restrictions.
