part of 'projects.dart';

extension _ProjectCosts on _PpmPanelState {
  List<Data> projectRows(String name) =>
      rows(name).where((r) => r['project_id'] == host.projectId).toList();

  // A receipt match uses the accrual distribution, unlike a direct AP charge.
  List<Data> sources(String kind) {
    final p = host.project;
    return rows(kind == 'gl' ? 'gl_sources' : 'invoices')
        .where(
          (r) =>
              r['unit'] == p?['unit'] &&
              r['segment'] == p?['segment'] &&
              (kind != 'ap' ||
                  r['account_type'] == 'Expense' ||
                  (r['account_type'] == 'Asset' &&
                      data['features']?.contains('cip') == true)),
        )
        .toList();
  }

  // Full-life budgets and costs as of the reporting day have different scopes.
  Widget costOverview() {
    final tasks = projectRows('portfolio'), funding = projectRows('funding');
    final planned = tasks.where((t) => t['budget'] != null).length;
    final actual = _sumCosts(tasks, 'actual'),
        revenue = _sumCosts(funding, 'recognized');
    final expensed = actual - _sumCosts(tasks, 'wip'),
        profit = revenue - expensed;
    final committed =
        _sumCosts(tasks, 'committed') + _sumCosts(tasks, 'reserved');
    final budget = planned > 0 ? _sumCosts(tasks, 'budget') : null;
    final available = budget == null
        ? null
        : budget - tasks.fold(BigInt.zero, (n, r) => n + _used(r));
    final pending = _sumCosts(funding, 'unposted');
    final remaining = tasks.any((t) => t['etc'] != null)
        ? _sumCosts(tasks, 'etc')
        : null;
    final sales = tasks.any((t) => t['sales'] != null)
        ? _sumCosts(tasks, 'sales')
        : null;
    final segment = _str(host.project?['segment']);
    String cash(BigInt? amount) =>
        amount == null ? '—' : GroupedAmount.display(money(amount, host.scale));
    final main = [
      (
        _pp('budget'),
        budget,
        bi(
          '$planned of ${tasks.length} tasks planned',
          '$planned من ${tasks.length} مهام لها موازنة',
        ),
      ),
      (
        _pp('actual'),
        actual,
        bi('Through ${host.reportingDay}', 'حتى ${host.reportingDay}'),
      ),
      (
        bi('Budget remaining', 'الموازنة المتبقية'),
        available,
        bi(
          'Open commitments  ${cash(committed)}',
          'ارتباطات مفتوحة  ${cash(committed)}',
        ),
      ),
      (
        _pp('profit'),
        profit,
        bi('Posted revenue  ${cash(revenue)}', 'إيراد مرحّل  ${cash(revenue)}'),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (canCost)
          _wrap([
            newCostButton(),
            budgetButton(),
            if (admin)
              host.button(
                '${bi("Supplier invoices", "فواتير الموردين")} (${sources("ap").length})',
                () => edit('ap', initialTask: focusedTask),
                key: 'cost-quick-ap',
              ),
          ])
        else
          _badge(
            financiallyClosed
                ? _pc('financial')
                : bi('Paused project', 'مشروع متوقف'),
          ),
        LayoutBuilder(
          builder: (ctx, c) {
            final min = MediaQuery.textScalerOf(ctx).scale(205);
            final count = c.maxWidth >= 4 * min
                ? 4
                : c.maxWidth >= 2 * min
                ? 2
                : 1;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (title, value, detail) in main)
                  Container(
                    width: (c.maxWidth - 10 * (count - 1)) / count,
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 14,
                    ),
                    decoration: BoxDecoration(
                      color: title == _pp('profit')
                          ? financeSoft
                          : const Color(0xfff8f9fa),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: hairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: mutedInk,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          cash(value),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: value != null && value.isNegative
                                ? const Color(0xffa13a1d)
                                : financeOliveDark,
                          ),
                        ),
                        Text(
                          detail,
                          style: const TextStyle(color: mutedInk, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        if (pending != BigInt.zero)
          Text(
            bi(
              '${cash(pending)} ${host.currency} in unposted documents is excluded from the totals.',
              'مستندات بقيمة ${cash(pending)} ${host.currency} لم تُرحّل بعد ولا تدخل في الإجماليات.',
            ),
            style: const TextStyle(color: Color(0xff874600)),
          ),
        _TaskCosts(panel: this),
        ExpansionTile(
          key: const ValueKey('cost-financials'),
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.insights_outlined),
          title: Text(
            bi('Financial details and forecast', 'التفاصيل المالية والتوقعات'),
          ),
          expandedAlignment: AlignmentDirectional.centerStart.resolve(
            Directionality.of(context),
          ),
          children: [
            _wrap([
              for (final (label, value) in [
                (
                  bi('Posted billing', 'الفوترة المرحّلة'),
                  _sumCosts(funding, 'billed'),
                ),
                (bi('Posted revenue', 'الإيراد المرحّل'), revenue),
                if (data['controls'] == true) ...[
                  (_pp('wip'), _sumCosts(tasks, 'wip')),
                  (_pp('expensed'), expensed),
                ],
                (_pp('etc'), remaining),
                (_pp('eac'), remaining == null ? null : actual + remaining),
                (_pp('sales'), sales),
                (
                  _pp('forecast_profit'),
                  sales == null || remaining == null
                      ? null
                      : sales - actual - remaining,
                ),
              ])
                RecordValue(label: label, value: cash(value), identifier: true),
              RecordValue(
                label: _pp('margin'),
                value: revenue == BigInt.zero
                    ? '—'
                    : '${(profit.toDouble() * 100 / revenue.toDouble()).toStringAsFixed(2)}%',
                identifier: true,
              ),
            ]),
            const SizedBox(height: 10),
            Text(
              bi(
                'Budgets cover all planned months. Remaining estimates cover ${tasks.where((t) => t["etc"] != null).length} of ${tasks.length} tasks.',
                'تغطي الموازنة كل الأشهر المخططة. تشمل تقديرات التكلفة المتبقية ${tasks.where((t) => t["etc"] != null).length} من ${tasks.length} مهام.',
              ),
            ),
            if (canCost)
              host.button(
                bi('Estimate remaining cost', 'تقدير التكلفة المتبقية'),
                () => edit('forecast'),
                key: 'cost-start-forecast',
              ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.help_outline),
          title: Text(
            bi('Which cost source should I use?', 'كيف أختار مصدر التكلفة؟'),
          ),
          expandedAlignment: AlignmentDirectional.centerStart.resolve(
            Directionality.of(context),
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  bi(
                    'Supplier invoice · In AP, approve the invoice with project segment $segment. For a PO receipt use Purchasing → Match invoice to receipt.',
                    'فاتورة مورد · اعتمد الفاتورة في حسابات الموردين برمز المشروع $segment. إذا استلمت أمر شراء فاختر المشتريات ثم مطابقة الفاتورة بالاستلام.',
                  ),
                ),
                Text(
                  bi(
                    'Already posted · Link the existing expense once. No new journal is created.',
                    'مصروف مرحّل · اربط المصروف الحالي مرة واحدة دون إنشاء قيد جديد.',
                  ),
                ),
                Text(
                  bi(
                    'Field work · Ask an administrator to set the expenditure rule and labor rates. Leave Device empty for a shared cost.',
                    'عمل ميداني · اطلب من المسؤول إعداد قاعدة الإنفاق ومعدلات العمل. اترك الجهاز فارغاً للتكلفة المشتركة.',
                  ),
                ),
                if (admin && canCost)
                  _wrap([
                    for (final k in ['gl', 'type', 'rate'])
                      host.button(_pp(k), () => edit(k), key: 'cost-help-$k'),
                  ]),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

BigInt _minorValue(dynamic v) => BigInt.tryParse(_str(v)) ?? BigInt.zero;
BigInt _sumCosts(List<Data> set, String k) =>
    set.fold(BigInt.zero, (a, r) => a + _minorValue(r[k]));
BigInt _used(Data r) {
  if (r['budget'] != null && r['available'] != null) {
    return _minorValue(r['budget']) - _minorValue(r['available']);
  }
  return _minorValue(r['actual']) +
      _minorValue(r['reserved']) +
      _minorValue(r['committed']) +
      _minorValue(r['cip']);
}

class _TaskCosts extends StatefulWidget {
  const _TaskCosts({required this.panel});
  final _PpmPanelState panel;
  @override
  State<_TaskCosts> createState() => _TaskCostsState();
}

class _TaskCostsState extends State<_TaskCosts> {
  String term = '', filter = 'all';
  int limit = 15;
  _PpmPanelState get panel => widget.panel;
  _ProjectsPageState get host => panel.host;
  String cash(BigInt? amount) =>
      amount == null ? '—' : GroupedAmount.display(money(amount, host.scale));
  BigInt? balance(Data r) =>
      r['budget'] == null ? null : _minorValue(r['budget']) - _used(r);
  String line(Data t) {
    final node = host.lookup('nodes', t['id']);
    final id = t['line'] ?? node?['line_id'] ?? node?['stage_line_id'];
    final item = host.lookup('lines', id);
    if (item == null) return _label('internal');
    final contract = host.lookup('contracts', item['contract_id']);
    return '${_str(contract?["reference"])} · ${host.line(id)}';
  }

  Widget taskRow(Data t, Data row, bool wide) {
    final name = _str(t['name']);
    final left = balance(row);
    final budget = row['budget'] == null ? null : _minorValue(row['budget']);
    final actual = _minorValue(row['actual']);
    final over = left != null && left.isNegative;
    final task = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          name,
          style: const TextStyle(fontWeight: FontWeight.w700, color: ink),
        ),
        Text(line(t), style: const TextStyle(color: mutedInk, fontSize: 13)),
      ],
    );
    final values = [
      (_pp('budget'), budget),
      (_pp('actual'), actual),
      (_pp('available'), left),
    ];
    final actions = Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (panel.canCost) ...[
          host.button(
            budget == null
                ? bi('Set budget', 'إعداد الموازنة')
                : bi('Edit budget', 'تعديل الموازنة'),
            () => panel.edit('budget', initialTask: t),
            key: 'task-budget-${t["id"]}',
          ),
          OutlinedButton.icon(
            key: ValueKey('task-cost-${t["id"]}'),
            onPressed: () => panel.startCost(task: t),
            icon: const Icon(Icons.add, size: 18),
            label: Text(bi('Cost', 'تكلفة')),
          ),
        ],
      ],
    );
    Widget amount(String label, BigInt? v) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!wide)
          Text(label, style: const TextStyle(color: mutedInk, fontSize: 14)),
        if (v == null && label == _pp('budget'))
          Text(
            bi('No budget', 'بلا موازنة'),
            style: const TextStyle(fontSize: 14, color: mutedInk),
          )
        else
          Text(
            cash(v),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: label == _pp('available') && over
                  ? const Color(0xff9b3519)
                  : ink,
            ),
          ),
        if (label == _pp('available') && over)
          Text(
            bi('Over budget', 'تجاوز الموازنة'),
            style: const TextStyle(color: Color(0xff9b3519), fontSize: 13),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: wide
          ? Row(
              spacing: 12,
              children: [
                Expanded(flex: 2, child: task),
                for (final (label, value) in values)
                  Expanded(child: amount(label, value)),
                if (panel.canCost) SizedBox(width: 278, child: actions),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                task,
                _wrap([
                  for (final (label, value) in values) amount(label, value),
                ]),
                if (panel.canCost) actions,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byId = {
      for (final t in panel.projectRows('portfolio')) t['task_id']: t,
    };
    final active = panel.projectRows('tasks');
    final tasks = active.isNotEmpty
        ? active
        : [
            for (final r in byId.values)
              if (r['task_id'] != null)
                <String, dynamic>{'id': r['task_id'], 'name': r['task']},
          ];
    final result = tasks.where((t) {
      final r = byId[t['id']] ?? <String, dynamic>{};
      if (host.costTask != null && host.costTask != t['id']) return false;
      return (filter == 'all' ||
              (filter == 'missing' && r['budget'] == null) ||
              (filter == 'over' && (balance(r)?.isNegative ?? false))) &&
          (term.isEmpty ||
              contractSearchKey('${t["name"]} ${line(t)}').contains(term));
    }).toList();
    return LayoutBuilder(
      builder: (ctx, c) {
        final wide = c.maxWidth >= MediaQuery.textScalerOf(ctx).scale(940);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            _wrap([
              _heading(
                '${bi("Task costs", "تكاليف المهام")} · ${result.length}',
              ),
              if (host.costTask != null)
                host.button(
                  bi('Show all tasks', 'عرض كل المهام'),
                  () => host.update(() => host.costTask = null),
                  key: 'cost-show-all',
                )
              else if (tasks.length > 1) ...[
                SizedBox(
                  width: 255,
                  child: TextField(
                    key: const ValueKey('cost-task-search'),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: bi('Task or contract', 'المهمة أو العقد'),
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() {
                      term = contractSearchKey(v.trim());
                      limit = 15;
                    }),
                  ),
                ),
                for (final (k, label) in [
                  ('missing', bi('No budget', 'بلا موازنة')),
                  ('over', bi('Over budget', 'تجاوز الموازنة')),
                ])
                  FilterChip(
                    label: Text(label),
                    selected: filter == k,
                    onSelected: (v) => setState(() {
                      filter = v ? k : 'all';
                      limit = 15;
                    }),
                  ),
              ],
            ]),
            const SizedBox(height: 12),
            if (result.isEmpty)
              Text(
                tasks.isEmpty
                    ? bi(
                        'No tasks available. Review Work breakdown.',
                        'لا توجد مهام متاحة. راجع شجرة العمل.',
                      )
                    : bi(
                        'No matching tasks. Change the search or filter.',
                        'لا توجد مهام مطابقة. غيّر البحث أو التصفية.',
                      ),
              ),
            if (wide && result.isNotEmpty)
              ColoredBox(
                color: financeSoft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(
                      color: mutedInk,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                    child: Row(
                      spacing: 12,
                      children: [
                        Expanded(flex: 2, child: Text('  ${_pp("task")}')),
                        for (final k in ['budget', 'actual', 'available'])
                          Expanded(child: Text(_pp(k))),
                        if (panel.canCost)
                          SizedBox(
                            width: 278,
                            child: Text(bi('Actions', 'الإجراءات')),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            for (final t in result.take(limit)) ...[
              taskRow(t, byId[t['id']] ?? {}, wide),
              const Divider(height: 1),
            ],
            if (result.length > limit)
              host.button(
                bi('Show more', 'عرض المزيد'),
                () => setState(() => limit += 15),
              ),
          ],
        );
      },
    );
  }
}
