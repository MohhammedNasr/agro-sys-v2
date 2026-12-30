part of 'finance.dart';

typedef HomeTask = ({String label, IconData icon, VoidCallback open});

String get _assetRegisterLabel => bi('Asset register', 'سجل الأصول');

const _tabLabels = {
  'GL': 'الأستاذ العام',
  'AR': 'العملاء',
  'AP': 'الموردون',
  'FA': 'الأصول',
  'CM': 'النقدية',
};

const _journalIcons = {
  'manual': Icons.edit_note_outlined,
  'recurring': Icons.event_repeat_outlined,
  'invoice': Icons.receipt_long_outlined,
  'receipt': Icons.payments_outlined,
  'credit': Icons.note_alt_outlined,
  'acquisition': Icons.add_business_outlined,
  'depreciation': Icons.trending_down_outlined,
  'disposal': Icons.remove_circle_outline,
  'deposit': Icons.savings_outlined,
  'withdrawal': Icons.outbox_outlined,
  'transfer': Icons.swap_horiz_rounded,
};

extension _HomeActions on _FinancePageState {
  bool _sharedRegisterTask(HomeTask task) =>
      _hasAssetRegister && task.label == _assetRegisterLabel;

  void _openAssetRegister() {
    if (_hasAssetRegister) {
      _publishPage(PageLinks.assets);
    } else {
      operations('inquiry');
    }
  }

  List<HomeTask> _tasksFor(String target) {
    final extra = widget.extraModules[target];
    if (extra != null) return extra;
    if (target == 'INV') {
      return [
        for (final area in _StockArea.values)
          (label: area.label, icon: area.icon, open: () => _inventory(area)),
        if (widget.admin &&
            widget.warehouseCatalog != null &&
            widget.onNavigate != null)
          (
            label: bi('Item register', 'سجل الأصناف'),
            icon: Icons.table_rows_outlined,
            open: () => _publishPage(PageLinks.items),
          ),
      ];
    }
    if (target == 'PO') {
      return [
        for (final k in _procurement)
          (
            label: opLabel(k),
            icon: switch (k) {
              'pr' => Icons.post_add_outlined,
              'order' => Icons.shopping_cart_outlined,
              _ => Icons.inventory_2_outlined,
            },
            open: () {
              _fromProcurement = true;
              module = 'FA';
              operations(k);
            },
          ),
      ];
    }
    void payables(_ApView view, {bool posting = false}) {
      apView = view;
      openPosting = posting;
      _go(_Page.payables);
    }

    void receivables(_ArView view) {
      arView = view;
      _go(_Page.receivables);
    }

    HomeTask op(String view, IconData icon) =>
        (label: opLabel(view), icon: icon, open: () => operations(view));
    if (target == 'CM') {
      return [
        op('bank_setup', Icons.account_balance_outlined),
        op('reconcile', Icons.rule_outlined),
      ];
    }
    return [
      if (target == 'FA') ...[
        (
          label: _assetRegisterLabel,
          icon: Icons.table_rows_outlined,
          open: _openAssetRegister,
        ),
        op('repairs', Icons.car_repair_outlined),
        if (_hasAssetRegister) op('inquiry', Icons.manage_search),
        op('asset', Icons.playlist_add_check),
        if (!_hasAssetRegister) op('source', Icons.receipt_long_outlined),
        op('adjust', Icons.tune),
        op('depreciation', Icons.trending_down_outlined),
        op('book', Icons.menu_book_outlined),
        op('pr', Icons.shopping_cart_outlined),
      ],
      if (target == 'AR') ...[
        (
          label: 'الفوترة',
          icon: Icons.receipt_long_outlined,
          open: () => receivables(_ArView.billing),
        ),
        (
          label: 'المتحصلات',
          icon: Icons.payments_outlined,
          open: () => receivables(_ArView.receipts),
        ),
        (
          label: 'إدارة الإيرادات',
          icon: Icons.trending_up,
          open: () => receivables(_ArView.revenue),
        ),
        (
          label: 'العملاء وأرصدتهم',
          icon: Icons.groups_outlined,
          open: () => receivables(_ArView.customers),
        ),
        (
          label: _postingTitle,
          icon: Icons.post_add_outlined,
          open: () => receivables(_ArView.posting),
        ),
      ] else if (target == 'AP') ...[
        (
          label: 'الفواتير',
          icon: Icons.receipt_long_outlined,
          open: () => payables(_ApView.invoices),
        ),
        (
          label: 'المدفوعات',
          icon: Icons.payments_outlined,
          open: () => payables(_ApView.payments),
        ),
        (
          label: 'الموردون ومواقعهم',
          icon: Icons.storefront_outlined,
          open: () => payables(_ApView.suppliers),
        ),
        (
          label: _postingTitle,
          icon: Icons.post_add_outlined,
          open: () => payables(_ApView.invoices, posting: true),
        ),
      ] else
        for (final entry in categories[target]!.entries)
          (
            label: switch (entry.key) {
              'manual' => 'إنشاء قيد يدوي',
              'recurring' => 'إنشاء قيود متكررة',
              _ => 'إنشاء قيد ${entry.value}',
            },
            icon: _journalIcons[entry.key]!,
            open: () => _start(entry.key),
          ),
      (
        label: switch (target) {
          'GL' => 'مراجعة قيود الدفاتر المساعدة والأستاذ العام',
          'AP' => 'مراجعة قيود الموردين',
          'AR' => 'مراجعة قيود العملاء',
          _ => 'مراجعة القيود',
        },
        icon: Icons.find_in_page_outlined,
        open: () => _review(),
      ),
      (
        label: 'الفترات المحاسبية',
        icon: Icons.calendar_month_outlined,
        open: _showPeriods,
      ),
      if (target == 'GL') ...[
        (
          label: 'ميزان المراجعة',
          icon: Icons.balance_outlined,
          open: () => _review(balance: true),
        ),
        (
          label: 'الهيكل المالي واستيراد Excel',
          icon: Icons.account_tree_outlined,
          open: _openSetup,
        ),
        (
          label: _fxTitle,
          icon: Icons.currency_exchange,
          open: _showExchangeRates,
        ),
      ],
    ];
  }

  List<HomeTask> _financialSettingsTasks() {
    HomeTask link(
      String module,
      String label,
      IconData icon,
      VoidCallback open,
    ) {
      final task = (label: label, icon: icon, open: open);
      return (label: label, icon: icon, open: () => _launchTask(module, task));
    }

    return [
      link(
        'GL',
        bi(
          'Financial structure and Excel import',
          'الهيكل المالي واستيراد Excel',
        ),
        Icons.account_tree_outlined,
        _openSetup,
      ),
      link(
        'GL',
        bi('Accounting periods', 'الفترات المحاسبية'),
        Icons.calendar_month_outlined,
        _showPeriods,
      ),
      link(
        'GL',
        bi('Exchange rates', 'أسعار الصرف'),
        Icons.currency_exchange,
        _showExchangeRates,
      ),
      link(
        'CM',
        bi('Banks, branches and accounts', 'البنوك والفروع والحسابات'),
        Icons.account_balance_outlined,
        () => operations('bank_setup'),
      ),
      link(
        'FA',
        bi('Asset books', 'دفاتر الأصول'),
        Icons.menu_book_outlined,
        () => operations('book'),
      ),
    ];
  }

  Future<void> _launchTask(String target, HomeTask task) async {
    if (busy) return;
    _selectModule(target);
    lastTask = _taskFocus['$target/${task.label}'];
    // Recording physical assets does not require a configured ledger.
    if (target == 'FA' && _sharedRegisterTask(task)) {
      task.open();
      return;
    }
    if (target == 'INV' && widget.admin) {
      await _run(_load);
      if (!mounted || module != target || error.isNotEmpty) return;
    }
    if (modules.containsKey(target) || target == 'PO') {
      if (!loaded ||
          widget.extraModules.isNotEmpty ||
          widget.settingsBuilder != null) {
        await _run(_load);
        if (!mounted || error.isNotEmpty || module != target) return;
      }
      if (widget.settingsBuilder != null && !widget.admin) return;
      if (setup == null && !_beforeSetup(task)) {
        if (widget.settingsBuilder != null) {
          updateHome(
            () => error = bi(
              'Set up the financial structure first.',
              'يرجى إعداد الهيكل المالي أولاً.',
            ),
          );
        }
        return;
      }
    }
    task.open();
  }

  List<(String, String, HomeTask)> _finderEntries(Map<String, String> tabs) => [
    for (final entry in tabs.entries)
      for (final task in _tasksFor(entry.key))
        (entry.key, ui(entry.value), task),
  ];
  Future<void> _findTask(Map<String, String> tabs) async {
    if (busy || ModalRoute.isCurrentOf(context) == false) return;
    final results = _finderEntries(tabs);
    final picked = await showWorkspaceDialog<(String, String, HomeTask)>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _AppFinder(results),
    );
    if (picked != null && mounted) await _launchTask(picked.$1, picked.$3);
  }

  Map<String, String> get _tabs => {
    ..._tabLabels,
    'AP': bi('Payables', _tabLabels['AP']!),
    'FA': bi('Assets', _tabLabels['FA']!),
    for (final name in widget.extraModules.keys) name: name,
    'PO': bi('Procurement', 'المشتريات'),
    'INV': bi('Inventory', 'المخزون'),
  };
  Widget _home() {
    final tabs = _tabs;
    final tasks = _tasksFor(module);
    final financial = modules.containsKey(module) || module == 'PO';
    final missing = financial && loaded && setup == null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): () => _findTask(tabs),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ModuleMenu(
              find: () => _findTask(tabs),
              employee: widget.employeeName,
              counts: counts ??= _counts(),
              refresh: () => updateHome(() => counts = null),
              more: more,
              toggle: () => updateHome(() => more = !more),
              follow: (m, v) => _run(() async {
                if (!loaded || widget.extraModules.isNotEmpty) await _load();
                if (!mounted || setup == null) return;
                updateHome(() {
                  module = m;
                  more = false;
                });
                if (v == 'journals') {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _review();
                  });
                } else if (m == 'AP' || m == 'AR' || m == 'PO') {
                  _tasksFor(module).first.open();
                } else {
                  operations(v);
                }
              }),
              tabs: tabs,
              selected: module,
              tasks: tasks,
              select: _selectModule,
              focusFor: (label) =>
                  _taskFocus.putIfAbsent('$module/$label', FocusNode.new),
              launch: (task) => _launchTask(module, task),
              enabled: (task) => !missing || _beforeSetup(task),
            ),
            if (missing)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  ui(
                    'يلزم إعداد دفتر الأستاذ والمقاطع أولاً. يتولى مسؤول الشركة استيراد ملف Excel من دفتر الأستاذ العام.',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openSetup() => _go(_Page.setup);
  bool _beforeSetup(HomeTask task) =>
      _sharedRegisterTask(task) ||
      task.open == _showPeriods ||
      task.open == _openSetup;
}

class _ModuleMenu extends StatelessWidget {
  const _ModuleMenu({
    required this.find,
    required this.employee,
    required this.counts,
    required this.refresh,
    required this.toggle,
    required this.more,
    required this.follow,
    required this.tabs,
    required this.selected,
    required this.tasks,
    required this.select,
    required this.launch,
    required this.focusFor,
    required this.enabled,
  });
  final String employee;
  final Future<Data> counts;
  final VoidCallback refresh, toggle, find;
  final bool more;
  final void Function(String, String) follow;
  final Map<String, String> tabs;
  final String selected;
  final List<HomeTask> tasks;
  final ValueChanged<String> select;
  final ValueChanged<HomeTask> launch;
  final FocusNode Function(String) focusFor;
  final bool Function(HomeTask) enabled;

  Widget _tabs(
    int index,
    bool compact,
    double scale,
    Duration motion,
  ) => DefaultTabController(
    key: ValueKey(tabs.keys.elementAt(index)),
    length: tabs.length,
    initialIndex: index,
    animationDuration: motion,
    child: Builder(
      builder: (ctx) {
        void shift(int delta) {
          DefaultTabController.of(ctx).animateTo(index + delta);
          select(tabs.keys.elementAt(index + delta));
        }

        return DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0x240b1d0a),
            border: Border.symmetric(
              horizontal: BorderSide(color: Colors.white24),
            ),
          ),
          child: Row(
            children: [
              if (compact)
                IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                  ),
                  tooltip: ui('الوحدة السابقة'),
                  color: Colors.white,
                  disabledColor: Colors.white38,
                  onPressed: index > 0 ? () => shift(-1) : null,
                  icon: const Icon(Icons.arrow_back_ios_new, size: 17),
                ),
              Expanded(
                child: TabBar(
                  isScrollable: compact,
                  tabAlignment: compact
                      ? TabAlignment.start
                      : TabAlignment.fill,
                  dividerColor: Colors.transparent,
                  labelColor: const Color(0xffefffc9),
                  unselectedLabelColor: const Color(0xfff2f6e2),
                  labelStyle: TextStyle(
                    fontFamily: arabicFont,
                    height: 1.3,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelStyle: TextStyle(
                    fontFamily: arabicFont,
                    height: 1.3,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  labelPadding: EdgeInsets.symmetric(
                    horizontal: compact ? 8 : 3,
                  ),
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: const BoxDecoration(
                    color: Color(0x1cdeff9a),
                    border: Border(
                      bottom: BorderSide(width: 3, color: Color(0xffcfe995)),
                    ),
                  ),
                  overlayColor: const WidgetStatePropertyAll(Colors.white12),
                  onTap: (i) => select(tabs.keys.elementAt(i)),
                  tabs: [
                    for (final t in tabs.entries)
                      Tab(
                        key: ValueKey('finance-${t.key}'),
                        height: 66 * scale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (modules.containsKey(t.key) && t.key != 'FA')
                              Text(
                                t.key,
                                style: const TextStyle(
                                  fontFamily: bundledLatinFont,
                                  fontSize: 13,
                                  height: 1.15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            Tooltip(
                              message: ui(t.value),
                              excludeFromSemantics: true,
                              child: Text(
                                ui(t.value),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (compact)
                IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                  ),
                  tooltip: ui('الوحدة التالية'),
                  color: Colors.white,
                  disabledColor: Colors.white38,
                  onPressed: index + 1 < tabs.length ? () => shift(1) : null,
                  icon: const Icon(Icons.arrow_forward_ios, size: 17),
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget _finish(BuildContext context, double inset, double scale) {
    final work = [
      ('GL', 'journals', 'journals', bi('Draft journals', 'قيود مسودة')),
      (
        'PO',
        'purchasing',
        'pr',
        bi('Purchasing follow-up', 'متابعة المشتريات'),
      ),
      ('FA', 'additions', 'asset', opLabel('asset')),
      (
        'CM',
        'unmatched',
        'reconcile',
        bi('Unmatched lines', 'سطور غير مطابقة'),
      ),
      ('AP', 'bills', 'bills', bi('Pending bills', 'فواتير موردين معلقة')),
      ('AR', 'billing', 'billing', bi('Pending billing', 'فواتير عملاء معلقة')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  bi('Things to Finish', 'مهام مطلوب إنجازها'),
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                ),
                tooltip: bi('Refresh tasks', 'تحديث المهام'),
                onPressed: refresh,
                icon: const Icon(Icons.refresh, color: Colors.white),
              ),
            ],
          ),
        ),
        Stack(
          children: [
            Positioned.fill(
              top: 36,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x60334821), Color(0x00334821)],
                  ),
                ),
                child: Image.asset(
                  'assets/finance/pivot.jpg',
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, .15),
                  excludeFromSemantics: true,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, 145),
              child: FutureBuilder<Data>(
                future: counts,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const SizedBox(
                      height: 86,
                      child: Center(child: LinearProgressIndicator()),
                    );
                  }
                  final c = snapshot.data!;
                  final open = work.where((w) => (c[w.$2] ?? 0) > 0).toList();
                  if (open.isEmpty && c.isNotEmpty) {
                    return Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 14,
                          runSpacing: 8,
                          children: [
                            const CircleAvatar(
                              backgroundColor: financeSelection,
                              child: Icon(
                                Icons.done_all_rounded,
                                color: financeOliveDark,
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bi('Company worklist', 'مهام الشركة'),
                                  style: const TextStyle(
                                    color: mutedInk,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  bi('All clear', 'لا مهام معلقة'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Card(
                          color: Colors.white,
                          child: Container(
                            width: 210 * scale,
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bi('Company worklist', 'مهام الشركة'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  c.isEmpty
                                      ? '—'
                                      : '${open.fold<int>(0, (sum, w) => sum + (c[w.$2] as int))}',
                                  style: const TextStyle(
                                    fontSize: 34,
                                    color: financeOlive,
                                  ),
                                ),
                                Text(
                                  c.isEmpty
                                      ? bi(
                                          'No task data',
                                          'لا توجد بيانات للمهام',
                                        )
                                      : bi('Open items', 'بنود مفتوحة'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        for (final w in open)
                          Card(
                            color: Colors.white,
                            child: Container(
                              width: 210 * scale,
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    w.$1 == 'FA' || w.$1 == 'PO'
                                        ? tabs[w.$1]!
                                        : w.$1,
                                    style: const TextStyle(color: financeOlive),
                                  ),
                                  Text(
                                    '${c[w.$2]}  ${w.$4}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  OutlinedButton(
                                    onPressed: () => follow(w.$1, w.$3),
                                    child: Text(bi('Review', 'مراجعة')),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _shortcut(HomeTask task, double scale) => OutlinedButton(
    key: ValueKey((selected, task.label)),
    focusNode: focusFor(task.label),
    onPressed: enabled(task) ? () => launch(task) : null,
    style:
        OutlinedButton.styleFrom(
          foregroundColor: financeOliveDark,
          disabledForegroundColor: Colors.white60,
          backgroundColor: const Color(0xfffcfdf8),
          disabledBackgroundColor: const Color(0x1fffffff),
          minimumSize: Size(0, 76 + 52 * scale),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          alignment: Alignment.topCenter,
          side: const BorderSide(color: Color(0x88ffffff)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: TextStyle(
            fontFamily: arabicFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.45,
          ),
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.focused) ||
                    states.contains(WidgetState.pressed)
                ? const Color(0x50536623)
                : states.contains(WidgetState.hovered)
                ? const Color(0x22536623)
                : null,
          ),
        ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: enabled(task) ? financeSelection : Colors.white12,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            task.icon,
            size: 28,
            color: enabled(task) ? financeOliveDark : Colors.white60,
          ),
        ),
        const SizedBox(height: 9),
        Container(
          constraints: BoxConstraints(minHeight: 46 * scale),
          alignment: Alignment.center,
          child: Text(ui(task.label), textAlign: TextAlign.center),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = math.max(
        1.0,
        MediaQuery.textScalerOf(context).scale(16) / 16,
      );
      final compact = box.maxWidth < tabs.length * 121 * scale;
      final index = tabs.keys.toList().indexOf(selected);
      final narrow = box.maxWidth < 600;
      final inset = narrow ? 12.0 : 22.0;
      final width = box.maxWidth - inset * 2;
      const gap = 12.0;
      final apps = switch (selected) {
        'المشروعات' => tasks.take(2).toList(),
        'GL' => tasks.skip(2).take(4).toList(),
        'FA' => tasks.take(3).toList(),
        'AP' => tasks.take(3).toList(),
        _ => tasks.take(4).toList(),
      };
      final quick = tasks.where((t) => !apps.contains(t)).toList();
      if (selected == 'AP' || selected == 'AR') {
        quick.insert(1, quick.removeLast());
      }
      final side = width >= 670 * scale && quick.isNotEmpty;
      final sideWidth = side ? math.min(260 * scale, width * .32) : width;
      final space = side ? width - sideWidth - 24 : width;
      final columns = math.max(
        1,
        math.min(
          selected == 'CM' ? 2 : 4,
          ((space + gap) / (132 * scale + gap)).floor(),
        ),
      );
      final cellWidth = (space - (columns - 1) * gap) / columns;
      final rowCount = math.max(1, math.min(columns, apps.length));
      final balancedWidth = side ? space - sideWidth - 24 : space;
      final idealWidth = (balancedWidth + gap) / rowCount - gap;
      final tileWidth = math.min(
        cellWidth,
        idealWidth.clamp(142 * scale, 184 * scale).toDouble(),
      );
      // Balance the quick-actions column with room on the right where possible.
      // On smaller screens keep the available columns and center each wrap run.
      final rowWidth = rowCount * (tileWidth + gap) - gap;
      final appWidth = side
          ? math.min(space, math.max(rowWidth, balancedWidth))
          : space;
      final now = DateTime.now().hour;
      final greeting = now < 12
          ? bi('Good morning', 'صباح الخير')
          : now < 18
          ? bi('Good afternoon', 'مساء الخير')
          : bi('Good evening', 'مساء الخير');
      Widget heading(String en, String ar) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          bi(en, ar),
          style: const TextStyle(
            color: Color(0xffe7f2c7),
            letterSpacing: .5,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      );
      Widget action(
        String label,
        VoidCallback? tap, {
        FocusNode? node,
        IconData? icon,
      }) => OutlinedButton.icon(
        focusNode: node,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white60,
          backgroundColor: const Color(0x0fffffff),
          disabledBackgroundColor: Colors.transparent,
          alignment: AlignmentDirectional.centerStart,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          side: const BorderSide(color: Colors.white38),
        ),
        icon: Icon(icon ?? Icons.chevron_right, size: 19),
        label: Text(ui(label)),
        onPressed: tap,
      );
      final motion = interactionMotion(context).duration ?? Duration.zero;
      return Material(
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [Color(0xff233d29), Color(0xff3b5427), Color(0xff65732d)],
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _FieldLines()),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (narrow) _tabs(index, compact, scale, motion),
                  Padding(
                    padding: EdgeInsets.fromLTRB(inset, 18, inset, 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            employee.isEmpty
                                ? greeting
                                : '$greeting, $employee',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: narrow ? 18 : 27,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (width < 620 * scale)
                          IconButton.outlined(
                            key: const ValueKey('app-search'),
                            tooltip: bi(
                              'Find an app or action',
                              'البحث عن تطبيق أو إجراء',
                            ),
                            onPressed: find,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white12,
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white54),
                            ),
                            icon: const Icon(Icons.search_rounded),
                          )
                        else
                          OutlinedButton(
                            key: const ValueKey('app-search'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              backgroundColor: Colors.white12,
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                            onPressed: find,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  bi(
                                    'Find an app or action',
                                    'البحث عن تطبيق أو إجراء',
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white54),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Text('/'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!narrow) _tabs(index, compact, scale, motion),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: inset,
                      vertical: 22,
                    ),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(selected),
                      duration: motion,
                      curve: Curves.easeOutCubic,
                      tween: Tween(begin: 0, end: 1),
                      builder: (ctx, t, child) => Transform.translate(
                        offset: Offset(0, (1 - t) * 8),
                        child: Opacity(opacity: .55 + t * .45, child: child),
                      ),
                      child: Wrap(
                        spacing: 24,
                        runSpacing: 16,
                        children: [
                          if (quick.isNotEmpty)
                            SizedBox(
                              width: sideWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 5,
                                children: [
                                  heading('QUICK ACTIONS', 'إجراءات سريعة'),
                                  for (final task in quick.take(
                                    more ? quick.length : 2,
                                  ))
                                    action(
                                      task.label,
                                      enabled(task) ? () => launch(task) : null,
                                      node: focusFor(task.label),
                                      icon: task.icon,
                                    ),
                                  if (quick.length > 2)
                                    action(
                                      more
                                          ? bi('Show less', 'عرض أقل')
                                          : bi('Show more', 'عرض المزيد'),
                                      toggle,
                                      icon: more
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                    ),
                                ],
                              ),
                            ),
                          SizedBox(
                            width: appWidth,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                heading('APPS', 'التطبيقات'),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: [
                                    for (final task in apps)
                                      SizedBox(
                                        width: tileWidth,
                                        child: _shortcut(task, scale),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _finish(context, inset, scale),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

// Subtle furrows below the shortcuts, drawn at the actual pane width.
class _FieldLines extends CustomPainter {
  const _FieldLines();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rings = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x12dbefa0)
      ..strokeWidth = 1.2;
    for (int i = 0; i < 13; i++) {
      canvas.drawCircle(Offset(w * .83, -56), 78 + i * 18, rings);
    }
    final field = Paint()..color = const Color(0x0effffff);
    canvas.drawPath(
      Path()
        ..moveTo(0, h * .6)
        ..cubicTo(w * .28, h * 1.18, w * .7, h * .46, w, h * .76)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      field,
    );
    final line = Paint()
      ..color = const Color(0x10ffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (int i = 0; i < 9; i++) {
      canvas.drawPath(
        Path()
          ..moveTo(-10, h - 80 + i * 12)
          ..cubicTo(
            w * .35,
            h + 42 + i * 6,
            w * .68,
            h - 160 + i * 18,
            w + 10,
            h - 36 + i * 10,
          ),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_FieldLines oldDelegate) => false;
}
