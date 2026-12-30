# AgroNova Inventory · دليل المخزون

## Before using live stock · قبل التشغيل الفعلي

The three Home icons share a single inventory ledger. Setup requires a company administrator, an active business unit, an approved chart of accounts, and open INV and GL months for financial movements. Use a test company for the example below.

أيقونات المخزون الثلاث تستخدم سجلاً واحداً للحركات. يلزم مسؤول شركة ووحدة أعمال نشطة ودليل حسابات معتمد وفترات مخزون وأستاذ عام مفتوحة للحركات المالية. استخدم شركة اختبار للمثال أدناه.

### Database setup for the implementer

1. In the intended Supabase project's SQL editor, run [the read-only check](../supabase/tests/inventory_preflight.sql). Continue only when **all seven flags are true**. If the last flag is false, check the installed version first.
2. Apply [the inventory migration](../supabase/migrations/20261220000100_inventory.sql) once after the existing finance, project, repair and account changes. It installs private tables, an authenticated RPC with company and warehouse checks, and controls on existing finance workflows. It replaces the asset guard with an equivalent guard that excludes stock PRs and receipts, extends the period check and adjusts the material costing function. The transaction commits as one unit. If it fails, capture the error, roll back the failed transaction if still open and investigate before retrying.
3. Run [the read-only verification](../supabase/tests/inventory_postflight.sql). Expect true, true, 8, 0, 0, 0 on a fresh installation. Refresh the app after the API schema reload. The migration does not create company warehouses, quantities, financial records, staff assignments or periods.
4. Confirm approved accounts, ownership, cutoff, tracking, review limits and role assignments with Finance and Operations before the first real movement. Keep the pre-upgrade database backup. After the first movement, correct errors using linked documents and reviewed adjustments. Dropping the inventory tables would destroy the audit trail.

### First setup · خطوات الإعداد

| English | العربية |
|---|---|
| In **Accounting periods**, choose **INV**, then choose the first open month. The first month is the only month for opening stock. Open GL and other required modules separately. | من **الفترات المحاسبية** اختر **INV** وحدد أول شهر مفتوح. يقبل النظام الأرصدة الافتتاحية في هذا الشهر فقط. افتح الأستاذ العام والوحدات المرتبطة بشكل مستقل. |
| **Home → Inventory → Warehouses → Create warehouse**. Enter a unique code, name, address and business unit. The unit determines the legal entity. The draft starts with MAIN, RECEIVING and DISPATCH bins. | **الرئيسية ← المخزون ← إدارة المخازن ← إنشاء مخزن**. أدخل رمزاً فريداً والاسم والعنوان ووحدة الأعمال لتحديد الكيان. تبدأ المسودة بمواقع التخزين الرئيسية والاستلام والشحن. |
| **Assign access** for each employee, then **Change status → Active**. The creator is the first supervisor. Assign another employee for receiving shipments. An operator records work, a supervisor can approve transfers and release holds within the assigned quantity limit, and administrators handle accounting. Dates and limits are optional. | حدد صلاحية كل موظف من **تحديد الصلاحيات** ثم اختر **تغيير الحالة ← نشط**. المنشئ هو أول مشرف. عيّن موظفاً آخر للاستلام. يسجل أمين المخزن الحركات ويعتمد المشرف التحويل والإفراج في حدود كميته ويتولى المسؤول المحاسبة. المدة والحد اختياريان. |
| **My warehouse → Add item**. Search by code or barcode before creating an item. Company admins and warehouse managers use the same registers and save directly. Enter the unit price and quantity in Basic details, then complete the supplier and invoice under Price & purchase. Stock changes on receipt or opening balance. | من **أصناف المخزن** ابحث بالكود أو الباركود قبل إضافة صنف جديد. مدير المخزن ومسؤول الشركة يفتحان نفس السجل ويحفظان مباشرة. اكتب الكود أو اضغط **إنشاء كود**. اختر التصنيف والوحدة، وأدخل سعر الشراء والكمية ثم أكمل **السعر والفاتورة**. سجّل الاستلام أو رصيد أول المدة لتحديث الكمية الفعلية. |
| Use **Opening balance** or the Tasks panel to download and preview the Excel template. Submit up to 200 rows. Give each bin and lot a unique reference. Use a total value in ledger currency. Choose **Already recorded in GL** only with evidence of an existing entry. Otherwise supply the opening equity account. Review imported rows in **Transactions**. | اختر **رصيد أول المدة** أو حمّل قالب إكسل من لوحة المهام وعاين حتى ٢٠٠ سطر. استخدم مرجعاً مستقلاً لكل موقع وتشغيلة والقيمة الإجمالية بعملة الدفتر. اختر **مثبت بالأستاذ مسبقاً** فقط بوجود إثبات، وإلا حدد حساب حقوق الملكية. راجع السطور المستوردة في **المستندات**. |

## Example · مثال تطبيقي

Use a sample coupling with EA as its base unit and six units per pack. Enable it at both stores. All amounts below are synthetic.

استخدم وصلة تجريبية بوحدة القطعة وعبوة من ست قطع. فعّلها في المخزنين. كل الأرقام أدناه للتجربة فقط.

| Action and result | الإجراء والنتيجة |
|---|---|
| **My warehouse → Purchasing and AP → Request purchase**. Request 4 packs at EGP 250 **per unit**. After review, create the purchase order for an active AP supplier. This orders 24 units without changing stock. | من **أصناف المخزن ← المشتريات ← طلب شراء** اطلب ٤ عبوات بسعر ٢٥٠ جنيهاً **للقطعة**. بعد المراجعة أنشئ أمر الشراء لمورد نشط. يصبح المطلوب ٢٤ قطعة دون تغيير الرصيد. |
| **Receive** against the PO. A posted movement adds 24 units at EGP 6,000. The journal debits inventory and credits receipt accrual. If inspection is required, receive to quarantine and release after inspection. | اختر **استلام** مقابل الأمر. تضاف ٢٤ قطعة بقيمة ٦٬٠٠٠ جنيه. القيد مدين مخزون ودائن استحقاق استلام. عند الحاجة اختر الحجز للفحص وأفرج عن الكمية بعد الفحص. |
| If the journal is a draft, choose **Post to GL**. Use **Create AP draft** on the receipt, confirm supplier site, number, date, quantity and exact net amount. In **AP** submit, approve and post the supplier journal. The invoice clears the accrual against payables. Never allocate the same purchase again as a direct project cost. | إذا كان القيد مسودة اختر **ترحيل للأستاذ العام**. من الاستلام اختر **إنشاء مسودة فاتورة مورد** وراجع الموقع والرقم والتاريخ والكمية والصافي. أرسل واعتمد ورحّل فاتورة المورد من **AP** لتسوية الاستحقاق مقابل المورد. تجنب تحميل نفس الشراء مرة ثانية على المشروع. |
| **Warehouse transfers → Request transfer** for 10 units. Approve to reserve 10. Physical stock is 24 and available stock is 14. Confirm pick, then ship. A smaller dispatch keeps its balance reserved on another reference. A transfer changes no company inventory value. | من **التحويلات بين المخازن ← طلب تحويل** اطلب ١٠ قطع. يحجز الاعتماد ١٠ من ٢٤ فيصبح المتاح ١٤. أكّد التجهيز ثم اشحن. عند الشحن الجزئي يستمر حجز الباقي بمرجع آخر. لا تتغير قيمة مخزون الشركة. |
| A **different employee** selects the receiving store and receives 8. Two remain in transit. Receive the last 2 or document a loss for separate approval. After full delivery there are 14 in MAIN and 10 at the site. | يختار **موظف آخر** المخزن المستلم ويستلم ٨ فتتبقى قطعتان بالطريق. استلمهما لاحقاً أو سجل الفاقد لمراجعة مستقلة. بعد اكتمال الاستلام يصبح الرصيد ١٤ في الرئيسي و١٠ بالموقع. |
| **Issue to project** for 6 against a task with an approved material type, same unit of measure, inventory offset account and sufficient budget. Select a device if needed. The project receives EGP 1,500 of cost. **Return to stock** for 1 on the original issue reduces cost to EGP 1,250. Company stock is 19 units worth EGP 4,750. Billing, client acceptance and revenue stay unchanged. | **صرف لمشروع** لعدد ٦ على مهمة لها نوع تكلفة مواد معتمد بنفس الوحدة وحساب مخزون مقابل وموازنة كافية. اختر الجهاز إن لزم. التكلفة ١٬٥٠٠ جنيه. من المستند الأصلي نفذ **رد للمخزن** لقطعة واحدة فتصبح التكلفة ١٬٢٥٠ جنيهاً والمخزون ١٩ قطعة بقيمة ٤٬٧٥٠ جنيهاً. لا تتغير الفوترة أو قبول العميل أو الإيراد. |

## Other work · حركات أخرى

- **Vehicle repairs** — issue parts to an open repair in the same business unit. Return unused parts using the issue reference. The repair cost report includes those entries. **إصلاح السيارات** — اصرف على إصلاح مفتوح بنفس وحدة الأعمال ورد القطع غير المستخدمة من مستند الصرف. تظهر الحركات في تكلفة الإصلاح.
- **Fixed assets** — create an item once. For new equipment open **Procurement → Purchase requisitions**, choose **Asset**, select the book and search for the active item. Create the PO, receive it, post receipt accounting in final mode and transfer the receipt to Mass Additions. Prepare and post the source line in Fixed Assets. The purchase leaves warehouse quantities unchanged. Existing direct transfers remain in history. Pending direct transfers can only be cancelled.

  **الأصول الثابتة** — سجّل الصنف مرة واحدة. افتح **المشتريات ← طلبات الشراء**، واختر **أصل**، ثم حدّد الدفتر والصنف المفعّل. أنشئ أمر الشراء واستلمه، ثم رحّل قيد الاستلام نهائيًا وانقل الاستلام إلى الإضافات المجمعة. جهّز سطر المصدر ورحّل الأصل في الأصول الثابتة. لا يؤثر ذلك في أرصدة المخزن. تظل التحويلات السابقة في السجل ويُتاح إلغاء التحويلات المعلّقة فقط.
- **Tools and customer property** — quantity and custody only. Record employee and due date, then use the original handover for returns. **العدد وممتلكات العميل** — تتبع كمي وعهدة فقط. سجل الموظف وتاريخ الاستحقاق ثم استخدم مستند التسليم للرد.
- **Counts and differences** — freeze the bin, record the physical count and submit evidence. A different administrator approves count differences, adjustments and transit losses. **الجرد والفروق** — جمّد الموقع وأدخل الكمية الفعلية والإثبات. يعتمد مسؤول آخر فروق الجرد والتسويات وفاقد النقل.
- **Close** — use **Reconcile inventory to GL**. Resolve pending documents, unposted journals and differences by full account. Review transit and unbilled receipts. Only the earliest open month can close. Closure blocks backdated stock changes. **الإقفال** — اختر **مطابقة المخزون مع الأستاذ العام**. عالج المستندات المعلقة والمسودات والفروق لكل حساب وراجع البضاعة بالطريق والاستلامات غير المفوترة. أغلق أقدم شهر مفتوح فقط. يمنع الإقفال التعديل بأثر رجعي.

## Current boundaries

Online operation, one SKU and lot or serial per movement, whole units for purchase orders, same-entity transfers and ledger currency. Ordinary owned stock uses moving average across stores per SKU. Serialized items use their own cost. The AP path matches exact net receipt value and allows supplier returns only against unmatched units. Tax differences, FX, invoice price variances, supplier credits after matching, and intercompany transfers need additional workflows. Direct capital purchases remain in FA. The inventory path supports noncapital material tasks. AP payments and bank reconciliation use the existing finance modules. Plan a pilot before high-volume use because the initial warehouse load retrieves the authorized history together.

التشغيل متصل بالنظام. كل حركة لصنف واحد وتشغيلة أو مسلسل واحد، وأوامر الشراء بوحدات صحيحة والتحويل داخل الكيان وبعملة الدفتر. التقييم بمتوسط متحرك للصنف عبر المخازن أو بالتكلفة الخاصة للمسلسل. المطابقة بصافي الاستلام بالضبط والرد للمورد للكمية غير المطابقة فقط. فروق الضريبة والعملات والأسعار والإشعارات بعد المطابقة والتحويل بين الشركات تحتاج مسارات إضافية. شراء الأصول المباشر من وحدة الأصول، وصرف مواد المشاريع لمهام غير رأسمالية. السداد والتسوية البنكية في الوحدات المالية القائمة. اختبر حجم العمل تدريجياً لأن السجل المسموح به يُحمّل دفعة واحدة.

## Inventory entry registers

The restricted warehouse login can see only its own item and asset submissions for the assigned warehouse. Corrections reuse the record and return it to review. Approval locks editing. A reviewer who opened a previous version must reload. The CSV button exports the entire authorized register regardless of the current search or page. Import barcode columns into Excel as text to preserve leading zeros.

Use one item record per combination of product, specification and color. Copy a row to start a variant with a fresh SKU and barcode. The copy button does not create stock. Print the requested number of identical labels for interchangeable units. For individually tracked devices, enter the manufacturer serial or generate an internal serial for one asset. These are internal Code 128 labels. The PDF supports 24 cut-out labels per A4 page or a 64 × 34 mm roll at actual size.

Apply the catalog register migration after the catalog entry migration. Until its context response advertises `registers`, the entry form uses the previous payload and offers the last saved label directly. Reload after migration to load the registers.

For a print regression check, run `flutter test --dart-define=LABEL_QA=true test/catalog_register_test.dart` then `python3 tool/check_catalog_labels.py` with Poppler, Pillow and zxing-cpp installed. The check renders all 17 sheets and decodes each slot.
