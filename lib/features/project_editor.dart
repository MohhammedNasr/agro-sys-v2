part of 'projects.dart';

class _ProjectEditor extends StatefulWidget {
  const _ProjectEditor({
    required this.host,
    required this.action,
    required this.initial,
  });
  final _ProjectsPageState host;
  final String action;
  final Data initial;
  @override
  State<_ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<_ProjectEditor> {
  _ProjectsPageState get host => widget.host;
  String get action => widget.action;
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final fields = <String, dynamic>{};
  final planCounts = <String, int>{};
  String value(String key) => _str(fields[key]);
  bool get correction => fields['correction_of'] != null;
  bool get task => value('kind') == 'task';
  bool get node => action == 'node_create' || action == 'node_save';
  bool get completingBilling =>
      action == 'link_contract' &&
      host.lookup('contracts', widget.initial['contract_id'])?['draft_link'] ==
          true;
  String get title => completingBilling
      ? _label('complete_billing')
      : action == 'event_save' &&
            !correction &&
            stageEvent &&
            value('kind') == 'accept'
      ? _stageCheck()
      : _label(
          action == 'event_save'
              ? (correction ? 'correction' : value('kind'))
              : action,
        );
  Data? get eventNode => host.lookup('nodes', fields['node_id']);
  String get method => node ? value('method') : _str(eventNode?['method']);
  String? get eventContract => host.eventContract(fields);
  List<Data> get lines => host
      .rows('lines')
      .where(
        (l) =>
            host.contractId == null ||
            l['contract_id'] == host.contractId ||
            l['id'] == fields['line_id'],
      )
      .toList();
  Set<String> units = {};
  int milestoneCount = 1;
  bool busy = false, dirty = false;
  String error = '', lastPayload = '', requestKey = '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (node || action == 'line_create') {
      for (final key in ['start_date', 'end_date']) {
        fields[key] = host.project?[key];
      }
    }
    if (node) {
      fields.addAll({'kind': 'task', 'calendar': 'daily'});
      for (final key in [
        'id',
        'version',
        'parent_id',
        'kind',
        'name',
        'weight',
        'owner_id',
        'start_date',
        'end_date',
        'line_id',
        'method',
        'target',
        'calendar',
      ]) {
        if (initial[key] != null) fields[key] = initial[key];
      }
      initPlan(initial);
      final marks = _rows(initial['milestones']);
      for (final (i, m) in marks.indexed) {
        fields['mark$i'] = m['code'];
        fields['weight$i'] = m['weight'];
      }
      if (marks.isNotEmpty) milestoneCount = marks.length;
    } else {
      fields.addAll(initial);
    }
    if (action == 'event_save') {
      fields['day'] = host.day.isEmpty ? dayKey(DateTime.now()) : host.day;
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void redraw() => setState(() {});
  void change(VoidCallback fn) => setState(() {
    dirty = true;
    error = '';
    fn();
  });

  Future<void> close() async {
    if (busy) return;
    if (dirty) {
      final discard = await showWorkspaceDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (ctx) => AlertDialog(
          title: PopupHeading(
            title: bi('Discard changes?', 'تجاهل التغييرات؟'),
            onClose: () => Navigator.pop(ctx, false),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(bi('Keep editing', 'متابعة التحرير')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(bi('Discard', 'تجاهل')),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  void require(Iterable<String> keys) {
    for (final k in keys) {
      if (value(k).isEmpty) {
        throw FormatException(bi('Choose ${_label(k)}.', 'اختر ${_label(k)}.'));
      }
    }
  }

  Data payload() {
    final out = Data.from(fields);
    if (action != 'project_create') out['project_id'] = host.projectId;
    if (action == 'project_create') {
      require(['unit', 'segment', 'manager_id', 'accountant_id']);
    }
    if (action == 'project_create' &&
        (value('cutover').compareTo(value('start_date')) < 0 ||
            value('cutover').compareTo(value('end_date')) > 0)) {
      throw FormatException(
        bi(
          'Choose a cutover date within the project period.',
          'اختر تاريخ بدء الاحتساب ضمن مدة المشروع.',
        ),
      );
    }
    if (action == 'link_draft') require(['contract_id']);
    if (action == 'link_contract') {
      require(['contract_id', 'customer_id', 'site']);
      out['customer_id'] = host.lookup(
        'customers',
        fields['customer_id'],
      )!['id'];
    }
    for (final k in ['price', 'total']) {
      if (out[k] != null) out[k] = minor(value(k), host.scale).toString();
    }
    if (node) {
      require(['owner_id']);
      savePlan(out);
      if (task) {
        require(['method']);
        if (method == 'devices') {
          require(['line_id']);
          if (!RegExp(r'^\d+(\.0+)?$').hasMatch(value('target'))) {
            throw FormatException(
              bi(
                'Enter a whole number of devices.',
                'أدخل عدداً صحيحاً من الأجهزة.',
              ),
            );
          }
        }
        if (['milestone', 'manual'].contains(method)) out['target'] = '100';
        if (method == 'milestone') {
          final marks = <Data>[
            for (int i = 0; i < milestoneCount; i++)
              {'code': value('mark$i'), 'weight': value('weight$i')},
          ];
          if (marks.map((m) => m['code'].toLowerCase()).toSet().length !=
                  marks.length ||
              marks.fold<BigInt>(
                    BigInt.zero,
                    (sum, m) => sum + minor(m['weight'], 6),
                  ) !=
                  BigInt.from(100000000)) {
            throw FormatException(
              bi(
                'Use unique milestone codes and weights totalling 100%.',
                'استخدم رموز مراحل فريدة وأوزاناً مجموعها ١٠٠٪.',
              ),
            );
          }
          out['milestones'] = marks;
        }
      } else {
        for (final k in ['method', 'target', 'line_id']) {
          out.remove(k);
        }
      }
      out.removeWhere((key, _) => RegExp(r'^(mark|weight)\d+$').hasMatch(key));
    }
    if (action == 'event_save' && method == 'devices') {
      if (units.isEmpty || !eligible.keys.toSet().containsAll(units)) {
        throw FormatException(
          bi(
            'Select eligible devices for this date.',
            'اختر الأجهزة المؤهلة لهذا التاريخ.',
          ),
        );
      }
      out['unit_ids'] = units.toList()..sort();
    }
    if (action == 'event_save' && method == 'milestone') require(['milestone']);
    return out;
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final data = payload();
      final content = jsonEncode(data);
      // A retry of the same request must retrieve its previous result.
      if (content != lastPayload) {
        lastPayload = content;
        requestKey = const Uuid().v4();
      }
      final result = await host.widget.request(action, {
        ...data,
        'request_key': requestKey,
      });
      if (mounted) Navigator.pop(context, result as Data);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _projectError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final approvalIssues = planIssues;
    final ok = switch (action) {
      'event_save' => bi('Save draft', 'حفظ المسودة'),
      'event_submit' ||
      'event_approve' ||
      'event_reject' ||
      'project_pause' ||
      'project_resume' ||
      'plan_approve' => bi('Confirm', 'تأكيد'),
      _ => _label('save'),
    };
    return PopScope(
      canPop: !busy && !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 710, maxHeight: 780),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(title: title, onClose: busy ? null : close),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: AbsorbPointer(
                      absorbing: busy,
                      child: Form(
                        key: form,
                        child: _wrap(switch (action) {
                          'project_create' => projectFields(),
                          'link_contract' || 'link_draft' => linkFields(),
                          'line_create' || 'line_save' => lineFields(),
                          'node_create' || 'node_save' => nodeFields(),
                          'event_save' => eventFields(),
                          _ => confirmation(approvalIssues),
                        }),
                      ),
                    ),
                  ),
                ),
                if (error.isNotEmpty)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
                ActionFooter(
                  actions: [
                    OutlinedButton(
                      onPressed: busy ? null : close,
                      child: Text(_label('cancel')),
                    ),
                    FilledButton(
                      key: const ValueKey('project-save'),
                      onPressed: busy || approvalIssues.isNotEmpty
                          ? null
                          : save,
                      child: Text(busy ? bi('Saving…', 'جارٍ الحفظ…') : ok),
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

  List<Widget> projectFields() {
    final Data setup = host.data['setup'];
    return [
      input(
        'code',
        bi('Project code', 'رمز المشروع'),
        max: 50,
        code: true,
        focus: true,
      ),
      input('name', bi('Project name', 'اسم المشروع')),
      select('unit', _label('unit'), {
        for (final e in enabledUnits(setup).entries)
          e.key: '${e.key} · ${e.value[0]}',
      }),
      select('segment', _label('segment'), {
        for (final e in enabledValues(setup, 4).entries)
          e.key: '${_ltr(e.key)} · ${e.value[0]}',
      }),
      person('manager_id'),
      person('accountant_id'),
      ...dates,
      input('cutover', _label('cutover'), date: true, max: 10),
      Text(
        bi(
          'Linking existing contracts does not create invoices. Review opening balances before selecting the cutover date.',
          'ربط عقد قائم لا يصدر فواتير. راجع الأرصدة الافتتاحية قبل تحديد تاريخ بدء الاحتساب.',
        ),
      ),
    ];
  }

  List<Widget> linkFields() {
    final customer = host.lookup(
      'customers',
      fields['customer_id'],
    )?['profile'];
    final contract = host.lookup('contracts', fields['contract_id']);
    return [
      if (completingBilling)
        RecordValue(
          label: _label('contract_id'),
          value: host.contract(fields['contract_id']),
        )
      else
        select('contract_id', _label('contract_id'), {
          for (final c in host.rows('contracts'))
            if (c['project_id'] == null) c['id']: host.contract(c['id']),
        }),
      if (contract != null)
        RecordValue(
          label: bi('Client on contract', 'العميل في العقد'),
          value: contract['client'] ?? '—',
        ),
      if (action == 'link_draft') ...[
        RecordValue(
          label: bi('Project', 'المشروع'),
          value: host.project!['name'],
        ),
        Text(
          bi(
            'This saves the assignment only. Approval and invoicing require the customer, billing site and contract value.',
            'يحفظ هذا الإجراء الربط المبدئي فقط. يلزم تحديد العميل وموقع الفوترة وقيمة العقد قبل الاعتماد والفوترة.',
          ),
        ),
      ] else ...[
        select('customer_id', _label('customer_id'), {
          for (final c in host.rows('customers'))
            if (c['profile']['active'] == true &&
                c['profile']['unit'] == host.project!['unit'])
              _str(c['id']):
                  '${c['profile']['code']} · ${c['profile']['name']}',
        }, after: () => fields.remove('site')),
        if (customer != null)
          select('site', _label('site'), {
            for (final s in _rows(customer['sites'])) s['name']: s['name'],
          }),
        input(
          'total',
          bi(
            'Contract value (${host.currency})',
            'قيمة العقد (${host.currency})',
          ),
          numeric: true,
          grouped: true,
        ),
        Text(
          bi(
            'Enter the contract limit in ledger currency. Allocate funding after the work plan is approved.',
            'أدخل حد العقد بعملة الأستاذ. وزّع التمويل بعد اعتماد خطة العمل.',
          ),
        ),
      ],
    ];
  }

  String get linePreview {
    final quantity = value('quantity');
    if (!RegExp(r'^\d{1,12}(\.\d{1,6})?$').hasMatch(quantity) ||
        value('price').isEmpty) {
      return '—';
    }
    try {
      final scaled =
          _scaledQuantity(quantity) * minor(value('price'), host.scale);
      return host.amount(
        (scaled + BigInt.from(500000)) ~/ BigInt.from(1000000),
      );
    } on FormatException {
      return '—';
    }
  }

  List<Widget> lineFields() => [
    RecordValue(
      label: _label('contract_id'),
      value: host.contract(fields['contract_id']),
    ),
    input(
      'code',
      bi('Line code', 'رمز البند'),
      max: 50,
      code: true,
      focus: true,
    ),
    input('name', bi('Line name', 'اسم البند')),
    input('uom', bi('Unit of measure', 'وحدة القياس'), max: 50),
    input('quantity', _label('quantity'), numeric: true, live: true),
    input(
      'price',
      bi('Unit price (${host.currency})', 'سعر الوحدة (${host.currency})'),
      numeric: true,
      live: true,
    ),
    RecordValue(
      label: bi('Line amount', 'قيمة البند'),
      value: linePreview,
      identifier: true,
    ),
    input('obligation', _label('obligation'), max: 50, code: true),
    ...dates,
    Text(
      bi(
        'Reuse an obligation code to group lines. The line value is allocated once.',
        'استخدم رمز التزام قائماً لتجميع البنود. تُخصص قيمة كل بند مرة واحدة.',
      ),
    ),
  ];

  List<Widget> nodeFields() => [
    select('kind', bi('Work item type', 'نوع عنصر العمل'), {
      for (final k in ['phase', 'package', 'task']) k: _label(k),
    }),
    input('name', bi('Work item name', 'اسم عنصر العمل'), focus: true),
    select(
      'parent_id',
      bi('Parent', 'العنصر الأب'),
      {
        for (final n in host.rows('nodes'))
          if (n['kind'] != 'task' && n['id'] != fields['id'])
            n['id']: n['name'],
      },
      optional: true,
      empty: bi('Project root', 'أصل المشروع'),
    ),
    person('owner_id', manager: false),
    input('weight', _label('weight'), numeric: true),
    ...dates,
    if (!task || !planning)
      select('calendar', bi('Baseline calendar', 'تقويم الخطة'), {
        'daily': bi('Every day', 'كل الأيام'),
        'weekdays': bi('Monday to Friday', 'من الاثنين إلى الجمعة'),
      }),
    if (task) ...[
      select(
        'line_id',
        _label('line_id'),
        {
          for (final l in lines)
            l['id']:
                '${host.contract(l["contract_id"])} · ${host.line(l["id"])}',
        },
        optional: !byDevice,
        empty: byDevice ? null : _label('internal'),
      ),
      select(
        'method',
        bi('Measure', 'طريقة القياس'),
        {
          for (final k in [
            'devices',
            'quantity',
            'milestone',
            'hours',
            'days',
            'timeline',
            'manual',
          ])
            k: _label(k),
        },
        after: () {
          if (percentageMeasure && plan == 'quantity') {
            fields['plan_method'] = 'time';
          }
        },
      ),
      if (method == 'milestone') ...[
        for (int i = 0; i < milestoneCount; i++) ...[
          input(
            'mark$i',
            bi('Milestone ${i + 1}', 'المرحلة ${i + 1}'),
            max: 50,
          ),
          input('weight$i', _label('weight'), numeric: true),
        ],
        OutlinedButton(
          onPressed: () => change(() => milestoneCount++),
          child: Text(bi('Add milestone', 'إضافة مرحلة')),
        ),
        if (milestoneCount > 1)
          OutlinedButton(
            onPressed: () => change(() => milestoneCount--),
            child: Text(bi('Remove last', 'إزالة الأخيرة')),
          ),
      ] else if (method == 'manual')
        RecordValue(label: _label('target'), value: '100%', identifier: true)
      else
        input('target', _label('target'), numeric: true, live: planning),
      if (planning)
        ...planFields()
      else
        Text(
          bi(
            'Internal tasks track progress only. Linking a line does not activate financial rules.',
            'المهام الداخلية للمتابعة فقط. ربط البند لا يفعّل القواعد المالية.',
          ),
        ),
    ],
  ];

  Map<String, String> get eligible {
    if (method != 'devices') return {};
    final contract = eventContract;
    final previous = host
        .rows('events')
        .where(
          (e) =>
              e['contract_id'] == contract &&
              (stageEvent
                  ? e['node_id'] == fields['node_id']
                  : host.lookup('nodes', e['node_id'])?['stage_line_id'] ==
                        null) &&
              e['state'] == 'approved',
        );
    final removed = <String, Set<String>>{};
    for (final e in previous.where((e) => e['correction_of'] != null)) {
      (removed[e['correction_of']] ??= <String>{}).addAll(
        (e['unit_ids'] as List).cast<String>(),
      );
    }
    final execution = <String>{},
        own = <String>{},
        accepted = <String>{},
        correctable = <String>{};
    for (final e in previous.where((e) => e['correction_of'] == null)) {
      for (final id in (e['unit_ids'] as List?) ?? []) {
        if (removed[e['id']]?.contains(id) == true) continue;
        if (e['kind'] == 'execute') {
          execution.add(id);
          if (e['node_id'] == fields['node_id']) own.add(id);
        } else if (e['kind'] == 'accept') {
          accepted.add(id);
        }
        if (e['id'] == fields['correction_of']) correctable.add(id);
      }
    }
    bool canSelect(String id) {
      if (correction) {
        return correctable.contains(id) &&
            (value('kind') == 'accept' || !accepted.contains(id));
      }
      return value('kind') == 'accept'
          ? own.contains(id) && !accepted.contains(id)
          : !execution.contains(id);
    }

    return {
      for (final u in host.rows('units'))
        if (u['contract_id'] == contract &&
            (correction ||
                (stageEvent ||
                    u['installed'] == true &&
                        _str(
                              u['installed_on'],
                            ).compareTo(host.project!['cutover']) >=
                            0 &&
                        _str(u['installed_on']).compareTo(value('day')) <=
                            0)) &&
            canSelect(u['id']))
          u['id']: stageEvent
              ? _ltr(u['code'])
              : '${_ltr(u["code"])} · ${_ltr(u["installed_on"])}',
    };
  }

  List<Widget> eventFields() {
    final marks = _rows(eventNode?['milestones']);
    final devices = eligible;
    final docs = host
        .rows('documents')
        .where(
          (d) =>
              d['contract_id'] == eventContract &&
              ((d['unit_ids'] as List?) ?? []).toSet().containsAll(units),
        );
    return [
      RecordValue(
        label: eventNode == null ? _label('line_id') : _label('task'),
        value: eventNode?['name'] ?? host.line(fields['line_id']),
      ),
      if (correction)
        Text(
          bi(
            'Enter only the portion to remove. The approved original remains in history.',
            'حدّد الجزء المطلوب خصمه فقط. تظل الواقعة المعتمدة محفوظة في السجل.',
          ),
        ),
      input(
        'day',
        value('kind') == 'accept' && !stageEvent
            ? bi('Acceptance date', 'تاريخ القبول')
            : _label('day'),
        date: true,
        max: 10,
      ),
      input(
        'reference',
        value('kind') == 'accept' && !stageEvent
            ? bi('Acceptance report number', 'رقم محضر القبول')
            : _label('reference'),
        max: 100,
        code: true,
        focus: true,
      ),
      if (method == 'devices') ...[
        if (stageEvent)
          Text(
            bi(
              'Internal stage only. This record cannot generate a financial proposal.',
              'مرحلة داخلية فقط. لا تولّد هذه الواقعة مقترحًا ماليًا.',
            ),
          ),
        OutlinedButton(
          key: const ValueKey('project-choose-units'),
          onPressed: devices.isEmpty
              ? null
              : () async {
                  final picked = await _pick(
                    context,
                    _label('devices'),
                    devices,
                    units.intersection(devices.keys.toSet()),
                    multiple: true,
                  );
                  if (picked != null && mounted) {
                    change(() {
                      units = picked;
                      fields.remove('document_id');
                    });
                  }
                },
          child: Text(
            bi(
              'Choose devices (${units.length})',
              'اختيار الأجهزة (${units.length})',
            ),
          ),
        ),
        if (devices.isEmpty)
          Text(
            bi(
              'No eligible devices. Check installation dates and approved work.',
              'لا توجد أجهزة متاحة. راجع تواريخ التركيب والتنفيذ المعتمد.',
            ),
          ),
        if (units.isNotEmpty)
          RecordValue(
            label: _label('devices'),
            identifier: true,
            value: units
                .map((id) => host.lookup('units', id)?['code'])
                .join(', '),
          ),
      ] else if (method == 'milestone')
        if (correction)
          RecordValue(label: _label('milestone'), value: value('milestone'))
        else
          select('milestone', bi('Milestone', 'المرحلة'), {
            for (final mark in marks)
              mark['code']: '${mark["code"]} · ${_num(mark["weight"])}%',
          })
      else if (eventNode != null) ...[
        if (method == 'timeline')
          if (correction)
            RecordValue(label: _label('period'), value: value('period'))
          else
            input('period', _label('period'), max: 60),
        input(
          'quantity',
          correction
              ? bi('Quantity to remove', 'الكمية المطلوب خصمها')
              : method == 'manual'
              ? _label('manual')
              : _label('quantity'),
          numeric: true,
        ),
      ],
      if (docs.isNotEmpty)
        select('document_id', bi('Installation document', 'مستند التركيب'), {
          for (final d in docs) d['id']: d['filename'],
        }, optional: true),
      input('evidence', _label('evidence'), max: 1000),
      if (correction)
        input('reason', bi('Correction reason', 'سبب التصحيح'), max: 1000),
    ];
  }

  List<Widget> confirmation(List<String> issues) {
    final e = host.lookup('events', fields['id']);
    if (issues.isNotEmpty) {
      return [
        for (final issue in issues)
          Text(
            issue,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ];
    }
    return [
      if (action == 'project_pause')
        Text(
          bi(
            'Pause work and financial proposals for ${host.project!["name"]}? Existing records will be kept.',
            'إيقاف العمل والمقترحات المالية لمشروع ${host.project!["name"]} مؤقتاً مع الاحتفاظ بالسجلات؟',
          ),
        )
      else if (action == 'project_resume')
        Text(
          bi(
            'Resume work on ${host.project!["name"]} after checking the approved plan?',
            'استئناف العمل في مشروع ${host.project!["name"]} بعد مراجعة الخطة المعتمدة؟',
          ),
        )
      else if (action == 'plan_approve')
        Text(
          bi(
            'Approve the baseline for ${host.project!["name"]}? Contract links and work items will be locked.',
            'اعتماد خط الأساس لمشروع ${host.project!["name"]}؟ ستُقفل روابط العقود وعناصر العمل.',
          ),
        )
      else if (e != null) ...[
        RecordValue(label: _label('reference'), value: e['reference']),
        RecordValue(label: _label('day'), value: e['day'], identifier: true),
        RecordValue(label: _label('evidence'), value: e['evidence']),
        if ((e['unit_ids'] as List?)?.isNotEmpty == true)
          RecordValue(
            label: _label('devices'),
            identifier: true,
            value: (e['unit_ids'] as List)
                .map((id) => host.lookup('units', id)?['code'] ?? id)
                .join(', '),
          ),
        if (e['quantity'] != null)
          RecordValue(label: _label('quantity'), value: _num(e['quantity'])),
        if (e['correction_of'] != null)
          RecordValue(
            label: bi('Correction reason', 'سبب التصحيح'),
            value: e['reason'],
          ),
        if (action == 'event_reject')
          input(
            'reason',
            bi('Rejection reason', 'سبب الرفض'),
            max: 1000,
            focus: true,
          ),
        if (action == 'event_approve')
          Text(
            bi(
              'Approval updates progress. Financial documents require separate review.',
              'الاعتماد يحدّث الإنجاز. تتطلب المستندات المالية مراجعة منفصلة.',
            ),
          ),
      ],
    ];
  }
}
