# Project costs and planning · تكاليف المشاريع وتخطيطها

For the main application, start with [the INSTALL-1700 quick guide](PROJECT_COSTS_QUICKSTART.md). The examples below use a separate training database.

للتطبيق الرئيسي، ابدأ من [الدليل السريع لعقد INSTALL-1700](PROJECT_COSTS_QUICKSTART.md). تستخدم الأمثلة أدناه قاعدة بيانات تدريبية منفصلة.

Use the [local synthetic demo](http://127.0.0.1:55565/) on the development computer. Choose English or العربية in the top bar. The demo contains sample data only. For installation, permissions and recovery see [the implementer guide](PPM_SETUP.md). For test coverage see [the status register](PPM_IMPLEMENTATION_STATUS.md).

## English

### Follow the example

![Synthetic P1 portfolio showing posted invoicing, costs and margin](ppm-portfolio.png)

1. Open Projects → P1 · Irrigation → Costs and planning. Set the date to 31 January 2026. P1 owns a 100,000 EGP installation line for ten pivots. Signing created the full invoice. Six installations and four acceptances support 60% execution and 40% acceptance. Open Progress and acceptance to inspect the certificates. Accepting the same pivot twice is blocked.
2. Open Contract funding. The posted invoice is 100,000, recognized revenue is 40,000 and deferred revenue is 60,000. Collections start at zero. Financial proposals on the issuing project retains the original AR documents and posting history. Accepting pivots five to seven requires recording the seventh installation first. The resulting additional revenue proposal is 30,000.
3. Open Cost register. The example charges 12,000 labor, 5,000 transport, 8,000 materials, and 4,000 subcontracting. The labor charge includes four overtime hours at a 1.5 multiplier within ten recorded hours. An approved 25% overhead rule adds 3,000 once. Select a row and expand its source details to see the reference, seven segments, source identifiers, approver and journal. The separate SQL test issues ten units and returns two to reach the same materials balance.
4. Open Budgets and forecasts. The current budget is 75,000. With no commitments, 43,000 remains. Estimated remaining cost is 38,000. Portfolio shows 70,000 at completion, 5,000 below the original budget. The forecast revenue assumption is 100,000. Projected profit is 30,000. Realized profit is 40,000 less 32,000, or 8,000 and 20%. A dash marks an unavailable ratio. Use Monthly profit to compare the same calendar month. Scroll horizontally for all measures or open row details.
5. The demonstration puts the whole budget into January. In the separate earned value test, half the 75,000 baseline falls in January and half in February. January planned value is 37,500. Approved acceptance gives earned value of 30,000. Cost variance is −2,000 and schedule variance is −7,500. Earned value does not post accounting entries.
6. Select All projects for a company view. Search for a task, reference or site. Use YYYY-MM in the period filter where shown. Export CSV includes all filtered rows, even those beyond Show more. Company-wide views include approvals, purchasing, resource windows and unmatched records.

### Try new work in the local demo

![Cost register with AP allocation, field cost entry and import](ppm-costs.png)

The examples below change the same disposable fixture. Run the setup again for an independent case. Use January 2026 for transactions. In forms, type major currency units. A value of 1000000.50 displays as 1,000,000.50. For a ledger with two decimal places the API receives 100000050. The AP distribution date comes from the selected invoice.

|Goal|Steps and checks|
|---|---|
|Set up a project|Use the existing contract register or start an internal project. A draft link may wait for AR customer, site and value. Approve a weighted WBS before charging. Use Approvals and history → Project purpose and site to classify a project. Use the task rule to control actual capital eligibility.|
|Share funding|Before any proposal or invoice, use Contract funding → Allocate line on the issuing project. Pick one task per row and enter amounts or percentages totalling exactly the line amount or 100%. Set start and end within every task. A 60/40 split on 100,000 gives 60,000 and 40,000. Open the receiving project’s Contracts tab to return to the issuer. P1 is already billed. Use a fresh line to try this step.|
|Distribute AP|Choose Cost register → Allocate AP invoice. Pick DEMO-AP and add a row. Assign 6,000 to P1 Install and 4,000 to P2 Service. Use category Direct. Preview, then confirm once. The approved AP draft posts once. Reverse cost requires a reason and a valid nonproject expense account such as 01-01-500000-010-0000-00-00 in this fixture. This reclassifies project expense and preserves AP liability.|
|Control funds|Create a cost or revenue budget against one task, category and month. Start at revision 0. Subsequent revisions require the current number and a reason. Transfer with both current revisions. Blocking mode is checked when approved. Advisory mode shows a warning. Only administrators may override with a justification. Include existing commitments once in remaining cost.|
|Buy and match|Under Purchasing create a requisition with a task, units, price and expense. Create the order with supplier Test and the receipt accrual account 01-01-210102-010-0001-00-00. Receive part or all and match one full receipt to an approved AP line debiting the accrual. Only the difference changes cost. Cancel the open remainder or return a full unmatched receipt with a reason. The controlled chain stays within one month.|
|Charge work|In Approvals and history set an expenditure rule with task, date range, category, unit, eligible flags and account combinations. Set an effective labor rate and overtime multiplier separately from billing. Add an optional overhead component. In Cost register enter time, stock issue, equipment, site cost, transport or external work. Do not enter an AP invoice as a field expense. A material return uses the original valuation. Payroll reconciliation posts only a difference and requires a reason.|
|Import|In Cost register download the JSON template, choose the task and set a unique reference, date, quantity and unit cost in minor units. Preview up to 500 rows. Download the row errors and correct them before processing. A failed batch rolls back. Keep source keys stable across retries.|
|Review|Managers submit eligible entries for their assigned projects. An administrator opens Approvals and history, checks the submitted details, and approves or rejects with a reason. The preview runs validation in a rolled-back transaction. Approval rechecks funds, dates and versions. A preview never reserves funds.|
|Recognize and bill|Use Line rules and Financial proposals for standard and cost-based workflows. Define a methods policy first if enabled. The existing rule still supplies the posting accounts and ceiling. Contract assets require a separate policy authorizer and named rule reviewer. Post recognition before settling to AR. Check the remaining balance after each settlement.|
|Tax, retention and exchange|For a fresh line with no existing proposal or approved line rule, use Finance policy → Tax, retention and FX. Enter pricing, percentages, days to release, currency and approved accounts. Issue invoice is the immediate-revenue path. Enter the current monthly FX version for foreign transactions. Apply receipt uses billing currency. Release retention changes the collectible amount without new revenue. Reverse receipt before issuing a full credit.|
|Capitalize|Select DEMO-CIP, enable CIP and allocate 50,000 to P1. Choose Capitalize and select the original charge, task and TEST book. Enter the current balance 50,000. Add two rows with different numbers, location, category, units and costs of 18,000 and 12,000. The transaction date is the in-service date. Verify both posted FA additions and 20,000 remaining CIP.|
|Plan resources|Create an availability window with skill, site, calendar and hours. Assign 32 hours to P1 and 16 to P2 using the same 40-hour window. Check eight hours of excess. Reassign the second booking to another window by selecting the original and entering a reason. A predecessor must finish before the assignment starts.|

### Test accounting map

|Event|Debit|Credit|
|---|---|---|
|Signing invoice|Receivables 100,000|Deferred revenue 100,000|
|Acceptance|Deferred revenue 40,000|Revenue 40,000|
|Example field charges|Direct expense 29,000 and overhead 3,000|Configured offset 32,000|
|Separate receipt case|Project expense 8,000|Receipt accrual 8,000|
|Matching supplier invoice|Receipt accrual 8,000|Supplier payable 8,000|
|Separate CIP case|Asset cost 30,000|CIP clearing 30,000|

## العربية

### متابعة المثال

١. افتح المشاريع ← مشروع الري P1 ← التكاليف والتخطيط. اختر ٣١ يناير ٢٠٢٦. قيمة بند تركيب عشرة أجهزة ري محوري هي ١٠٠٬٠٠٠ جنيه. صدرت الفاتورة بالكامل عند التوقيع. تم تركيب ستة أجهزة وقبول أربعة، فنسبة التنفيذ ٦٠٪ والقبول ٤٠٪. افتح الإنجاز والقبول لمراجعة الأدلة.

٢. افتح تمويل العقود. المفوتر ١٠٠٬٠٠٠ جنيه والإيراد المثبت ٤٠٬٠٠٠ والمؤجل ٦٠٬٠٠٠ والتحصيل صفر. يعرض المشروع صاحب العقد المقترحات المالية ومستندات العملاء والقيود. لترتفع نسبة القبول إلى ٧٠٪ سجّل تركيب الجهاز السابع ثم اعتمد قبول الأجهزة من الخامس إلى السابع. المقترح الإضافي ٣٠٬٠٠٠ فقط.

٣. في سجل التكاليف تبلغ العمالة ١٢٬٠٠٠ والنقل ٥٬٠٠٠ والمواد ٨٬٠٠٠ ومقاولو الباطن ٤٬٠٠٠. تتضمن الساعات العشر أربع ساعات إضافية بمعامل ١٫٥. تُضاف تكاليف غير مباشرة بنسبة ٢٥٪ من العمالة فتبلغ ٣٬٠٠٠ ويصبح الإجمالي ٣٢٬٠٠٠. اضغط على الصف لعرض المصدر والاعتماد ورقم القيد ومقاطع الحساب.

٤. في الموازنات والتوقعات تبلغ الموازنة ٧٥٬٠٠٠ والمتاح ٤٣٬٠٠٠ والمتبقي المتوقع ٣٨٬٠٠٠. تكلفة الإتمام المتوقعة ٧٠٬٠٠٠ بوفر ٥٬٠٠٠. الربح المحقق ٨٬٠٠٠ وهامشه ٢٠٪. الربح المتوقع ٣٠٬٠٠٠ على أساس إيراد متوقع ١٠٠٬٠٠٠. عند غياب أساس الحساب تظهر شرطة. استخدم الربح الشهري لمقارنة نفس الفترة والتصدير لحفظ النتائج المصفاة.

٥. في اختبار مستقل موزع بالتساوي بين يناير وفبراير، القيمة المخططة في نهاية يناير ٣٧٬٥٠٠ والمكتسبة ٣٠٬٠٠٠ على أساس القبول المعتمد. انحراف التكلفة سالب ٢٬٠٠٠ وانحراف الجدول سالب ٧٬٥٠٠. حساب القيمة المكتسبة لا ينشئ قيداً.

### خطوات التشغيل

|العملية|الخطوات|
|---|---|
|المشروع والعقد|اربط العقد مبدئياً ثم أكمل العميل وموقع الفوترة والقيمة قبل الاعتماد. اعتمد شجرة العمل وحدد غرض المشروع والموقع من الاعتمادات والسجل. يمكن إنشاء مشروع داخلي بمهام دون بنود تجارية.|
|التمويل المشترك|قبل إصدار مقترحات أو فواتير افتح تمويل العقود ثم توزيع البند. اختر مهام المشاريع وأدخل المبالغ أو النسب وفترة السريان. مجموع النسب ١٠٠٪. يبقى للعقد مصدر واحد وأدلة واحدة. استخدم بنداً جديداً لأن بند المثال مفوتر.|
|الموردون|في سجل التكاليف اختر توزيع فاتورة مورد ثم DEMO-AP. خصص ٦٬٠٠٠ لمهمة التركيب و٤٬٠٠٠ للخدمة بالمشروع الثاني. عاين ثم أكد. العكس يعيد تصنيف المصروف إلى الحساب المقابل ويبقي التزام المورد قائماً.|
|الموازنة والشراء|ابدأ بإصدار صفر لكل مهمة وفئة وشهر. اختر تنبيهاً أو منعاً. أنشئ طلب شراء ثم أمراً ثم استلاماً جزئياً. طابق بند فاتورة المورد بحساب استحقاق الاستلام. يظهر فرق السعر فقط كتكلفة إضافية. ألغِ الرصيد المفتوح مع بيان السبب.|
|العمل والمواد|حدد قاعدة الإنفاق والحسابات وصلاحية التحميل والفوترة والرسملة. أدخل معدل العمالة ومعامل الوقت الإضافي وجدول التكاليف غير المباشرة. سجّل الوقت أو صرف المواد أو الاستخدام. اربط المرتجع أو تسوية الرواتب بالمصدر. لا تُدخل مصروف المورد مرتين.|
|الاستيراد والمراجعة|نزّل النموذج بصيغة JSON واختر المهمة. اكتب مرجعاً فريداً وأدخل التكلفة بوحدات العملة الصغرى. مثال ١٢٥ جنيهاً تُكتب ١٢٥٠٠ في الملف. في الشاشة تُكتب ١٢٥. عاين الأخطاء قبل التأكيد. يرسل المدير المعاملة للمراجعة ويعتمدها المسؤول أو يرفضها بسبب موثّق.|
|الفوترة والإيراد|استخدم قواعد البند والمقترحات المالية. تتطلب طرق الحساب الخاصة موافقة مستقلة. رحّل إثبات أصل العقد قبل تسويته بالفاتورة. لا تُكرر الإيراد عند التسوية.|
|الضريبة والاحتجاز والصرف|استخدم بنداً مستقلاً بلا قاعدة معتمدة. بعد إتاحة السياسة حدد شمول السعر للضريبة ونسب الاحتجاز وأيام الإفراج والحسابات والعملة وإصدار سعر الصرف. حرّر المحتجز جزئياً أو كلياً. اعكس التحصيل قبل الإشعار الدائن الكامل.|
|الأصول|وزّع DEMO-CIP بمبلغ ٥٠٬٠٠٠ وفعّل التحميل على المشروعات تحت التنفيذ. اختر رسملة ثم دفتر TEST وأدخل الرصيد. أضف أصلين بقيمة ١٨٬٠٠٠ و١٢٬٠٠٠ مع رقم وموقع وفئة ووحدات لكل أصل. تاريخ الحركة هو تاريخ بدء الاستخدام. المتبقي ٢٠٬٠٠٠.|
|الموارد|سجّل الإتاحة والمهارة والموقع والساعات. خصص ٣٢ و١٦ ساعة لمورد متاح ٤٠ ساعة عبر مشروعين. يظهر تجاوز ٨ ساعات. أعد تخصيص الحجز الثاني لمورد آخر باختيار الحركة الأصلية وبيان السبب.|
