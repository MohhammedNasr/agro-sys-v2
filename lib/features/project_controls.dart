part of 'projects.dart';

const _controlTabs = ['wip', 'variations', 'closing'];
const _costKinds = ['defer', 'recognize', 'undo_release', 'restore'];
const _changes = ['variation', 'approve_change', 'reject_change'];

String _pc(String k) => switch (k) {
  'defer' => bi('Move to WIP', 'تحويل إلى أعمال تحت التنفيذ'),
  'recognize' => bi('Recognize cost', 'الاعتراف بالتكلفة'),
  'restore' => bi('Restore original expense', 'استعادة المصروف الأصلي'),
  'undo_release' => bi('Reverse recognition', 'عكس الاعتراف'),
  'variation' => bi('Request additional scope', 'طلب أعمال إضافية'),
  'approve_change' => bi('Approve change', 'اعتماد التغيير'),
  'reject_change' => bi('Reject change', 'رفض التغيير'),
  'close_month' => bi('Close project month', 'إقفال شهر المشروع'),
  'reopen_month' => bi('Reopen latest month', 'إعادة فتح آخر شهر'),
  'complete_work' => bi('Complete operations', 'إقفال الأعمال'),
  'reopen_work' => bi('Reopen operations', 'إعادة فتح الأعمال'),
  'close_finance' => bi('Close finances', 'الإقفال المالي'),
  'reopen_finance' => bi('Reopen finances', 'إعادة الفتح المالي'),
  'open' => bi('In progress', 'قيد التنفيذ'),
  'operational' => bi('Operations complete', 'مكتمل تشغيلياً'),
  'financial' => bi('Financially closed', 'مقفل مالياً'),
  'original' => bi('Original cost', 'التكلفة الأصلية'),
  'available' => bi('Available to defer', 'متاح للتأجيل'),
  'eligible' => bi('Eligible for recognition', 'متاح للاعتراف'),
  'released' => bi('Already recognized from WIP', 'معترف به من رصيد الأعمال'),
  'asset' => bi('WIP asset account', 'حساب أصل الأعمال تحت التنفيذ'),
  'expense' => bi('Cost of sales account', 'حساب تكلفة المبيعات'),
  'gl_cost' => bi('GL expense', 'مصروف الأستاذ العام'),
  'gl_revenue' => bi('GL revenue', 'إيراد الأستاذ العام'),
  'cost_gap' => bi('Expense difference', 'فرق المصروف'),
  'rev_gap' => bi('Revenue difference', 'فرق الإيراد'),
  'outstanding' => bi('AR outstanding', 'رصيد العملاء المستحق'),
  'commitments' => bi('Open commitments', 'الارتباطات المفتوحة'),
  'through_day' => bi('Closed through', 'مقفل حتى'),
  _ => _pp(k),
};

String _pcError(String k) => switch (k) {
  'pc_unwind' => bi(
    'Reverse recognition and restore WIP before correcting the original cost.',
    'اعكس الاعتراف واستعد المصروف الأصلي قبل تصحيح التكلفة.',
  ),
  'pc_limit' || 'pc_source' => bi(
    'Refresh the cost. Check the eligible amount, date and any later corrections.',
    'حدّث التكلفة وراجع المبلغ المتاح والتاريخ والتصحيحات اللاحقة.',
  ),
  'pc_busy' => bi(
    'Another project update is running. Refresh and retry.',
    'يجري تحديث المشروع. حدّث البيانات وأعد المحاولة.',
  ),
  'pc_scope' => bi(
    'Use a unique line code, positive quantity and price, and fewer weight points than the source task. Check the dates.',
    'استخدم رمز بند فريداً وكمية وسعراً موجبين ووزناً أقل من وزن المهمة الأصلية. راجع التواريخ.',
  ),
  'pc_revise' => bi(
    'The original plan changed. Reject this request and submit a revised one.',
    'تغيرت الخطة الأصلية. ارفض الطلب وقدّم طلباً محدثاً.',
  ),
  'pc_period' => bi(
    'This project month is closed. Choose an open date or reopen the month first.',
    'شهر المشروع مقفل. اختر تاريخاً مفتوحاً أو أعد فتح الشهر أولاً.',
  ),
  'pc_sequence' => bi(
    'Close months in order and reopen the latest first. Finish operations before financial close.',
    'أقفل الشهور بالترتيب وأعد فتح الأحدث أولاً. أنهِ الأعمال قبل الإقفال المالي.',
  ),
  'pc_closed' => bi(
    'Reopen the project in Reconcile and close before making this change.',
    'أعد فتح المشروع من المطابقة والإقفال قبل التعديل.',
  ),
  'pc_unresolved' => bi(
    'Refresh the checklist and resolve outstanding items through the selected date.',
    'حدّث قائمة المطابقة وعالج البنود المعلّقة حتى التاريخ المحدد.',
  ),
  'pc_review' => bi(
    'Review the final profit and AR balance first.',
    'راجع الربح النهائي ورصيد العملاء أولاً.',
  ),
  _ => bi(
    'Check the required fields and enter a reason of at least 3 characters.',
    'راجع الحقول المطلوبة وأدخل سبباً من ٣ أحرف على الأقل.',
  ),
};

String _pcHint(String k) => switch (k) {
  'drafts' => bi(
    'Review draft journals and post or correct them.',
    'راجع مسودات القيود ورحّلها أو صحّحها.',
  ),
  'pending' => bi(
    'Resolve pending cost approvals and financial proposals.',
    'عالج اعتمادات التكاليف والمقترحات المالية المعلقة.',
  ),
  'ap_lines' => bi(
    'Allocate remaining supplier invoice lines.',
    'وزّع بنود فواتير الموردين المتبقية.',
  ),
  'unlinked' => bi(
    'Link posted GL expenses to tasks.',
    'اربط مصروفات الأستاذ المرحّلة بالمهام.',
  ),
  'evidence' => bi(
    'Review pending progress and acceptance evidence.',
    'راجع أدلة التنفيذ والاستلام المعلقة.',
  ),
  'changes' => bi(
    'Approve or reject open change orders.',
    'اعتمد أو ارفض أوامر التغيير المفتوحة.',
  ),
  'receipts' => bi(
    'Match or return outstanding purchase receipts.',
    'طابق أو أعد استلامات المشتريات المفتوحة.',
  ),
  'commitments' => bi(
    'Clear open commitments and reservations.',
    'سوِّ الارتباطات والحجوزات المفتوحة.',
  ),
  'cost_gap' => bi(
    'Reconcile recognized cost with GL expenses.',
    'طابق التكلفة المعترف بها مع مصروفات الأستاذ.',
  ),
  'rev_gap' => bi(
    'Reconcile posted project revenue with GL.',
    'طابق إيراد المشروع المرحّل مع الأستاذ.',
  ),
  'segment_conflict' => bi(
    'Review projects sharing this business unit and segment.',
    'راجع المشاريع التي تشترك في وحدة الأعمال والقطاع.',
  ),
  'delivery' => bi(
    'Complete customer acceptance for all delivery lines.',
    'أكمل استلام العميل لكل بنود التسليم.',
  ),
  'unfinished' => bi(
    'Clear remaining WIP and construction in progress.',
    'سوِّ أرصدة الأعمال والإنشاءات تحت التنفيذ.',
  ),
  'lines_left' => bi(
    'Finish billing, revenue recognition and retention settlements.',
    'أكمل الفوترة والاعتراف بالإيراد وتسوية المحتجزات.',
  ),
  'future' => bi(
    'Review later transactions or select a later date.',
    'راجع المعاملات اللاحقة أو اختر تاريخاً لاحقاً.',
  ),
  'overreleased' => bi(
    'Reverse excess cost recognition after changes to acceptance or revenue.',
    'اعكس التكلفة الزائدة بعد تعديل الاستلام أو الإيراد.',
  ),
  _ => _pc(k),
};

String _pcMoney(dynamic n, int scale) => GroupedAmount.display(money(n, scale));
Widget _pcMetrics(Data row, int scale, String fields) => _wrap([
  for (final k in fields.split(' '))
    if (row[k] != null)
      RecordValue(label: _pc(k), value: _ltr(_pcMoney(row[k], scale))),
]);
Widget _pcSnapshot(Data row, int scale) => _pcMetrics(
  row,
  scale,
  'actual wip expensed gl_cost cost_gap recognized gl_revenue rev_gap profit billed outstanding deferred unbilled cip commitments',
);

List<Data> _deliveryTasks(_ProjectsPageState host) => host
    .rows('nodes')
    .where(
      (n) =>
          (n['project_id'] == null || n['project_id'] == host.projectId) &&
          n['line_id'] != null &&
          ['devices', 'quantity', 'hours', 'days'].contains(n['method']),
    )
    .toList();

class _ProjectControls extends StatefulWidget {
  const _ProjectControls({required this.panel, super.key});
  final _PpmPanelState panel;
  @override
  State<_ProjectControls> createState() => _ProjectControlsState();
}

class _ProjectControlsState extends State<_ProjectControls> {
  _PpmPanelState get panel => widget.panel;
  _ProjectsPageState get host => panel.host;
  Data get status => panel.projectRows('control_status').firstOrNull ?? {};
  String get phase => status['phase'] ?? 'open';
  String get through => _str(status['through_day']);
  List<Data> get history => panel.projectRows('control_history');
  bool get enabled => host.active && phase != 'financial';
  late String day;
  Data? check;
  String failure = '', query = '';
  int pageSize = 15;
  @override
  void initState() {
    super.initState();
    day = host.reportingDay;
    if (panel.section == 'closing') refreshCheck();
  }

  Future<void> refreshCheck() async {
    setState(() {
      check = null;
      failure = '';
    });
    try {
      final r = await host.widget.request('pc_check', {
        'project_id': host.projectId,
        'day': day,
      });
      if (mounted) setState(() => check = r as Data);
    } catch (e) {
      if (mounted) setState(() => failure = _ppError(e));
    }
  }

  Future<void> edit(String kind, [Data? row]) async {
    final answer = await showWorkspaceDialog<Data>(
      context: context,
      useRootNavigator: false,
      builder: (_) =>
          _ControlEditor(panel: panel, kind: kind, source: row ?? {}, day: day),
    );
    if (!mounted || answer == null) return;
    if (kind == 'approve_change') {
      await host.refresh();
    } else {
      panel.showControlResult(kind, answer);
      await panel.load();
    }
  }

  Widget action(
    String k, {
    Data? row,
    bool main = false,
    bool allow = true,
  }) => host.button(
    _pc(k),
    allow ? () => edit(k, row) : null,
    key:
        'pc-$k${row == null ? '' : '-${row["movement"] ?? row["request_id"]}'}',
    primary: main,
  );

  List<Widget> costs() {
    final all = panel.projectRows('holds');
    final filtered = all
        .where(
          (r) => contractSearchKey(
            '${r['source']} ${panel.task(r['task_id'])} ${r['device'] ?? ''}',
          ).contains(contractSearchKey(query)),
        )
        .toList();
    return [
      Text(
        bi(
          'Choose a posted direct expense to defer. The full cost stays in budget usage. Recognition follows customer acceptance and posted revenue, whichever covers less.',
          'اختر مصروفاً مباشراً مرحّلاً لتأجيله. تظل التكلفة كاملة ضمن الموازنة المستخدمة. يتحدد الاعتراف بالأقل بين استلام العميل والإيراد المرحّل.',
        ),
      ),
      if (all.isEmpty) ...[
        Text(
          bi(
            'No eligible costs yet. Allocate a supplier invoice or link a posted expense to a task on a contract line.',
            'لا توجد تكاليف مؤهلة. وزّع فاتورة مورد أو اربط مصروفاً مرحّلاً بمهمة مرتبطة ببند عقد.',
          ),
        ),
        host.button(_pp('costs'), () => panel.selectSection('costs')),
      ] else
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: bi(
              'Source, task or device',
              'المصدر أو المهمة أو الجهاز',
            ),
          ),
          onChanged: (v) => setState(() {
            query = v;
            pageSize = 15;
          }),
        ),
      if (all.isNotEmpty && filtered.isEmpty)
        Text(bi('No matching costs.', 'لا توجد تكاليف مطابقة.')),
      for (final r in filtered.take(pageSize))
        _box([
          _wrap([
            _heading(_str(r['source'])),
            _badge(_str(r['day'])),
            Text(panel.task(r['task_id'])),
            if (r['device'] != null) _badge(r['device']),
          ]),
          _pcMetrics(
            {...r, 'wip': r['held']},
            host.scale,
            'original available wip released eligible',
          ),
          if (r['held'] > 0 && r['eligible'] == 0)
            Text(
              bi(
                'Check approved delivery and the final revenue journal for this line. A tagged device must be accepted and covered by revenue.',
                'راجع التسليم المعتمد وقيد الإيراد النهائي لهذا البند. يجب استلام الجهاز المحدد وتغطية قيمته بالإيراد.',
              ),
            ),
          if (enabled)
            _wrap([
              if (r['eligible'] > 0) action('recognize', row: r, main: true),
              if (r['available'] > 0)
                action('defer', row: r, main: r['eligible'] == 0),
              if (r['released'] > 0) action('undo_release', row: r),
              if (r['held'] > 0 && r['released'] == 0)
                action('restore', row: r),
            ]),
        ]),
      if (filtered.length > pageSize)
        host.button(
          bi('Show more', 'عرض المزيد'),
          () => setState(() => pageSize += 15),
        ),
    ];
  }

  List<Widget> variations() {
    final decisions = {
      for (final r in history)
        if (r['payload']['proposal'] != null) r['payload']['proposal'],
    };
    final requests = history
        .where(
          (r) =>
              r['kind'] == 'variation' && !decisions.contains(r['request_id']),
        )
        .toList();
    final possible = _deliveryTasks(host).isNotEmpty;
    return [
      Text(
        bi(
          'Additional scope gets a separate line, delivery task and optional cost budget after approval. Existing invoices and accepted quantities stay unchanged. Set line rules before billing the new work.',
          'بعد الاعتماد يُضاف بند مستقل ومهمة تسليم وموازنة تكلفة اختيارية. تظل الفواتير والكميات المستلمة السابقة كما هي. اضبط قواعد البند قبل فوترة الأعمال الجديدة.',
        ),
      ),
      if (enabled && phase == 'open' && possible)
        _wrap([action('variation', main: true)]),
      if (!possible)
        Text(
          bi(
            'Link a delivery task measured in devices, quantity, hours or days first.',
            'اربط أولاً مهمة تسليم تقاس بالأجهزة أو الكمية أو الساعات أو الأيام.',
          ),
        ),
      _heading(
        '${bi("Awaiting approval", "بانتظار الاعتماد")} (${requests.length})',
      ),
      for (final r in requests)
        _box([
          _pcChangeSummary(host, r['result']),
          Text('${r["by_name"]} · ${r["day"]} · ${r["reason"]}'),
          if (panel.admin && enabled && phase == 'open')
            _wrap([
              action('approve_change', row: r, main: true),
              action('reject_change', row: r),
            ]),
        ]),
    ];
  }

  Widget checklist(
    String title,
    List issues,
    List<Widget> actions,
    String description,
  ) => _box([
    _wrap([
      _heading(title),
      _badge(
        issues.isEmpty
            ? bi('Checks passed', 'اكتملت المراجعة')
            : '${bi("To resolve", "للمعالجة")} · ${issues.length}',
      ),
    ]),
    Text(description),
    for (final k in issues)
      Text(
        '• ${_pcHint(k)}${check?[k] == null ? '' : ' (${['cost_gap', 'rev_gap', 'commitments'].contains(k) ? _pcMoney(check![k], host.scale) : check![k]})'}',
        style: const TextStyle(color: Color(0xff923c17)),
      ),
    if (actions.isNotEmpty) _wrap(actions),
  ]);
  List<Widget> closing() {
    final c = check;
    final month = _str(c?['as_of']);
    final next = through.isEmpty
        ? null
        : dayKey(
            DateTime.parse(through).add(const Duration(days: 1)),
          ).substring(0, 7);
    final latest = through.isNotEmpty && through == month;
    final sequential = next == null || month.startsWith(next);
    final List period = c?['period_issues'] ?? [],
        ops = c?['operational_issues'] ?? [],
        fin = c?['financial_issues'] ?? [];
    final ready =
        phase == 'operational' &&
        latest &&
        period.isEmpty &&
        fin.isEmpty &&
        ops.isEmpty &&
        _str(status['completed']).compareTo(month) <= 0;
    return [
      _wrap([
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_month),
          label: Text(
            '${bi("Review month", "شهر المراجعة")} · ${_ltr(day.substring(0, 7))}',
          ),
          onPressed: c == null && failure.isEmpty
              ? null
              : () async {
                  final date = await _calendar(
                    context,
                    bi('Choose a day in the month', 'اختر يوماً في الشهر'),
                    day,
                  );
                  if (!mounted || date == null) return;
                  day = date;
                  await refreshCheck();
                },
        ),
        if (through != '')
          RecordValue(label: _pc('through_day'), value: _ltr(through)),
        if (status['completed'] != null)
          RecordValue(
            label: bi('Operations completed', 'اكتملت الأعمال'),
            value: _ltr(status['completed']),
          ),
      ]),
      if (failure.isNotEmpty)
        Text(failure)
      else if (c == null)
        const LinearProgressIndicator()
      else ...[
        _heading(
          '${bi("Cumulative through", "تراكمي حتى")} ${_ltr(month)} · ${host.currency}',
        ),
        _pcSnapshot(c, host.scale),
        if (phase == 'financial') ...[
          Text(
            bi(
              'Reopening finances leaves operations and closed months locked.',
              'إعادة الفتح المالي لا تفتح الأعمال أو الشهور المقفلة.',
            ),
          ),
          if (host.active) _wrap([action('reopen_finance')]),
        ] else ...[
          checklist(
            bi('Month-end reconciliation', 'مطابقة نهاية الشهر'),
            period,
            [
              if (enabled && sequential)
                action('close_month', allow: period.isEmpty, main: true),
              if (enabled && latest) action('reopen_month'),
            ],
            through.isEmpty
                ? bi(
                    'The first close freezes this project through the selected month, including earlier activity. GL and subledger periods stay unchanged.',
                    'يجمد الإقفال الأول حركة المشروع حتى نهاية الشهر المختار بما فيها الحركات السابقة. لا يغير فترات الأستاذ والدفاتر الفرعية.',
                  )
                : bi(
                    'Next month to close is $next. Select ${through.substring(0, 7)} to reopen the latest month.',
                    'الشهر التالي للإقفال هو $next. اختر ${through.substring(0, 7)} لإعادة فتح آخر شهر.',
                  ),
          ),
          checklist(
            bi('Operational completion', 'إتمام الأعمال'),
            ops,
            [
              if (enabled && phase == 'open')
                action('complete_work', allow: ops.isEmpty),
              if (enabled && phase == 'operational') action('reopen_work'),
            ],
            bi(
              'Finishing operations locks progress and scope. Accounting stays open.',
              'إنهاء الأعمال يقفل التنفيذ وتغييرات النطاق وتظل المحاسبة مفتوحة.',
            ),
          ),
          checklist(
            bi('Financial close', 'الإقفال المالي'),
            fin,
            [if (enabled) action('close_finance', allow: ready, main: ready)],
            bi(
              'Finish operations, resolve all differences and select the latest closed month. Review profit and receivables before locking financial activity.',
              'أنه الأعمال وسوّ الفروق واختر آخر شهر مقفل. راجع الربح والذمم المدينة قبل إيقاف الحركات المالية.',
            ),
          ),
        ],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final String tab = panel.section;
    final entries = history.where(
      (r) => switch (tab) {
        'variations' => _changes.contains(r['kind']),
        'wip' => _costKinds.contains(r['kind']),
        _ => !_changes.contains(r['kind']) && !_costKinds.contains(r['kind']),
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _wrap([_heading(_pp(tab)), _badge(_pc(phase))]),
        if (!host.active)
          Text(
            bi(
              'Activate the project to make changes.',
              'فعّل المشروع لإجراء تغييرات.',
            ),
          ),
        ...switch (tab) {
          'wip' => costs(),
          'variations' => variations(),
          _ => closing(),
        },
        if (entries.isNotEmpty)
          ExpansionTile(
            title: Text('${bi("History", "السجل")} (${entries.length})'),
            children: [
              for (final r in entries)
                ExpansionTile(
                  title: Text(
                    '${r["day"]} · ${_pc(r["kind"])} · ${r["result"]["code"] ?? r["result"]["source"] ?? r["result"]["through_day"] ?? ""}',
                  ),
                  subtitle: Text('${r["by_name"]} · ${r["reason"]}'),
                  children: [_pcEffect(host, r['kind'], r['result'])],
                ),
            ],
          ),
      ],
    );
  }
}

extension on _PpmPanelState {
  void showControlResult(String k, Data r) {
    notice = r['journal'] != null
        ? bi(
            'Posted to GL · Journal ${r["journal"]}',
            'تم الترحيل للأستاذ · قيد ${r["journal"]}',
          )
        : bi('Saved · ${_pc(k)}', 'تم الحفظ · ${_pc(k)}');
  }
}

Widget _pcChangeSummary(_ProjectsPageState host, Data r) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: 8,
  children: [
    _heading('${r["code"]} · ${r["name"]}'),
    Text(host.contract(r['contract'])),
    _wrap([
      RecordValue(label: _label(r['method']), value: _num(r['quantity'])),
      _pcMetrics(r, host.scale, 'price amount budget'),
      RecordValue(
        label: bi('Revised contract value', 'قيمة العقد المعدّلة'),
        value: _ltr(
          '${_pcMoney(r["before"], host.scale)} → ${_pcMoney(r["after"], host.scale)} ${host.currency}',
        ),
      ),
      RecordValue(
        label: '${r["from_task"]} · ${_label("weight")}',
        value: _ltr(
          '${_num(r["weight_before"])}% → ${_num(r["weight_after"])}%',
        ),
      ),
      RecordValue(
        label: bi('New task end', 'نهاية المهمة الجديدة'),
        value: _ltr(r['end']),
      ),
    ]),
  ],
);

Widget _pcEffect(_ProjectsPageState host, String k, Data r) {
  if (_costKinds.contains(k)) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text(
          '${r["source"]} · ${_pcMoney(r["amount"], host.scale)} ${host.currency}',
        ),
        for (final key in ['debit', 'credit'])
          RecordValue(
            label: key == 'debit' ? bi('Debit', 'مدين') : bi('Credit', 'دائن'),
            value: _ltr((r[key] as List).join('-')),
          ),
        RecordValue(
          label: _pp('wip'),
          value: _ltr(
            '${_pcMoney(r["before"], host.scale)} → ${_pcMoney(r["after"], host.scale)}',
          ),
        ),
        if (r['journal'] != null)
          Text('${bi("GL journal", "قيد الأستاذ")} ${r["journal"]}'),
      ],
    );
  }
  if (k == 'reject_change') return Text(_str(r['code']));
  if (_changes.contains(k)) return _pcChangeSummary(host, r);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (r['phase'] != null) _badge(_pc(r['phase'])),
      if (r.containsKey('through_day'))
        RecordValue(
          label: _pc('through_day'),
          value: _ltr(r['through_day'] ?? '—'),
        ),
      if (r['snapshot'] != null) ...[
        Text('${bi("As of", "حتى")} ${r["snapshot"]["as_of"]}'),
        _pcSnapshot(r['snapshot'], host.scale),
      ],
    ],
  );
}

class _ControlEditor extends StatefulWidget {
  const _ControlEditor({
    required this.panel,
    required this.kind,
    required this.source,
    required this.day,
  });
  final _PpmPanelState panel;
  final String kind, day;
  final Data source;
  @override
  State<_ControlEditor> createState() => _ControlEditorState();
}

class _ControlEditorState extends State<_ControlEditor>
    with FinanceFields<_ControlEditor> {
  _ProjectsPageState get host => widget.panel.host;
  String get k => widget.kind;
  Data get source => widget.source;
  bool get cost => _costKinds.contains(k);
  late String day, end;
  bool busy = false, reviewed = false;
  Data? preview, task;
  String error = '';
  final fields = <String, String>{};
  final accounts = <String, List<String>>{};
  final token = const Uuid().v4();
  String get limit => switch (k) {
    'recognize' => 'eligible',
    'defer' => 'available',
    'undo_release' => 'released',
    _ => 'held',
  };
  @override
  void initState() {
    super.initState();
    day = widget.day;
    end = _str(host.project?['end_date']);
    if (k == 'variation') chooseTask(_deliveryTasks(host).first);
    if (cost) fields['amount'] = _pcMoney(source[limit], host.scale);
  }

  void chooseTask(Data t) {
    task = t;
    final price = host.lookup('lines', t['line_id'])?['price'];
    fields['price'] = price == null ? '' : _pcMoney(price, host.scale);
  }

  Widget field(
    String key,
    String title, {
    bool cash = false,
    bool numeric = false,
  }) => SizedBox(
    width: key == 'reason' ? 640 : 300,
    child: TextFormField(
      key: ValueKey('pc-$key${key == 'price' ? (task?['id']) : ''}'),
      initialValue: fields[key],
      maxLength: key == 'reason' ? 500 : null,
      maxLines: key == 'reason' ? 2 : 1,
      inputFormatters: cash ? const [GroupedAmount()] : null,
      textDirection: cash || numeric ? TextDirection.ltr : null,
      keyboardType: cash || numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(
        labelText: '$title${key == 'budget' ? '' : ' *'}',
        suffixText: cash ? host.currency : null,
      ),
      onChanged: (v) => fields[key] = v.trim(),
    ),
  );
  Widget calendar(bool finish) {
    final label = finish
        ? bi('New task end', 'نهاية المهمة الجديدة')
        : k == 'variation'
        ? bi('Effective from', 'ساري من')
        : bi('Date', 'التاريخ');
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today),
      label: Text('$label · ${_ltr(finish ? end : day)}'),
      onPressed: () async {
        final d = await _calendar(context, label, finish ? end : day);
        if (d != null && mounted)
          setState(() {
            if (finish) {
              end = d;
            } else {
              day = d;
            }
          });
      },
    );
  }

  Widget account(String key) => OutlinedButton.icon(
    key: ValueKey('pc-$key'),
    icon: const Icon(Icons.manage_search),
    label: RecordValue(
      label: '${_pc(key)} *',
      value: _ltr(
        accounts[key]?.join('-') ?? bi('Choose account', 'اختر الحساب'),
      ),
    ),
    onPressed: () async {
      final v = await chooseProjectAccount(
        host.data['setup'],
        host.project!,
        key == 'asset' ? 'Asset' : 'Expense',
        accounts[key]?.join('-') ?? '',
        lockProject: true,
      );
      if (v != null && mounted) setState(() => accounts[key] = v);
    },
  );
  List<Widget> variation() {
    final t = task!;
    final tasks = _deliveryTasks(host);
    String name(Data n) =>
        '${host.contract(host.lookup("lines", n["line_id"])?["contract_id"])} · ${host.line(n["line_id"])} · ${n["name"]}';
    return [
      OutlinedButton.icon(
        icon: const Icon(Icons.account_tree_outlined),
        label: RecordValue(
          label: bi('Original delivery task', 'مهمة التسليم الأصلية'),
          value: name(t),
        ),
        onPressed: () async {
          final id = await _choose(
            context,
            bi('Delivery task', 'مهمة التسليم'),
            {for (final n in tasks) n['id']: name(n)},
            t['id'],
          );
          if (mounted && id != null)
            setState(() => chooseTask(_byId(tasks, id)!));
        },
      ),
      Text(
        bi(
          'The new task takes part of the original ${_num(t["weight"])}% weight. Existing delivery quantity stays unchanged.',
          'تأخذ المهمة الجديدة جزءاً من الوزن الأصلي ${_num(t["weight"])}٪. لا تتغير كمية التسليم السابقة.',
        ),
      ),
      _wrap([
        field('code', bi('New line code', 'رمز البند الجديد')),
        field(
          'name',
          bi('New line and task name', 'اسم البند والمهمة الجديدة'),
        ),
        field(
          'quantity',
          '${bi("Added quantity", "الكمية المضافة")} · ${_label(t["method"])}',
          numeric: true,
        ),
        field('price', bi('Unit price', 'سعر الوحدة'), cash: true),
        field(
          'weight',
          bi('Weight points to move', 'نقاط الوزن المنقولة'),
          numeric: true,
        ),
        field(
          'budget',
          bi('Added direct cost budget', 'موازنة التكلفة المباشرة الإضافية'),
          cash: true,
        ),
      ]),
      Text(
        bi(
          'The optional budget applies to the first month of the new task. Approval may extend the project end date.',
          'تخص الموازنة الاختيارية أول شهر للمهمة الجديدة. قد يؤدي الاعتماد إلى تمديد تاريخ نهاية المشروع.',
        ),
      ),
    ];
  }

  String requiredField(String name) {
    final value = fields[name] ?? '';
    if (value.isEmpty) throw FormatException(_pcError('pc_fields'));
    return value;
  }

  String amount(String key) {
    final n = minor(GroupedAmount.raw(requiredField(key)), host.scale);
    if (n <= BigInt.zero)
      throw FormatException(
        bi('Enter a positive amount.', 'أدخل مبلغاً موجباً.'),
      );
    return n.toString();
  }

  Data request() {
    final reason = requiredField('reason');
    if (reason.length < 3) throw FormatException(_pcError('pc_fields'));
    if (cost && source['asset'] == null && accounts.length != 2)
      throw FormatException(
        bi(
          'Choose both WIP and cost of sales accounts.',
          'اختر حساب الأعمال تحت التنفيذ وحساب تكلفة المبيعات.',
        ),
      );
    if (cost &&
        BigInt.parse(amount('amount')) > BigInt.parse('${source[limit]}'))
      throw FormatException(_pcError('pc_limit'));
    if (k == 'close_finance' && !reviewed)
      throw FormatException(_pcError('pc_review'));
    return {
      'project_id': host.projectId,
      'request_id': token,
      'kind': k,
      'reason': reason,
      'day': day,
      if (cost) ...{
        'movement': source['movement'],
        'amount': amount('amount'),
        ...accounts,
      },
      if (k == 'variation') ...{
        'task': task!['id'],
        'line': task!['line_id'],
        'end': end,
        'code': requiredField('code'),
        'name': requiredField('name'),
        'quantity': western(requiredField('quantity')),
        'weight': western(requiredField('weight')),
        'price': amount('price'),
        if ((fields['budget'] ?? '').isNotEmpty) 'budget': amount('budget'),
      },
      if (k == 'approve_change' || k == 'reject_change')
        'proposal': source['request_id'],
      if (k == 'close_finance') 'reviewed': reviewed,
    };
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final prior = preview;
      final payload = prior == null
          ? request()
          : <String, dynamic>{...prior['request'] as Data, 'preview': prior};
      final r =
          await host.widget.request(
                prior == null ? 'pc_preview' : 'pc_apply',
                payload,
              )
              as Data;
      if (!mounted) return;
      if (prior == null) {
        setState(() => preview = r);
      } else {
        Navigator.pop(context, r);
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is FormatException ? ui(e.message) : _ppError(e),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = preview;
    final confirm = view != null;
    final title = confirm
        ? (cost
              ? bi('Post to GL', 'ترحيل للأستاذ')
              : k == 'variation'
              ? bi('Submit request', 'تقديم الطلب')
              : bi('Confirm', 'تأكيد'))
        : bi('Preview', 'معاينة');
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: _pc(k),
                  onClose: busy ? null : () => Navigator.pop(context),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    key: ValueKey(confirm),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AbsorbPointer(
                      absorbing: busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 14,
                        children: [
                          Text('${host.project?["name"]} · ${host.currency}'),
                          if (confirm) ...[
                            Text('$day · ${fields["reason"]}'),
                            _pcEffect(host, k, view['effect']),
                            if (cost)
                              Text(
                                bi(
                                  'Confirmation posts a final, balanced GL journal. The original cost stays in budget usage.',
                                  'يؤدي التأكيد إلى ترحيل قيد نهائي متوازن للأستاذ. تظل التكلفة الأصلية ضمن الموازنة المستخدمة.',
                                ),
                              ),
                            if (k == 'variation')
                              Text(
                                bi(
                                  'The contract changes only after approval.',
                                  'يتغير العقد بعد الاعتماد فقط.',
                                ),
                              ),
                            if (k == 'approve_change')
                              Text(
                                bi(
                                  'This adds a separate contract line and delivery task. Set its rules before billing.',
                                  'يُضاف بند مستقل ومهمة تسليم. اضبط قواعد البند قبل الفوترة.',
                                ),
                              ),
                            host.button(
                              bi('Edit', 'تعديل'),
                              () => setState(() {
                                preview = null;
                                error = '';
                              }),
                            ),
                          ] else ...[
                            if (cost) ...[
                              Text(
                                '${source["source"]} · ${widget.panel.task(source["task_id"])}',
                              ),
                              _pcMetrics(
                                {...source, 'wip': source['held']},
                                host.scale,
                                'original wip $limit',
                              ),
                              if (source['asset'] == null)
                                _wrap([account('asset'), account('expense')]),
                              field(
                                'amount',
                                bi('Amount', 'المبلغ'),
                                cash: true,
                              ),
                            ],
                            if (k == 'variation') ...variation(),
                            if (k == 'approve_change' ||
                                k == 'reject_change') ...[
                              _pcChangeSummary(host, source['result']),
                              Text(
                                '${source["day"]} · ${source["by_name"]} · ${source["reason"]}',
                              ),
                            ],
                            if (k == 'variation' || k == 'complete_work')
                              _wrap([
                                calendar(false),
                                if (k == 'variation') calendar(true),
                              ])
                            else
                              Text(
                                '${bi("Date", "التاريخ")} · ${_ltr(k.endsWith("_month") || k == "close_finance" ? day.substring(0, 7) : day)}',
                              ),
                            if (k == 'close_finance')
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  bi(
                                    'I reviewed final profit and outstanding receivables.',
                                    'راجعت الربح النهائي والذمم المدينة المستحقة.',
                                  ),
                                ),
                                value: reviewed,
                                onChanged: (v) =>
                                    setState(() => reviewed = v == true),
                              ),
                            field(
                              'reason',
                              bi(
                                'Reason or evidence reference',
                                'السبب أو مرجع المستند',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (error.isNotEmpty)
                  Flexible(
                    child: SingleChildScrollView(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
                ActionFooter(
                  actions: [
                    host.button(
                      title,
                      busy ? null : submit,
                      key: confirm ? 'pc-apply' : 'pc-preview',
                      primary: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
