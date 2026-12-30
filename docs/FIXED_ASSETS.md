# Assets | الأصول

## One register for equipment and accounting | سجل واحد للمخزن والحسابات

Open **Assets → [Asset register](https://agro-sys-v2.vercel.app/assets)**. Search by code or barcode before adding equipment. Use **Inventory → [Item register](https://agro-sys-v2.vercel.app/items)** for supplies and spare parts.

افتح **الأصول ← [سجل الأصول](https://agro-sys-v2.vercel.app/assets)** وابحث بالكود أو الباركود قبل إضافة أي جهاز. للمستهلكات وقطع الغيار افتح **المخزون ← [سجل الأصناف](https://agro-sys-v2.vercel.app/items)**.

| Who | What to do | الخطوات |
| --- | --- | --- |
| Warehouse manager · مدير المخزن | Choose **Add asset** once. Enter the name, quantity, location, custodian, purchase price per unit and currency. Use **Edit** for corrections. | اختر **إضافة أصل** مرة واحدة. سجّل الاسم والكمية والموقع وصاحب العهدة وسعر شراء الوحدة والعملة. استخدم **تعديل** للتصحيح. |
| Accounting · الحسابات | Find that row and choose **Accounting**. Verify the purchase total in the book currency. Complete the book, category, in-service date, useful life and accounts. Save as **Ready to post** when complete. | اختر **المحاسبة** في صف الأصل نفسه. راجع إجمالي الشراء بعملة الدفتر. استكمل الدفتر والفئة وتاريخ بدء الخدمة والعمر الإنتاجي والحسابات. احفظ بحالة **جاهز للترحيل** عند اكتمال البيانات. |
| Administrator · المسؤول | Review **Pending additions** and choose **Post asset**. Check the draft journal in **Capitalized assets** before final posting. | راجع **إضافات معلقة** واختر **ترحيل الأصل**. افتح **أصول تم تسجيلها محاسبيًا** وراجع مسودة القيد قبل الترحيل النهائي. |

The warehouse manager can record a price without a book or access to **Accounting tools**. Only authorized staff can manage books, depreciation, posting and financial reports. Saving a purchase price creates no journal. A later price correction leaves the accounting cost and depreciation unchanged. Never enter the equipment twice or link it manually. For an asset acquired through Procurement, follow the receipt instructions below.

يحفظ مدير المخزن سعر الشراء دون الحاجة إلى دفتر أو صلاحية دخول **أدوات المحاسبة**. تقتصر الدفاتر والإهلاك والترحيل والتقارير المالية على المخوّلين. حفظ السعر لا ينشئ قيدًا، وتعديله لاحقًا لا يغيّر التكلفة الدفترية أو الإهلاك. لا حاجة لإعادة إدخال الأصل أو ربطه يدويًا. عند الشراء بأمر شراء من نوع «أصل»، اتبع خطوات الاستلام أدناه.

**Example** · Three chairs at EGP 900 each have a total purchase price of EGP 2,700. Check the suggested cost against the invoice. If the purchase currency differs from the ledger currency, Accounting enters the verified cost in the ledger currency. Check the actual in-service date separately. The accounting number and the original physical barcode identify the same asset.

**مثال** · ثلاثة كراسي بسعر ٩٠٠ جنيه للكرسي، بإجمالي ٢٬٧٠٠ جنيه. راجع التكلفة المقترحة مع الفاتورة. إذا اختلفت عملة الشراء عن عملة الدفتر، تُدخل الحسابات التكلفة بعد التحقق منها بعملة الدفتر. راجع تاريخ بدء الخدمة الفعلي بشكل مستقل. يشير الرقم المحاسبي والباركود الأصلي إلى نفس الأصل.

Records already created through purchasing or a prior accounting import appear once. If they have no warehouse entry, warehouse staff can look up the physical details in read-only mode. Do not add another record. For a warehouse asset with a saved accounting draft, its code, barcode and quantity stay fixed. Record newly acquired units separately.

الأصل المسجل من المشتريات أو استيراد سابق يظهر مرة واحدة. لو مفيش له بيانات في المخزن، مدير المخزن يقدر يشوف بياناته الأساسية للعرض فقط. ما تسجّلوش من جديد. بعد حفظ المسودة المحاسبية لأصل المخزن، الكود والباركود والكمية بيبقوا ثابتين. سجّل أي وحدات جديدة بشكل منفصل.

## Finding and editing assets | البحث وتعديل الأصول

Click an asset name for details. Search, status and invoice filters apply across all pages. The register shows up to 20 matches at a time. Close the editor to return to your current page. Back from an accounting tool returns to the asset register. For transfers, adjustments, retirements, history and repairs, choose **Accounting tools → Movements and repairs**.

اضغط على اسم الأصل لعرض التفاصيل. البحث والتصفية بيشملوا كل الصفحات، وفي كل صفحة ٢٠ سجل على الأكثر. اقفل نافذة التعديل للرجوع لنفس الصفحة. زر الرجوع من الإهلاك بيرجعك لسجل الأصول. للنقل والتعديلات والاستبعاد وسجل الحركات والإصلاحات، افتح **أدوات المحاسبة ← الحركات والإصلاحات**.

## Corporate book setup

Open **Assets → Corporate books**. Administrators can save a draft with a unique code, a business unit and an effective date. Enter dates as YYYY-MM-DD or use the calendar. A draft stays available for editing and cannot be selected for purchases or asset transactions.

For example, a book starting on 2026-01-01 accepts an in-service date of 2026-01-01. It rejects 2025-12-31. This date applies to the individual book. It leaves the first open FA period unchanged. Use the separate **Accounting periods** screen for posting access.

Before activation, review the ledger and unit, complete the description and confirm all four accounts. Asset cost, clearing and reserve must be distinct Asset combinations. Depreciation expense requires an Expense combination. Each of the seven segments must be enabled and postable. Optional minimums apply to the total cost and number of units in the addition. Each enabled minimum must be met. An empty or zero limit is off.

**Activate book** requires an explicit confirmation. Activation locks the settings. The ledger supplies currency, precision and first fiscal month. Books that predate this release retain their original eligibility and display a dash for an unknown date.

## إعداد دفتر الأصول

من **الأصول ← الدفاتر المؤسسية**، أدخل رمز الدفتر ووحدة الأعمال وتاريخ البدء، ثم اختر **حفظ المسودة**. يمكنك إكمال الإعداد لاحقاً من **تعديل المسودة**. لا تظهر المسودة ضمن خيارات الشراء أو إضافة الأصول.

قبل التفعيل، راجع العملة والتقويم ووحدة الأعمال وأدخل الوصف. اختر ثلاثة حسابات أصول تفصيلية مختلفة للتكلفة والتسوية ومجمع الإهلاك وحساب مصروف للإهلاك. عند تحديد حد أدنى للتكلفة وعدد الوحدات معاً، يجب استيفاء الحدين. اترك الحقل فارغاً أو أدخل صفراً لإلغاء الحد.

يؤدي **تفعيل الدفتر** إلى قفل الإعدادات. تُفتح الفترات من صفحة الفترات المحاسبية المستقلة. لا يُسمح بحركات تسبق تاريخ بدء الدفتر حتى إذا كانت الفترة مفتوحة.

## Useful life by category | العمر الإنتاجي حسب الفئة

1. After activating the book, open **Asset categories → Create · Asset categories**. Enter a category code, description and **Default life (years)**, such as 5 or 2.5. Use whole monthly periods up to 83.25 years. Check the accounts and save.

   بعد تفعيل الدفتر، افتح **فئات الأصول ← إنشاء · فئات الأصول**. أدخل رمز الفئة والوصف و**العمر الافتراضي بالسنوات**، مثل ٥ أو ٢٫٥. اختر مدة تعادل عددًا صحيحًا من الشهور حتى ٨٣٫٢٥ سنة. راجع الحسابات واحفظ.

2. In **Accounting** on an asset row, **Edit source line** or **Asset migration**, choose the category under **Financial details**. For example, a pump may inherit 5 years. Enter 4 for one pump or select **Use category life** to restore 5. Changing categories loads the new category’s life and expense account. Check both before posting.

   من **المحاسبة** في صف الأصل أو من **تعديل سطر المصدر** أو **ترحيل الأصول السابقة**، اختر الفئة ضمن **البيانات المالية**. مثلاً إذا كان عمر فئة المضخات ٥ سنوات، يمكنك إدخال ٤ لمضخة واحدة أو اختيار **استعادة عمر الفئة** للعودة إلى ٥. عند تغيير الفئة راجع العمر وحساب المصروف الجديدين قبل الترحيل.

3. In Excel, enter the category code and leave **Life Years** blank to inherit its default. A value in that column overrides the life for that row only. The same rule applies to the optional life field on each project capitalization line.

   في ملف Excel أدخل رمز الفئة واترك عمود **Life Years** فارغًا لاستخدام عمر الفئة. أي رقم تُدخله يخص أصل هذا السطر وحده. تنطبق القاعدة نفسها على حقل العمر الاختياري في كل سطر من رسملة المشروعات.

Legacy files headed **Life Months** are still interpreted in months. In the asset register, estimated years are optional and independent of the accounting schedule.

القوالب القديمة بعنوان **Life Months** تستخدم الشهور. العمر المتوقع في سجل الأصول اختياري ولا يغيّر جدول الإهلاك.

## Edit an asset category | تعديل فئة أصول

As a company administrator, open **Asset register → Accounting tools → Books and categories → Asset categories**. Select the corporate book, find the category and choose **Edit** beside its code. Change the description, default life in years or the asset cost, clearing, accumulated depreciation and depreciation expense accounts. Select **Save and close**. The code and book stay fixed. The new defaults are available for future additions. Saving the category leaves previously saved assets and journals unchanged.

بصفتك مسؤول الشركة، افتح **سجل الأصول ← أدوات المحاسبة ← الدفاتر والفئات ← فئات الأصول**. اختر الدفتر المؤسسي وابحث عن الفئة ثم اضغط **تعديل** بجوار رمزها. عدّل الوصف أو العمر الافتراضي بالسنوات أو حسابات تكلفة الأصل والتسوية ومجمع الإهلاك ومصروف الإهلاك. اختر **حفظ وإغلاق**. يظل رمز الفئة والدفتر ثابتين. تُستخدم الإعدادات الجديدة للإضافات اللاحقة وتظل الأصول والقيود المحفوظة كما هي.

## New purchases | المشتريات الجديدة

1. Search **Inventory → Item register** for the item. Use **Add item** if it is missing. Make sure the item is active. You can use the same item code for an inventory purchase or an asset purchase.

   ابحث عن الصنف في **المخزون ← سجل الأصناف**. إذا لم تجده، اختر **إضافة صنف** وتأكد من تفعيله. يمكنك استخدام كود الصنف نفسه عند الشراء للمخزون أو للأصول.

2. In **Procurement → Purchase requisitions**, set **Line type** to **Asset**, choose the corporate book and click **Select item**. Enter the quantity and unit price, save the requisition, create the purchase order and receive it. This route leaves stock on hand unchanged.

   افتح **المشتريات ← طلبات الشراء**، وحدد **أصل** في **نوع السطر**، ثم حدّد الدفتر المؤسسي واضغط **اختر الصنف**. أدخل الكمية وسعر الوحدة واحفظ الطلب، ثم أنشئ أمر الشراء وسجّل الاستلام. يظل رصيد المخزون كما هو.

3. In **Receipt accounting**, use **Final post to GL**, then **Transfer to Mass Additions**. In **Assets → Prepare source lines**, check the receipt, category, useful life, location and in-service date. Save as **Ready to post**, select **Post asset** and review the resulting journal before final posting.

   من **محاسبة الاستلام** اختر **ترحيل نهائي للأستاذ العام** ثم **نقل إلى الإضافات المجمعة**. من **الأصول ← إعداد سطور المصدر** راجع الاستلام والفئة والعمر الإنتاجي والموقع وتاريخ بدء الخدمة. احفظ بحالة **جاهز للترحيل** ثم اختر **ترحيل الأصل** وراجع القيد قبل ترحيله نهائيًا.

## Moving existing assets into AgroNova | ترحيل الأصول السابقة

For a 1 January 2026 cutover, reconcile each existing asset’s cost, accumulated depreciation and net book value at 31 December 2025 to the old register and the opening GL. Keep the old asset number as a reference. Recreating old purchase orders or adding the same equipment to opening stock can count its cost twice.

عند بدء التشغيل في ١ يناير ٢٠٢٦، طابق تكلفة كل أصل قائم ومجمع إهلاكه وصافي قيمته الدفترية في ٣١ ديسمبر ٢٠٢٥ مع سجل الأصول السابق والأرصدة الافتتاحية للأستاذ العام. احتفظ برقم الأصل القديم كمرجع. قد تتكرر التكلفة إذا أعدت إنشاء أوامر الشراء السابقة أو أضفت المعدات نفسها إلى رصيد المخزون الافتتاحي.

An administrator opens **Assets → Pending additions**, selects the active book and chooses **Asset migration** from **Tasks**. Use **Asset migration in Excel** to download a separate template. Keep the **Asset Migration** tab and its 19 columns, including **Original Depreciation Start Date**. Enter dates as text in YYYY-MM-DD format. One file can contain up to 200 assets and 6,000 historical months. The ordinary additions template remains unchanged.

يفتح المسؤول **الأصول ← إضافات معلقة** ويختار الدفتر المفعّل ثم **ترحيل الأصول السابقة** من **المهام**. لإدخال عدة أصول، اختر **ترحيل الأصول السابقة بملف Excel** ونزّل القالب. احتفظ بورقة **Asset Migration** وبالأعمدة التسعة عشر ومن بينها تاريخ بدء الإهلاك الأصلي. اكتب التواريخ كنص بصيغة YYYY-MM-DD. الحد الأقصى للملف ٢٠٠ أصل و٦٠٠٠ شهر إهلاك.

1. Enter the original service date, depreciation start date, category, total cost and residual value. Check the original useful life and override the category default if needed. The first live month is the first day of the month that AgroNova will depreciate normally. It must be on or after the book start. Historical dates may precede the book. The depreciation start must be on or after service and before cutover.

   أدخل تاريخ الخدمة وتاريخ بدء الإهلاك والفئة والتكلفة الإجمالية والقيمة التخريدية. راجع العمر الإنتاجي الأصلي وعدّل العمر الموروث من الفئة لهذا الأصل عند الحاجة. حدّد أول يوم من شهر التشغيل الفعلي الذي سيبدأ فيه الإهلاك المعتاد، على ألا يسبق بدء الدفتر. يمكن أن تسبق التواريخ التاريخية بدء الدفتر. يبدأ الإهلاك من تاريخ الخدمة أو بعده وقبل التحويل.

2. Choose **Preview depreciation**. Review monthly charges, fiscal year-to-date depreciation, accumulated depreciation and net book value against the prior register. The calculation uses the same full-month straight-line and rounding rules as normal posting. The last historical month is the earlier of the final depreciable month and the month before cutover. Investigate differences from changes in basis, life, method, pauses or impairment before importing. No acquisition or opening-balance journal is created.

   اختر **معاينة الإهلاك** وطابق القسط الشهري وإهلاك السنة المالية ومجمع الإهلاك وصافي القيمة الدفترية مع السجل السابق. يحسب النظام القسط الثابت عن شهر كامل حتى انتهاء العمر أو الشهر السابق للتحويل أيهما أقرب. راجع فروق تعديل التكلفة أو العمر أو الطريقة أو توقف الإهلاك أو الاضمحلال قبل الاعتماد. لا يُنشأ قيد اقتناء أو رصيد افتتاحي.

3. Leave **Prepare monthly GL drafts for missing balances** clear when the history is already accounted for. Select it only after confirming the missing balances. Both FA and GL must be open for each eligible month. Check every month's status before approval. A matching later opening or a matching existing monthly depreciation or reserve entry, including a draft, suppresses a new draft. These checks cannot identify every legacy journal with a different account mapping. Closed or covered months stay in FA with no deferred catch-up entry. If the coverage is unexpected, correct the setup and preview again before importing.

   إذا كانت الأرصدة محمّلة فاترك **إعداد مسودات قيود شهرية للأرصدة غير المحمّلة** دون تحديد. فعّله فقط بعد مراجعة الأستاذ. يجب فتح الشهر في الأصول والأستاذ معاً. يمنع النظام إنشاء مسودة عند العثور على رصيد افتتاحي لاحق يغطي الشهر أو قيد شهري مطابق، حتى إن كان مسودة. راجع أي اختلاف في ربط الحسابات القديمة. تبقى الأشهر المغلقة أو المغطاة في سجل الأصول دون تجميع الإهلاك في شهر التحويل. صحّح الإعدادات وأعد المعاينة قبل الاعتماد إذا لزم الأمر.

4. Choose **Review and import → Approve and import**. In **Capitalized assets → Historical depreciation**, select a draft number to review the month-end debit to depreciation expense and credit to accumulated depreciation. Final-post separately before processing later asset events. The original asset cost must be reconciled separately with GL.

   اختر **مراجعة واستيراد ← اعتماد واستيراد**. افتح **أصول تم تسجيلها محاسبيًا ← الإهلاك التاريخي** واضغط رقم المسودة لمراجعة قيد نهاية الشهر المدين بمصروف الإهلاك والدائن بمجمع الإهلاك. رحّل المسودات نهائياً قبل تسجيل الحركات اللاحقة. طابق التكلفة الأصلية مع الأستاذ بشكل منفصل.

For a pivot costing EGP 120,000 with zero residual, a 60-month life, January 2024 depreciation start and January 2026 cutover, the schedule contains 24 charges of EGP 2,000. Opening reserve is EGP 48,000. Net book value is EGP 72,000. January 2026 is month 25.

مثال لجهاز ري محوري تكلفته ١٢٠٬٠٠٠ جنيه، قيمته التخريدية صفر وعمره ٥ سنوات. إذا بدأ الإهلاك في يناير ٢٠٢٤ والتحويل في يناير ٢٠٢٦، تظهر ٢٤ دفعة شهرية كل منها ٢٬٠٠٠ جنيه. مجمع الإهلاك الافتتاحي ٤٨٬٠٠٠ جنيه والصافي ٧٢٬٠٠٠ جنيه. يناير ٢٠٢٦ هو الشهر رقم ٢٥.

Install [the FA conversion migration](../supabase/migrations/20261230000100_fa_migration.sql) in migration order. On the previous database version only the local calculation preview is available. It cannot verify GL or import records. The included asset book test runs [the rollback-only migration cases](../supabase/tests/asset_migration.sql).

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

Install the [shared register migration](../supabase/migrations/20261230000700_unified_assets.sql) in sequence. The catalog submission holds the equipment data. Its company-scoped asset reference identifies the accounting data. Saving the first accounting details and assigning that reference happen in one transaction. Existing accounting records that have no catalog submission remain visible to authorized accounting users. Matching names alone do not establish a shared identity.

The company-scoped `finance_items` table holds `book_draft/draft` and `book/active` records. Activation preserves the ID. The server maintains state, version and actor metadata. The public `finance_operations` RPC lists both kinds through `op_list`. Admin writes use `op_book_draft` or `op_book_activate` with code, unit, startDate, ledger snapshot, description, minCost, minUnits and the four account arrays. Send the current top-level id and version on edits. Amounts use integer strings in minor units. Legacy `op_book` calls also require the start date and ledger. Apply `20261230000200_fa_category_life.sql` with the updated client. The category supplies life when the asset has no override. Existing posted assets keep their stored life.

Run `flutter test` for UI, forecast and workbook scenarios. Run `supabase/tests/local.sh` on a development machine with PostgreSQL for rollback fixtures including `asset_books.sql` and `asset_integrity.sql`. They cover draft access, stale activation, thresholds, date boundaries, atomic upload, PO receipt clearing, disabled accounts, sequencing, rounding and retirement.

Scope is corporate books and the existing single-asset posting workflow. Tax books, posted alternative methods, full CIP accounting, bulk depreciation runs, partial retirements and physical inventory remain separate work.
