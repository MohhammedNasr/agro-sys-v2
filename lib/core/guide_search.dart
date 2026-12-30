part of 'workflow_assistant.dart';

typedef GuideReply = ({
  GuideTopic? topic,
  String text,
  List<GuideTopic> choices,
});
typedef GuideMatch = ({GuideTopic topic, double score});

const _related = <GuideTopic, List<GuideTopic>>{
  GuideTopic.registerSearch: [
    GuideTopic.registerEdit,
    GuideTopic.registerExport,
    GuideTopic.labelPrint,
  ],
  GuideTopic.registerExport: [
    GuideTopic.registerSearch,
    GuideTopic.registerEdit,
  ],
  GuideTopic.registerDelete: [
    GuideTopic.registerEdit,
    GuideTopic.registerSearch,
  ],
  GuideTopic.registerDescription: [
    GuideTopic.registerEdit,
    GuideTopic.registerExport,
  ],
  GuideTopic.registerEdit: [
    GuideTopic.registerDescription,
    GuideTopic.registerDelete,
    GuideTopic.purchasePrice,
    GuideTopic.registerSearch,
    GuideTopic.labelPrint,
  ],
  GuideTopic.purchasePrice: [
    GuideTopic.registerEdit,
    GuideTopic.stockReceipt,
    GuideTopic.registerExport,
  ],
  GuideTopic.labelPrint: [
    GuideTopic.barcode,
    GuideTopic.registerSearch,
    GuideTopic.companyAssets,
  ],
  GuideTopic.assetSpecs: [
    GuideTopic.companyAssets,
    GuideTopic.purchasePrice,
    GuideTopic.registerEdit,
  ],
  GuideTopic.inventoryItem: [
    GuideTopic.sku,
    GuideTopic.barcode,
    GuideTopic.inventoryChoices,
    GuideTopic.purchasePrice,
    GuideTopic.registerSearch,
    GuideTopic.tracking,
    GuideTopic.itemApproval,
  ],
  GuideTopic.sku: [
    GuideTopic.barcode,
    GuideTopic.inventoryChoices,
    GuideTopic.itemApproval,
  ],
  GuideTopic.barcode: [
    GuideTopic.labelPrint,
    GuideTopic.sku,
    GuideTopic.tracking,
    GuideTopic.itemApproval,
  ],
  GuideTopic.inventoryChoices: [GuideTopic.tracking, GuideTopic.itemApproval],
  GuideTopic.tracking: [GuideTopic.itemApproval, GuideTopic.stockReceipt],
  GuideTopic.itemApproval: [GuideTopic.opening, GuideTopic.stockReceipt],
  GuideTopic.warehouse: [
    GuideTopic.permissions,
    GuideTopic.periods,
    GuideTopic.inventoryItem,
  ],
  GuideTopic.stockReceipt: [
    GuideTopic.stockIssue,
    GuideTopic.stockTransfer,
    GuideTopic.custody,
  ],
  GuideTopic.stockIssue: [
    GuideTopic.stockTransfer,
    GuideTopic.custody,
    GuideTopic.stockAsset,
  ],
  GuideTopic.assetOrStock: [
    GuideTopic.companyAssets,
    GuideTopic.inventoryItem,
    GuideTopic.stockAsset,
  ],
  GuideTopic.assetAccounting: [
    GuideTopic.companyAssets,
    GuideTopic.assetPosting,
    GuideTopic.assetBook,
    GuideTopic.purchasePrice,
  ],
  GuideTopic.assetPosting: [
    GuideTopic.assetAccounting,
    GuideTopic.assetBook,
    GuideTopic.periods,
    GuideTopic.journal,
  ],
  GuideTopic.assetQuantity: [
    GuideTopic.labelPrint,
    GuideTopic.registerEdit,
    GuideTopic.assetSpecs,
  ],
  GuideTopic.companyAssets: [
    GuideTopic.assetQuantity,
    GuideTopic.assetSpecs,
    GuideTopic.purchasePrice,
    GuideTopic.assetAccounting,
    GuideTopic.registerEdit,
    GuideTopic.assetPosting,
    GuideTopic.assetBook,
    GuideTopic.assetMove,
    GuideTopic.stockAsset,
    GuideTopic.repairs,
    GuideTopic.assetOrStock,
  ],
  GuideTopic.assetBook: [GuideTopic.assetAccounting, GuideTopic.periods],
  GuideTopic.assets: [GuideTopic.companyAssets, GuideTopic.assetBook],
  GuideTopic.employees: [GuideTopic.permissions, GuideTopic.workers],
  GuideTopic.workers: [
    GuideTopic.housing,
    GuideTopic.device,
    GuideTopic.attendance,
  ],
  GuideTopic.housing: [GuideTopic.workers, GuideTopic.attendance],
  GuideTopic.attendance: [GuideTopic.device, GuideTopic.workers],
  GuideTopic.contracts: [
    GuideTopic.goals,
    GuideTopic.pivot,
    GuideTopic.reports,
  ],
  GuideTopic.pivot: [
    GuideTopic.transport,
    GuideTopic.installation,
    GuideTopic.handover,
  ],
  GuideTopic.transport: [GuideTopic.installation, GuideTopic.followups],
  GuideTopic.installation: [
    GuideTopic.handover,
    GuideTopic.followups,
    GuideTopic.reports,
  ],
  GuideTopic.handover: [GuideTopic.certificate, GuideTopic.followups],
  GuideTopic.certificate: [GuideTopic.reports, GuideTopic.followups],
  GuideTopic.reports: [GuideTopic.handover, GuideTopic.followups],
  GuideTopic.settings: [
    GuideTopic.employees,
    GuideTopic.company,
    GuideTopic.contracts,
  ],
  GuideTopic.requisition: [GuideTopic.supplier, GuideTopic.order],
  GuideTopic.supplier: [GuideTopic.order, GuideTopic.requisition],
  GuideTopic.order: [GuideTopic.receipt, GuideTopic.stockReceipt],
  GuideTopic.receipt: [GuideTopic.assets, GuideTopic.apInvoice],
  GuideTopic.apInvoice: [GuideTopic.journal, GuideTopic.periods],
  GuideTopic.arInvoice: [GuideTopic.balances, GuideTopic.proposal],
  GuideTopic.journal: [GuideTopic.periods, GuideTopic.trialBalance],
  GuideTopic.banks: [GuideTopic.reconciliation, GuideTopic.exchange],
  GuideTopic.plan: [GuideTopic.signature, GuideTopic.work, GuideTopic.budget],
  GuideTopic.work: [
    GuideTopic.proposal,
    GuideTopic.recognition,
    GuideTopic.costs,
  ],
};

const _noise = {
  'how',
  'can',
  'you',
  'do',
  'does',
  'my',
  'the',
  'what',
  'is',
  'in',
  'to',
  'a',
  'an',
  'i',
  'want',
  'me',
  'here',
  'need',
  'at',
  'for',
  'of',
  'on',
  'where',
  'please',
  'about',
  'with',
  'why',
  'am',
  'and',
  'this',
  'or',
  'could',
  'find',
  'tell',
  'it',
  'are',
  'new',
  'like',
  'our',
  'ازاي',
  'كيف',
  'فين',
  'اين',
  'انا',
  'هو',
  'هي',
  'ايه',
  'ممكن',
  'لو',
  'سمحت',
  'فضلك',
  'اعمل',
  'محتاج',
  'عايز',
  'عاوزه',
  'عاوز',
  'عندي',
  'ده',
  'دي',
  'عن',
  'من',
  'في',
  'مع',
  'او',
  'علي',
  'هل',
  'ما',
  'اللي',
  'بعد',
  'يعني',
  'ليه',
  'مفيش',
  'مش',
  'طب',
  'حد',
  'لي',
  'يا',
  'جديد',
};

String _clean(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll(RegExp('[ً-ْـ]'), '')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp('[^a-zء-ي0-9٠-٩]+'), ' ')
    .trim();

Set<String> _terms(String value) => _clean(value)
    .split(' ')
    .map(
      (word) => word.replaceFirst(RegExp(r'^(?:وال|بال|ال)(?=[ء-ي]{3})'), ''),
    )
    .where((word) => word.length > 1 && !_noise.contains(word))
    .toSet();

bool _closeWord(String a, String b) {
  if (a.length < 4 || b.length < 4 || (a.length - b.length).abs() > 1) {
    return false;
  }
  if (a.length > b.length) return _closeWord(b, a);
  var i = 0;
  while (i < a.length && a[i] == b[i]) {
    i++;
  }
  if (a.length < b.length) return a.substring(i) == b.substring(i + 1);
  if (i == a.length || a.substring(i + 1) == b.substring(i + 1)) return true;
  return i + 1 < a.length &&
      a[i] == b[i + 1] &&
      a[i + 1] == b[i] &&
      a.substring(i + 2) == b.substring(i + 2);
}

final _equipment = _terms(_equipmentNames);
final _assetWords = RegExp(
  r'اصل|اصول|asset|كراسي|كرسي|مكاتب|لابتوب|دولاب|chairs?|desks?|laptops?',
);
final _index = <GuideTopic, Set<String>>{
  for (final topic in GuideTopic.values)
    topic: {
      ..._terms(WorkflowAssistant._examples[topic] ?? ''),
      if (_articles[topic] case final article?)
        ..._terms([article.en, article.ar, article.keywords].join(' ')),
    },
};
final _rarity = <String, double>{
  for (final word in _index.values.expand((words) => words).toSet())
    word:
        1 /
        math.sqrt(_index.values.where((words) => words.contains(word)).length),
};

/// Shared by the guide, its suggested questions, and video search. A topic
/// describes a task, never the existence, contents or status of a record.
GuideTopic? catalogTask(String query, {GuideTopic? context}) {
  final q = _clean(query);
  bool has(String pattern) => RegExp(pattern).hasMatch(q);
  if (has(r'(?:^| )(?:20|٢٠) (?:صنف|اصل|سجل|items|assets|rows)(?: |$)')) {
    return GuideTopic.registerSearch;
  }
  final register = has(
    r'سجل الاص|اصناف|الصنف|صنف|اصل|اصول|مخزن|مخزون|item|asset|inventory|catalog|register',
  );
  final inCatalog =
      register ||
      const {
        GuideTopic.inventoryItem,
        GuideTopic.companyAssets,
        GuideTopic.assetAccounting,
        GuideTopic.registerEdit,
        GuideTopic.registerDescription,
        GuideTopic.registerDelete,
        GuideTopic.assetQuantity,
        GuideTopic.barcode,
        GuideTopic.purchasePrice,
        GuideTopic.registerSearch,
        GuideTopic.labelPrint,
        GuideTopic.registerExport,
        GuideTopic.assetSpecs,
      }.contains(context);
  if ((inCatalog || has(r'المحذوفات')) &&
      !has(r'فاتوره|موظف|invoice|employee|عقد|contract')) {
    if (has(r'وصف|description')) return GuideTopic.registerDescription;
    if (has(
          r'حذف|احذف|مسح|امسح|استرجع|استرجاع|ارجع المحذوف|delete|remove|trash|restore|recover',
        ) &&
        !has(r'باركود|barcode|فلتر|filter|بحث|search|scan')) {
      return GuideTopic.registerDelete;
    }
  }
  final assetContext =
      _assetWords.hasMatch(q) ||
      const {
        GuideTopic.companyAssets,
        GuideTopic.assetQuantity,
        GuideTopic.assetSpecs,
        GuideTopic.assetAccounting,
        GuideTopic.assetBook,
        GuideTopic.assetPosting,
      }.contains(context);
  if (has(
    r'عمر الفئه|العمر الافتراضي|العمر الانتاجي|دفتر الاصول|الدفاتر المؤسسيه|category life|useful life|default life|asset books?\b|corporate books?\b',
  )) {
    return GuideTopic.assetBook;
  }
  if (has(r'العمر المتوقع|estimated life') ||
      (assetContext && has(r'عمر الاصل|العمر بالسنوات|life in years'))) {
    return GuideTopic.assetSpecs;
  }
  if (has(
        r'اضافات معلقه|pending additions|capitalized assets|اصول تم تسجيلها محاسبيا',
      ) ||
      assetContext &&
          has(
            r'ترحيل الاصل|ارحل الاصل|بعد الحفظ|مش ظاهر|اختفي|post (?:an |the )?asset|asset posting|after saving|saved asset|missing asset',
          )) {
    return GuideTopic.assetPosting;
  }
  if (has(r'اهلاك|depreciation|ادوات المحاسبه|accounting tools') ||
      assetContext &&
          !has(r'استلام|receipt|invoice|فاتوره') &&
          has(
            r'محاسب|الحسابات|بيانات ماليه|اربط|ربط|مرتين|تقارير الاصول|accounting|financial details|link (?:an? |the )?asset\b|link .*book|asset reports?|twice|duplicate',
          )) {
    return GuideTopic.assetAccounting;
  }
  if (has(r'سعر (?:ال)?شراء|سعر (?:ال)?وحده|purchase price|unit price') ||
      inCatalog && has(r'سعر|اسعار|تكلفه الشراء|price')) {
    return GuideTopic.purchasePrice;
  }
  if (has(
        r'راجع الرقم المسلسل|بالرقم المسلسل|باركود واحد|باركود مشترك|shared barcode|by quantity|by serial',
      ) ||
      ((assetContext || has(r'مسلسل|سيريال|serial')) &&
          has(
            r'كميه|عدد|ازود|زياده|قطعه|قطع متطابقه|quantity|qty|units?|increase|split|identical',
          )) ||
      (!has(r'صنف|اصناف|item|stock|بضاعه') &&
          has(
            r'ازود الكميه|زياده الكميه|increase (?:the )?(?:qty|quantity)',
          ))) {
    return GuideTopic.assetQuantity;
  }
  if (has(r'باركود|barcode|ملصق|labels?') &&
      has(r'طباع|اطبع|طبع|print|pdf|ملصق|labels?|نسخ|لون|مقاس')) {
    return GuideTopic.labelPrint;
  }
  if (has(r'barocde|barcode|باركود') &&
      has(r'create|generate|make|اعمل|انشاء|انشي|اولد') &&
      !has(r'اضيف صنف|add item')) {
    return GuideTopic.barcode;
  }
  if (has(
    r'خامه|مقاسات|ابعاد الاصل|صاحب العهده|dimensions|material|asset specs',
  )) {
    return GuideTopic.assetSpecs;
  }
  if ((inCatalog ||
          has(
            r'تصدير (?:الكل|النتايج|النتائج)|^(?:(?:تصدير|export) )?(?:csv|excel|اكسل|اكسيل)$',
          )) &&
      has(r'csv|export|excel|تصدير|اصدر|انزل|اكسل|اكسيل')) {
    return GuideTopic.registerExport;
  }
  if (has(
        r'باقي الاصناف|باقي الاصول|الصفحه التاليه|(?:نسخ|مشاركه) رابط السجل|register link|next page',
      ) ||
      inCatalog &&
          has(
            r'فلتر|تصفيه|ابحث|ادور|باقي|صفحات|صفحه|الرابط|لينك|filter|search|share|link|paging',
          )) {
    return GuideTopic.registerSearch;
  }
  if (inCatalog &&
      has(r'تعديل|اعدل|اغير|اصحح|edit|correct|update') &&
      !has(r'فاتوره|موظف|invoice|employee|عقد|contract')) {
    return GuideTopic.registerEdit;
  }
  if (has(r'تصنيف جديد|اضيف تصنيف|وحده الصرف|new category|issue unit')) {
    return GuideTopic.inventoryChoices;
  }
  if (has(
        r'^(?:ال)?اصول(?: الثابته)?$|^(?:fixed )?assets?$|(?:اضيف|اضافه|اسجل|تسجيل) (?:ال)?اصل(?: |$)|(?:add|register|record) (?:an? |the )?(?:new )?(?:fixed )?asset\b',
      ) &&
      !has(r'استلام|receipt|مخزون|inventory|stock')) {
    return GuideTopic.companyAssets;
  }
  return null;
}

extension GuideSearch on WorkflowAssistant {
  List<GuideTopic> related(GuideTopic? topic) =>
      _related[topic] ?? const [GuideTopic.search, GuideTopic.settings];

  List<GuideMatch> search(String query, {GuideTopic? context}) {
    final words = _terms(query);
    if (words.isEmpty) return [];
    final hits = <GuideMatch>[];
    for (final entry in _index.entries) {
      var points = 0.0;
      for (final word in words) {
        if (entry.value.contains(word)) {
          points += _rarity[word]!;
        } else if (word.length >= 3 &&
            entry.value.any((w) => w.startsWith(word))) {
          points += .45;
        } else if (word.length >= 4 &&
            entry.value.any((w) => _closeWord(w, word))) {
          points += .40;
        }
      }
      if (points == 0) continue;
      if (entry.key == context) points += .12;
      hits.add((topic: entry.key, score: points));
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    final task = catalogTask(query, context: context);
    if (task != null) {
      hits.removeWhere((h) => h.topic == task);
      hits.insert(0, (topic: task, score: 1.0));
    }
    return hits.take(4).toList();
  }

  // Topic shortcuts can only resolve to entries the current account can see.
  String? _destination(GuideTopic? topic, bool asset) => switch (topic) {
    GuideTopic.registerEdit ||
    GuideTopic.registerDelete ||
    GuideTopic.registerDescription ||
    GuideTopic.registerSearch ||
    GuideTopic.labelPrint ||
    GuideTopic.registerExport ||
    GuideTopic.purchasePrice =>
      asset
          ? bi('Asset register', 'سجل الأصول')
          : bi('Item register', 'سجل الأصناف'),
    GuideTopic.inventoryItem ||
    GuideTopic.inventoryChoices => bi('Item register', 'سجل الأصناف'),
    GuideTopic.sku ||
    GuideTopic.barcode ||
    GuideTopic.stockIssue ||
    GuideTopic.stockReceipt ||
    GuideTopic.tracking ||
    GuideTopic.opening ||
    GuideTopic.itemApproval ||
    GuideTopic.custody ||
    GuideTopic.counts => bi('My warehouse', 'أصناف المخزن'),
    GuideTopic.stockTransfer => bi(
      'Warehouse transfers',
      'التحويلات بين المخازن',
    ),
    GuideTopic.warehouse => bi('Warehouses', 'إدارة المخازن'),
    GuideTopic.assetQuantity ||
    GuideTopic.assetSpecs ||
    GuideTopic.companyAssets ||
    GuideTopic.assetAccounting ||
    GuideTopic.assetPosting ||
    GuideTopic.assetMove => bi('Asset register', 'سجل الأصول'),
    GuideTopic.assetBook => bi('Corporate books', 'الدفاتر المؤسسية'),
    GuideTopic.repairs => bi('Repair Log', 'سجل الإصلاحات'),
    GuideTopic.assets => bi('Prepare source lines', 'إعداد سطور المصدر'),
    GuideTopic.workers => bi('Site workforce', 'العاملون بالموقع'),
    GuideTopic.housing => bi('Cabins and housing', 'الكرفانات والسكن'),
    GuideTopic.attendance => bi('Daily attendance', 'الحضور اليومي'),
    GuideTopic.device => bi('Attendance devices', 'أجهزة الحضور'),
    GuideTopic.employees => bi('Employees', 'الموظفون'),
    GuideTopic.permissions => bi('Permissions', 'الصلاحيات'),
    GuideTopic.contracts ||
    GuideTopic.pivot ||
    GuideTopic.installation ||
    GuideTopic.handover ||
    GuideTopic.certificate ||
    GuideTopic.reports ||
    GuideTopic.goals ||
    GuideTopic.followups ||
    GuideTopic.transport => bi('Contracts', 'العقود'),
    GuideTopic.stockAsset ||
    GuideTopic.requisition ||
    GuideTopic.order => bi('Purchase requisitions', 'طلبات الشراء'),
    GuideTopic.receipt => bi('Purchase orders', 'أوامر الشراء'),
    _ => null,
  };

  List<String> paths(
    String query,
    Iterable<(String, String)> directory, {
    GuideTopic? topic,
  }) {
    final words = _terms(query);
    if (words.isEmpty && topic == null) return [];
    final assetWords = _terms(companyAssetKeywords);
    final result = <String>{};
    final destination = _destination(
      topic,
      _assetWords.hasMatch(_clean(query)),
    );
    for (final (area, name) in directory) {
      final label = _clean('$area $name');
      if (name == destination ||
          words.isNotEmpty && words.every(label.contains) ||
          name == bi('Asset register', 'سجل الأصول') &&
              words.any(
                (word) =>
                    assetWords.contains(word) && (_rarity[word] ?? 0) >= .7,
              )) {
        result.add(bi('$area → $name', '$area ← $name'));
      }
      if (result.length == 4) break;
    }
    return result.toList();
  }

  GuideReply reply(
    String query,
    GuideSnapshot screen, {
    GuideTopic? chosen,
    GuideTopic? previous,
    Iterable<(String, String)> directory = const [],
  }) {
    final q = _clean(query);
    final context = previous ?? screen.topic;
    GuideReply explain(GuideTopic topic) {
      final next = topic == GuideTopic.next;
      final current = next ? screen.topic : topic;
      return (
        topic: current,
        text: next && screen.step == null && current != null
            ? current.instructions ?? answer(topic, screen)
            : answer(topic, screen),
        choices: related(current),
      );
    }

    GuideReply clarify(List<GuideTopic> options) => (
      topic: context,
      text: bi('Which task do you mean?', 'تقصد أي مهمة؟'),
      choices: options,
    );
    if (chosen != null) return explain(chosen);
    if (context != null &&
        RegExp(
          r'^(where( is it| do i go| do i find (it|that)| is that| can i find it)|فين ده|فين دي|الاقيه فين|الاقيها فين|اروح فين|منين)$',
        ).hasMatch(q)) {
      final destination = _destination(
        context,
        screen.topic == GuideTopic.companyAssets ||
            screen.topic == GuideTopic.assetAccounting,
      );
      final routes = [
        for (final (area, name) in directory)
          if (name == destination) bi('$area → $name', '$area ← $name'),
      ];
      if (routes.isNotEmpty) {
        return (topic: context, text: routes.first, choices: related(context));
      }
      return explain(context);
    }
    if (RegExp(
      r'^(what next|and then|then what|after that|what about after saving|what happens after saving|who approves (it|this)|وبعدين|وبعدها|وبعد كده|بعد الحفظ|مين بيعتمد|مين بيعتمده|بعد ما احفظ|بعد كده ايه)$',
    ).hasMatch(q)) {
      if (previous == null &&
          screen.step != null &&
          (q == 'what next' || q == 'وبعدين')) {
        return explain(GuideTopic.next);
      }
      final next = switch (context) {
        GuideTopic.inventoryItem ||
        GuideTopic.sku ||
        GuideTopic.barcode ||
        GuideTopic.tracking ||
        GuideTopic.inventoryChoices => GuideTopic.itemApproval,
        GuideTopic.requisition => GuideTopic.order,
        GuideTopic.order => GuideTopic.receipt,
        GuideTopic.receipt => GuideTopic.apInvoice,
        GuideTopic.handover => GuideTopic.certificate,
        GuideTopic.certificate => GuideTopic.reports,
        GuideTopic.companyAssets ||
        GuideTopic.assetAccounting => GuideTopic.assetPosting,
        _ => GuideTopic.next,
      };
      return explain(next);
    }
    if (RegExp(
      r'^(help|stuck|i m stuck|i am stuck|what now|why (can t|cant|cannot) i save|won t save|مش راضي يحفظ|ليه مش بيحفظ|ايه اللي ناقص|مش عارف اكمل|اعمل ايه دلوقتي|فيه ايه غلط|ناقص ايه|مش فاهم|ساعدني)$',
    ).hasMatch(q)) {
      return explain(GuideTopic.next);
    }
    if (screen.step != null &&
        RegExp(
          r"(can t|cant|cannot|unable to|won t|wont|couldn t) (save|continue|submit|proceed)|\bstuck\b|مش (بيحفظ|راضي يحفظ|عارف احفظ|عارفه احفظ|عارف اكمل|عارفه اكمل)|ناقص(ني)? ايه|ايه (الغلط|الناقص)|الحفظ مش شغال",
        ).hasMatch(q)) {
      return explain(GuideTopic.next);
    }
    // Numeric examples in a how-to are common when moving from one unit to three.
    if (!query.contains('@') &&
        catalogTask(query, context: context) == GuideTopic.assetQuantity &&
        RegExp(
          r'^(how|why|can i|ازاي|كيف|ليه|عايز|مش عارف|راجع الرقم)',
        ).hasMatch(q)) {
      return explain(GuideTopic.assetQuantity);
    }
    if (q.startsWith('how ') &&
        !query.contains('@') &&
        !RegExp(r'[0-9٠-٩]').hasMatch(q) &&
        catalogTask(query, context: context) == GuideTopic.registerDelete) {
      return explain(GuideTopic.registerDelete);
    }
    // Do not turn a status check or command into an assertion about a record.
    final statusQuery = q.replaceAll(
      RegExp(
        r'(?:batch|دفعه|الدفعه) [13١٣](?= |$)|ean 13\b|(?:20|٢٠) (?=صنف |اصل |سجل |items|assets|rows)|(?:400|٤٠٠) (?=ملصق|قطعه|labels|copies)',
      ),
      '',
    );
    if (RegExp(
          r'^(is (this|my|the) |did |was |has |هل تم|اتحفظ|اترحل)|[0-9٠-٩]|\b(fraudulent|delete|yesterday|authorized)\b',
        ).hasMatch(statusQuery) ||
        query.contains('@')) {
      return (
        topic: null,
        text: answer(null, screen),
        choices: [if (screen.step != null) GuideTopic.next, ?screen.topic],
      );
    }
    if (RegExp(r'^(how|where|what|ازاي|كيف|امتي|ايه|فين) ').hasMatch(q) &&
        RegExp(r'(?:coico|كويكو)').hasMatch(q)) {
      return explain(GuideTopic.certificate);
    }
    final task = catalogTask(query, context: context);
    if (task != null) return explain(task);
    final terms = _terms(query);
    final stock = terms.any(
      const {
        'stock',
        'inventory',
        'warehouse',
        'مخزون',
        'مخزن',
        'مخازن',
      }.contains,
    );
    final moving = terms.any(
      const {
        'send',
        'transfer',
        'move',
        'convert',
        'reassign',
        'تحويل',
        'احول',
        'انقل',
        'نقل',
      }.contains,
    );
    final equipment = terms.any(_equipment.contains);
    if (stock &&
        (equipment ||
            terms.any(
              const {'asset', 'assets', 'اصل', 'اصول', 'ثابته'}.contains,
            ))) {
      return explain(moving ? GuideTopic.stockAsset : GuideTopic.assetOrStock);
    }
    if (equipment && moving) return explain(GuideTopic.assetMove);
    if (context == GuideTopic.companyAssets &&
        RegExp(
          r'after saving|saved|i can t see it|where did it go|مش لاقيه|مش ظاهر|بعد الحفظ|حفظته',
        ).hasMatch(q)) {
      return explain(GuideTopic.assetPosting);
    }
    if (equipment &&
        terms.any(
          const {
            'register',
            'add',
            'record',
            'enter',
            'manage',
            'اسجل',
            'اضيف',
            'اضافه',
          }.contains,
        )) {
      return explain(GuideTopic.companyAssets);
    }
    final path = locate(query, directory);
    if (path != null && !RegExp(r'^(how |كيف |ازاي )').hasMatch(q)) {
      return (
        topic: null,
        text: path,
        choices: search(query).take(2).map((h) => h.topic).toList(),
      );
    }
    final exact = classify(query);
    if (exact != null) return explain(exact);
    if (RegExp(r'^(invoice|invoices|فاتوره|الفاتوره|فواتير)$').hasMatch(q)) {
      return clarify([GuideTopic.apInvoice, GuideTopic.arInvoice]);
    }
    if (RegExp(
      r'^(employee|add employee|اضافه موظف|اضيف موظف|موظف)$',
    ).hasMatch(q)) {
      return clarify([GuideTopic.employees, GuideTopic.workers]);
    }
    final hits = search(query, context: context);
    final pathsFound = paths(query, directory);
    if (hits.length > 1 &&
        RegExp(r' (or|او) ').hasMatch(q) &&
        hits[1].score > .45) {
      return clarify(hits.take(3).map((h) => h.topic).toList());
    }
    if (pathsFound.isNotEmpty && hits.isEmpty) {
      return (topic: null, text: pathsFound.join('\n'), choices: const []);
    }
    final page = screen.screen;
    if (hits.isEmpty) {
      return (
        topic: context,
        text: bi(
          'What are you trying to do on $page? Try the field name or choose a task below.',
          'ماذا تريد أن تفعل في «$page»؟ اكتب اسم الحقل أو اختر مهمة بالأسفل.',
        ),
        choices: [
          if (screen.step != null) GuideTopic.next,
          ?screen.topic,
          ...related(context).take(2),
        ],
      );
    }
    if (hits.length > 1 &&
        (hits.first.score - hits[1].score < .24 ||
            hits.first.score < .39 ||
            _terms(query).length > 3 && hits.first.score < .70)) {
      return clarify(hits.take(3).map((h) => h.topic).toList());
    }
    return explain(hits.first.topic);
  }
}
