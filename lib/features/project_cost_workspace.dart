part of 'projects.dart';

// A shared picker keeps less frequent actions out of the daily workflow.
typedef _ProjectChoice = ({
  String id,
  String title,
  IconData icon,
  String detail,
});

Future<String?> _projectMenu(
  BuildContext context,
  String title,
  List<_ProjectChoice> entries, {
  required String prefix,
  String? current,
}) => showWorkspaceDialog<String>(
  context: context,
  useRootNavigator: false,
  builder: (ctx) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 590, maxHeight: 680),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PopupHeading(title: title, onClose: () => Navigator.pop(ctx)),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  spacing: 8,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in entries)
                      WorkspaceOption(
                        key: ValueKey('$prefix-${e.id}'),
                        icon: e.icon,
                        label: e.title,
                        selected: current == null ? null : current == e.id,
                        detail: e.detail.isEmpty
                            ? null
                            : Text(
                                e.detail,
                                style: Theme.of(ctx).textTheme.bodyMedium
                                    ?.copyWith(color: mutedInk),
                              ),
                        onPressed: () => Navigator.pop(ctx, e.id),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

extension _ProjectHeader on _ProjectsPageState {
  Future<void> showProjectInfo(Data p) async {
    await showWorkspaceDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: bi('Project details', 'بيانات المشروع'),
                  onClose: () => Navigator.pop(ctx),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(
                      spacing: 14,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _heading('${p["name"]}  ·  ${_ltr(p["code"])}'),
                        _wrap([
                          for (final k in [
                            'unit',
                            'segment',
                            'manager_id',
                            'accountant_id',
                            'start_date',
                            'end_date',
                            'cutover',
                          ])
                            RecordValue(
                              label: _label(k),
                              value: k.endsWith('_id')
                                  ? employee(p[k])
                                  : _str(p[k]),
                              identifier: !k.endsWith('_id'),
                            ),
                        ]),
                        const Divider(),
                        _heading(
                          bi(
                            'Overall project progress',
                            'إنجاز المشروع بالكامل',
                          ),
                        ),
                        progress(data['progress'] ?? {}),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget projectBar(Data p) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.company}  /  ${bi("Projects", "المشاريع")}  /  ${_ltr(p["code"])}',
          style: const TextStyle(color: Color(0xffe5edcd), fontSize: 14),
        ),
        _wrap([
          Text(
            _str(p['name']),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
          _badge(_label(p['state'])),
        ]),
      ],
    );
    final tools = _wrap([
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: financeOliveDark,
        ),
        icon: const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text('${bi("As of", "حتى")}  ${_ltr(reportingDay)}'),
        onPressed: loading
            ? null
            : () async {
                final chosen = await _calendar(
                  context,
                  bi('Progress as of', 'الإنجاز حتى تاريخ'),
                  reportingDay,
                );
                if (chosen == null || !mounted) return;
                day = chosen;
                await refresh();
              },
      ),
      if (day.isNotEmpty)
        OutlinedButton(
          style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
          onPressed: () {
            day = '';
            refresh();
          },
          child: Text(bi('Today', 'اليوم')),
        ),
      IconButton.outlined(
        key: const ValueKey('project-info'),
        style: WorkspaceBanner.iconStyle,
        tooltip: bi('Project details', 'بيانات المشروع'),
        onPressed: () => showProjectInfo(p),
        icon: const Icon(Icons.info_outline_rounded),
      ),
      IconButton.outlined(
        style: WorkspaceBanner.iconStyle,
        tooltip: bi('Refresh', 'تحديث'),
        onPressed: loading ? null : refresh,
        icon: const Icon(Icons.refresh_rounded),
      ),
    ]);
    return WorkspaceBanner(
      compact: true,
      child: LayoutBuilder(
        builder: (ctx, c) {
          final wide =
              c.maxWidth >=
              MediaQuery.textScalerOf(ctx).scale(day.isEmpty ? 830 : 960);
          final row = Row(
            spacing: 12,
            children: [
              Expanded(child: title),
              if (wide) tools,
            ],
          );
          return wide
              ? row
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [row, tools],
                );
        },
      ),
    );
  }

  Widget projectNavigation(Data p) {
    final areas = <String, IconData>{
      'contracts': Icons.description_outlined,
      'work': Icons.account_tree_outlined,
      'progress': Icons.task_alt,
      if ((active || p['state'] == 'paused') &&
          (data['ppm_available'] == true || data['shared'] is List))
        'ppm': Icons.account_balance_wallet_outlined,
      'rules': Icons.rule,
      'proposals': Icons.receipt_long_outlined,
      'reports': Icons.bar_chart_outlined,
    };
    return LayoutBuilder(
      builder: (ctx, c) {
        final compact = c.maxWidth < MediaQuery.textScalerOf(ctx).scale(1100);
        final narrow = c.maxWidth < MediaQuery.textScalerOf(ctx).scale(610);
        final main = areas.keys.where(
          (k) =>
              !compact ||
              (narrow
                  ? k == tab
                  : ['contracts', 'work', 'progress', 'ppm'].contains(k) ||
                        k == tab),
        );
        if (narrow) {
          return OutlinedButton.icon(
            key: const ValueKey('project-switch'),
            icon: const Icon(Icons.menu),
            label: Text('${_label(tab)}  ▾'),
            onPressed: () => chooseArea(areas),
          );
        }
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in main)
              Semantics(
                selected: k == tab,
                child: OutlinedButton(
                  key: ValueKey('project-tab-$k'),
                  onPressed: () => selectArea(k),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                    side: BorderSide(
                      color: k == tab ? financeOlive : controlBorder,
                    ),
                    foregroundColor: k == tab ? Colors.white : financeOliveDark,
                    backgroundColor: k == tab ? financeOlive : Colors.white,
                  ),
                  child: Text(_label(k)),
                ),
              ),
            if (compact)
              OutlinedButton.icon(
                key: const ValueKey('project-switch'),
                icon: const Icon(Icons.expand_more),
                label: Text(bi('More', 'المزيد')),
                onPressed: () => chooseArea(areas),
              ),
          ],
        );
      },
    );
  }

  Future<void> chooseArea(Map<String, IconData> areas) async {
    final id = await _projectMenu(
      context,
      bi('Project sections', 'أقسام المشروع'),
      [
        for (final entry in areas.entries)
          (
            id: entry.key,
            title: _label(entry.key),
            icon: entry.value,
            detail: '',
          ),
      ],
      prefix: 'project-tab',
      current: tab,
    );
    if (id != null && mounted) selectArea(id);
  }
}

extension _CostNavigation on _PpmPanelState {
  static const _daily = ['overview', 'costs', 'funds', 'events'];
  static const _reports = [
    'portfolio',
    'contracts_cost',
    'devices_cost',
    'monthly',
    'exceptions',
  ];
  bool get financiallyClosed =>
      projectRows('control_status').firstOrNull?['phase'] == 'financial';
  bool get canCost => host.active && !financiallyClosed;
  int get waiting => rows('events').where((r) => r['stage'] == 'review').length;
  String shortTitle(String k) => switch (k) {
    'overview' => bi('Overview', 'نظرة عامة'),
    'costs' => _pp('costs'),
    'funds' => bi('Budgets', 'الموازنات'),
    'events' =>
      admin && waiting > 0
          ? bi('Approvals ($waiting)', 'الاعتمادات ($waiting)')
          : bi('History & approvals', 'السجل والاعتمادات'),
    _ => _pp(k),
  };
  IconData icon(String k) => switch (k) {
    'costs' => Icons.receipt_long_outlined,
    'funds' => Icons.account_balance_wallet_outlined,
    'events' => Icons.fact_check_outlined,
    'overview' => Icons.grid_view_outlined,
    'wip' => Icons.pending_actions,
    'closing' => Icons.lock_clock_outlined,
    'purchases' => Icons.shopping_cart_outlined,
    'variations' => Icons.edit_document,
    'funding' => Icons.request_quote_outlined,
    'capacity' => Icons.groups_outlined,
    _ => Icons.bar_chart_outlined,
  };
  bool visible(String k) => _controlTabs.contains(k)
      ? data['controls'] == true && (admin || k == 'variations')
      : k != 'exceptions' || admin;

  Future<void> moreSections(Iterable<String> keys, String title) async {
    final key = await _projectMenu(
      context,
      title,
      [
        for (final k in keys.where(visible))
          (
            id: k,
            title: _pp(k),
            icon: icon(k),
            detail: switch (k) {
              'events' => bi(
                'Review requests and manage expenditure rules',
                'مراجعة الطلبات وإعداد قواعد الإنفاق',
              ),
              'funds' => bi(
                'Monthly plans, transfers and forecasts',
                'الخطط الشهرية والمناقلات والتوقعات',
              ),
              'wip' => bi(
                'Defer and recognize posted costs',
                'تأجيل التكاليف المرحّلة والاعتراف بها',
              ),
              'purchases' => bi(
                'Requisitions, orders and receipt matching',
                'الطلبات والأوامر ومطابقة الاستلام',
              ),
              'closing' => bi(
                'Check balances and lock or reopen a period',
                'مراجعة الأرصدة وإقفال الفترة أو فتحها',
              ),
              _ => '',
            },
          ),
      ],
      prefix: 'ppm-tab',
      current: section,
    );
    if (key != null && mounted) selectSection(key);
  }

  Widget costNavigation() => LayoutBuilder(
    builder: (ctx, c) {
      final compact = c.maxWidth < MediaQuery.textScalerOf(ctx).scale(900);
      final reports = bi('Cost reports', 'تقارير التكاليف'),
          more = bi('More', 'المزيد');
      final other = _sections.keys.where(
        (k) => !_daily.contains(k) && !_reports.contains(k),
      );
      Widget choice(
        String id,
        String title,
        VoidCallback choose,
        bool active,
      ) => OutlinedButton(
        key: ValueKey('ppm-tab-$id'),
        onPressed: choose,
        style: OutlinedButton.styleFrom(
          foregroundColor: financeOliveDark,
          backgroundColor: active ? financeSelection : Colors.white,
          side: BorderSide(
            width: active ? 1.5 : 1,
            color: active ? financeOlive : controlBorder,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (active) const Icon(Icons.check, size: 18),
            Flexible(child: Text(title)),
            if (id == 'reports' || id == 'more')
              const Icon(Icons.expand_more, size: 18),
          ],
        ),
      );
      if (compact) {
        return OutlinedButton.icon(
          key: const ValueKey('ppm-switch'),
          onPressed: () => moreSections(_sections.keys, _label('ppm')),
          icon: const Icon(Icons.expand_more),
          label: Text(shortTitle(section)),
        );
      }
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final k in _daily)
            choice(k, shortTitle(k), () => selectSection(k), section == k),
          choice(
            'reports',
            reports,
            () => moreSections(_reports, reports),
            _reports.contains(section),
          ),
          choice(
            'more',
            more,
            () => moreSections(other, bi('More tools', 'أدوات إضافية')),
            other.contains(section),
          ),
        ],
      );
    },
  );

  Future<void> startCost({Data? task}) async {
    const fieldTypes = [
      'site',
      'labor',
      'transport',
      'equipment',
      'material',
      'subcontract',
    ];
    final id = await _projectMenu(
      context,
      task == null
          ? bi('Add cost', 'إضافة تكلفة')
          : '${bi("Add cost", "إضافة تكلفة")} · ${task["name"]}',
      [
        if (admin) ...[
          (
            id: 'ap',
            title: bi('Supplier invoice', 'فاتورة مورد'),
            icon: Icons.receipt_long_outlined,
            detail: bi(
              '${sources("ap").length} available lines · Allocate a supplier invoice from AP',
              'بنود متاحة ${sources("ap").length} · توزيع فاتورة من حسابات الموردين',
            ),
          ),
          (
            id: 'gl',
            title: bi('Posted expense', 'مصروف مرحّل'),
            icon: Icons.link,
            detail: bi(
              '${sources("gl").length} available lines · Link a GL, equipment or cash expense',
              'بنود متاحة ${sources("gl").length} · ربط مصروف أستاذ أو معدات أو نقدية',
            ),
          ),
        ],
        for (final k in fieldTypes)
          (
            id: k,
            title: switch (k) {
              'site' => bi('Site expense', 'مصروف موقع'),
              'labor' => bi('Labor hours', 'ساعات العمل'),
              _ => _pp(k),
            },
            icon: switch (k) {
              'site' => Icons.construction,
              'labor' => Icons.schedule,
              'transport' => Icons.local_shipping_outlined,
              'equipment' => Icons.agriculture_outlined,
              'material' => Icons.inventory_2_outlined,
              _ => Icons.handshake_outlined,
            },
            detail: switch (k) {
              'labor' => bi(
                'Use the resource’s hourly rate',
                'باستخدام معدل الساعة للمورد',
              ),
              'site' => bi(
                'Record a new cost without an existing invoice',
                'تسجيل تكلفة جديدة دون فاتورة سابقة',
              ),
              _ => '',
            },
          ),
      ],
      prefix: 'cost-start',
    );
    if (id != null && mounted) await edit(id, initialTask: task);
  }

  Widget costRecords(List<Data> items) {
    final review = section == 'events';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in items.take(limit)) ...[
          Builder(
            builder: (ctx) {
              final taskId = row['task_id'] ?? row['body']?['task'];
              final status = _str(
                review ? row['stage'] : row['journal_status'],
              );
              final reference = _str(review ? row['ref'] : row['source']);
              final summary = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  _wrap([
                    Text(
                      _ltr(reference),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (status.isNotEmpty) _badge(_pp(status)),
                  ]),
                  Text(
                    '${_ltr(row["day"])}  ·  ${_pp(_str(row["kind"] ?? row["category"]))}',
                    style: const TextStyle(color: mutedInk, fontSize: 14),
                  ),
                ],
              );
              final facts = _wrap([
                if (taskId != null)
                  RecordValue(label: _pp('task'), value: task(taskId)),
                if (row['amount'] != null || row['body']?['amount'] != null)
                  RecordValue(
                    label: '${_pp("amount")} · ${host.currency}',
                    value: display(
                      'amount',
                      row['amount'] ?? row['body']?['amount'],
                    ),
                    identifier: true,
                  ),
                if (row['device'] != null)
                  RecordValue(label: _pp('device'), value: _str(row['device'])),
                if (!review && row['bucket'] != null)
                  _badge(_pp(_str(row['bucket']))),
              ]);
              final buttons = _wrap([
                if (admin && status == 'review') ...[
                  host.button(
                    bi('Review request', 'مراجعة الطلب'),
                    () => edit('approve', event: row),
                    primary: true,
                  ),
                  host.button(
                    bi('Reject', 'رفض'),
                    () => edit('reject', event: row),
                  ),
                ] else
                  host.button(bi('Details', 'التفاصيل'), () => details(row)),
              ]);
              return LayoutBuilder(
                builder: (ctx, c) =>
                    c.maxWidth < MediaQuery.textScalerOf(ctx).scale(940)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [summary, facts, buttons],
                      )
                    : Row(
                        spacing: 16,
                        children: [
                          Expanded(flex: 3, child: summary),
                          Expanded(flex: 5, child: facts),
                          buttons,
                        ],
                      ),
              );
            },
          ),
          const Divider(height: 24),
        ],
      ],
    );
  }

  Data? get focusedTask =>
      host.costTask == null ? null : _byId(projectRows('tasks'), host.costTask);
  Widget newCostButton() => FilledButton.icon(
    key: const ValueKey('cost-add'),
    onPressed: () => startCost(task: focusedTask),
    icon: const Icon(Icons.add),
    label: Text(bi('Add cost', 'إضافة تكلفة')),
  );
  Widget budgetButton() => OutlinedButton.icon(
    key: const ValueKey('cost-plan'),
    icon: const Icon(Icons.calendar_month_outlined),
    label: Text(bi('Plan task budgets', 'تخطيط موازنات المهام')),
    onPressed: () async {
      final done = await showWorkspaceDialog<String>(
        context: context,
        useRootNavigator: false,
        builder: (_) => _BudgetSheet(panel: this),
      );
      if (done != null && mounted) {
        notice = done;
        await load();
      }
    },
  );
}
