import 'dart:math' as math;
import '../l10n/language.dart';

part 'guide_content.dart';
part 'guide_search.dart';

const _equipmentNames =
    'computer computers pc pcs laptop laptops monitor desk desks table tables chair chairs furniture '
    'كمبيوتر حاسب لابتوب لاب توب شاشة مكاتب مكتب ترابيزة طاولة طاولات كراسي كرسي أثاث';
const companyAssetKeywords =
    '$_equipmentNames office equipment company assets fixed assets أجهزة أصول الشركة الأصول الثابتة';

/// A read-only projection of a screen. Keep user-entered data, server messages
/// and financial amounts out of this type. Scope only invalidates old turns.
typedef GuideSnapshot = ({
  String screen,
  String? step,
  GuideTopic? topic,
  Object? scope,
  bool suggestCheck,
});

GuideSnapshot guide(
  String screen, {
  String? step,
  GuideTopic? topic,
  Object? scope,
  bool suggestCheck = true,
}) => (
  screen: screen,
  step: step,
  topic: topic,
  scope: scope,
  suggestCheck: suggestCheck,
);

enum GuideTopic {
  next,
  supplier,
  order,
  receipt,
  apInvoice,
  arInvoice,
  balances,
  signature,
  work,
  plan,
  budget,
  proposal,
  recognition,
  costs,
  periods,
  journal,
  assets,
  banks,
  reconciliation,
  inventoryItem,
  inventoryChoices,
  registerSearch,
  registerExport,
  registerEdit,
  registerDescription,
  registerDelete,
  labelPrint,
  assetQuantity,
  assetSpecs,
  purchasePrice,
  warehouse,
  stockTransfer,
  stockReceipt,
  stockIssue,
  companyAssets,
  assetOrStock,
  assetAccounting,
  assetPosting,
  assetBook,
  assetMove,
  repairs,
  sku,
  barcode,
  itemApproval,
  opening,
  tracking,
  custody,
  counts,
  stockAsset,
  company,
  employees,
  permissions,
  workers,
  housing,
  attendance,
  device,
  contracts,
  goals,
  pivot,
  transport,
  installation,
  handover,
  certificate,
  followups,
  reports,
  settings,
  financeSetup,
  trialBalance,
  exchange,
  requisition,
  search,
  home;

  String get question => switch (this) {
    next => bi('What is missing?', 'ما الخطوة الناقصة؟'),
    supplier => bi('Can I suggest a supplier?', 'هل يمكنني اقتراح مورد؟'),
    order => bi('How do I create a purchase order?', 'كيف أنشئ أمر شراء؟'),
    receipt => bi('How do I receive an order?', 'كيف أستلم أمر الشراء؟'),
    apInvoice => bi(
      'How do I submit a supplier invoice?',
      'كيف أرسل فاتورة المورد للاعتماد؟',
    ),
    arInvoice => bi(
      'How do I complete an AR invoice?',
      'كيف أكمل فاتورة العميل؟',
    ),
    balances => bi('Where are the invoice balances?', 'أين أرصدة الفاتورة؟'),
    signature => bi(
      'How do I record a contract signature?',
      'كيف أسجل توقيع العقد؟',
    ),
    work => bi('How do I record work?', 'كيف أسجل التنفيذ؟'),
    plan => bi(
      'What do I check before plan approval?',
      'ماذا أراجع قبل اعتماد الخطة؟',
    ),
    budget => bi('How do I set a task budget?', 'كيف أحدد موازنة المهمة؟'),
    proposal => bi('How do I bill a project?', 'كيف أفوتر المشروع؟'),
    recognition => bi(
      'How do I recognize project revenue?',
      'كيف أثبت إيراد المشروع؟',
    ),
    costs => bi('How do I allocate project costs?', 'كيف أوزع تكاليف المشروع؟'),
    periods => bi('Where do I open a period?', 'أين أفتح الفترة؟'),
    journal => bi('How do I check a journal?', 'كيف أراجع القيد؟'),
    assets => bi('How do I transfer an asset receipt?', 'كيف أنقل استلام أصل؟'),
    banks => bi('How do I set up a bank account?', 'كيف أنشئ حساباً بنكياً؟'),
    reconciliation => bi(
      'How do I reconcile a statement?',
      'كيف أطابق كشف البنك؟',
    ),
    inventoryItem => bi(
      'How do I add an inventory item?',
      'كيف أضيف صنفاً للمخزون؟',
    ),
    inventoryChoices => bi(
      'How do I add a unit or category?',
      'كيف أضيف تصنيف أو وحدة صرف؟',
    ),
    warehouse => bi('How do I create a warehouse?', 'كيف أنشئ مخزناً؟'),
    stockTransfer => bi('How do I transfer stock?', 'كيف أحوّل المخزون؟'),
    stockReceipt => bi('How do I receive stock?', 'كيف أستلم صنفاً؟'),
    stockIssue => bi('How do I issue stock?', 'كيف أصرف صنفاً؟'),
    home => bi('How do I return home?', 'كيف أعود للرئيسية؟'),
    _ => _articles[this]!.question,
  };

  // Only instructions with a supported route in this release. A topic never
  // asserts that a particular document exists, qualifies or has been posted.
  String? get instructions => switch (this) {
    next => null,
    supplier => bi(
      'In Procurement → Purchase requisitions, enter a supplier name or use Find supplier. You may leave it blank. The buyer must confirm a supplier on the order.',
      'في المشتريات ← طلبات الشراء، اكتب اسم المورد أو استخدم «بحث عن مورد». يمكنك تركه فارغاً. يجب تحديد المورد في أمر الشراء.',
    ),
    order => bi(
      'An administrator opens Purchase requisitions and chooses Create order on an open request. Confirm the supplier and receipt accrual account, then save.',
      'يفتح المسؤول طلبات الشراء ويختار «إنشاء أمر شراء» لطلب مفتوح. راجع المورد وحساب استحقاق الاستلام ثم احفظ.',
    ),
    receipt => bi(
      'In Purchase orders, an administrator chooses Receive order on an open order. Enter the actual quantity and date. Saving creates a draft journal in Receipt accounting.',
      'في أوامر الشراء يختار المسؤول «استلام أمر الشراء» لأمر مفتوح. أدخل الكمية المستلمة والتاريخ. ينشئ الحفظ مسودة قيد في محاسبة الاستلام.',
    ),
    apInvoice => bi(
      'In AP → Invoices, choose an active supplier, complete the header and distributions, then check the total including tax. Choose Invoice Actions → Save and review, then submit for approval. Administrator approval creates a draft journal.',
      'في حسابات الموردين ← الفواتير اختر مورداً نشطاً وأكمل بيانات الفاتورة والتوزيعات وراجع الإجمالي شامل الضريبة. اختر «إجراءات الفاتورة» ثم «حفظ ومراجعة» وأرسلها للاعتماد. اعتماد المسؤول ينشئ مسودة قيد.',
    ),
    arInvoice => bi(
      'Open the invoice in AR → Billing and check Source. For Project Module drafts, an administrator chooses Complete invoice in Projects → Financial proposals. For a manual draft, an administrator can complete the transaction in AR.',
      'افتح الفاتورة في حسابات العملاء ← الفوترة وراجع المصدر. يُكمل المسؤول مسودة وحدة المشاريع من المشاريع ← المقترحات المالية ← إكمال الفاتورة. يمكن للمسؤول إكمال المسودة اليدوية من حسابات العملاء.',
    ),
    balances => bi(
      'Open the AR invoice in Billing. Choose Actions → View Balance Details for outstanding amounts, or View Accounting for related entries.',
      'افتح فاتورة العميل من الفوترة. اختر الإجراءات ← عرض تفاصيل الأرصدة للمبالغ المتبقية أو عرض القيود المحاسبية للقيود المرتبطة.',
    ),
    signature => bi(
      'On an active project, open Contracts → the contract line → Record signature. Save the event with evidence. In Progress and acceptance, submit the draft for review. An administrator reviews the event. Billing depends on the approved line rules.',
      'في مشروع نشط افتح العقود ← بند العقد ← تسجيل التوقيع. احفظ الواقعة مع الإثبات. من الإنجاز والقبول أرسل المسودة للمراجعة. يراجع المسؤول الواقعة. تتوقف الفوترة على قواعد البند المعتمدة.',
    ),
    work => bi(
      'On an active project, open Work breakdown and choose Record work on a task. Submit the event in Progress and acceptance for administrator review. Record client acceptance on a delivery task. Verifying an internal stage does not count as client acceptance.',
      'في مشروع نشط افتح شجرة العمل واختر «تسجيل التنفيذ» على المهمة. أرسل الواقعة من الإنجاز والقبول لمراجعة المسؤول. سجّل قبول العميل على مهمة التسليم. التحقق من مرحلة داخلية لا يُحتسب قبولاً من العميل.',
    ),
    proposal => bi(
      'Check the approved billing rule and its event. In Financial proposals, choose the contract line and date, then Preview amounts. If eligible, choose Create proposals → Review proposal → Create invoice draft. Check AR → Billing for source Project Module.',
      'راجع قاعدة الفوترة المعتمدة والواقعة المطلوبة. في المقترحات المالية اختر البند والتاريخ ثم معاينة المبالغ. عند الاستحقاق اختر إنشاء المقترحات ← مراجعة المقترح ← إنشاء مسودة فاتورة. راجع مصدر «وحدة المشاريع» في حسابات العملاء ← الفوترة.',
    ),
    recognition => bi(
      'Review the approved revenue rule and its evidence for the selected line. In Financial proposals, preview amounts for the date. If eligible, create and review the revenue proposal. Confirming recognition creates a draft journal. Check its posting separately.',
      'راجع قاعدة الإيراد المعتمدة وإثباتها للبند. في المقترحات المالية عاين المبالغ حتى التاريخ المختار. عند الاستحقاق أنشئ مقترح الإيراد وراجعه. تأكيد الإثبات ينشئ مسودة قيد. راجع الترحيل بشكل منفصل.',
    ),
    plan => bi(
      'Check billing details and compare the total of contract lines with the contract value. In Work breakdown, check weights, targets and delivery quantities. Internal stages track work separately from contract deliveries.',
      'راجع بيانات الفوترة وطابق إجمالي البنود مع قيمة العقد. في شجرة العمل راجع الأوزان والمستهدفات وكميات التسليم. تُتابع المراحل الداخلية منفصلة عن التسليم التعاقدي.',
    ),
    budget => bi(
      'Open Costs and planning → Plan task budgets. Choose the month and enter the full monthly budget for each task you want to change. Review it, then save as an administrator or send for approval.',
      'افتح التكاليف والتخطيط ← تخطيط موازنات المهام. اختر الشهر وأدخل الموازنة الشهرية الكاملة لكل مهمة ترغب في تعديلها. راجعها ثم احفظها كمسؤول أو أرسلها للاعتماد.',
    ),
    costs => bi(
      'Choose the project segment on the AP distribution. After invoice approval, an administrator can use Costs and planning → Add cost → Supplier invoice. Check the business unit, project and available amount before allocating the line to a task.',
      'اختر مقطع المشروع في توزيع فاتورة المورد. بعد اعتماد الفاتورة يختار المسؤول التكاليف والتخطيط ← إضافة تكلفة ← فاتورة مورد. راجع وحدة الأعمال والمشروع والمبلغ المتاح قبل توزيع السطر على المهمة.',
    ),
    periods => bi(
      'Use Accounting periods for the relevant module. Check the module and month before opening it. Period changes require administrator access.',
      'افتح الفترات المحاسبية للوحدة المعنية وراجع الوحدة والشهر قبل الفتح. تغيير الفترة يتطلب صلاحية المسؤول.',
    ),
    journal => bi(
      'In GL, open journal review and filter by source and status. Open the journal and compare debit, credit and accounting date. A draft awaits final posting.',
      'افتح مراجعة القيود في الأستاذ العام وحدد المصدر والحالة. افتح القيد وراجع المدين والدائن والتاريخ. المسودة تنتظر الترحيل النهائي.',
    ),
    assets => bi(
      'Check that the order line type is Asset. In Receipt accounting, review the journal. After final posting, choose Transfer to Mass Additions. In Assets → Prepare source lines, complete the receipt line without adding the equipment again.',
      'تحقق من أن نوع سطر الأمر «أصل». راجع القيد في «محاسبة الاستلام». بعد الترحيل النهائي اختر «نقل إلى الإضافات المجمعة». من «الأصول» ← «إعداد سطور المصدر» أكمل سطر الاستلام دون تسجيل الأصل مرة أخرى.',
    ),
    banks => bi(
      'In Cash Management → Bank Creation, create the bank, then the branch, then its account. Check the business unit and cash account.',
      'في إدارة النقدية ← إنشاء البنوك أنشئ البنك ثم الفرع ثم الحساب. راجع وحدة الأعمال وحساب النقدية.',
    ),
    reconciliation => bi(
      'Open Bank Statement and Reconciliation. Select the account and statement. For manual matching, compare the open line with a posted line for the same bank and signed amount.',
      'افتح كشوف البنك والمطابقة البنكية وحدد الحساب والكشف. للمطابقة اليدوية قارن السطر المفتوح بسطر مرحّل لنفس البنك والمبلغ والإشارة.',
    ),
    inventoryItem => bi(
      'Open Inventory → Item register → Add item. Enter a unique SKU or select Generate SKU. Add the name and category. Use Description for any extra details. Warehouse managers and company admins can enter the unit purchase price in Basic details and save directly. For stock use Receive or Opening balance.',
      'افتح «المخزون» ← «سجل الأصناف» واضغط «إضافة صنف». اكتب الاسم واختر التصنيف. اكتب كود خاص بالصنف أو اضغط «إنشاء كود». لو عندك تفاصيل إضافية اكتبها في «وصف». سعر شراء الوحدة موجود في البيانات الأساسية لمدير المخزن ومسؤول الشركة. أكمل بيانات الشراء من «السعر والفاتورة» ثم احفظ. لإضافة الكمية للمخزن سجّل «استلام» أو «رصيد أول المدة».',
    ),
    inventoryChoices => bi(
      'Search Category or Issue unit. Select a match, or type a new value and select Add to list to reuse it. Pick the type to see its specifications.',
      'اضغط على «التصنيف» لعرض القائمة. اكتب جزءًا من الاسم للبحث. لإضافة تصنيف جديد، اكتب اسمه واضغط «إضافة للقائمة». حدد النوع لعرض مواصفاته.',
    ),
    warehouse => bi(
      'An administrator opens Inventory → Warehouses → Create warehouse. Enter code, name, address and business unit. Save the draft, check Assign access and the inventory period, then use Change status to activate the warehouse.',
      'يفتح المسؤول المخزون ← إدارة المخازن ← إنشاء مخزن. أدخل الرمز والاسم والعنوان ووحدة الأعمال. احفظ المسودة وراجع الصلاحيات وفترة المخزون ثم اختر «تغيير الحالة» لتفعيل المخزن.',
    ),
    stockTransfer => bi(
      'Enable the item in both warehouses in the same legal entity. Request a transfer from the source, specify the bins and quantity, and submit for review. After approval, confirm picking and ship. A different employee records the quantity received at the destination.',
      'فعّل الصنف في المخزنين داخل نفس الكيان القانوني. اطلب التحويل من المخزن المصدر وحدد مواقع التخزين والكمية وأرسل الطلب للمراجعة. بعد الاعتماد أكّد التجهيز والشحن. يسجل موظف آخر الكمية المستلمة في المخزن المستلم.',
    ),
    stockReceipt => bi(
      'In My warehouse → Stock, choose Receive and an approved item. Select a bin and, for purchased stock, an open purchase order. Check the lot or serial if tracked, actual quantity, date and reference. Review the receipt in Transactions.',
      'من أصناف المخزن ← الأرصدة اختر «استلام» ثم صنفاً معتمداً. حدد موقع التخزين وأمر شراء مفتوحاً للمخزون المشترى. راجع رقم الدفعة أو الرقم المسلسل عند التتبع والكمية المستلمة والتاريخ والمرجع. تابع الاستلام في المستندات.',
    ),
    stockIssue => bi(
      'In My warehouse → Stock, select the item and the issue purpose. Choose the source bin, check available units and enter the quantity, date, reference and reason. For a project issue choose the project and task. Review the result in Transactions.',
      'من أصناف المخزن ← الأرصدة اختر الصنف وغرض الصرف. حدد موقع المصدر وراجع المتاح وأدخل الكمية والتاريخ والمرجع والسبب. للصرف على مشروع حدد المشروع والمهمة. راجع النتيجة في المستندات.',
    ),
    home => bi(
      'Select the AgroNova name or leaf at the top. Save unfinished changes before leaving.',
      'اضغط اسم AgroNova أو رمز الورقة بالأعلى. احفظ التعديلات قبل المغادرة.',
    ),
    _ => _articles[this]!.answer,
  };
}

/// Bilingual nearest-neighbour intent model. Train a small TF-IDF index from
/// reviewed examples on the device. No network, generative output or logging.
class WorkflowAssistant {
  static const _examples = <GuideTopic, String>{
    GuideTopic.next:
        'what is missing|what step is missing|which steps are missing|what fields are missing|what is missing here|what is still missing|missing step|missing steps|what is the next step|next|what next|what do i do next|what should i do next|what should i do|what do i need to do|help me here|help|check this form|what am i missing|why cant i save|why can t i save|ما الخطوة الناقصة|ما الناقص|ما الخطوة التالية|الخطوة التالية|ما الذي ينقصني|ايه ناقص|ناقص ايه|ايه اللي ناقص|ايه الخطوة الجاية|اعمل ايه|اعمل ايه بعد كده|ليه مش عارف احفظ',
    GuideTopic.supplier:
        'suggest a supplier|optional supplier|supplier on requisition|add supplier to purchase requisition|can i suggest a supplier|supplier on pr|المورد اختياري|اقتراح مورد|المورد في طلب الشراء|هل يمكنني اقتراح مورد|اضافة مورد لطلب الشراء',
    GuideTopic.order:
        'create purchase order|create po|convert pr to po|create an order from a requisition|انشئ امر شراء|تحويل الطلب لامر شراء|انشاء امر شراء',
    GuideTopic.receipt:
        'receive a purchase order|receive an order|receive po|استلم امر الشراء|استلام امر شراء',
    GuideTopic.apInvoice:
        'submit supplier invoice|submit a supplier invoice|approve ap invoice|create supplier invoice|save supplier invoice|ap invoice approval|ارسل فاتورة المورد للاعتماد|اعتماد فاتورة مورد|انشاء فاتورة مورد|تقديم فاتورة المورد',
    GuideTopic.arInvoice:
        'complete an ar invoice|complete customer invoice|complete project invoice|complete an invoice from projects|اكمل فاتورة العميل|اكمال فاتورة المشروع|اكمال فاتورة عميل',
    GuideTopic.balances:
        'invoice balances|view invoice balance|view invoice journals|view ar invoice accounting|ارصدة الفاتورة|عرض رصيد الفاتورة|قيود الفاتورة',
    GuideTopic.signature:
        'record contract signature|contract signed|contract is signed|record a contract signature|approve contract signature|sign contract|اسجل توقيع العقد|توقيع العقد|العقد اتوقع|اعتماد توقيع العقد',
    GuideTopic.work:
        'record work|record acceptance|record progress|project progress|client acceptance|verify internal stage|اسجل التنفيذ|تسجيل التنفيذ|تسجيل القبول|قبول العميل|مرحلة داخلية',
    GuideTopic.plan:
        'what do i check before plan approval|approve plan|approve project plan|why can t i approve plan|ماذا اراجع قبل اعتماد الخطة|اعتماد الخطة|اعتماد خطة المشروع',
    GuideTopic.budget:
        'set a task budget|set project budget|create task budget|plan task budgets|task budget|احدد موازنة المهمة|موازنة المهمة|تخطيط موازنات المهام',
    GuideTopic.proposal:
        'bill a project|project billing|invoice from project|create project invoice|create invoice draft from project|create financial proposal|financial proposals|افوتر المشروع|فوترة المشروع|فاتورة من المشروع|المقترحات المالية|انشاء فاتورة مشروع',
    GuideTopic.recognition:
        'recognize project revenue|project revenue recognition|recognise project revenue|recognize revenue|recognition of project revenue|اثبت ايراد المشروع|اثبات ايراد المشروع|الاعتراف بايراد المشروع|اثبات الايراد',
    GuideTopic.costs:
        'allocate project costs|allocate ap invoice to project|project cost allocation|allocate supplier invoice to task|اوزع تكاليف المشروع|توزيع تكاليف المشروع|تحميل فاتورة المورد على المشروع',
    GuideTopic.periods:
        'open a period|open accounting period|open gl period|open ar period|open ap period|open periods|افتح الفترة|فتح فترة محاسبية|فتح الفترات',
    GuideTopic.journal:
        'check a journal|review journal entries|review gl journal|journal status filter|اراجع القيد|مراجعة القيود',
    GuideTopic.assets:
        'transfer asset receipt|transfer an asset receipt|transfer to mass additions|prepare source lines|انقل استلام اصل|نقل الى الاضافات المجمعة|اعداد سطور المصدر',
    GuideTopic.banks:
        'set up a bank account|create bank account|bank creation|انشئ حسابا بنكيا|انشاء حساب بنكي|انشاء بنك',
    GuideTopic.reconciliation:
        'reconcile a statement|bank reconciliation|match bank statement|اطابق كشف البنك|مطابقة كشف البنك|المطابقة البنكية',
    GuideTopic.inventoryItem:
        'use inventory add item|inventory add item|add inventory item|add item|add new item|create item|add item inventory|add item in inventory|add item to warehouse|create sku|اضافة صنف|اضيف صنف|اضيف صنفا للمخزون|اضيف صنف للمخزون|اضافة صنف جديد|اضيف صنف جديد|اضيف صنف في المخزن',
    GuideTopic.barcode:
        'اعمل باركود للصنف|انشاء باركود|اعمل باركود|create a barcode|generate a barcode',
    GuideTopic.inventoryChoices:
        'add unit or category|add unit|add category|add base unit|create category|new unit|new category|اضيف تصنيف|اضافة تصنيف|اضيف وحدة او فئة|اضيف فئة|اضيف وحدة|اضافة فئة|اضافة وحدة',
    GuideTopic.warehouse:
        'create warehouse|add warehouse|set up warehouse|انشئ مخزنا|انشئ مخزن|انشاء مخزن|اضيف مخزن',
    GuideTopic.stockTransfer:
        'transfer stock|warehouse transfer|transfer between warehouses|transfer inventory|احول المخزون|تحويل بين المخازن|احول بين المخازن',
    GuideTopic.stockReceipt:
        'receive stock|receive inventory|receive item|استلم صنفا|استلم صنف|استلام صنف|استلام المخزون',
    GuideTopic.stockIssue:
        'issue stock|issue to project|issue item|اصرف صنفا|اصرف صنف|صرف صنف|صرف لمشروع',
    GuideTopic.home: 'return home|go home|اعود للرئيسية|ارجع للرئيسية',
  };

  static const _ignore = {
    'how',
    'where',
    'do',
    'to',
    'i',
    'a',
    'the',
    'an',
    'are',
    'can',
    'is',
    'please',
    'my',
    'كيف',
    'اين',
    'ازاي',
    'من',
    'فضلك',
    'لو',
    'سمحت',
  };
  Set<String> _tokens(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll(RegExp('[ً-ْـ]'), '')
      .split(RegExp('[^a-zء-ي0-9٠-٩]+'))
      .where((s) => s.isNotEmpty && !_ignore.contains(s))
      .toSet();

  final _training = <(GuideTopic, Set<String>)>[];
  final _weights = <String, double>{};
  late final _exactQuestion = <String, GuideTopic>{
    for (final topic in GuideTopic.values) topic.question.toLowerCase(): topic,
    for (final entry in _articles.entries) ...{
      entry.value.en.toLowerCase(): entry.key,
      entry.value.ar: entry.key,
    },
  };

  WorkflowAssistant() {
    for (final entry in _examples.entries) {
      for (final text in entry.value.split('|')) {
        final sample = _tokens(text);
        _training.add((entry.key, sample));
        for (final term in sample) {
          _weights[term] = (_weights[term] ?? 0) + 1;
        }
      }
    }
    _weights.updateAll(
      (_, n) => math
          .pow(1 + math.log((_training.length + 1) / (n + 1)), 2)
          .toDouble(),
    );
  }

  double _norm(Set<String> words) =>
      words.fold(0.0, (v, w) => v + _weights[w]!);
  GuideTopic? classify(String question) {
    final exact = _exactQuestion[question.trim().toLowerCase()];
    if (exact != null) return exact;
    if (RegExp(
      r'^(is (my|this|the) |has |did |was |هل تم|هل تمّت)',
      caseSensitive: false,
    ).hasMatch(question.trim())) {
      return null;
    }
    if (question.length > 240 || RegExp(r'[0-9٠-٩@/=:]').hasMatch(question)) {
      return null;
    }
    final words = _tokens(question);
    // An unknown term can change the meaning (e.g. reversal vs approval).
    if (words.isEmpty || words.any((w) => !_weights.containsKey(w))) {
      return null;
    }
    final scores = <GuideTopic, double>{};
    for (final (topic, example) in _training) {
      if (!example.containsAll(words)) continue;
      final score = math.sqrt(_norm(words) / _norm(example));
      scores[topic] = math.max(scores[topic] ?? 0, score);
    }
    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.isEmpty ||
        sorted.first.value < .91 ||
        sorted.length > 1 && sorted.first.value - sorted[1].value < .12) {
      return null;
    }
    return sorted.first.key;
  }

  // Exact lookup uses the current user's real app finder, including newly
  // registered actions. Unknown names never fall back to a guessed location.
  String? locate(String query, Iterable<(String, String)> entries) {
    String clean(String v) => v
        .toLowerCase()
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll(RegExp('[ً-ْـ؟?]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final name = clean(query).replaceFirst(
      RegExp(
        r'^(where (can i find|do i find|is)|how do i open|find|اين اجد|اين|فين) (the )?',
      ),
      '',
    );
    if (name.isEmpty) return null;
    final matches = {
      for (final (area, label) in entries)
        if (clean(label) == name || clean('$area $label') == name)
          bi('$area → $label', '$area ← $label'),
    };
    if (matches.isEmpty) return null;
    return matches.join('\n');
  }

  String answer(GuideTopic? topic, GuideSnapshot snapshot) =>
      (topic == GuideTopic.next ? snapshot.step : topic?.instructions) ??
      bi(
        'I can’t verify that here. Open the relevant form and ask “What is missing?” or check with your administrator before proceeding.',
        'لا أستطيع التحقق من ذلك هنا. افتح النموذج المعني واسأل «ما الخطوة الناقصة؟» أو راجع المسؤول قبل المتابعة.',
      );
}
