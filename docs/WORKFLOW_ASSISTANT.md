# Ask AgroNova · اسأل أجرونوفا

Open the document you are working on and select **Ask AgroNova** in the header. Search in English or Arabic by task or field name. Try “office chairs” or “barcode”. On Home, use an **Open** result to launch the matching app. In a form, ask **What is missing?** to check the current inputs. On a wide screen you can keep the assistant open while editing. Refresh the business screen to pick up changes made by colleagues.

افتح المستند الذي تعمل عليه ثم اختر **اسأل أجرونوفا** من أعلى الشاشة. اكتب اسم المهمة أو الحقل مثل «كرسي» أو «باركود». في الرئيسية اختر «فتح» للانتقال إلى التطبيق. داخل النموذج اسأل «ناقص إيه؟» لمراجعة الحقول. على الشاشات الكبيرة يمكنك ترك المساعد مفتوحاً أثناء التعديل. حدّث شاشة العمل للاطلاع على تعديلات الزملاء.

| Try this | جرّب هذا | What to expect · النتيجة |
| --- | --- | --- |
| What is missing? | ما الخطوة الناقصة؟ | The next check available for this screen · الخطوة التي يمكن التحقق منها في الشاشة الحالية |
| Where is Purchase orders? | أين أوامر الشراء؟ | A matching path in the current user's Home menu · مسار مطابق ضمن قائمة المستخدم في الصفحة الرئيسية |
| Where do I register a laptop? | فين أسجّل كرسي أو لابتوب؟ | Assets → Asset register · الأصول ← سجل الأصول |
| How does Accounting complete an asset? | كيف تستكمل الحسابات بيانات الأصل؟ | Choose Accounting on the same row · اختر «المحاسبة» في نفس صف الأصل |
| Should I use Assets or Inventory? | أسجّل الصنف في الأصول ولا المخزون؟ | Equipment in Assets, supplies in Inventory · الأجهزة في «الأصول» والمستهلكات في «المخزون» |
| How do I generate an SKU? | إزاي أعمل كود للصنف؟ | In Add item choose Generate SKU · في إضافة صنف اضغط إنشاء كود |
| Who approves it? | مين بيعتمده؟ | Managers save directly. Entry-only users submit for review · مدير المخزن يحفظ مباشرة، وحساب الإدخال يرسل للمراجعة |
| How do I submit a supplier invoice? | كيف أرسل فاتورة المورد للاعتماد؟ | The submission process and who approves it · خطوات الإرسال ومن يعتمدها |
| How do I complete an AR invoice? | كيف أكمل فاتورة العميل؟ | Different routes for project and manual invoices · مسار الإكمال حسب مصدر الفاتورة |
| How do I allocate project costs? | كيف أوزع تكاليف المشروع؟ | Where to allocate a supplier invoice · أين توزع تكلفة فاتورة المورد |

The guide uses reviewed instructions, visible form checks and the current menu. It runs locally. Check the record itself for a document’s status. The application checks eligibility on the server when you submit.

لا يعتمد المساعد المستندات ولا يرحّل القيود ولا يغيّر السجلات ولا يؤكد حالة مستند من رقمه. يتحقق النظام من الأهلية النهائية على الخادم. إذا تعذّر تأكيد الإجابة فراجع الرسالة الظاهرة في الشاشة أو ارجع إلى المسؤول المختص.

## Inventory and asset help

Share [inventory videos](https://agro-sys-v2.vercel.app/help/inventory) or
[asset videos](https://agro-sys-v2.vercel.app/help/assets). Both links require sign-in.
Ask AgroNova matches the same video catalog filtered by the employee’s access.
Try «فين باقي الأصناف؟», «فين سعر الشراء؟», «إزاي أطبع باركود؟» or «تصدير CSV».
The register shows up to 20 rows per page. After searching or filtering, select
**Export CSV** and choose between matching rows and all authorized rows. Both options include every applicable page. The warehouse manager enters the purchase price on the [asset record](https://agro-sys-v2.vercel.app/assets).
An authorized accountant completes that record. The manager’s access to purchase
prices does not include books, depreciation, posting or financial reports.

## Maintaining the assistant

- The panel reads a small snapshot after each rendered frame while open and again when the user sends a question. Keep the conversation as the user fixes fields. Clear it when the screen, scope or language changes. A failed read must return an unknown state. Keep snapshot readers synchronous, read-only and free of I/O.
- Finance guidance reuses the AP, AR, GL and procurement form checks. Project guidance reads the selected project, tab, user permissions and current selections. Home lookup reads the current app finder on request. New menu entries become searchable through that finder.
- Intent matching combines precise bilingual examples with ranked terms, partial words, spelling variants and the preceding topic. The topic catalog lives in `lib/core/guide_content.dart`. Search results can open a matching task from the active Home menu. Queries and turns stay in memory while the panel is mounted. The assistant has no server-side model, background database subscription or access to external records.
- For a new workflow, expose its next check from the same validation or eligibility logic as the screen. If no reliable check exists, leave the step null. Only add procedural answers after checking both language versions, permissions and the actual navigation path. New business rules and new instructions require review and a new build.
- Run `flutter test` after changes. Include cases for invalid and corrected inputs, draft and approved states, changed record or language, missing access, menu removal and ambiguous questions. See `test/workflow_assistant_test.dart` and the finance, project and shell widget tests.
