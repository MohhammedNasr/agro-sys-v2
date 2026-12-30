part of 'projects.dart';

const _ppFields = {
  'budget':
      'task basis category amount revision control quantity? rate? reason? override?',
  'budget_transfer':
      'task target basis category amount revision target_revision reason',
  'forecast': 'task basis category amount revision reason?',
  'reserve': 'task description units price expense category override?',
  'order': 'original supplier offset',
  'receive': 'original units',
  'cancel': 'original reason',
  'return': 'original reason',
  'ap': 'invoice_id category capital billable override?',
  'gl': 'journal_line task category override?',
  'profile': 'task purpose site reason',
  'reverse_receipt': 'original reason',
  'match': 'invoice_id receipt override?',
  'transfer': 'original task reason',
  'reverse': 'original offset? reason',
  'labor': 'task resource quantity overtime',
  'rate': 'task resource rate overtime',
  'type':
      'task type category uom chargeable billable capital end expense offset_type offset',
  'burden': 'task type component percent expense offset',
  'material': 'task inventory valuation quantity rate',
  'material_return': 'original quantity',
  'payroll': 'original amount reason',
  'equipment': 'task resource quantity rate',
  'site': 'task description quantity rate',
  'transport': 'task description quantity rate',
  'subcontract': 'task description quantity rate',
  'fund': 'line end price_mode',
  'policy': 'line feature reason',
  'invoice': 'line amount fx_version?',
  'release': 'original amount',
  'credit': 'original reason',
  'collect': 'original amount fx_version?',
  'capitalize': 'original task book remaining',
  'capacity': 'type resource skill site calendar hours end',
  'assign': 'task capacity_id end hours predecessor? original? reason?',
};
const _ppCodes = 'expense offset cash gain loss tax_account revenue';
const _ppNumbers =
    'amount quantity price rate overtime percent units hours revision target_revision remaining cost tax retain markup release_days billing_rate fx_version life';
const _ppMoney = 'amount price rate cost remaining billing_rate';
const _defaults = {
  'revision': '0',
  'target_revision': '0',
  'category': 'Direct',
  'control': 'advisory',
  'capital': 'false',
  'billable': 'false',
  'chargeable': 'true',
  'calendar': 'daily',
  'price_mode': 'percent',
  'units': '1',
  'offset_type': 'Liability',
  'tax': '0',
  'retain': '0',
  'release_days': '0',
  'pricing': 'exclusive',
  'billing': 'existing',
  'revenue': 'existing',
};

class _PpmEntry extends StatefulWidget {
  const _PpmEntry({
    required this.panel,
    required this.kind,
    this.event,
    this.batch,
    this.initialTask,
  });
  final _PpmPanelState panel;
  final String kind;
  final Data? event;
  final List<Data>? batch;
  final Data? initialTask;
  @override
  State<_PpmEntry> createState() => _PpmEntryState();
}

class _PpmEntryState extends State<_PpmEntry> with FinanceFields<_PpmEntry> {
  _PpmPanelState get panel => widget.panel;
  _ProjectsPageState get host => panel.host;
  String get k => widget.kind;
  String get title => switch (k) {
    'site' => bi('Site expense', 'مصروف موقع'),
    'ap' => bi('Allocate supplier invoice', 'توزيع فاتورة مورد'),
    'approve' => bi('Approve and process', 'اعتماد وتنفيذ'),
    'reject' => bi('Reject', 'رفض'),
    'batch' => bi('Import field costs', 'استيراد تكاليف الموقع'),
    _ => _pp(k),
  };
  final values = <String, String>{};
  int parts = 1;
  Data? preview;
  bool busy = false;
  String error = '';
  String token = const Uuid().v4();
  List<Data> rows(String name) => panel.rows(name);
  List<Data> get tasks =>
      rows('tasks').where((t) => t['project_id'] == host.projectId).toList();
  String v(String field) => values[field] ?? '';
  bool get planning => ['budget', 'budget_transfer', 'forecast'].contains(k);
  bool get linked => ['ap', 'gl'].contains(k);
  bool get hasDevice =>
      [
        'ap',
        'gl',
        'labor',
        'material',
        'equipment',
        'transport',
        'site',
        'subcontract',
      ].contains(k) &&
      host.rows('units').isNotEmpty;
  String get sourceField => k == 'gl' ? 'journal_line' : 'invoice_id';
  String sourceKey(Data f) =>
      '${f[k == 'gl' ? 'journal_id' : 'id']}/${f["distribution"]}';
  Data? get source =>
      panel.sources(k).where((f) => sourceKey(f) == v(sourceField)).firstOrNull;

  Data? get selectedTask => _byId(tasks, v(k == 'ap' ? '0.task' : 'task'));
  String get taskDay => _str(source?['day'] ?? v('day'));
  String get taskWindow {
    final t = selectedTask;
    if (t == null || t['start'] == null) return '';
    final start = [_str(t['start']), _str(host.project?['cutover'])]..sort();
    return '${start.last} – ${t["end"]}';
  }

  int revision(String taskKey) {
    final line = panel
        .projectRows('funds')
        .where(
          (r) =>
              r['task_id'] == v(taskKey) &&
              r['category'] == v('category') &&
              _str(
                r['period'],
              ).startsWith(western(v('day')).split('-').take(2).join('-')),
        )
        .firstOrNull;
    return int.tryParse(_str(line?['revisions']?[v('basis')])) ?? 0;
  }

  void chooseSource(String id) {
    values[sourceField] = id;
    final s = source!;
    values['ref'] = k == 'gl' ? 'GL-$id' : 'AP-$id';
    if (k == 'ap') {
      parts = 1;
      values.removeWhere((key, _) => key.contains('.'));
      values['0.amount'] = panel.display('amount', s['amount']);
      values['capital'] = s['account_type'] == 'Asset' ? 'true' : 'false';
    }
    values.remove('device');
    final eligible = tasks.where(validOnSourceDate);
    final preset = widget.initialTask;
    values[k == 'gl' ? 'task' : '0.task'] = preset != null
        ? (validOnSourceDate(preset) ? _str(preset['id']) : '')
        : (eligible.length == 1 ? _str(eligible.first['id']) : '');
  }

  bool validOnSourceDate(Data task) =>
      _str(host.project?['cutover']).compareTo(taskDay) <= 0 &&
      _str(task['start']).compareTo(taskDay) <= 0 &&
      (task['end'] == null || _str(task['end']).compareTo(taskDay) >= 0);

  @override
  void initState() {
    super.initState();
    values.addAll(_defaults);
    final day = host.reportingDay;
    final t = widget.initialTask ?? (tasks.length == 1 ? tasks.first : null);
    values.addAll({
      'day': day,
      if (planning ||
          [
            'site',
            'transport',
            'subcontract',
            'equipment',
            'labor',
            'material',
          ].contains(k))
        'ref':
            '${k.toUpperCase()}-${day.replaceAll("-", "")}-${token.substring(0, 8)}',
      'end': _str(t?['end']),
      'task': _str(t?['id']),
      '0.task': _str(t?['id']),
      'basis': k == 'forecast' ? 'etc' : 'cost',
      'overtime': k == 'rate' ? '1.5' : '0',
      'currency': host.currency,
      if (['site', 'equipment', 'transport', 'subcontract'].contains(k))
        'quantity': '1',
    });
    if (k == 'budget' && t != null) {
      values['control'] = _planFor(v('task'))?['control_mode'] ?? 'advisory';
    }
    if (linked && panel.sources(k).length == 1) {
      chooseSource(sourceKey(panel.sources(k).single));
    }
  }

  void change(void Function() action) {
    setState(() {
      final oldKey = (v('task'), v('category'), v('day'), v('basis'));
      action();
      if (k == 'budget' &&
          oldKey != (v('task'), v('category'), v('day'), v('basis'))) {
        values['control'] = _planFor(v('task'))?['control_mode'] ?? 'advisory';
      }
      token = const Uuid().v4();
      preview = null;
      error = '';
    });
  }

  List<String> get fields {
    if (widget.event != null) return k == 'reject' ? ['reason'] : [];
    if (widget.batch != null) return [];
    return [
      if (!linked) 'ref',
      if (!linked && k != 'match') 'day',
      for (final field in _ppFields[k]!.split(' '))
        if (!['revision', 'target_revision'].contains(field) &&
            !(field == 'override?' && !panel.admin) &&
            !(field == 'capital' &&
                panel.data['features']?.contains('cip') != true))
          if (field == 'reason?' && planning && revision('task') > 0)
            'reason'
          else
            field,
      if (hasDevice && k != 'ap') 'device?',
      if (k == 'policy')
        ...switch (v('feature')) {
          'trade' =>
            'currency pricing tax retain release_days revenue cash tax_account? gain? loss?'
                .split(' '),
          'methods' => 'billing revenue billing_rate? markup?'.split(' '),
          'asset' => ['reviewer'],
          _ => <String>[],
        },
    ];
  }

  Map<String, String>? options(String key, String name) {
    final options_ = switch (name) {
      'basis' => k == 'forecast' ? 'etc sales' : 'cost revenue',
      'price_mode' => 'percent amount',
      'offset_type' => 'Asset Liability',
      'chargeable' || 'billable' || 'capital' => 'true false',
      'control' => 'advisory block',
      'calendar' => 'weekdays daily',
      'purpose' => 'customer internal capital',
      'type' =>
        k == 'capacity'
            ? 'person crew equipment'
            : 'labor material equipment transport site subcontract',
      'pricing' => 'exclusive inclusive',
      'billing' || 'revenue' when v('feature') == 'methods' =>
        'existing rate reimbursable plus complete spent',
      _ => '',
    };
    if (options_.isNotEmpty) {
      return {
        for (final a in options_.split(' '))
          a: _pp(a == 'capital' ? 'capital_project' : a),
      };
    }
    if (name == 'feature') {
      return {
        for (final f in ['methods', 'asset', 'trade'])
          if (panel.data['features'].contains(f)) f: _pp(f),
      };
    }
    if (name == 'book') return {for (final f in panel.data['books']) f: f};
    if (name == 'reviewer') {
      return {
        for (final f in host.rows('employees'))
          if (f['role'] == 'admin') _str(f['id']): _str(f['name']),
      };
    }
    if (['task', 'target', 'predecessor'].contains(name)) {
      return {
        for (final f
            in (['fund', 'transfer', 'budget_transfer'].contains(k)
                ? rows('tasks')
                : tasks))
          if (!linked || source == null || validOnSourceDate(f))
            _str(f['id']): panel.task(f['id']),
      };
    }
    if (name == 'device') {
      final node = host.lookup('nodes', selectedTask?['id']);
      final line = host.lookup(
        'lines',
        node?['line_id'] ?? node?['stage_line_id'],
      );
      final sharedContract =
          k != 'ap' ||
          List.generate(parts, (i) => v('$i.task')).every((id) {
            final n = host.lookup('nodes', id);
            return id.isEmpty ||
                host.lookup(
                      'lines',
                      n?['line_id'] ?? n?['stage_line_id'],
                    )?['contract_id'] ==
                    line?['contract_id'];
          });
      return {
        for (final u in host.rows('units'))
          if (sharedContract &&
              line != null &&
              u['contract_id'] == line['contract_id'])
            _str(u['id']): _str(u['code']),
      };
    }
    if (name == 'capacity_id') {
      return {
        for (final f in rows('capacity'))
          _str(f['id']): '${f["resource"]} · ${f["day"]} · ${f["site"]}',
      };
    }
    if (name == 'line') {
      return {
        for (final f in rows('funding'))
          if (f['owner_id'] == host.projectId)
            _str(f['line_id']): host.line(f['line_id']),
      };
    }
    if (name == 'journal_line') {
      return {
        for (final f in panel.sources('gl'))
          sourceKey(
            f,
          ): '${f["source"]} · ${f["ref"]} #${f["distribution"]} · ${panel.display("amount", f["amount"])} · ${f["day"]} · ${_str(f["note"])}',
      };
    }
    if (name == 'invoice_id') {
      return {
        for (final f in (k == 'ap' ? panel.sources(k) : rows('invoices')))
          '${f["id"]}/${f["distribution"]}':
              '${_str(f["supplier"])} · ${f["number"]} · #${f["distribution"]} · ${panel.display("amount", f["amount"])} · ${f["day"]} · ${_pp(_str(f["status"]))}',
      };
    }
    if (name == 'original' || name == 'receipt') {
      final eligible = switch (k) {
        'order' => 'reserve',
        'receive' => 'order',
        'cancel' => 'reserve order',
        'return' || 'match' => 'receive',
        'material_return' => 'material',
        'payroll' => 'labor',
        'assign' => 'assign',
        'release' || 'credit' || 'collect' => 'invoice',
        'reverse_receipt' => 'collect',
        'capitalize' =>
          'ap material transport equipment labor site subcontract',
        _ => 'ap labor material equipment transport subcontract site transfer',
      };
      return {
        for (final f in rows('events'))
          if (f['stage'] == 'approved' &&
              eligible.split(' ').contains(f['kind']))
            _str(f['id']): '${f["ref"]} · ${_pp(f["kind"])} · ${f["day"]}',
      };
    }
    return null;
  }

  bool account(String n) =>
      _ppCodes.split(' ').contains(n) &&
      !(n == 'revenue' && v('feature') == 'methods');
  String label(String n) => switch (n) {
    'category' when k == 'capitalize' => bi(
      'Asset category code',
      'رمز فئة الأصل',
    ),
    'life' => bi('Override life (years)', 'تعديل عمر الأصل بالسنوات'),
    'quantity' when k == 'labor' => bi(
      'Total hours including overtime',
      'إجمالي الساعات شاملاً الإضافي',
    ),
    'amount' when k == 'ap' => bi('Allocated amount', 'المبلغ الموزّع'),
    'task' when k == 'ap' => bi('Charge to task', 'تحميل على مهمة'),
    'day' when planning => bi('Date in planning month', 'تاريخ ضمن شهر الخطة'),
    'amount' when planning => '${_pp(v("basis"))} (${host.currency})',
    'rate' when k != 'rate' => _pp('unit_rate'),
    'overtime' when k == 'rate' => _pp('multiplier'),
    'type' when k == 'capacity' => bi('Resource type', 'نوع المورد'),
    'type' => bi('Expenditure type', 'نوع المصروف'),
    'tax' => bi('Tax %', 'نسبة الضريبة'),
    'revenue' when v('feature') == 'trade' => bi(
      'Revenue account',
      'حساب الإيراد',
    ),
    'capacity_id' => _pp('capacity_id'),
    'amount' when ['invoice', 'collect'].contains(k) => bi(
      'Amount in billing currency',
      'المبلغ بعملة الفاتورة',
    ),
    _ => _pp(n),
  };
  Widget field(String spec, {String prefix = ''}) {
    final optional = spec.endsWith('?');
    final name = spec.replaceAll('?', ''),
        key = prefix + spec.replaceAll('?', '');
    final title_ = label(name) + (optional ? '' : ' *');
    final opts = options(key, name);
    if (name == 'device' && (opts?.isEmpty ?? true)) {
      return const SizedBox.shrink();
    }
    if (account(name) && host.data['setup']?['values'] != null) {
      final type = switch (name) {
        'expense' => v('capital') == 'true' ? 'Asset' : 'Expense',
        'offset' when k == 'reverse' => 'Expense',
        'offset' => v('offset_type'),
        'revenue' || 'gain' => 'Revenue',
        'loss' => 'Expense',
        'cash' => 'Asset',
        _ => 'Liability',
      };
      return SizedBox(
        width: 310,
        child: OutlinedButton.icon(
          key: ValueKey('ppm-field-$key'),
          icon: const Icon(Icons.manage_search),
          label: RecordValue(
            label: title_,
            value: v(key) == ''
                ? bi('Choose account', 'اختر الحساب')
                : _ltr(v(key)),
          ),
          onPressed: () async {
            final codes = await chooseProjectAccount(
              host.data['setup'],
              host.project!,
              type,
              v(key),
              lockProject: name == 'expense',
            );
            if (mounted && codes != null) {
              change(() => values[key] = codes.join('-'));
            }
          },
        ),
      );
    }
    final numeric = _ppNumbers.split(' ').contains(name),
        isMoney = _ppMoney.split(' ').contains(name);
    final date = name == 'day' || name == 'end';
    return SizedBox(
      width: 310,
      child: opts != null
          ? OutlinedButton(
              key: ValueKey('ppm-field-$key'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.all(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: RecordValue(
                      label: title_,
                      value:
                          opts[v(key)] ??
                          (name == 'device'
                              ? bi('Shared cost', 'تكلفة مشتركة')
                              : bi('Choose', 'اختر')),
                    ),
                  ),
                  const Icon(Icons.expand_more),
                ],
              ),
              onPressed: () async {
                final selected = await _choose(context, title_, {
                  if (optional) '': bi('None', 'بدون'),
                  ...opts,
                }, v(key));
                if (selected != null && mounted) {
                  change(() {
                    values[key] = selected;
                    if (linked && key == sourceField) chooseSource(selected);
                    if (name == 'task') {
                      values.remove('device');
                      if (k == 'type') {
                        values['end'] = _str(selectedTask?['end']);
                      }
                    }
                    if (name == 'capital') values.remove('expense');
                    if (name == 'offset_type') values.remove('offset');
                    if (name == 'feature') {
                      values['revenue'] = selected == 'methods'
                          ? 'existing'
                          : '';
                    }
                  });
                }
              },
            )
          : KeyedSubtree(
              key: ValueKey((
                key,
                linked ? v(sourceField) : '',
                name == 'end' ? v('task') : '',
              )),
              child: TextFormField(
                key: ValueKey('ppm-field-$key'),
                initialValue: v(key),
                autofocus: name == 'ref' && v('ref').isEmpty,
                textDirection: numeric || date || account(name)
                    ? TextDirection.ltr
                    : null,
                inputFormatters: isMoney ? const [GroupedAmount()] : null,
                keyboardType: numeric
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : null,
                decoration: InputDecoration(
                  labelText: title_,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: date
                      ? 'YYYY-MM-DD'
                      : account(name)
                      ? '01-01-500000-010-0001-00-00'
                      : null,
                  suffixIcon: date
                      ? Builder(
                          builder: (ctx) => IconButton(
                            tooltip: title_,
                            icon: const Icon(Icons.calendar_month),
                            onPressed: () async {
                              final value = await _calendar(
                                context,
                                title_,
                                v(key),
                              );
                              if (value != null && ctx.mounted) {
                                final input = ctx
                                    .findAncestorStateOfType<
                                      FormFieldState<String>
                                    >();
                                input?.didChange(value);
                                change(() => values[key] = value);
                              }
                            },
                          ),
                        )
                      : null,
                ),
                onChanged: (x) => change(() => values[key] = x.trim()),
              ),
            ),
    );
  }

  Data read(List<String> specs, {String prefix = ''}) {
    final result = <String, dynamic>{};
    for (final spec in specs) {
      final key = spec.replaceAll('?', ''), raw = v(prefix + key);
      if (raw.isEmpty) {
        if (spec.endsWith('?')) continue;
        throw FormatException('${label(key)} · ${bi("Required", "مطلوب")}');
      }
      if (key == 'life') {
        final months = assetLifeMonths(raw);
        if (months != null) {
          result[key] = months;
          continue;
        }
        throw FormatException(
          bi(
            'Enter years such as 5 or 2.5, or leave blank for the category default.',
            'اكتب العمر بالسنوات مثل ٥ أو ٢٫٥ أو اتركه فارغًا لاستخدام عمر الفئة.',
          ),
        );
      }
      if (_ppMoney.split(' ').contains(key)) {
        result[key] = minor(GroupedAmount.raw(raw), host.scale).toString();
      } else if (account(key)) {
        final codes = western(raw).split('-').map((x) => x.trim()).toList();
        if (codes.length != 7 || codes.contains('')) {
          throw FormatException(
            bi(
              'Enter seven segments separated by hyphens.',
              'أدخل المقاطع السبعة وافصلها بشرطة.',
            ),
          );
        }
        result[key] = codes;
      } else if (['chargeable', 'billable', 'capital'].contains(key)) {
        result[key] = raw == 'true';
      } else if (_ppNumbers.split(' ').contains(key) ||
          key == 'day' ||
          key == 'end') {
        result[key] = western(raw);
      } else {
        result[key] = raw;
      }
    }
    return result;
  }

  List<String> get partFields => k == 'capitalize'
      ? [
          'number',
          'description',
          'category',
          'life?',
          'location',
          'units',
          'cost',
        ]
      : ['task', k == 'fund' ? v('price_mode') : 'amount'];
  List<Data> collect() {
    if (widget.batch != null) return widget.batch!;
    final b = read(fields);
    if (widget.event != null) {
      return [
        {...b, 'id': widget.event!['id'], 'version': widget.event!['version']},
      ];
    }
    b['kind'] = k == 'match' ? 'ap' : k;
    if (planning) {
      b['revision'] = revision('task');
      if (k == 'budget_transfer') b['target_revision'] = revision('target');
    }
    if (linked) b['ref'] = v('ref');
    if (k == 'gl') {
      b['journal_id'] = source!['journal_id'];
      b['distribution'] = source!['distribution'];
      b['day'] = source!['day'];
      b.remove('journal_line');
    }
    if (['ap', 'match'].contains(k)) {
      final f = rows(
        'invoices',
      ).firstWhere((x) => '${x["id"]}/${x["distribution"]}' == v('invoice_id'));
      b.addAll({
        'invoice': f['id'],
        'invoice_version': f['version'],
        'distribution': f['distribution'],
        'day': f['day'],
      });
    }
    if (['ap', 'fund', 'capitalize'].contains(k)) {
      b[k == 'capitalize' ? 'assets' : 'splits'] = [
        for (int i = 0; i < parts; i++) read(partFields, prefix: '$i.'),
      ];
      if (k == 'ap') {
        if (v('device').isNotEmpty) b['device'] = v('device');
        final splits = (b['splits'] as List).cast<Data>();
        if (splits.map((s) => s['task']).toSet().length != parts ||
            splits.any((s) => s['amount'] == '0')) {
          throw FormatException(
            bi(
              'Choose each task once and enter a positive allocation.',
              'اختر كل مهمة مرة واحدة وأدخل مبلغاً موجباً لكل مهمة.',
            ),
          );
        }
        final sum = total(b['splits'], 'amount');
        if (sum != BigInt.parse(_str(source!['amount']))) {
          throw FormatException(
            bi(
              'Split the full net amount across the selected tasks.',
              'وزّع صافي البند بالكامل على المهام المختارة.',
            ),
          );
        }
      }
    }
    if (['receive', 'order', 'cancel', 'return'].contains(k)) {
      b['item_version'] = _byId(rows('purchases'), b['original'])?['version'];
    }
    if (k == 'rate') b['type'] = 'labor';
    if (k == 'policy') b['direction'] = 'ledger_per_unit';
    if (k == 'assign') b['capacity'] = b.remove('capacity_id');
    return [b];
  }

  bool get guided =>
      linked ||
      planning ||
      [
        'labor',
        'equipment',
        'material',
        'site',
        'transport',
        'subcontract',
      ].contains(k);

  List<Widget> advanced(List<String> entries) {
    if (entries.isEmpty) return [];
    return [
      ExpansionTile(
        key: const ValueKey('ppm-optional'),
        tilePadding: EdgeInsets.zero,
        maintainState: true,
        title: Text(bi('More options', 'خيارات إضافية')),
        subtitle: Text(
          entries.map((spec) => label(spec.replaceAll('?', ''))).join(' · '),
        ),
        expandedAlignment: AlignmentDirectional.centerStart.resolve(
          Directionality.of(context),
        ),
        children: [
          _wrap([for (final spec in entries) field(spec)]),
        ],
      ),
    ];
  }

  List<Widget> guidedFields() {
    final optional = fields
        .where(
          (f) => [
            'override?',
            'quantity?',
            'rate?',
            'overtime',
            'reason?',
          ].contains(f),
        )
        .toList();
    final dataFields = fields.where(
      (f) => !optional.contains(f) && f != 'ref' && f != 'day' && f != 'task',
    );
    return [
      _wrap([
        field('task'),
        field('day'),
        for (final name in dataFields) field(name),
        field('ref'),
      ]),
      if (planning && selectedTask != null) ...[
        if (_planFor(v('task')) case final Data plan)
          _wrap([
            if (plan[_basisKey] != null)
              RecordValue(
                label: bi('Current plan', 'الخطة الحالية'),
                value: panel.display('amount', plan[_basisKey]),
                identifier: true,
              ),
            if (plan['available'] != null)
              RecordValue(
                label: bi('Available this month', 'متاح هذا الشهر'),
                value: panel.display('amount', plan['available']),
                identifier: true,
              ),
          ]),
      ],
      ...advanced(optional),
    ];
  }

  String get _basisKey => switch (v('basis')) {
    'cost' => 'budget',
    'revenue' => 'revenue_budget',
    _ => v('basis'),
  };
  Data? _planFor(String id) {
    final month = western(taskDay).split('-').take(2).join('-');
    return panel
        .projectRows('funds')
        .where(
          (r) =>
              r['task_id'] == id &&
              r['category'] == v('category') &&
              _str(r['period']).startsWith(month),
        )
        .firstOrNull;
  }

  BigInt? get unallocated {
    if (source == null) return null;
    var n = _minorValue(source!['amount']);
    try {
      for (int i = 0; i < parts; i++) {
        n -= minor(GroupedAmount.raw(v('$i.amount')), host.scale);
      }
    } on FormatException {
      return null;
    }
    return n;
  }

  String moneyText(BigInt n) => GroupedAmount.display(money(n, host.scale));
  Widget allocationTotal() {
    final remaining = unallocated;
    final ok = remaining == BigInt.zero;
    final label = remaining == null
        ? bi('Check the amounts', 'راجع المبالغ')
        : ok
        ? bi('Fully allocated', 'تم التوزيع بالكامل')
        : remaining.isNegative
        ? bi('Overallocated', 'زيادة عن صافي البند')
        : bi('Left to allocate', 'متبقي للتوزيع');
    return Container(
      key: const ValueKey('ap-balance'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ok ? financeSoft : const Color(0xfffff4e1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: _wrap([
        Icon(
          ok ? Icons.check_circle_outline : Icons.info_outline,
          color: ok ? financeOlive : const Color(0xff89470d),
        ),
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        if (remaining != null)
          Text(
            _ltr('${moneyText(remaining.abs())} ${host.currency}'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
      ]),
    );
  }

  List<Widget> linkedFields() {
    final row = source;
    final eligible = tasks.where(validOnSourceDate).length;
    return [
      _wrap([
        field(sourceField),
        if (row != null) ...[
          RecordValue(
            label: '${_pp("amount")} (${host.currency})',
            value: panel.display('amount', row['amount']),
            identifier: true,
          ),
          RecordValue(
            label: _pp('day'),
            value: _str(row['day']),
            identifier: true,
          ),
          if (k == 'ap') _badge(_pp(_str(row['status']))),
        ],
      ]),
      if (row != null) ...[
        if (k == 'gl')
          Text(
            bi(
              'Link this posted expense to one task. No new journal will be created.',
              'اربط المصروف المرحّل بمهمة واحدة. لن يُنشأ قيد جديد.',
            ),
          ),
        if (k == 'ap' && row['status'] == 'draft')
          Text(
            bi(
              'Final confirmation posts the whole invoice journal, including its other lines.',
              'التأكيد النهائي يرحّل قيد الفاتورة بالكامل بما فيه البنود الأخرى.',
            ),
            style: const TextStyle(
              color: Color(0xff874600),
              fontWeight: FontWeight.w600,
            ),
          ),
        if (eligible == 0)
          Text(
            bi(
              'No task is active on $taskDay. Check the invoice date, cutover and task dates.',
              'لا توجد مهمة سارية في $taskDay. راجع تاريخ المستند وبدء الاحتساب وتواريخ المهام.',
            ),
          )
        else ...[
          if (widget.initialTask != null &&
              !validOnSourceDate(widget.initialTask!))
            Text(
              bi(
                'The selected task is outside this date. Choose another task or source.',
                'المهمة المحددة خارج هذا التاريخ. اختر مهمة أو مصدراً آخر.',
              ),
            ),
          if (k == 'ap') ...[
            for (int i = 0; i < parts; i++) ...[
              _wrap([
                field('task', prefix: '$i.'),
                field('amount', prefix: '$i.'),
              ]),
              if (_planFor(v('$i.task'))?['available']
                  case final Object available)
                Text(
                  '${bi("Available before allocation", "المتاح قبل التوزيع")} · ${_ltr(panel.display("amount", available))} ${host.currency}',
                ),
            ],
            allocationTotal(),
            _wrap([
              if (parts < eligible)
                host.button(
                  bi('Split with another task', 'توزيع على مهمة أخرى'),
                  () => change(() {
                    final rest = unallocated;
                    values['$parts.amount'] = rest != null && rest > BigInt.zero
                        ? moneyText(rest)
                        : '';
                    parts++;
                  }),
                  key: 'ppm-add',
                ),
              if (parts > 1)
                host.button(
                  bi('Remove last task', 'حذف المهمة الأخيرة'),
                  () => change(() {
                    parts--;
                    values.remove('$parts.amount');
                    values.remove('$parts.task');
                  }),
                  key: 'ppm-remove',
                ),
            ]),
          ] else
            _wrap([field('task')]),
          _wrap([field('category'), if (hasDevice) field('device?')]),
          if (hasDevice && parts > 1)
            Text(
              bi(
                'A device applies to every split. Leave it empty for a shared expense.',
                'ينطبق الجهاز على جميع التوزيعات. اتركه فارغاً للتكلفة المشتركة.',
              ),
            ),
          if (row['codes'] != null)
            RecordValue(
              label: bi('Source account', 'حساب المصدر'),
              value: (row['codes'] as List).join('-'),
              identifier: true,
            ),
          ...advanced(
            fields
                .where((f) => ['billable', 'capital', 'override?'].contains(f))
                .toList(),
          ),
        ],
      ],
    ];
  }

  List<Widget> reviewDetails() {
    final row = source;
    return [
      _wrap([
        _badge(bi('Preview only', 'معاينة فقط')),
        Text(_str(host.project?['name'])),
        Text(_ltr(taskDay)),
      ]),
      if (linked && row != null) ...[
        _heading(
          '${_str(row["supplier"] ?? row["source"])} · ${_ltr(row["number"] ?? row["ref"])} · #${row["distribution"]}',
        ),
        RecordValue(
          label: '${_pp("amount")} · ${host.currency}',
          value: panel.display('amount', row['amount']),
          identifier: true,
        ),
        if (k == 'ap')
          for (int i = 0; i < parts; i++)
            RecordValue(
              label: panel.task(v('$i.task')),
              value: v('$i.amount'),
              identifier: true,
            )
        else
          Text(panel.task(v('task'))),
        _wrap([
          RecordValue(label: _pp('category'), value: v('category')),
          if (v('device') != '')
            RecordValue(
              label: _pp('device'),
              value: _str(host.lookup('units', v('device'))?['code']),
            ),
          if (k == 'ap')
            RecordValue(label: _pp('billable'), value: _pp(v('billable'))),
          if (v('capital') == 'true') _badge(_pp('capital')),
          if (v('override') != '')
            RecordValue(label: _pp('override'), value: v('override')),
        ]),
        if (row['codes'] != null)
          RecordValue(
            label: bi('Source account', 'حساب المصدر'),
            value: (row['codes'] as List).join('-'),
            identifier: true,
          ),
        if (k == 'ap' && row['status'] == 'draft')
          Text(
            bi(
              'Confirming posts the entire invoice journal, including all other lines.',
              'التأكيد يرحّل قيد الفاتورة بالكامل بما فيه كل البنود الأخرى.',
            ),
            style: const TextStyle(
              color: Color(0xff874600),
              fontWeight: FontWeight.bold,
            ),
          )
        else
          Text(
            bi(
              'This links the existing posting. No new journal will be created.',
              'سيُربط الترحيل الحالي دون إنشاء قيد جديد.',
            ),
          ),
      ] else
        _wrap([
          for (final name in fields.map((s) => s.replaceAll('?', '')))
            if (v(name).isNotEmpty && name != 'day')
              RecordValue(
                label: label(name),
                value: options(name, name)?[v(name)] ?? v(name),
              ),
        ]),
      if (planning)
        Text(
          bi(
            'This plan does not create a journal.',
            'لا يترتب على حفظ الخطة إنشاء قيد.',
          ),
        ),
      host.button(
        bi('Edit details', 'تعديل البيانات'),
        () => change(() {}),
        key: 'ppm-edit-review',
      ),
    ];
  }

  Future<void> send(String action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await host.widget.request('ppm_$action', {
        'request_key': token,
        'rows': collect(),
      });
      if (!mounted) return;
      if (action == 'preview') {
        setState(() {
          preview = result as Data;
          final problem = _rows(
            preview?['rows'],
          ).where((r) => r['error'] != null).firstOrNull;
          if (problem != null && widget.batch == null) {
            error = _ppError(problem['error']);
          }
        });
      } else {
        final journal = _rows(
          result is Data ? result['rows'] : null,
        ).firstOrNull?['result']?['journal'];
        final assigned = linked
            ? bi('Cost allocated', 'تم توزيع التكلفة')
            : title;
        final reference = _str(
          widget.event?["ref"] ??
              (linked ? (source?['number'] ?? source?['ref']) : null) ??
              v("ref"),
        );
        Navigator.pop(
          context,
          action == 'submit'
              ? bi(
                  'Sent for approval. Track it in Approvals and history.',
                  'تم الإرسال للاعتماد. تابع الطلب في الاعتمادات والسجل.',
                )
              : '$assigned · ${bi("Saved", "تم الحفظ")} $reference${journal == null ? "" : " · ${_pp('journal')} $journal"}',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? ui(e.message) : _ppError(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _rows(preview?['rows']);
    final empty = linked && panel.sources(k).isEmpty;
    final segment = _str(host.project?['segment']);
    final ready = results.isNotEmpty && !results.any((x) => x['error'] != null);
    final approval = widget.event != null;
    final ok = switch (k) {
      'approve' => bi('Approve and process', 'اعتماد وتنفيذ'),
      'reject' => bi('Reject', 'رفض'),
      _ when !ready => bi('Preview', 'معاينة'),
      _ when planning => bi('Save plan', 'حفظ الخطة'),
      'gl' => bi('Link expense', 'ربط المصروف'),
      'ap' when source?['status'] == 'draft' => bi(
        'Allocate and post invoice',
        'توزيع وترحيل الفاتورة',
      ),
      'ap' => bi('Confirm allocation', 'تأكيد التوزيع'),
      _ => bi('Confirm and process', 'تأكيد وتنفيذ'),
    };
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: linked || planning ? 820 : 1040,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: ready
                      ? bi('Review · $title', 'مراجعة · $title')
                      : title,
                  onClose: busy ? null : () => Navigator.pop(context),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    key: ValueKey(ready),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AbsorbPointer(
                      absorbing: busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 14,
                        children: [
                          if (approval)
                            _wrap([
                              for (final item
                                  in (widget.event!['body'] as Data).entries)
                                RecordValue(
                                  label: label(item.key),
                                  value: item.key == 'task'
                                      ? panel.task(item.value)
                                      : item.key == 'device'
                                      ? _str(
                                          host.lookup(
                                                'units',
                                                item.value,
                                              )?['code'] ??
                                              item.value,
                                        )
                                      : item.value is List
                                      ? (item.value as List).join('-')
                                      : panel.display(item.key, item.value),
                                ),
                            ]),
                          if (empty)
                            Text(
                              k == 'ap'
                                  ? bi(
                                      'No approved invoice lines are available for project $segment. In AP, approve the supplier invoice with $segment on its expense line, then refresh Costs and planning.',
                                      'لا توجد بنود فواتير معتمدة متاحة للمشروع $segment. اعتمد فاتورة المورد برمز $segment على بند المصروف ثم حدّث التكاليف والتخطيط.',
                                    )
                                  : bi(
                                      'No unassigned posted expenses for project $segment. Use the AP option for supplier invoices. Check the project date and GL project segment.',
                                      'لا توجد مصروفات مرحّلة غير موزعة للمشروع $segment. استخدم خيار فواتير الموردين للموردين. راجع تاريخ المشروع ومقطعه في الأستاذ.',
                                    ),
                            ),
                          if (!empty) ...[
                            if (!ready || !guided) ...[
                              if (linked)
                                ...linkedFields()
                              else ...[
                                if (k == 'budget')
                                  Text(
                                    bi(
                                      'Set the amount for one task, category and month. Keep the same category when recording costs.',
                                      'حدّد مبلغ المهمة والفئة والشهر. استخدم الفئة نفسها عند تسجيل التكاليف.',
                                    ),
                                  ),
                                if (k == 'type')
                                  Text(
                                    bi(
                                      'Choose the accounts once for this task and cost type. The expense uses project $segment.',
                                      'اختر الحسابات مرة واحدة لهذه المهمة ونوع التكلفة. يستخدم المصروف مقطع المشروع $segment.',
                                    ),
                                  ),
                                if (k == 'labor')
                                  Text(
                                    bi(
                                      'Use the same resource name as the labor rate for this task.',
                                      'استخدم اسم المورد نفسه المسجل في معدل العمل لهذه المهمة.',
                                    ),
                                  ),
                                if (widget.batch != null)
                                  Text(
                                    '${widget.batch!.length} · ${bi("Rows in ledger minor units", "صفوف بوحدات العملة الصغرى")}',
                                  ),
                                if (k == 'reverse')
                                  Text(
                                    bi(
                                      'AP reversal moves the expense to the offset account. The payable remains open.',
                                      'ينقل العكس تكلفة الفاتورة للحساب المقابل ويظل استحقاق المورد قائماً.',
                                    ),
                                  ),
                                if (k == 'forecast')
                                  Text(
                                    bi(
                                      'Include outstanding commitments once in the remaining estimate.',
                                      'أدرج الارتباطات القائمة مرة واحدة في التكلفة المتبقية.',
                                    ),
                                  ),
                                if (guided)
                                  ...guidedFields()
                                else
                                  _wrap([
                                    for (final name in fields) field(name),
                                  ]),
                                if (planning && revision('task') > 0)
                                  Text(
                                    bi(
                                      'Current revision ${revision("task")}. Enter a reason for changing this plan.',
                                      'الإصدار الحالي ${revision("task")}. أدخل سبب تعديل الخطة.',
                                    ),
                                  ),
                                if (taskWindow.isNotEmpty &&
                                    (fields.contains('task') || k == 'ap'))
                                  Text(
                                    '${bi("Task dates", "تواريخ المهمة")} · ${_ltr(taskWindow)}',
                                  ),
                                if (['fund', 'capitalize'].contains(k)) ...[
                                  if (k == 'capitalize')
                                    Text(
                                      bi(
                                        'Use an asset category code from the selected book. Leave life blank to use the category default.',
                                        'أدخل رمز فئة أصول من الدفتر المحدد. اترك العمر فارغًا لاستخدام عمر الفئة.',
                                      ),
                                    ),
                                  for (int i = 0; i < parts; i++)
                                    _box([
                                      _heading(
                                        '${bi("Line", "البند")} ${i + 1}',
                                      ),
                                      _wrap([
                                        for (final name in partFields)
                                          field(name, prefix: '$i.'),
                                      ]),
                                    ]),
                                  _wrap([
                                    host.button(
                                      bi('Add line', 'إضافة بند'),
                                      () => change(() => parts++),
                                      key: 'ppm-add',
                                    ),
                                    if (parts > 1)
                                      host.button(
                                        bi('Remove last line', 'حذف آخر بند'),
                                        () => change(() => parts--),
                                      ),
                                  ]),
                                ],
                              ],
                            ] else
                              ...reviewDetails(),
                            if (results.isNotEmpty) ...[
                              if (!guided || !ready)
                                _heading(bi('Preview only', 'معاينة فقط')),
                              if (widget.batch != null && !ready)
                                host.button(
                                  bi('Save row errors', 'حفظ أخطاء الصفوف'),
                                  () async {
                                    final errors = results
                                        .where((r) => r['error'] != null)
                                        .toList();
                                    try {
                                      await FilePicker.platform.saveFile(
                                        fileName: 'AgroNova-errors.json',
                                        bytes: Uint8List.fromList(
                                          utf8.encode(
                                            const JsonEncoder.withIndent(
                                              '  ',
                                            ).convert(errors),
                                          ),
                                        ),
                                      );
                                    } catch (_) {
                                      if (mounted) {
                                        setState(
                                          () => error = bi(
                                            'Could not save errors.',
                                            'تعذّر حفظ الأخطاء.',
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                              for (final row in results)
                                if (row['error'] != null)
                                  Text(
                                    '#${row["row"]} · ${_ppError(row["error"])}',
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  )
                                else
                                  _wrap([
                                    if (widget.batch != null)
                                      _badge('#${row["row"]}'),
                                    for (final a
                                        in (row['result'] as Data).entries)
                                      if (!(guided &&
                                              [
                                                'amount',
                                                'source',
                                                'revision',
                                              ].contains(a.key) &&
                                              (planning || linked)) &&
                                          ![
                                            'journal',
                                            'assets',
                                            'document',
                                            'item',
                                            'policy',
                                            'adjustment',
                                            'variance_journal',
                                          ].contains(a.key))
                                        RecordValue(
                                          label: _pp(a.key),
                                          value: panel.display(a.key, a.value),
                                        ),
                                  ]),
                            ],
                            if ((ready &&
                                    !planning &&
                                    k != 'gl' &&
                                    k != 'ap') ||
                                k == 'approve')
                              Text(
                                bi(
                                  'Processing posts applicable journals and locks approved transactions.',
                                  'ينفّذ التأكيد الترحيل المحاسبي عند الاقتضاء ويقفل المعاملات المعتمدة.',
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (error != '')
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
                ActionFooter(
                  actions: [
                    if (empty)
                      OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(bi('Close', 'إغلاق')),
                      ),
                    if (!approval &&
                        widget.batch == null &&
                        _managerActions.split(' ').contains(k))
                      OutlinedButton(
                        onPressed: busy ? null : () => send('submit'),
                        key: const ValueKey('ppm-request-approval'),
                        child: Text(bi('Send for approval', 'إرسال للاعتماد')),
                      ),
                    if (panel.admin && !empty)
                      FilledButton(
                        key: const ValueKey('ppm-save'),
                        onPressed:
                            busy ||
                                (linked &&
                                    (source == null ||
                                        !tasks.any(validOnSourceDate)))
                            ? null
                            : () => send(
                                approval
                                    ? k
                                    : ready
                                    ? 'apply'
                                    : 'preview',
                              ),
                        child: Text(ok),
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
