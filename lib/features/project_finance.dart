part of 'finance.dart';

/// Project finance is always scoped to the selected project. The server owns
/// policy, rounding, reservations, document creation and the journal order.
class ProjectFinancePanel extends StatefulWidget {
  const ProjectFinancePanel({
    super.key,
    required this.workspace,
    required this.project,
    required this.tab,
    required this.admin,
    required this.request,
    required this.refresh,
    this.contractId,
    this.lineId,
    this.asOf,
    this.onOpenDocument,
  });

  final Data workspace, project;
  final String tab;
  final String? contractId, lineId, asOf;
  final bool admin;
  final Future<dynamic> Function(String, Data) request;
  final Future<void> Function() refresh;
  final Future<void> Function(String, String)? onOpenDocument;

  @override
  State<ProjectFinancePanel> createState() => _ProjectFinanceState();
}

abstract class ProjectFinanceState extends State<ProjectFinancePanel> {
  String? get nextStep;
  Object get selectionKey;
}

class _ProjectFinanceState extends ProjectFinanceState
    with _FinanceFields<ProjectFinancePanel>, _FinanceTable {
  @override
  Object get selectionKey => (selection, day, period, status, page);
  @override
  String? get nextStep {
    if (lines.isEmpty)
      return bi('Add a contract line first.', 'أضف بند عقد أولاً.');
    if (widget.workspace['setup'] == null)
      return bi('Activate the ledger first.', 'فعّل دفتر الأستاذ أولاً.');
    if (busy)
      return bi(
        'Wait for the project figures to load.',
        'انتظر تحميل بيانات المشروع.',
      );
    if (error.isNotEmpty || reloadRequired || data == null) return null;
    if (widget.tab == 'reports')
      return bi(
        'Check the contract line and period filters before comparing billing and revenue.',
        'راجع مرشح بند العقد والفترة قبل مقارنة الفوترة والإيراد.',
      );
    if (selection.isEmpty)
      return bi('Choose a contract line.', 'اختر بند العقد.');
    if (widget.tab == 'proposals') {
      final visible = filteredProposals;
      final offset = math.min(page, math.max(0, (visible.length - 1) ~/ 10));
      final shown = visible.skip(offset * 10).take(10);
      if (shown.length == 1) {
        final p = shown.first;
        if (p['state'] == 'draft')
          return bi(
            'The displayed invoice is a draft. An administrator can review and use Complete invoice here.',
            'الفاتورة المعروضة مسودة. يمكن للمسؤول مراجعتها واختيار إكمال الفاتورة هنا.',
          );
        if (p['state'] == 'reserved')
          return bi(
            'This proposal is reserved. Choose Review proposal and check the evidence, amounts and accounts before confirming.',
            'المقترح محجوز. اختر مراجعة المقترح وتحقق من الإثبات والمبالغ والحسابات قبل التأكيد.',
          );
      }
      if (shown.isNotEmpty)
        return bi(
          'Check the status and Evidence and amounts for the specific proposal.',
          'راجع حالة المقترح المعني وافتح الأدلة والمبالغ.',
        );
      if (status.isNotEmpty)
        return bi(
          'Clear the proposal status filter to check other states.',
          'امسح مرشح حالة المقترح لعرض الحالات الأخرى.',
        );
    }
    if (effectiveRule == null)
      return bi(
        'No approved rule appears for this line and date. Check Line rules and the effective date.',
        'لا تظهر قاعدة معتمدة لهذا البند والتاريخ. راجع قواعد البند وتاريخ السريان.',
      );
    return bi(
      'An approved rule is loaded. In Financial proposals, use Preview amounts to check eligibility for this date.',
      'توجد قاعدة معتمدة. استخدم معاينة المبالغ في المقترحات المالية للتحقق من الاستحقاق لهذا التاريخ.',
    );
  }

  Data? data;
  bool busy = false, reloadRequired = false;
  String error = '',
      selection = '',
      day = '',
      period = '',
      status = '',
      obligation = '';
  int epoch = 0, page = 0, rulePage = 0;
  Data draft = {};
  final attempts = <String, String>{};
  final notice = GlobalKey();

  Data get project => widget.project;
  Data get setup => widget.workspace['setup'];
  int get scale => setup['ledger']['scale'];
  String get currency => setup['ledger']['currency'];
  List<Data> workspaceRows(String key) =>
      (widget.workspace[key] as List? ?? const []).cast<Data>();
  List<Data> rows(String key) => (data?[key] as List? ?? const []).cast<Data>();
  List<Data> get lines => workspaceRows('lines')
      .where(
        (l) =>
            l['project_id'] == project['id'] &&
            (widget.contractId == null ||
                widget.contractId == '' ||
                l['contract_id'] == widget.contractId),
      )
      .toList();
  Data? byId(String key, dynamic id) =>
      workspaceRows(key).where((r) => r['id'] == id).firstOrNull;
  Data get line => lines.firstWhere((l) => l['id'] == selection);
  Data? get customer => byId('customers', line['customer_id'])?['profile'];
  String lineTitle(Data l) => [
    byId('contracts', l['contract_id'])?['reference'],
    l['code'],
    l['name'],
  ].whereType<String>().join(' · ');
  String fmt(Object? minorValue) {
    final n = BigInt.tryParse('$minorValue');
    if (n == null) return '—';
    return '${n.isNegative ? "-" : ""}${money(n.abs(), scale)}';
  }

  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void didUpdateWidget(ProjectFinancePanel old) {
    super.didUpdateWidget(old);
    if (old.project['id'] != project['id'] ||
        old.contractId != widget.contractId ||
        old.lineId != widget.lineId ||
        old.tab != widget.tab ||
        old.admin != widget.admin ||
        old.asOf != widget.asOf ||
        (selection.isNotEmpty && !lines.any((l) => l['id'] == selection)) ||
        (selection.isEmpty && widget.tab != 'reports' && lines.isNotEmpty)) {
      reset();
    } else if (old.workspace != widget.workspace && !busy && lines.isNotEmpty) {
      run(load);
    }
  }

  void reset() {
    epoch++;
    busy = reloadRequired = false;
    data = null;
    error = status = period = obligation = '';
    attempts.clear();
    final today = dayKey(DateTime.now());
    final start = project['cutover'] as String? ?? '';
    day = widget.asOf?.isNotEmpty == true
        ? widget.asOf!
        : today.compareTo(start) < 0
        ? start
        : today;
    if (widget.tab == 'reports' && widget.asOf?.isNotEmpty == true) {
      period = day.substring(0, 7);
    }
    final requested = widget.lineId;
    chooseLine(
      lines.any((l) => l['id'] == requested)
          ? requested!
          : widget.tab == 'reports'
          ? ''
          : lines.firstOrNull?['id'] ?? '',
    );
    if (lines.isNotEmpty && widget.workspace['setup'] != null) run(load);
  }

  void chooseLine(String value) {
    selection = value;
    error = status = obligation = '';
    page = rulePage = 0;
    draft = {};
  }

  void change(VoidCallback fn) => setState(fn);
  Future<dynamic> request(String action, Data body) =>
      widget.request(action, {'project_id': project['id'], ...body});

  Future<void> load() async {
    final ticket = epoch;
    final result = await request('pf_load', {
      if (widget.tab == 'reports' && period.isNotEmpty) 'period': period,
    });
    if (!mounted || epoch != ticket) return;
    data = result as Data;
    reloadRequired = false;
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    final ticket = epoch;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await work();
    } catch (e) {
      if (!mounted || ticket != epoch) return;
      if (e is PostgrestException &&
          {'pf_stale', 'stale', 'ar_changed'}.contains(e.message)) {
        reloadRequired = true;
      }
      error = switch (e) {
        FormatException() => ui(e.message),
        PostgrestException() => issue(e.message),
        _ => bi(
          'Connection interrupted. Refresh to check the latest status before retrying.',
          'انقطع الاتصال. حدّث البيانات لمراجعة الحالة قبل إعادة المحاولة.',
        ),
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = notice.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx);
      });
    } finally {
      if (mounted && ticket == epoch) setState(() => busy = false);
    }
  }

  // Retry an unchanged, unacknowledged request with its original id. Force a
  // fresh read before another action if the write or its response was lost.
  Future<void> write(String action, Data body, String success) async {
    final ticket = epoch;
    final key = jsonEncode([project['id'], action, body]);
    final id = attempts.putIfAbsent(key, () => const Uuid().v4());
    reloadRequired = true;
    try {
      await request(action, {...body, 'request_key': id});
    } on PostgrestException catch (e) {
      if (mounted && ticket == epoch) {
        reloadRequired = {
          'stale',
          'pf_stale',
          'ar_changed',
          'pf_changed',
        }.contains(e.message);
      }
      rethrow;
    }
    if (!mounted || ticket != epoch) return;
    attempts.remove(key);
    showFeedback(context, success);
    await load();
    if (mounted && ticket == epoch) await widget.refresh();
  }

  String issue(String? code) => switch (code) {
    'access_denied' => bi(
      'You do not have permission for this action.',
      'لا تملك صلاحية هذا الإجراء.',
    ),
    'period_closed' => bi(
      'Open the accounting period before posting.',
      'افتح الفترة المحاسبية قبل الترحيل.',
    ),
    'pf_stale' || 'pf_changed' || 'stale' => bi(
      'Figures have changed. Refresh and review the updated proposal.',
      'تغيّرت الأرقام. حدّث البيانات وراجع المقترح مجدداً.',
    ),
    'ar_parent' => bi(
      'Post the original invoice first.',
      'رحّل قيد الفاتورة الأصلية أولاً.',
    ),
    'ar_account' || 'pf_account' || 'disabled_segment' => bi(
      'Choose active detail accounts matching the company, project and account type.',
      'اختر حسابات تفصيلية مفعلة تطابق الشركة والمشروع ونوع الحساب.',
    ),
    'pf_overlap' => bi(
      'Use a later effective date after existing versions and documents, or override the latest version before creating its invoice.',
      'اختر تاريخ سريان بعد النسخ والمستندات الحالية أو استبدل آخر نسخة قبل إنشاء فاتورتها.',
    ),
    'pf_override_reason' => bi(
      'Enter a reason for replacing the approved version.',
      'أدخل سبب استبدال النسخة المعتمدة.',
    ),
    'pf_asset' => bi(
      'Awaiting contract asset settlement setup',
      'بانتظار إعداد تسوية أصل العقد',
    ),
    'pf_policy' => bi(
      'Verify the approval reference and the billing and recognition conditions.',
      'راجع مرجع اعتماد السياسة وشروط الفوترة والإثبات.',
    ),
    'pf_rule' => bi(
      'Check the rule dates, limits, approvers and accounts.',
      'راجع تواريخ القاعدة وحدودها والمعتمدين والحسابات.',
    ),
    'pf_none' || 'no_rule' => bi(
      'No active rule on this date.',
      'لا توجد قاعدة فعالة في هذا التاريخ.',
    ),
    'pf_balance' || 'ar_recognize' => bi(
      'The available balance changed. Review the allocation.',
      'تغيّر الرصيد المتاح. راجع التوزيع.',
    ),
    'pf_duplicate' || 'duplicate_reference' => bi(
      'This reference is already in use.',
      'هذا المرجع مُستخدم بالفعل.',
    ),
    'pf_cutover' => bi(
      'Use a date on or after cutover.',
      'اختر تاريخاً من بداية التشغيل أو بعدها.',
    ),
    'pf_scope' => bi(
      'Check the contract line and project assignment.',
      'راجع بند العقد وربطه بالمشروع.',
    ),
    'pf_period' || 'pf_date' => bi(
      'Check the effective date, event date and period.',
      'راجع تاريخ السريان والواقعة والفترة.',
    ),
    'pf_amount' || 'pf_allocation' => bi(
      'Review the amount, available balance and invoice allocation.',
      'راجع المبلغ والرصيد المتاح وتوزيعه على الفواتير.',
    ),
    'pf_locked' || 'pf_key' => bi(
      'Refresh the proposal and check its current status.',
      'حدّث المقترح وراجع حالته الحالية.',
    ),
    'pf_reference' => bi(
      'Enter a unique document number and description.',
      'أدخل رقم مستند فريداً وبياناً.',
    ),
    'pf_customer' => bi(
      'Check the customer, site and receivables account.',
      'راجع العميل وموقع الفوترة وحساب الذمم.',
    ),
    'pf_opening' => bi(
      'Recheck pre-cutover invoices and enter the reconciliation reference under Measurement.',
      'راجع فواتير ما قبل بدء الاحتساب وأدخل مرجع المطابقة في تبويب القياس.',
    ),
    'pf_prerequisite' => bi(
      'Complete the linked document and check posting order.',
      'أكمل المستند المرتبط وراجع ترتيب الترحيل.',
    ),
    'pf_unsupported' => bi(
      'Use the ledger currency without tax or retention.',
      'استخدم عملة الدفتر دون ضريبة أو احتجاز.',
    ),
    _ =>
      _messages[code] != null
          ? ui(_messages[code]!)
          : bi(
              'Check the financial setup and refresh the project.',
              'راجع الإعداد المالي وحدّث المشروع.',
            ),
  };

  Widget heading(String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget dateField(
    String label,
    String value,
    ValueChanged<String> onDate, {
    String key = 'pf-day',
  }) => OutlinedButton.icon(
    key: ValueKey(key),
    icon: const Icon(Icons.calendar_today_outlined, size: 18),
    label: Text('$label  \u2066$value\u2069'),
    onPressed: () async {
      final selected = await showWorkspaceDialog<DateTime>(
        context: context,
        useRootNavigator: false,
        builder: (_) => WorkspaceDateDialog(
          title: label,
          initialDate: DateTime.tryParse(value),
          firstDate: DateTime(1900),
          lastDate: DateTime(2999, 12, 31),
        ),
      );
      if (mounted && selected != null) change(() => onDate(dayKey(selected)));
    },
  );

  Future<bool> confirm(
    String title,
    String details, {
    BuildContext? dialogContext,
    bool Function()? validate,
    List<Widget> content = const [],
  }) async =>
      await showWorkspaceDialog<bool>(
        // A nested confirmation must be owned by the visible review sheet.
        context: dialogContext ?? context,
        useRootNavigator: false,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(
                    title: title,
                    onClose: () => Navigator.pop(ctx, false),
                  ),
                  const SizedBox(height: 12),
                  Text(details),
                  ...content,
                  const SizedBox(height: 16),
                  ActionFooter(
                    actions: [
                      OutlinedButton(
                        autofocus: true,
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(bi('Cancel', 'إلغاء')),
                      ),
                      FilledButton(
                        key: const ValueKey('pf-confirm'),
                        onPressed: () {
                          if (validate == null || validate()) {
                            Navigator.pop(ctx, true);
                          }
                        },
                        child: Text(bi('Confirm', 'تأكيد')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;

  Widget journalLines(List raw) {
    final entries = raw.cast<Data>();
    if (entries.isEmpty) return const SizedBox.shrink();
    final debit = bi('Debit', 'مدين'), credit = bi('Credit', 'دائن');
    Widget account(Data entry) {
      final List codes = entry['codes'];
      final name = setup['values']['2'][codes[2]]?[0];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _code(codes.join('-')),
          if (name != null)
            Text(name, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(510)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in entries) ...[
                const Divider(),
                account(entry),
                _wrap([
                  RecordValue(
                    label: debit,
                    value: fmt(entry['dr']),
                    identifier: true,
                  ),
                  RecordValue(
                    label: credit,
                    value: fmt(entry['cr']),
                    identifier: true,
                  ),
                ]),
              ],
            ],
          );
        }
        return _table(
          [bi('Account', 'الحساب'), debit, credit],
          [
            for (final entry in entries)
              [
                account(entry),
                Text(fmt(entry['dr']), textDirection: TextDirection.ltr),
                Text(fmt(entry['cr']), textDirection: TextDirection.ltr),
              ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return EmptyNotice(
        bi('Add a contract line first.', 'أضف بند عقد أولاً.'),
      );
    }
    if (widget.workspace['setup'] == null) {
      return EmptyNotice(
        bi('Activate the ledger first.', 'فعّل دفتر الأستاذ أولاً.'),
      );
    }
    final report = widget.tab == 'reports';
    final rules = widget.tab == 'rules';
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AbsorbPointer(
            absorbing: busy,
            child: _wrap([
              KeyedSubtree(
                key: const ValueKey('pf-line'),
                child: _filter(
                  bi('Contract line', 'بند العقد'),
                  selection,
                  {
                    if (report) '': bi('All lines', 'كل البنود'),
                    for (final l in lines) l['id']: lineTitle(l),
                  },
                  (value) => change(() => chooseLine(value)),
                  width: 330,
                ),
              ),
              if (!report)
                dateField(
                  bi('As of', 'تاريخ التقييم'),
                  day,
                  (date) => day = date,
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => run(load),
                icon: const Icon(Icons.refresh),
                label: Text(bi('Refresh', 'تحديث')),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          if (busy && data == null) const LinearProgressIndicator(),
          if (busy && data != null)
            Semantics(
              liveRegion: true,
              child: Text(bi('Working…', 'جارٍ التنفيذ…')),
            ),
          Semantics(
            key: notice,
            liveRegion: true,
            child: error.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      error,
                      style: const TextStyle(color: _financeError),
                    ),
                  ),
          ),
          if (data != null)
            AbsorbPointer(
              absorbing: busy || reloadRequired,
              child: FocusScope(
                canRequestFocus: !reloadRequired,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!report) ...[
                      _wrap([
                        RecordValue(
                          label: bi('Line value', 'قيمة البند'),
                          value: '${fmt(line['amount'])} $currency',
                          identifier: true,
                        ),
                        RecordValue(
                          label: bi('AR customer', 'عميل الحسابات'),
                          value: customer?['name'] ?? '—',
                        ),
                        RecordValue(
                          label: bi('Billing site', 'موقع الفوترة'),
                          value: line['site'] ?? '—',
                        ),
                        RecordValue(
                          label: bi('Business unit', 'وحدة الأعمال'),
                          value: project['unit'],
                          identifier: true,
                        ),
                        RecordValue(
                          label: bi('Project segment', 'مقطع المشروع'),
                          value: project['segment'],
                          identifier: true,
                        ),
                      ]),
                      const SizedBox(height: 16),
                    ],
                    if (rules)
                      ...ruleEditor()
                    else if (report)
                      ...reportView()
                    else
                      ...proposalView(),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
