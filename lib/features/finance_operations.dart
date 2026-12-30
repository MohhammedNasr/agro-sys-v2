part of 'finance.dart';

String opLabel(String name) => switch (name) {
  'repairs' => bi('Repair Log', 'سجل الإصلاحات'),
  'repair_create' => bi('Report a fault', 'تسجيل بلاغ عطل'),
  'repair_status' => bi('Update status', 'تحديث الحالة'),
  'repair_send' => bi('Direct invoice', 'فاتورة مباشرة'),
  'repair_team' => bi('AP recipients', 'مستلمو إشعارات الموردين'),
  'repair_peer' => bi('Vehicle comparison settings', 'إعدادات مقارنة السيارات'),
  'repair_reading' => bi('Verify odometer reading', 'توثيق قراءة العداد'),
  'repair_credit' => bi(
    'Link posted credit or return',
    'ربط إشعار دائن أو مردود مرحّل',
  ),
  'details' => bi('Asset details', 'تفاصيل الأصل'),
  'asset' => bi('Pending additions', 'إضافات معلقة'),
  'add' => bi('Add asset', 'إضافة أصل يدوياً'),
  'prepare' => bi('Edit source line', 'تعديل سطر المصدر'),
  'upload' => bi('Add assets in Excel', 'إضافة أصول بملف Excel'),
  'migration' => bi('Asset migration', 'ترحيل الأصول السابقة'),
  'migration_upload' => bi(
    'Asset migration in Excel',
    'ترحيل الأصول السابقة بملف Excel',
  ),
  'historical_depreciation' => bi(
    'Historical depreciation',
    'الإهلاك التاريخي',
  ),
  'inquiry' => bi('Capitalized assets', 'أصول تم تسجيلها محاسبيًا'),
  'source' => bi('Prepare source lines', 'إعداد سطور المصدر'),
  'book' => bi('Corporate books', 'الدفاتر المؤسسية'),
  'book_activate' => bi('Activate book', 'تفعيل الدفتر'),
  'active' => bi('Active', 'نشط'),
  'category' => bi('Asset categories', 'فئات الأصول'),
  'pr' => bi('Purchase requisitions', 'طلبات الشراء'),
  'order' => bi('Purchase orders', 'أوامر الشراء'),
  'receive' => bi('Receive order', 'استلام أمر الشراء'),
  'receipt' => bi('Receipt accounting', 'محاسبة الاستلام'),
  'transferMass' => bi(
    'Transfer to Mass Additions',
    'نقل إلى الإضافات المجمعة',
  ),
  'adjust' => bi('Adjustments', 'التعديلات'),
  'move' => bi('Transfers', 'النقل'),
  'disposal' => bi('Retirements', 'الاستبعادات'),
  'depreciation' => bi('Depreciation', 'الإهلاك'),
  'event' => bi('Asset history', 'حركات الأصول'),
  'bank_setup' => bi('Bank Creation', 'إنشاء البنوك'),
  'institution' => bi('Create bank', 'إنشاء بنك'),
  'branch' => bi('Create bank branch', 'إنشاء فرع بنك'),
  'bank' => bi('Bank account', 'الحساب البنكي'),
  'bank_details' => bi('Account settings', 'إعدادات الحساب'),
  'reconcile' => bi(
    'Bank Statement and Reconciliation',
    'كشوف البنك والمطابقة البنكية',
  ),
  'balances' => bi('Cash Balances', 'الأرصدة النقدية'),
  'manual_statement' => bi('Create bank statement', 'إنشاء كشف بنك'),
  'cash' => bi('Cash transactions', 'حركات النقدية'),
  'position' => bi('Cash position', 'المركز النقدي'),
  'statement' => bi('Bank statements', 'كشوف البنك'),
  'statement_line' => bi('Manual reconciliation', 'المطابقة اليدوية'),
  'match' => bi('Match', 'مطابقة'),
  'unmatch' => bi('Unmatch', 'إلغاء المطابقة'),
  'auto' => bi('Auto-match', 'مطابقة تلقائية'),
  'post' => bi('Post asset', 'ترحيل الأصل'),
  'batch' => bi('Process selected records', 'معالجة السجلات المحددة'),
  'final' => bi('Final post to GL', 'ترحيل نهائي للأستاذ العام'),
  'draft' => bi('Draft', 'مسودة'),
  'ready' => bi('Ready to post', 'جاهز للترحيل'),
  'exception' => bi('Exception', 'استثناء'),
  'new' => bi('Incomplete', 'غير مكتمل'),
  'hold' => bi('On hold', 'معلق'),
  'open' => bi('Open', 'مفتوح'),
  'posted' => bi('Posted', 'مرحّل'),
  'retired' => bi('Retired', 'مستبعد'),
  'ordered' => bi('Ordered', 'تم الطلب'),
  'received' => bi('Received', 'تم الاستلام'),
  'transferred' => bi('Transferred', 'تم النقل'),
  'matched' => bi('Matched', 'مطابق'),
  'service' => bi('Service', 'خدمة'),
  'deposit' => bi('Deposit', 'إيداع'),
  'withdrawal' => bi('Withdrawal', 'سحب'),
  'transfer' => bi('Bank transfer', 'تحويل بنكي'),
  'fee' => bi('Bank fees', 'رسوم بنكية'),
  'interest' => bi('Interest income', 'إيراد فوائد'),
  _ => name,
};

class _Operations extends StatefulWidget {
  const _Operations({super.key, required this.host, this.assetRow});
  final Data? assetRow;
  final _FinancePageState host;
  @override
  State<_Operations> createState() => _OperationsState();
}

const _events = ['adjust', 'move', 'disposal', 'depreciation'];
const _procurement = ['pr', 'order', 'receipt'];
const _queues = ['new', 'hold', 'ready'];

class _OperationsState extends State<_Operations>
    with _FinanceFields<_Operations>, _FinanceTable {
  void updateForm(VoidCallback change) => setState(change);
  _FinancePageState get host => widget.host;
  Data get cfg => host.config;
  bool get admin => host.widget.admin;
  bool get inRegister => widget.assetRow != null;
  bool get fa => inRegister || host.module == 'FA';
  String? registerBook;
  String get view => host.operationView;
  String get scope => inRegister
      ? registerBook ?? ''
      : fa
      ? host.book
      : host.bank;
  String get scopeKind => fa ? 'book' : 'bank';
  int get scale => host.scale;
  String form = '', message = '', error = '', query = '', queue = '';
  final filters = <String, String>{};
  int? statementId;
  final scroll = ScrollController();
  final categoryEditButton = FocusNode();
  int? lastCategoryId;
  bool get editingCategory => form == 'category' && selected != null;
  final bookDate = TextEditingController();
  bool bookEdited = false;
  bool busy = false;
  int limit = 40;
  int supplierRevision = 0;
  int lifeRevision = 0;
  bool showPurchaseFilters = false;
  int? purchaseDetail;
  RepairBook? repairs;
  List<Data> repairVendors = [];
  bool analysis = false;
  int? incident;
  String rangeFrom = '${DateTime.now().year}-01-01',
      rangeTo = dayKey(DateTime.now());
  Map<String, String> repairFilters = {};
  bool returnToRepairs = false;
  List<Data> all = [], ledger = [], upload = [];
  Data? migrationReview;
  List<Data>? migrationHistory;
  int historyOffset = 0, migrationIndex = 0;
  CashOverview? cashOverview;
  Data? selected;
  Data fields = {};
  Iterable<Data> rows(String kind) => all.where((r) => r['kind'] == kind);
  Iterable<Data> get availableScopes =>
      rows(scopeKind).where((r) => !fa || r['state'] == 'active');
  Iterable<Data> get scoped => all.where((r) => r['body'][scopeKind] == scope);
  Iterable<Data> get assets => scoped.where((r) => r['kind'] == 'asset');
  Data? find(String kind, String code) =>
      rows(kind).where((r) => r['code'] == code).firstOrNull;
  String fmt(dynamic amount) {
    final n = BigInt.tryParse('$amount');
    return n == null
        ? '—'
        : '${n.isNegative ? '-' : ''}${money(n.abs(), scale)}';
  }

  void scopeTo(String value) {
    if (inRegister) {
      registerBook = value;
    } else if (fa) {
      host.book = value;
    } else {
      host.bank = value;
    }
  }

  @override
  void initState() {
    super.initState();
    run(refresh);
  }

  @override
  void dispose() {
    categoryEditButton.dispose();
    bookDate.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (fa && !inRegister) await host._loadPeriods('FA');
    if (!mounted) return;
    final data = <Data>[], entries = <Data>[];
    while (mounted) {
      final page =
          (await host.widget.request('op_list', {
                    if (inRegister)
                      'assetContext': widget.assetRow!['financeId'] ?? 0,
                    if (data.isNotEmpty) 'before': data.last['id'],
                  })
                  as List)
              .cast<Data>();
      data.addAll(page);
      if (page.length < 100) break;
    }
    while (!fa && view != 'bank_setup' && mounted) {
      final page =
          (await host.widget.request('op_ledger', {'offset': entries.length})
                  as List)
              .cast<Data>();
      entries.addAll(page);
      if (page.length < 250) break;
    }
    if (!mounted) return;
    all = data;
    if (inRegister) {
      openAccounting();
      return;
    }
    if (view == 'repairs') await loadRepairs();
    ledger = entries;
    if (!fa && view != 'bank_setup') cashOverview = CashOverview(data, entries);
    if (!availableScopes.any((r) => r['code'] == scope)) {
      scopeTo(availableScopes.firstOrNull?['code'] ?? '');
    }
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void go(String next) {
    if (inRegister) {
      Navigator.of(context).pop();
      return;
    }
    final returningToCategory = next == 'category' && editingCategory;
    lastCategoryId = returningToCategory ? selected!['id'] : null;
    setState(() {
      form = '';
      error = '';
      message = '';
      if (!returningToCategory) query = '';
      queue = '';
      if (!returningToCategory) limit = 40;
      showPurchaseFilters = false;
      purchaseDetail = null;
      filters.clear();
      statementId = null;
      upload = [];
      migrationReview = null;
      migrationHistory = null;
      fields = {};
      selected = null;
      host.operationView = next;
    });
    if (PageLinks.operations.containsKey(next)) {
      host._publishPage(PageLinks.operations[next]);
    }
    top();
    if (returningToCategory && !busy) _restoreCategoryFocus();
  }

  void _restoreCategoryFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || categoryEditButton.context == null) return;
      categoryEditButton.requestFocus();
      Scrollable.ensureVisible(
        categoryEditButton.context!,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy || host.busy) return;
    setState(() {
      busy = true;
      error = '';
      message = '';
    });
    try {
      await fn();
    } on FormatException catch (e) {
      error = ui(e.message);
    } on PostgrestException catch (e) {
      error =
          repairMessage(e) ??
          switch (e.message) {
            'stale' when inRegister => bi(
              'The record changed. Close, refresh and reopen this asset.',
              'بيانات الأصل اتغيّرت. اقفل النافذة وحدّث السجل وافتح الأصل تاني.',
            ),
            'fa_duplicate' => bi(
              'Asset number already exists.',
              'رقم الأصل مسجل بالفعل.',
            ),
            'fa_serial_conflict' => bi(
              'This identifier already belongs to an asset. Find it by serial number and use its current asset number.',
              'هذا المعرّف مسجل لأصل آخر. ابحث بالرقم المسلسل واستخدم رقم الأصل الحالي.',
            ),
            'fa_use_migration' => bi(
              'An earlier depreciation date is saved. Use Asset migration or clear that date and save the draft first.',
              'تم حفظ تاريخ إهلاك سابق. استخدم ترحيل الأصول السابقة أو امسح التاريخ واحفظ المسودة أولاً.',
            ),
            'fa_warehouse_changed' => bi(
              'Refresh the warehouse draft. Check the book, original number, units and serial number.',
              'حدّث مسودة المخزن وراجع الدفتر ورقم الأصل الأصلي وعدد الوحدات والرقم المسلسل.',
            ),
            'fa_category' => bi(
              'Choose a category configured for this book.',
              'اختر فئة معرّفة في هذا الدفتر.',
            ),
            'fa_life' => _lifeError,
            'fa_category_description' => _categoryDescriptionError,
            'stale' when editingCategory => bi(
              'This category has changed. Cancel, refresh the list and reopen the category to review the latest values.',
              'تغيّرت بيانات الفئة. ألغِ التعديل وحدّث القائمة ثم افتح الفئة مجددًا لمراجعة أحدث البيانات.',
            ),
            'op_asset_item' => bi(
              'Select an active item for this book again. The selected item is unavailable or its code changed.',
              'اختر صنفًا مفعّلًا لهذا الدفتر مجددًا. الصنف لم يعد متاحًا أو تغيّر كوده.',
            ),
            'fa_cutover' => bi(
              'Use the first day of a month on or after the book start.',
              'اختر أول يوم من شهر لا يسبق تاريخ بدء الدفتر.',
            ),
            'fa_start' => bi(
              'Depreciation must start on or after the service date and before cutover.',
              'يجب أن يبدأ الإهلاك من تاريخ بدء الخدمة أو بعده وقبل تاريخ التحويل.',
            ),
            'fa_batch_size' => bi(
              'Split the file into batches of up to 6,000 depreciation months.',
              'قسّم الملف إلى دفعات بحد أقصى ٦٠٠٠ شهر إهلاك للدفعة.',
            ),
            'fa_review_changed' => bi(
              'The data or eligible months changed. Review the schedule again.',
              'تغيرت البيانات أو الأشهر المؤهلة. راجع الجدول مرة أخرى.',
            ),
            'unknown_action'
                when migrating || selected?['body']?['origin'] == 'Migration' =>
              bi(
                'Asset migration needs the database update. Nothing was saved.',
                'يلزم تحديث قاعدة البيانات لترحيل الأصول. لم يُحفظ شيء.',
              ),
            _
                when e.code == 'PGRST202' &&
                    (view == 'repairs' ||
                        form == 'pr' &&
                            (fields['repairId'] != null ||
                                fields['supplier'] == null)) =>
              _repairInstall,
            _
                when e.code == 'PGRST202' &&
                    form == 'pr' &&
                    fields['supplier']?.toString().trim().isNotEmpty == true =>
              bi(
                "Suggested supplier storage isn't enabled yet. Your requisition wasn't saved. Clear the supplier or ask an administrator to enable it.",
                'حفظ المورد المقترح غير مفعّل بعد. لم يُحفظ الطلب. امسح اسم المورد أو اطلب من المسؤول تفعيل الميزة.',
              ),
            'invalid_pr_supplier' => bi(
              'Enter a supplier name of up to 160 characters.',
              'أدخل اسم المورد بما لا يتجاوز 160 حرفاً.',
            ),
            'op_book' => bi(
              'Activate a corporate book first.',
              'فعّل دفتراً مؤسسياً أولاً.',
            ),
            'op_start_date' => _bookDateError,
            'op_before_book' => bi(
              'The date is before the book start date.',
              'التاريخ يسبق تاريخ بدء الدفتر.',
            ),
            'op_threshold' when form == 'receive' => bi(
              'The receipt and any remaining order must each meet the minimum cost and units.',
              'يجب استيفاء الحد الأدنى للتكلفة والوحدات في الاستلام وفي أي كمية متبقية من الأمر.',
            ),
            'op_threshold' => bi(
              'Check the minimum cost and units for this book.',
              'راجع الحد الأدنى للتكلفة والوحدات في هذا الدفتر.',
            ),
            'op_book_rules' => _bookThresholdError,
            'op_book_ledger' => bi(
              'Ledger settings changed. Reload Finance and review the book.',
              'تغيّرت إعدادات الأستاذ العام. أعد فتح المالية وراجع الدفتر.',
            ),
            'op_book_duplicate' => _bookDuplicateError,
            'op_institution' => bi('Select a bank first.', 'اختر البنك أولاً.'),
            'op_branch' => bi(
              'Select a branch of this bank.',
              'اختر فرعاً تابعاً للبنك.',
            ),
            'op_bank' => bi(
              'Select a valid bank account in this business unit.',
              'اختر حساباً بنكياً صالحاً لوحدة الأعمال.',
            ),
            'op_asset' => bi(
              'Check asset details and dates. The depreciable balance must cover at least one minor currency unit for each remaining month.',
              'راجع بيانات الأصل وتواريخه. يجب أن يغطي الرصيد القابل للإهلاك أصغر وحدة من العملة على الأقل لكل شهر متبقٍ.',
            ),
            'op_sequence' => bi(
              'Check the transaction date and post depreciation for earlier months first.',
              'راجع تاريخ الحركة ورحّل إهلاك الشهور السابقة أولاً.',
            ),
            'op_quantity' => bi(
              'Quantity exceeds the remaining order.',
              'الكمية تتجاوز المتبقي من الأمر.',
            ),
            'op_receipt' => bi(
              'Only finally posted asset receipts can transfer once.',
              'ينقل استلام الأصل مرة واحدة بعد الترحيل النهائي.',
            ),
            'op_statement' => bi(
              'Check statement dates and amounts. Opening plus lines must equal closing.',
              'راجع التواريخ والمبالغ وتساوي الافتتاحي مع الحركات والختامي.',
            ),
            'op_distinct' => bi(
              'Choose distinct accounts.',
              'اختر حسابات مختلفة.',
            ),
            'op_locked' => bi(
              'This record is locked. Check for earlier draft journals.',
              'السجل مقفل. راجع مسودات القيود السابقة.',
            ),
            'op_match' => bi(
              'Match an open line with the same bank and signed amount.',
              'طابق سطراً مفتوحاً بنفس البنك والمبلغ والإشارة.',
            ),
            _ when e.code == '23505' => bi(
              'Number, account or match already used.',
              'الرقم أو الحساب أو المطابقة مستخدم بالفعل.',
            ),
            _ =>
              _messages[e.message] != null
                  ? ui(_messages[e.message]!)
                  : bi(
                      'Check required values, dates and account combinations.',
                      'راجع القيم المطلوبة والتواريخ والحسابات.',
                    ),
          };
      if (migrating &&
          e.message.startsWith('fa_') &&
          int.tryParse('${e.details}') != null) {
        error = '${bi("Asset", "الأصل")} ${e.details} · $error';
      }
    } catch (_) {
      error = bi(
        'Could not complete the request. Refresh to check the latest records.',
        'تعذر إتمام الطلب. حدّث الصفحة لمراجعة آخر السجلات.',
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (error.isNotEmpty) top();
      }
    }
  }

  Future<void> submit(
    String action, {
    Data? row,
    Data? body,
    String? after,
    List<Data>? lines,
    String? warning,
  }) async {
    if (busy || host.busy) return;
    if (warning != null &&
        !await host._confirm(opLabel(action), warning, bi('Confirm', 'تأكيد')))
      return;
    if (!mounted) return;
    await run(() async {
      final data = body ?? payload();
      final repairPr = action == 'pr' && data['repairId'] != null;
      final result = await host.widget.request(
        inRegister && widget.assetRow!['financeId'] == null
            ? 'inbox_complete'
            : repairPr
            ? 'repair_pr'
            : 'op_$action',
        {
          if (repairPr)
            for (final key in _jobKeys) key: data[key],
          if (row != null) ...{'id': row['id'], 'version': row['version']},
          'body': data,
          if (lines != null) 'rows': lines,
        },
      );
      if (!mounted) return;
      if (inRegister) {
        Navigator.of(context).pop('saved');
        return;
      }
      if (action == scopeKind) scopeTo(data['code'].toString().trim());
      if (action == 'book_activate') scopeTo(result['code']);
      if (action == 'transfer') scopeTo(row!['body']['book']);
      if (editingCategory &&
          query.isNotEmpty &&
          !data.values.join(' ').toLowerCase().contains(query.toLowerCase())) {
        // A search for the old description would hide the updated row.
        query = data['code'];
      }
      final keepStatement = action == 'match' || action == 'unmatch'
          ? statementId
          : null;
      if (action == 'pr' && returnToRepairs) {
        returnToRepairs = false;
        go('repairs');
      } else {
        go(after ?? view);
      }
      statementId = keepStatement;
      message = bi('Saved', 'تم الحفظ');
      if ((action == 'add' || action == 'transfer') &&
          result is Map &&
          result['assetNumber'] != null) {
        message +=
            ' · ${bi("Asset number", "رقم الأصل")} ${result["assetNumber"]}';
      }
      if (action == 'category' && row != null) {
        message =
            '${bi('Category updated', 'تم تحديث الفئة')} · ${row['code']}';
      } else if (action == 'book_activate') {
        message = bi('Book activated', 'تم تفعيل الدفتر');
      } else if (action == 'book_draft') {
        message = bi('Book draft saved', 'تم حفظ مسودة الدفتر');
      }
      if (action == 'auto' || lines != null) message += ' · ${result['count']}';
      if (['receive', 'cash', 'post'].contains(action))
        message += ' · ${opLabel('draft')} #${result['journal_id']}';
      await refresh();
      if (mounted && action == 'category' && row != null) {
        _restoreCategoryFocus();
      }
    });
  }

  Widget button(String title, VoidCallback? fn, {bool primary = false}) =>
      primary
      ? FilledButton(onPressed: fn, child: Text(title))
      : OutlinedButton(onPressed: fn, child: Text(title));
  Widget link(String k) => _link(opLabel(k), () => go(k));
  Widget journal(Data r) => r['journal_id'] == null
      ? const Text('—')
      : _link(
          '#${r['journal_id']} · ${r['journal_status'] == 'final' ? opLabel("posted") : opLabel("draft")}',
          () => host._review(journalId: r['journal_id']),
        );
  Widget finalButton(Data r) => admin && r['journal_status'] == 'draft'
      ? button(
          opLabel('final'),
          () => submit(
            'final',
            row: r,
            body: {},
            warning: bi(
              'Post journal #${r['journal_id']} permanently?',
              'ترحيل القيد رقم ${r['journal_id']} نهائياً؟',
            ),
          ),
        )
      : const Text('—');
  Widget rail(_ChooseTask choose) {
    Widget task(String title, VoidCallback open) => button(title, choose(open));
    Widget link(String k) => task(opLabel(k), () {
      go(k);
      if (k == 'repairs') run(loadRepairs);
    });
    Widget bankAction(String title, VoidCallback open) =>
        button(title, scope.isEmpty ? null : choose(open));
    Widget group(String en, String ar, List<Widget> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            bi(en, ar),
            style: const TextStyle(
              color: financeOliveDark,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        for (final item in items)
          Padding(padding: const EdgeInsets.only(bottom: 5), child: item),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (purchasing) ...[
          group('Procurement', 'المشتريات', [
            for (final k in _procurement) link(k),
          ]),
          group('Assets', 'الأصول', [link('source'), link('book')]),
        ] else if (fa) ...[
          group('Transactions', 'الحركات', [
            link('repairs'),
            task(
              bi('What-if analysis', 'محاكاة الإهلاك'),
              () => showAssetForecast(
                context,
                body: const {},
                scale: scale,
                currency: host.currency,
              ),
            ),
            if (host._hasAssetRegister)
              task(_assetRegisterLabel, host._openAssetRegister),
            if (scope != '')
              for (final k in [
                if (!host._hasAssetRegister) 'add',
                'upload',
                if (admin) 'migration',
              ])
                task(opLabel(k), () => edit(k)),
            for (final k in [
              'asset',
              if (!host._hasAssetRegister) 'source',
              'inquiry',
              ..._events,
              'event',
            ])
              link(k),
          ]),
          group('Procurement', 'المشتريات', [
            for (final k in _procurement) link(k),
          ]),
          group('Setup', 'الإعداد', [link('book'), link('category')]),
        ] else ...[
          group('Cash management', 'إدارة النقدية', [
            for (final k in ['reconcile', 'balances'])
              if (k != view) link(k),
          ]),
          group('Bank statements', 'كشوف البنك', [
            bankAction(
              opLabel('manual_statement'),
              () => edit('manual_statement'),
            ),
            bankAction(
              bi('Import from Excel', 'استيراد من Excel'),
              () => edit('statement'),
            ),
            bankAction(opLabel('statement'), () => go('statement')),
          ]),
          group('Reconciliation', 'التسوية', [
            if (admin) bankAction(opLabel("auto"), () => autoMatch(scope)),
            bankAction(opLabel('statement_line'), () => go('statement_line')),
          ]),
          group('External cash transactions', 'حركات النقدية الخارجية', [
            bankAction(
              bi('Create transaction', 'إنشاء حركة'),
              () => edit('cash'),
            ),
            bankAction(opLabel('cash'), () => go('cash')),
            bankAction(opLabel('position'), () => go('position')),
          ]),
        ],
        group('Accounting', 'المحاسبة', [
          if (!fa) task(_fxTitle, host._showExchangeRates),
          if (!fa)
            for (final entry in categories['CM']!.entries)
              task(
                ui('إنشاء قيد ${entry.value}'),
                () => host._start(entry.key),
              ),
          task(
            bi('Review journal entries', 'مراجعة القيود'),
            () => host._review(),
          ),
          task(
            bi('Accounting periods', 'الفترات المحاسبية'),
            host._showPeriods,
          ),
        ]),
      ],
    );
  }

  void _back() {
    if (busy || host.busy) return;
    if (migrationReview != null) {
      editMigrationInputs();
    } else if (form == 'book') {
      cancelBook();
    } else if (form == 'pr' && returnToRepairs) {
      returnToRepairs = false;
      go('repairs');
    } else if (form.isNotEmpty) {
      go(view);
    } else if (view == 'repairs' && (incident != null || analysis)) {
      updateForm(() {
        if (incident != null) {
          incident = null;
        } else {
          analysis = false;
        }
      });
      top();
    } else if (!fa && view != 'bank_setup' && view != 'reconcile') {
      go('reconcile');
    } else {
      host._back();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (inRegister) return accountingDialog();
    final heading = _wrap([
      button(bi('Back', 'رجوع'), busy ? null : _back),
      Text(
        editingCategory
            ? bi('Edit asset category', 'تعديل فئة الأصول')
            : opLabel(form == '' ? view : form),
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 21,
          color: financeOliveDark,
        ),
      ),
      if (scope != '' &&
          form.isEmpty &&
          view != 'bank_setup' &&
          view != 'book' &&
          view != 'repairs')
        _filter(
          view == 'balances' || view == 'reconcile'
              ? bi('Account for actions', 'حساب العمليات')
              : opLabel(scopeKind),
          scope,
          {
            for (final r in availableScopes)
              r['code']: '${r["code"]} · ${r["body"]["description"]}',
          },
          (v) {
            scopeTo(v);
            if (view == 'balances' || view == 'reconcile') {
              setState(() {});
            } else {
              go(view);
            }
          },
          width: 240,
        ),
      if (admin && fa && form.isEmpty && (view == 'asset' || view == 'source'))
        button(
          assetInboxLabel,
          busy
              ? null
              : () async {
                  await showWorkspaceDialog<void>(
                    context: context,
                    builder: (_) =>
                        AssetInbox(request: host.widget.request, book: scope),
                  );
                  if (mounted) await run(refresh);
                },
        ),
      Text(host.currency),
      if (form.isEmpty)
        button(bi('Refresh', 'تحديث'), busy ? null : () => run(refresh)),
    ]);
    return WorkspaceBackScope(
      onBack: _back,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: form.isEmpty && view != 'bank_setup'
                ? _taskHeader(heading, _taskButton(context, rail))
                : heading,
          ),
          if (busy || host.busy) const LinearProgressIndicator(),
          Expanded(
            child: AbsorbPointer(
              absorbing: busy || host.busy,
              child: SingleChildScrollView(
                controller: scroll,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != '' || host.error != '' || message != '')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(
                          [
                            error,
                            ui(host.error),
                            message,
                          ].where((s) => s != '').join(' · '),
                          style: TextStyle(
                            color: error != '' || host.error != ''
                                ? _financeError
                                : financeOlive,
                          ),
                        ),
                      ),
                    if (view == 'repairs')
                      ...repairWorkspace()
                    else if (form != '')
                      KeyedSubtree(key: ValueKey(form), child: editor())
                    else
                      LayoutBuilder(
                        builder: (context, c) {
                          if (!fa && view == 'bank_setup') {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: bankSetup(),
                            );
                          }
                          final body = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (scope.isEmpty &&
                                  fa &&
                                  (view == 'asset' || view == 'source')) ...[
                                tiles(),
                                const SizedBox(height: 14),
                              ],
                              if (!fa && view == 'reconcile')
                                ...reconciliation()
                              else if (!fa && view == 'balances')
                                ...balances()
                              else if (!fa && scope.isEmpty)
                                ...noAccounts()
                              else if (scope == '' &&
                                  view != 'book' &&
                                  !_procurement.contains(view))
                                _panel(bi('Get started', 'ابدأ هنا'), [
                                  Text(
                                    bi(
                                      'Activate a corporate book before adding assets.',
                                      'فعّل دفتراً مؤسسياً قبل إضافة الأصول.',
                                    ),
                                  ),
                                  if (rows('book_draft').isNotEmpty)
                                    button(
                                      bi(
                                        'View book drafts',
                                        'عرض مسودات الدفاتر',
                                      ),
                                      () => go('book'),
                                      primary: true,
                                    )
                                  else if (admin)
                                    button(
                                      bi('Create', 'إنشاء') +
                                          ' · ' +
                                          opLabel(scopeKind),
                                      () => edit(scopeKind),
                                      primary: true,
                                    ),
                                ])
                              else
                                ...content(),
                            ],
                          );
                          return body;
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String assetQueue(Data r) {
    if (r['state'] != 'ready') return r['state'];
    final Data b = r['body'];
    if (!host._isOpen('FA', b['day'].toString().substring(0, 7)))
      return 'exception';
    for (final k in ['expense', 'reserve', 'costAccount', 'clearing']) {
      if (b[k] is List &&
          usesDisabled(cfg, [
            {'codes': b[k]},
          ]))
        return 'exception';
    }
    return 'ready';
  }

  Widget tiles() {
    final pending = assets.where((r) => _queues.contains(r['state']));
    final active = assets.where(
      (r) =>
          r['state'] == 'posted' &&
          (r['journal_status'] == 'final' ||
              r['body']['origin'] == 'Migration'),
    );
    return LayoutBuilder(
      builder: (context, c) {
        final factor = MediaQuery.textScalerOf(context).scale(1);
        final width = c.maxWidth >= 700 * factor
            ? (c.maxWidth - 48) / 5
            : math.min(c.maxWidth, 164.0 * factor);
        return _wrap([
          for (final k in ['asset', ..._events])
            SizedBox(
              width: width,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: Size(0, 145 * factor),
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 6,
                  ),
                  backgroundColor: view == k || k == 'asset' && view == 'source'
                      ? financeSelection
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onPressed: () => go(k),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      k == 'asset' ? bi('Additions', 'الإضافات') : opLabel(k),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (k == 'asset')
                      for (final s in [
                        'new',
                        'exception',
                        'ready',
                        if (pending.any((r) => r['state'] == 'hold')) 'hold',
                      ])
                        Text(
                          '${pending.where((r) => assetQueue(r) == s).length}  ${opLabel(s)}',
                          style: TextStyle(
                            color:
                                s == 'exception' &&
                                    pending.any((r) => assetQueue(r) == s)
                                ? _financeError
                                : financeOlive,
                            fontSize: 13,
                          ),
                        )
                    else ...[
                      Text(
                        '${active.where((r) => k != "depreciation" || r["body"]["months"] < int.parse(r["body"]["life"])).length}',
                        style: const TextStyle(fontSize: 26),
                      ),
                      Text(bi('Active assets', 'أصول نشطة')),
                    ],
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }

  List<Widget> batchActions(List<Data> results) {
    if (!admin) return [];
    final shown = results
        .take(limit)
        .where((r) => !fa || r['body']['book'] == scope);
    final drafts = shown.where((r) => r['journal_status'] == 'draft');
    final eligible = shown.where(
      (r) =>
          r['kind'] == 'receipt' &&
          r['body']['type'] == 'asset' &&
          r['state'] == 'received' &&
          r['journal_status'] == 'final',
    );
    final ready = shown.where(
      (r) => r['kind'] == 'asset' && assetQueue(r) == 'ready',
    );
    Widget batch(
      String action,
      Iterable<Data> targets,
      String label,
      String after,
    ) {
      final group = targets.take(200).toList();
      return button(
        '$label (${group.length})',
        () => submit(
          'batch',
          body: {'action': action},
          lines: [
            for (final r in group) {'id': r['id'], 'version': r['version']},
          ],
          after: after,
          warning:
              bi(
                '${label} for $scope? Only these visible rows will be processed.',
                '${label} في $scope؟ ستتم معالجة السطور الظاهرة التالية فقط.',
              ) +
              '\n' +
              group
                  .map(
                    (r) => action == 'final'
                        ? '#${r["journal_id"]}'
                        : r['body']['number'] ?? r['code'],
                  )
                  .join(', '),
        ),
      );
    }

    return [
      if (eligible.isNotEmpty)
        batch('transfer', eligible, opLabel('transferMass'), 'source'),
      if (ready.isNotEmpty)
        batch(
          'post',
          ready,
          bi(
            'Post ready assets · draft journals',
            'ترحيل الأصول الجاهزة وإنشاء مسودات قيود',
          ),
          'inquiry',
        ),
      if (drafts.isNotEmpty) batch('final', drafts, opLabel('final'), view),
    ];
  }

  List<Widget> content() {
    final purchase = _procurement.contains(view);
    final assetList = view == 'asset' || view == 'source';
    final event = _events.contains(view);
    final criteria = <String, String>{
      if (fa && (assetList || view == 'inquiry')) ...{
        'po': bi('PO number', 'رقم أمر الشراء'),
        'supplier': bi('Supplier', 'المورد'),
        'invoice': bi('Invoice number', 'رقم الفاتورة'),
        'project': bi('Project', 'المشروع'),
      },
    };
    final results = all.where((r) {
      final Data b = r['body'];
      if (view == 'statement_line' &&
          statementId != null &&
          r['parent_id'] != statementId)
        return false;
      if (purchase && b['type'] == 'asset' && b['book'] != scope) return false;
      if (view == 'book') {
        if (r['kind'] != 'book' && r['kind'] != 'book_draft') return false;
      } else if (purchase || view == scopeKind) {
        if (r['kind'] != view) return false;
      } else if (b[scopeKind] != scope)
        return false;
      else if (assetList) {
        if (r['kind'] != 'asset' || !_queues.contains(r['state'])) return false;
      } else if (view == 'inquiry' || event) {
        if (r['kind'] != 'asset' ||
            !(event ? ['posted'] : ['posted', 'retired']).contains(r['state']))
          return false;
      } else if (r['kind'] != view)
        return false;
      return (queue == '' ||
              queue == (assetList ? assetQueue(r) : r['state'])) &&
          filters.entries.every(
            (e) => (b[e.key] ?? '').toString().toLowerCase().contains(
              e.value.toLowerCase(),
            ),
          ) &&
          '${r["code"]} ${b.values.join(" ")}'.toLowerCase().contains(
            query.toLowerCase(),
          );
    }).toList();
    if (purchase) return purchaseRegister(results);
    if (assetList || view == 'inquiry') {
      // Keep unnumbered and legacy identifiers after the numeric sequence.
      results.sort((a, b) {
        final left = '${a["body"]["number"] ?? ""}';
        final right = '${b["body"]["number"] ?? ""}';
        final x = BigInt.tryParse(left, radix: 10);
        final y = BigInt.tryParse(right, radix: 10);
        if (x == null && y == null) return left.compareTo(right);
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      });
    }
    return [
      if (fa && !['book', 'category'].contains(view)) tiles(),
      if (view == 'book') bookLedger(),
      if (view == 'book' && scope.isNotEmpty)
        _wrap([
          RecordValue(
            label: bi('Selected book', 'الدفتر المحدد'),
            value: scope,
          ),
          button(opLabel('category'), () => go('category')),
        ]),
      const SizedBox(height: 12),
      if (view == 'position')
        ...position()
      else ...[
        _wrap([
          if (['cash', 'statement'].contains(view) ||
              admin && ['book', 'category'].contains(view))
            button(
              bi('Create', 'إنشاء') + ' · ' + opLabel(view),
              () => edit(view),
              primary: true,
            ),
          if (assetList || view == 'inquiry')
            if (host._hasAssetRegister)
              button(
                _assetRegisterLabel,
                host._openAssetRegister,
                primary: true,
              )
            else
              button(opLabel('add'), () => edit('add'), primary: true),
          if (assetList || view == 'inquiry')
            button(opLabel('upload'), () => edit('upload')),
          if (admin && (assetList || view == 'inquiry'))
            button(opLabel('migration'), () => edit('migration')),
          if (view == 'inquiry')
            button(bi('Pending additions', 'إضافات معلقة'), () => go('asset')),
          if (assetList) link('receipt'),
          ...batchActions(results),
          if (view == 'statement_line' && statementId != null)
            button(
              bi('All statements', 'كل الكشوف'),
              () => go('statement_line'),
            ),
          if (view == 'statement_line') link('statement'),
        ]),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: ValueKey((view, scope)),
          child: _panel(bi('Search', 'بحث'), [
            _wrap([
              _text(
                bi('Search all fields', 'بحث في كل الحقول'),
                query,
                (s) => setState(() => query = s),
                width: 215,
              ),
              if (view == 'book')
                _filter(bi('Status', 'الحالة'), queue, {
                  '': bi('All', 'الكل'),
                  'draft': opLabel('draft'),
                  'active': opLabel('active'),
                }, (v) => setState(() => queue = v)),
              if (assetList || view == 'statement_line')
                _filter(bi('Queue', 'قائمة الانتظار'), queue, {
                  '': bi('All', 'الكل'),
                  if (assetList) 'exception': opLabel('exception'),
                  for (final s in assetList ? _queues : ['open', 'matched'])
                    s: opLabel(s),
                }, (v) => setState(() => queue = v)),
              for (final e in criteria.entries)
                _text(
                  e.value,
                  filters[e.key] ?? '',
                  (v) => setState(() => filters[e.key] = v),
                  width: 165,
                ),
            ]),
          ]),
        ),
        if (event)
          Text(
            bi(
              'Choose an active asset. Post its acquisition journal first.',
              'اختر أصلاً نشطاً بعد ترحيل قيد الإضافة نهائياً.',
            ),
          ),
        if (assetList && results.any((r) => assetQueue(r) == 'exception'))
          Text(
            bi(
              'Exception · Check the open FA month and enabled account segments before posting.',
              'استثناء · راجع فتح شهر الأصول وتفعيل المقاطع قبل الترحيل.',
            ),
            style: const TextStyle(color: _financeError),
          ),
        if (view == 'book')
          bookTable(results.take(limit))
        else
          grid(results.take(limit)),
        if (results.length > limit)
          button(
            bi('Show more', 'عرض المزيد'),
            () => setState(() => limit += 40),
          ),
      ],
    ];
  }

  Widget grid(Iterable<Data> results) {
    final status = bi('Status', 'الحالة'),
        action = bi('Action', 'الإجراء'),
        description = bi('Description', 'الوصف'),
        units = bi('Units', 'الوحدات'),
        amount = bi('Amount', 'المبلغ'),
        day = bi('Date', 'التاريخ'),
        po = bi('PO number', 'رقم أمر الشراء'),
        supplier = bi('Supplier', 'المورد'),
        entry = bi('Journal', 'القيد'),
        account = bi('Account', 'الحساب'),
        cost = bi('Cost', 'التكلفة'),
        reference = bi('Reference', 'المرجع'),
        asset = bi('Asset number', 'رقم الأصل');
    final headings = switch (view) {
      'category' => [
        reference,
        if (admin) action,
        description,
        bi('Business unit', 'وحدة الأعمال'),
        bi('Default life (years)', 'العمر الافتراضي بالسنوات'),
        account,
        bi('Clearing', 'التسوية'),
        bi('Reserve', 'المجمع'),
        bi('Expense', 'المصروف'),
      ],
      'cash' => [
        reference,
        day,
        description,
        action,
        amount,
        bi('Destination', 'الوجهة'),
        entry,
        status,
      ],
      'statement' => [
        reference,
        bi('Opening', 'الافتتاحي'),
        bi('Closing', 'الختامي'),
        bi('Unmatched', 'غير مطابق'),
        action,
      ],
      'statement_line' => [
        action,
        status,
        day,
        reference,
        amount,
        bi('Statement', 'الكشف'),
        entry,
      ],
      'asset' || 'source' => [
        asset,
        bi('Serial number', 'الرقم المسلسل'),
        description,
        status,
        action,
        cost,
        units,
        bi('In service', 'بدء الخدمة'),
        bi('Category', 'الفئة'),
        supplier,
        po,
        bi('Receipt', 'الاستلام'),
        bi('Invoice', 'الفاتورة'),
        bi('Project', 'المشروع'),
        bi('Source', 'المصدر'),
      ],
      _ => [
        asset,
        bi('Serial number', 'الرقم المسلسل'),
        action,
        entry,
        description,
        status,
        cost,
        bi('Accumulated', 'مجمع الإهلاك'),
        bi('Book value', 'القيمة الدفترية'),
        day,
        bi('Location', 'الموقع'),
        bi('Employee', 'الموظف'),
        bi('Comments', 'تعليقات'),
      ],
    };
    List<Widget> cells(Data r) {
      final Data b = r['body'];
      final String state = r['state'], code = r['code'];
      Text val(String k) => Text('${b[k] ?? "—"}');
      Text combo(String k) =>
          Text(b[k].join('-'), textDirection: TextDirection.ltr);
      final stateText = Text(
        opLabel(r['kind'] == 'asset' ? assetQueue(r) : state),
      );
      switch (view) {
        case 'category':
          return [
            Text(code, textDirection: TextDirection.ltr),
            if (admin)
              OutlinedButton(
                focusNode: lastCategoryId != null && lastCategoryId == r['id']
                    ? categoryEditButton
                    : null,
                onPressed: state == 'active' && !busy
                    ? () => edit('category', r)
                    : null,
                child: Text(bi('Edit', 'تعديل')),
              ),
            val('description'),
            val('unit'),
            Text(assetLifeYears(b['life']), textDirection: TextDirection.ltr),
            for (final k in ['costAccount', 'clearing', 'reserve', 'expense'])
              if (b[k] == null) const Text('—') else combo(k),
          ];
        case 'cash':
          return [
            Text(code),
            val('day'),
            val('description'),
            Text(opLabel(b['action'])),
            Text(fmt(b['amount'])),
            val('target'),
            journal(r),
            finalButton(r),
          ];
        case 'statement':
          return [
            Text(code),
            Text(fmt(b['opening'])),
            Text(fmt(b['closing'])),
            Text(
              '${rows("statement_line").where((l) => l["parent_id"] == r["id"] && l["state"] == "open").length}',
            ),
            _link(opLabel('statement_line'), () => openStatement(r)),
          ];
        case 'statement_line':
          return [
            if (!admin)
              const Text('—')
            else if (state == 'matched')
              button(
                opLabel('unmatch'),
                () => submit('unmatch', row: r, body: {}, warning: b['ref']),
              )
            else
              button(opLabel('match'), () => edit('match', r)),
            stateText,
            val('day'),
            val('ref'),
            Text(fmt(b['amount'])),
            val('statement'),
            val('match'),
          ];
        case 'asset':
        case 'source':
          return [
            val('number'),
            val('serial'),
            _link(
              b['description'] == '' ? opLabel('prepare') : b['description'],
              () => edit('prepare', r),
            ),
            stateText,
            if (assetQueue(r) == 'ready' && admin)
              button(
                opLabel('post'),
                () => submit(
                  'post',
                  row: r,
                  body: {},
                  after: 'inquiry',
                  warning: bi(
                    'Capitalize ${b["number"]} for ${fmt(b["cost"])} ${host.currency} and create a draft FA journal?',
                    'ترحيل الأصل ${b["number"]} بمبلغ ${fmt(b["cost"])} ${host.currency} وإنشاء مسودة قيد؟',
                  ),
                ),
                primary: true,
              )
            else if (isWarehouseDraft(r))
              _wrap([
                button(
                  bi('Edit draft', 'تعديل المسودة'),
                  () => edit('prepare', r),
                ),
                if (admin && r['state'] != 'hold')
                  button(
                    bi('Migrate draft', 'ترحيل المسودة'),
                    () => edit('migration', r),
                  ),
              ])
            else
              button(opLabel('prepare'), () => edit('prepare', r)),
            Text(fmt(b['cost'])),
            val('units'),
            val('day'),
            val('category'),
            val('supplier'),
            val('po'),
            val('receipt'),
            val('invoice'),
            val('project'),
            if (b['origin'] == 'Warehouse')
              Text(bi('Warehouse draft', 'مسودة من المخزن'))
            else
              val('origin'),
          ];
        default:
          return [
            val('number'),
            val('serial'),
            if (view == 'event')
              Text(opLabel(b['action']))
            else if (r['journal_status'] == 'draft')
              finalButton(r)
            else if (view == 'depreciation' &&
                b['months'] == int.tryParse('${b["life"]}'))
              Text(bi('Fully depreciated', 'مُهلك بالكامل'))
            else if (_events.contains(view) && admin)
              button(opLabel(view), () => edit(view, r))
            else
              _link(bi('Details', 'التفاصيل'), () => edit('details', r)),
            if (r['kind'] == 'asset' && b['origin'] == 'Migration')
              _link(
                opLabel('historical_depreciation'),
                () => edit('details', r),
              )
            else
              journal(r),
            val('description'),
            stateText,
            Text(fmt(b['cost'])),
            Text(fmt(b['accumulated'])),
            Text(
              fmt(
                state == 'retired'
                    ? 0
                    : BigInt.parse(b['cost']) - BigInt.parse(b['accumulated']),
              ),
            ),
            val('day'),
            val('location'),
            val('employee'),
            val('comments'),
          ];
      }
    }

    return _table(headings, [for (final r in results) cells(r)]);
  }

  List<Widget> position() {
    final entries = ledger.where((e) => e['bank'] == scope);
    final matched = rows(
      'statement_line',
    ).map((r) => r['body']['match']).toSet();
    BigInt sum(bool cleared) => entries
        .where((e) => !cleared || matched.contains(e['key']))
        .fold(BigInt.zero, (n, e) => n + BigInt.parse(e['amount']));
    return [
      _panel(bi('Final journals only', 'القيود النهائية فقط'), [
        _wrap([
          RecordValue(
            label: bi('Ledger balance', 'رصيد الأستاذ'),
            value: fmt(sum(false)),
          ),
          RecordValue(label: bi('Reconciled', 'مطابق'), value: fmt(sum(true))),
          RecordValue(
            label: bi('Outstanding', 'غير مطابق'),
            value: fmt(sum(false) - sum(true)),
          ),
          link('statement_line'),
        ]),
      ]),
      _table(
        [
          bi('Journal / line', 'قيد / سطر'),
          bi('Date', 'التاريخ'),
          bi('Source', 'المصدر'),
          bi('Reference', 'المرجع'),
          bi('Amount', 'المبلغ'),
          bi('Status', 'الحالة'),
        ],
        [
          for (final e in entries.take(limit))
            [
              _link(e['key'], () => host._review(journalId: e['journal_id'])),
              Text(e['day']),
              Text(e['source']),
              Text(e['ref']),
              Text(fmt(e['amount'])),
              Text(opLabel(matched.contains(e['key']) ? 'matched' : 'open')),
            ],
        ],
      ),
      if (entries.length > limit)
        button(
          bi('Show more', 'عرض المزيد'),
          () => setState(() => limit += 40),
        ),
    ];
  }
}
