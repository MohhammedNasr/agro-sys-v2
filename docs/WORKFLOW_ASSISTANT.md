# Ask AgroNova · اسأل أجرونوفا

Open the document you are working on and select **Ask AgroNova** in the header. Select **What is missing?** or type a question in English or Arabic. On a wide screen you can keep the assistant open while editing. Refresh the business screen to pick up changes made by colleagues.

افتح المستند الذي تعمل عليه ثم اختر **اسأل أجرونوفا** من أعلى الشاشة. اختر **ما الخطوة الناقصة؟** أو اكتب سؤالك بالعربية أو الإنجليزية. على الشاشات الكبيرة يمكنك ترك المساعد مفتوحاً أثناء التعديل. حدّث شاشة العمل للاطلاع على تعديلات الزملاء.

| Try this | جرّب هذا | What to expect · النتيجة |
| --- | --- | --- |
| What is missing? | ما الخطوة الناقصة؟ | The next check available for this screen · الخطوة التي يمكن التحقق منها في الشاشة الحالية |
| Where is Purchase orders? | أين أوامر الشراء؟ | A matching path in the current user's Home menu · مسار مطابق ضمن قائمة المستخدم في الصفحة الرئيسية |
| How do I submit a supplier invoice? | كيف أرسل فاتورة المورد للاعتماد؟ | The submission process and who approves it · خطوات الإرسال ومن يعتمدها |
| How do I complete an AR invoice? | كيف أكمل فاتورة العميل؟ | Different routes for project and manual invoices · مسار الإكمال حسب مصدر الفاتورة |
| How do I allocate project costs? | كيف أوزع تكاليف المشروع؟ | Where to allocate a supplier invoice · أين توزع تكلفة فاتورة المورد |

The assistant cannot approve, post, edit records or confirm the status of a document by number. The application checks final eligibility on the server. If the assistant cannot verify an answer, check the on-screen message or ask the responsible administrator.

لا يعتمد المساعد المستندات ولا يرحّل القيود ولا يغيّر السجلات ولا يؤكد حالة مستند من رقمه. يتحقق النظام من الأهلية النهائية على الخادم. إذا تعذّر تأكيد الإجابة فراجع الرسالة الظاهرة في الشاشة أو ارجع إلى المسؤول المختص.

## Maintaining the assistant

- The panel reads a small snapshot after each rendered frame while open and again when the user sends a question. A changed snapshot clears stale replies. A failed read must return an unknown state. Keep snapshot readers synchronous, read-only and free of I/O.
- Finance guidance reuses the AP, AR, GL and procurement form checks. Project guidance reads the selected project, tab, user permissions and current selections. Home lookup reads the current app finder on request. New menu entries become searchable through that finder.
- Intent matching uses an on-device bilingual TF-IDF model and reviewed answers. Queries and turns stay in memory while the panel is mounted. The assistant has no server-side model, background database subscription or access to external records.
- For a new workflow, expose its next check from the same validation or eligibility logic as the screen. If no reliable check exists, leave the step null. Only add procedural answers after checking both language versions, permissions and the actual navigation path. New business rules and new instructions require review and a new build.
- Run `flutter test` after changes. Include cases for invalid and corrected inputs, draft and approved states, changed record or language, missing access, menu removal and ambiguous questions. See `test/workflow_assistant_test.dart` and the finance, project and shell widget tests.
