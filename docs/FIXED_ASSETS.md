# Fixed Assets

## Corporate book setup

Open **Fixed Assets → Assets → Corporate books**. Administrators can save a draft with a unique code, a business unit and an effective date. Enter dates as YYYY-MM-DD or use the calendar. A draft stays available for editing and cannot be selected for purchases or asset transactions.

For example, a book starting on 2026-01-01 accepts an in-service date of 2026-01-01. It rejects 2025-12-31. This date applies to the individual book. It leaves the first open FA period unchanged. Use the separate **Accounting periods** screen for posting access.

Before activation, review the ledger and unit, complete the description and useful life in months, and confirm all four accounts. Asset cost, clearing and reserve must be distinct Asset combinations. Depreciation expense requires an Expense combination. Each of the seven segments must be enabled and postable. Optional minimums apply to the total cost and number of units in the addition. Each enabled minimum must be met. An empty or zero limit is off.

**Activate book** requires an explicit confirmation. Activation locks the settings. The ledger supplies currency, precision and first fiscal month. Books that predate this release retain their original eligibility and display a dash for an unknown date.

## إعداد دفتر الأصول

من **الأصول الثابتة ← الأصول ← الدفاتر المؤسسية**، أدخل رمز الدفتر ووحدة الأعمال وتاريخ البدء، ثم اختر **حفظ المسودة**. يمكنك إكمال الإعداد لاحقاً من **تعديل المسودة**. لا تظهر المسودة ضمن خيارات الشراء أو إضافة الأصول.

قبل التفعيل، راجع العملة والتقويم ووحدة الأعمال وأدخل الوصف والعمر بالأشهر. اختر ثلاثة حسابات أصول تفصيلية مختلفة للتكلفة والتسوية ومجمع الإهلاك وحساب مصروف للإهلاك. عند تحديد حد أدنى للتكلفة وعدد الوحدات معاً، يجب استيفاء الحدين. اترك الحقل فارغاً أو أدخل صفراً لإلغاء الحد.

يؤدي **تفعيل الدفتر** إلى قفل الإعدادات. تُفتح الفترات من صفحة الفترات المحاسبية المستقلة. لا يُسمح بحركات تسبق تاريخ بدء الدفتر حتى إذا كانت الفترة مفتوحة.

## Accounting and controls

| Stage | Required checks | Accounting |
| --- | --- | --- |
| Asset requisition and PO | Active book for the unit, limits met, valid supplier accrual | No entry |
| PO receipt | Date on or after start, quantity available, receipt and any remainder meet both minimums | Draft GL debit clearing, credit accrual |
| Transfer to mass additions | Final asset receipt, one transfer per receipt | One new source line |
| Prepare addition | Retain receipt cost, units and original clearing. Validate category or book accounts, life, assignment and date | New or on hold → ready |
| Post addition | Open FA period, ready record, valid accounts | Draft FA debit cost, credit clearing |
| Final posting | Recheck reserve and expense in addition to the posting lines | Enables subsequent events |
| Depreciation | Open FA month in sequence, final acquisition, no unfinished prior events | Debit expense, credit reserve |
| Retirement | No skipped month, full retirement without proceeds | Credit cost, debit reserve and any remaining loss |

Ready additions and cost adjustments must leave at least one minor currency unit for each remaining monthly entry. The current posting engine cannot create a zero-value journal. For each month, it rounds the remaining depreciable amount divided by remaining life to the nearest minor unit, with halves rounded up. It repeats from the new reserve. It blocks transfers, adjustments and retirements that would skip a due month. Previously stranded assets require separate review.

## Depreciation preview

Choose **What-if analysis** for a new scenario, or open an asset and preview its schedule. The preview runs locally and never changes the book or ledger. A partially depreciated asset starts with the saved reserve and elapsed months. Recalculating from the service date models a new scenario using the entered cost. It does not reconstruct past adjustments.

Full-month straight-line matches the current posting method. The preview also models a half charge at each end for mid-month, a next-month start, and double-declining balance with a switch to straight-line when it would charge at least as much. On a 12,000 cost over 60 months with no residual, mid-month projects 100, then 59 charges of 200, then 100. These alternative methods are simulation only.

## Implementation and verification

The existing company-scoped `finance_items` table holds `book_draft/draft` and `book/active` records. The same ID survives activation. State, version and actor metadata are maintained on the server. The public `finance_operations` RPC lists both kinds through `op_list`. Admin writes use `op_book_draft` or `op_book_activate` with a body containing code, unit, startDate, ledger snapshot, description, life, minCost, minUnits and the four account arrays. Send the current top-level id and version on edits. Amounts use integer strings in minor units. Legacy `op_book` calls also require the start date and ledger. Deploy the Flutter client together with migrations 01200 and 01300.

Run `flutter test` for UI, forecast and workbook scenarios. Run `supabase/tests/local.sh` on a development machine with PostgreSQL for rollback fixtures including `asset_books.sql` and `asset_integrity.sql`. They cover draft access, stale activation, thresholds, date boundaries, atomic upload, PO receipt clearing, disabled accounts, sequencing, rounding and retirement.

Scope is corporate books and the existing single-asset posting workflow. Tax books, posted alternative methods, full CIP accounting, bulk depreciation runs, partial retirements and physical inventory remain separate work.
