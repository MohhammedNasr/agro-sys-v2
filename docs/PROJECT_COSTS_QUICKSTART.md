# AgroNova | Project costs · تكاليف المشروع

**Projects → Manage projects → Costs** beside **agronova**. You can also choose **Task costs** under a task in **Work breakdown**. Use **Show all tasks** to leave that task filter. The information icon beside the date opens the project details.

**المشاريع ← إدارة المشاريع ← التكاليف** بجانب **agronova**. يمكنك أيضاً اختيار **تكاليف المهمة** من **شجرة العمل** ثم **عرض كل المهام** لإلغاء التصفية. افتح بيانات المشروع من رمز المعلومات بجوار التاريخ.

## First use with INSTALL-1700

Use **project segment 0005** and a date within the work item's dates, on or after cutover. Use the date above the tabs to review another day. Confirm the project and business unit before processing a transaction.

1. Choose **Plan task budgets**, select the month and keep the **Direct** category for direct expenses. Enter a full monthly amount beside each task. For example, enter **75,000** for electrical connections and **125,000** for mechanical assembly. This example totals **EGP 200,000** if there are no other task budgets in that month and category. A blank keeps the previous amount. Zero sets it to zero. Explain changes to existing budgets. **Review** shows only changed tasks. Admins can **Save budgets** and assigned managers can **Send for approval**. Saving a budget creates no journal. For a new category or a different control mode, open the single task budget.
2. **Choose one route per cost** using the table below. Select a WBS task, then choose a device if the whole cost belongs to one pivot. Leaving Device empty keeps the expense at task level. Link internal stages to a contract line to include them in contract costs. Independent tasks appear separately. Use the same category as your budget.
3. **Preview** before confirming. Admin confirmation can post a journal. To request review instead, use **Send for approval** where available. The administrator checks **History & approvals**. The company-wide queue opens on pending requests when available. Check the task and project before approving. A pending request is excluded from actual costs.
4. Open **Financial details and forecast** and choose **Estimate remaining cost** for each task and month. Include outstanding commitments once. Replace an old estimate with an updated amount or zero as work is completed. A blank estimate means missing input. Cost at completion equals actual cost plus the remaining estimates entered. Enter revenue forecasts separately to see projected profit.
5. Open **Cost reports** to check **By task**, **By contract** and **By device**. Compare the cost register to GL and review **Unmatched and draft**. The overview uses posted billing and posted revenue. A completed AR invoice with a draft journal stays outside posted billing until posting. Costs do not approve delivery or recognize revenue under the acceptance rule.

| Source | Action | Accounting effect |
|---|---|---|
| Supplier expense | AP → Invoices → Create supplier invoice. Code the expense line to 0005, submit and approve. Choose **+ Cost → Supplier invoice** on the first task. For an EGP 30,000 line, enter 18,000 and choose **Split with another task**. The next row starts at 12,000. Select a different task, check **Fully allocated** and preview. | Uses the existing invoice journal. Confirming a draft posts the **whole** journal. If linked to a project PO receipt, use **More → Purchasing → Match invoice to receipt** instead. |
| Already posted manual GL, FA or CM expense | Choose **Add cost → Posted expense**. Select the existing expense line and its task. | The full signed amount enters project costs once. No new journal. |
| Field work without a previous entry | Under **History & approvals → Cost setup**, an admin sets **Expenditure rule** for the task and cost type with the correct debit and offset accounts. For timesheets set **Labor rate** for the same task and resource. Choose **Add cost** and select the type of work. | Confirmation creates the applicable journal. Use total hours including overtime. Material issues need a stock reference and valuation source. Payroll and inventory require manual input or import. |
| Purchase commitments | **Purchasing** → Requisition → Order → Receive → Match invoice to receipt. | Open reservations and commitments reduce available funds. Receiving replaces the applicable commitment with actual cost. |

**Illustration only.** One accepted device at EGP 100,000 with EGP 65,000 of tagged expenses shows EGP 35,000 profit once the associated recognition is posted. The device view uses accepted units only when their contract prices reconcile to posted acceptance-based revenue. It excludes shared costs. Check contract profit for the full amount including shared costs. An empty device margin can mean recognition is pending or incomplete.

## الاستخدام مع عقد INSTALL-1700

اختر مقطع المشروع **0005** وتاريخاً ضمن مدة المهمة بدءاً من تاريخ الاحتساب. يمكنك تغيير تاريخ العرض من أعلى التبويبات. تحقّق من المشروع ووحدة الأعمال قبل التنفيذ.

1. اختر **تخطيط موازنات المهام** وحدّد الشهر وفئة Direct للتكاليف المباشرة. أدخل الموازنة الشهرية الكاملة لكل مهمة. مثال توضيحي لشهر ديسمبر ٢٠٢٦ بمبلغ **٧٥٬٠٠٠** للتوصيلات الكهربائية و**١٢٥٬٠٠٠** لتركيب الهيكل الميكانيكي. الإجمالي **٢٠٠٬٠٠٠ جنيه** إذا لم توجد موازنات أخرى للشهر والفئة. الحقل الفارغ يُبقي المبلغ السابق والصفر يُصفّره. اذكر سبب تعديل أي موازنة حالية. اضغط **مراجعة** ثم **حفظ الموازنات** للمسؤول أو **إرسال للاعتماد** لمدير المشروع المكلّف. لا ينشئ حفظ الموازنة قيداً. لإضافة فئة جديدة أو تعديل نوع الرقابة افتح موازنة المهمة الواحدة.
2. **اختر مساراً واحداً لكل تكلفة**. اختر المهمة والجهاز إذا كانت التكلفة تخص جهازاً واحداً. اترك الجهاز فارغاً للمصروف المشترك. ترتبط تكاليف المرحلة الداخلية بالعقد من خلال بند العقد. تظهر المهام المستقلة في صف منفصل. استخدم فئة الموازنة نفسها.
3. **المعاينة والاعتماد**. راجع المبلغ والحسابات قبل التأكيد. يمكن للمسؤول تنفيذ الترحيل عند التأكيد. يتيح زر «إرسال للاعتماد» إرسال الطلب للمسؤول في «السجل والاعتمادات». يعرض السجل طلبات الشركة فتأكد من اسم المشروع والمهمة. لا يدخل الطلب قيد المراجعة ضمن التكلفة الفعلية.
4. افتح **التفاصيل المالية والتوقعات** ثم اختر **تقدير التكلفة المتبقية**. أدخل المتبقي لكل مهمة وشهر مع تضمين الارتباطات المفتوحة مرة واحدة. حدّث التقدير عند التنفيذ وأدخِل صفراً عند الانتهاء. تكلفة الإتمام تساوي التكلفة الفعلية مضافاً إليها التقديرات المتبقية المُدخلة. أدخل توقع الإيرادات لحساب الربح المتوقع.
5. افتح **تقارير التكاليف** للمراجعة حسب المهمة والعقد والجهاز. طابق سجل التكاليف مع الأستاذ وراجع «غير المطابق والمسودات». تُحتسب الفوترة والإيرادات المرحّلة فقط في النظرة العامة. يظل قيد الفاتورة المسودة خارج الفوترة المرحّلة. بموجب قاعدة قبول العميل لا يؤدي تسجيل مصروف إلى إثبات إيراد أو اعتماد تسليم.

| المصدر | الإجراء | الأثر المحاسبي |
|---|---|---|
| فاتورة مورد | اختر 0005 على بند المصروف في حسابات الموردين ثم أرسل الفاتورة واعتمدها. اختر «+ تكلفة» بجوار المهمة ثم «فاتورة مورد». في مثال لبند صافيه ٣٠٬٠٠٠ جنيه أدخل ١٨٬٠٠٠ ثم اضغط «توزيع على مهمة أخرى». يظهر المتبقي ١٢٬٠٠٠ تلقائياً. اختر مهمة مختلفة وتأكد من ظهور «تم التوزيع بالكامل» ثم عاين. | يستخدم النظام القيد القائم. إذا كان مسودة فإن التأكيد يرحّل **القيد بالكامل**. لفاتورة مرتبطة باستلام أمر شراء للمشروع استخدم المطابقة مع الاستلام. |
| مصروف مرحّل في الأستاذ أو الأصول أو النقدية | «إضافة تكلفة» ثم «مصروف مرحّل» ثم اختر البند والمهمة. | يُحمّل كامل مبلغ البند مرة واحدة دون قيد إضافي. |
| عمل ميداني لم يُسجّل سابقاً | من «السجل والاعتمادات» ثم «إعدادات التكاليف» حدّد «قاعدة الإنفاق» للمهمة والنوع وحسابَي المدين والمقابل. حدّد «معدل تكلفة العمل» للمورد نفسه عند إدخال ساعات العمل. ثم اختر «إضافة تكلفة» وحدّد نوع العمل. | ينشئ التأكيد القيد المناسب. يشمل إجمالي الساعات الساعات الإضافية. يتطلب صرف المواد مرجع المخزون ومصدر التقييم. بيانات الرواتب والمخزون تُدخل يدوياً أو تُستورد. |
| ارتباطات الشراء | المشتريات ← طلب شراء ← أمر شراء ← استلام ← مطابقة الفاتورة بالاستلام. | تُخفض الحجوزات والارتباطات الرصيد المتاح. يحل المصروف الفعلي محل الارتباط المقابل عند الاستلام. |

**مثال توضيحي فقط.** عند قبول جهاز بقيمة ١٠٠٬٠٠٠ جنيه وتسجيل تكاليف تخصه بقيمة ٦٥٬٠٠٠ جنيه، يظهر ربح ٣٥٬٠٠٠ جنيه بعد ترحيل الإيراد ومطابقته لقيمة الأجهزة المقبولة. تظهر المصروفات المشتركة ضمن العقد وتُستبعد من هامش الجهاز. قد يبقى الهامش فارغاً لحين اكتمال إثبات الإيراد.
