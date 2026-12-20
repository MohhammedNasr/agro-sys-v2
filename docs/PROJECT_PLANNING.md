# Task planning | تخطيط المهام

Open **Projects → PLAN-10 → Work breakdown** in the [local practice app](http://127.0.0.1:55566/). Select **Progress as of today** and choose **15 January 2026**. The header shows **48.5% planned**, **0% executed**, and **0% accepted**. Click **Edit work item** on a draft task to change **Planning method**. Select a schedule to inspect its dated increments and cumulative percentage. Plan approval locks editing.

من [نسخة التدريب المحلية](http://127.0.0.1:55566/) افتح **المشاريع ← PLAN-10 ← شجرة العمل**. اختر **الإنجاز حتى اليوم** وحدد **15 يناير 2026**. ستظهر النسبة المخططة **48.5%** والتنفيذ والقبول **0%**. اختر **تعديل عنصر العمل** في المسودة لتغيير **طريقة التخطيط**. افتح جدول المهمة لمتابعة كل تاريخ والنسبة التراكمية. اعتماد الخطة يقفل التعديل.

## Choose a baseline | اختيار الخطة

| Method | What to enter | طريقة الإدخال |
|---|---|---|
| Time-based • حسب الوقت | Start, end and calendar. Progress grows with elapsed calendar or working days. | حدد البداية والنهاية وتقويم كل الأيام أو أيام العمل. تتزايد النسبة بمرور الأيام. |
| Quantity-based • حسب الكمية | Add the extra amount due on each date. For ten devices use 4 on Jan 12 and 6 on Jan 20. The cumulative plan is 0%, 40%, then 100%. | أدخل الكمية الإضافية لكل موعد. مثال 4 أجهزة في 12 يناير ثم 6 في 20 يناير. تصبح النسبة 40% ثم 100%. |
| Milestone-based • حسب المراحل | Enter unique names, dates and weights totaling 100% within the task. At each due date its weight becomes planned. | أدخل لكل مرحلة اسمًا فريدًا وتاريخًا ووزنًا. يجب أن تجمع أوزان المراحل داخل المهمة إلى 100%. |

A dated quantity plan needs a numerical target. For percentage-only measures select time or milestones. Use whole quantities for devices. Dates stay inside the task period and advance in order. Combine quantities due on the same day. For monthly plans use each month-end. Named milestones may share a date. These schedules drive Planned only. The Measure field determines how actual work is recorded.

تحتاج خطة الكميات إلى مستهدف عددي. عندما تكون طريقة القياس نسبة فقط، اختر الوقت أو المراحل. استخدم أعدادًا صحيحة للأجهزة ورتب التواريخ ضمن فترة المهمة. اجمع كميات اليوم الواحد في صف واحد. للخطة الشهرية اختر نهاية كل شهر. يمكن أن تتزامن عدة مراحل مختلفة. طريقة التخطيط تحدد المخطط فقط، وطريقة القياس تحدد كيفية تسجيل التنفيذ الفعلي.

## Five stages, ten devices | خمس مراحل لعشرة أجهزة

For a staged installation, keep the same **Contract line** selected for all five tasks. Use **Measure → Devices** and **Target 10** on each task. In **Device task role**, choose **Internal stage** for the first four and **Contract delivery** for handover. The task weight is its share of overall progress. A device task always needs a contract line. Each internal stage can verify the same devices. Delivery targets must add up to the contract quantity. You can deliver four and then six devices against a single delivery task.

اختر بند العقد نفسه للمهام الخمس. اختر **أجهزة** و**المستهدف 10** لكل مهمة. من **دور مهمة الأجهزة** حدد **مرحلة داخلية** للأعمال الأربع الأولى و**تسليم تعاقدي** للتسليم النهائي. تتطلب متابعة الأجهزة اختيار بند عقد حتى للمراحل الداخلية. يساوي مجموع مستهدفات التسليم كمية البند. يمكن تسليم أربعة أجهزة ثم ستة ضمن مهمة تسليم واحدة. وزن المهمة هو نصيبها من الإنجاز الكلي.

| Task • المهمة | Method • الطريقة | Weight • الوزن | Planned on Jan 15 • المخطط | Contribution • المساهمة |
|---|---|---:|---:|---:|
| Site preparation • تجهيز الموقع | Time | 20% | 100% | 20% |
| Mechanical installation • تركيب الهيكل الميكانيكي | Quantity | 35% | 40% | 14% |
| Electrical work • التوصيلات الكهربائية | Time | 20% | 50% | 10% |
| Testing • الاختبارات والتشغيل | Milestone | 15% | 30% | 4.5% |
| Handover • التسليم النهائي | Quantity | 10% | 0% | 0% |

The project combines all five weights. The commercial line measures delivery only. On January 27 the overall plan reaches 94% while delivery reaches 40%. No invoice or journal follows from scheduling. Each stage can verify a registered device once. Only delivery uses installation evidence and customer acceptance for the contract. Stages do not impose a mandatory execution order.

يجمع المشروع أوزان المهام الخمس. يقيس بند العقد التسليم فقط. في 27 يناير يصل المخطط العام إلى 94% والتسليم إلى 40%. لا ينتج عن التخطيط قيد أو فاتورة. يمكن تأكيد الجهاز المسجل مرة واحدة في كل مرحلة. يقتصر احتساب التنفيذ التعاقدي وقبول العميل على التسليم. لا يفرض النظام ترتيبًا إلزاميًا لتنفيذ المراحل.

## Approval and signature | الاعتماد والتوقيع

Review weights, delivery targets and line values in the draft. Each contract's lines must add up to its full value. Resolve any differences using the actual agreement. **Approve plan** locks the work items. On an active project, an admin can approve the applicable **Line rules** version. For an agreed advance, choose **Billing → Billing trigger → Contract signature**, check the agreed amount or percentage, revenue policy, accounts and effective date, then **Save draft version → Approve version**. The advance template starts at 100%. Check this against the agreement.

Record an actual signature from **Contracts → contract line → Record signature**. Enter the date, reference and evidence, then select **Save draft → Progress and acceptance → Submit for review → Approve event**. The signature date must be on or after cutover. Check **Financial proposals** for an existing proposal. If needed, select the line and date, **Preview amounts**, and review before **Create proposals**. Creating and completing an invoice are separate actions.

راجع الأوزان ومستهدفات التسليم وقيم البنود أثناء إعداد المسودة. يجب أن يساوي مجموع قيم البنود قيمة كل عقد. ارجع إلى الاتفاق الفعلي لمعالجة أي فرق. يقفل **اعتماد الخطة** عناصر العمل. بعد التفعيل يستطيع المسؤول اعتماد نسخة قواعد البند. إذا نص الاتفاق على دفعة عند التوقيع، اختر **الفوترة ← شرط الفوترة ← توقيع العقد**. راجع القيمة أو النسبة وسياسة الإيراد والحسابات وتاريخ السريان ثم اختر **حفظ نسخة مسودة ← اعتماد النسخة**. يبدأ قالب الفوترة المسبقة بنسبة 100%، فراجع النسبة المتفق عليها.

سجّل التوقيع الفعلي من **العقود ← بند العقد ← تسجيل التوقيع**. أدخل التاريخ والمرجع والدليل، ثم اختر **حفظ المسودة ← الإنجاز والقبول ← إرسال للمراجعة ← اعتماد الواقعة**. يجب ألا يسبق تاريخ التوقيع تاريخ بدء العمل على النظام. راجع **المقترحات المالية** أولاً. إذا لزم الأمر، حدد البند والتاريخ، واختر **معاينة المبالغ** ثم راجعها قبل **إنشاء المقترحات**. إنشاء الفاتورة وإكمالها خطوتان منفصلتان.

## Deployment notes

After Projects and draft links through `20261217001600`, install `20261218000000_project_task_plans.sql` for the three planning methods. The separate portfolio integration in `20261218000800_project_planning.sql` needs the seven PPM migrations. Skip both planning files on older practice databases that already received the combined migration. Check for the existing `project_load_before_planning` function first. The application enables the controls only when the database advertises planning version 1. Existing tasks default to elapsed time. Explicit schedules spread monetary planned value over the task's original budget. Time-based tasks retain the existing monthly budget calculation for planned value. Earned value continues to depend on approved progress.

The local practice server uses `projects_demo.cjs --practice` with the separate synthetic training metadata. From the lab directory run `project_planning_demo.cjs` via Node to initialize the optional draft on unused K2. The helper verifies the loopback database and test fixture. It leaves existing links and projects intact. The completed example and live database are separate.
