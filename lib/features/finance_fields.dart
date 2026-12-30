part of 'finance.dart';

typedef _ChooseTask = VoidCallback Function(VoidCallback task);

/// Launch the selected task from the original page, after the drawer closes.
Widget _taskButton(BuildContext context, Widget Function(_ChooseTask) tasks) =>
    OutlinedButton.icon(
      key: const ValueKey('finance-tasks'),
      icon: const Icon(Icons.view_sidebar_outlined, size: 19),
      label: Text(bi('Tasks', 'المهام')),
      onPressed: () async {
        final selected = await showDialog<VoidCallback>(
          context: context,
          useRootNavigator: false,
          animationStyle: interactionMotion(context),
          barrierColor: const Color(0x44182030),
          builder: (ctx) => Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Material(
              color: Colors.white,
              elevation: 10,
              child: SizedBox(
                width: 330,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 0),
                      child: PopupHeading(
                        title: bi('Tasks', 'المهام'),
                        onClose: () => Navigator.pop(ctx),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                        child: tasks(
                          (task) =>
                              () => Navigator.pop(ctx, task),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (context.mounted) selected?.call();
      },
    );

Widget _taskHeader(Widget title, Widget tasks) => LayoutBuilder(
  builder: (context, c) =>
      c.maxWidth < MediaQuery.textScalerOf(context).scale(380)
      ? _wrap([title, tasks])
      : Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: 12),
            tasks,
          ],
        ),
);

mixin _FinanceTable {
  Widget _table(List<String> headers, List<List<Widget>> rows) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: workspaceCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) => _FinanceHorizontalScroll(
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: c.maxWidth),
                child: DataTable(
                  headingRowHeight: math.max(
                    44,
                    MediaQuery.textScalerOf(context).scale(24) + 12,
                  ),
                  dataRowMinHeight: 50,
                  dataRowMaxHeight: double.infinity,
                  horizontalMargin: 12,
                  columnSpacing: 24,
                  dividerThickness: 1,
                  headingRowColor: const WidgetStatePropertyAll(financeSoft),
                  headingTextStyle: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                  columns: [
                    for (final h in headers) DataColumn(label: Text(ui(h))),
                  ],
                  rows: [
                    for (final (i, cells) in rows.indexed)
                      DataRow(
                        color: WidgetStatePropertyAll(
                          i.isEven ? Colors.white : const Color(0xfff8faf7),
                        ),
                        cells: [for (final w in cells) DataCell(w)],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: EdgeInsets.all(12),
              child: Text(ui('لا توجد بيانات للعرض.')),
            ),
        ],
      ),
    );
  }

  Widget _link(String label, VoidCallback go) => OutlinedButton(
    onPressed: go,
    style: OutlinedButton.styleFrom(
      foregroundColor: financeOlive,
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
    child: Text(ui(label)),
  );
}

class _FinanceHorizontalScroll extends StatefulWidget {
  const _FinanceHorizontalScroll({required this.child});
  final Widget child;
  @override
  State<_FinanceHorizontalScroll> createState() =>
      _FinanceHorizontalScrollState();
}

class _FinanceHorizontalScrollState extends State<_FinanceHorizontalScroll> {
  final _controller = ScrollController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      interactive: true,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 9),
        child: widget.child,
      ),
    ),
  );
}

typedef _FinanceFields<T extends StatefulWidget> = FinanceFields<T>;

mixin FinanceFields<T extends StatefulWidget> on State<T> {
  Future<List<String>?> chooseProjectAccount(
    Data setup,
    Data project,
    String type,
    String current, {
    required bool lockProject,
  }) {
    final company = enabledUnits(setup)[project['unit']]?[1];
    Map options(int i) => {
      for (final e in enabledValues(setup, i).entries)
        if ((i != 0 || e.key == company) &&
            (i != 2 || e.value[1] == type) &&
            (i != 4 || !lockProject || e.key == project['segment']))
          e.key: e.value,
    };
    List<String> defaults() => List.generate(7, (i) {
      if (i == 0) return company ?? '';
      if (i == 4 && lockProject) return project['segment'];
      final values = options(i);
      return i != 2 && values.length == 1 ? values.keys.first : '';
    });
    final old = current.split('-');
    return _selectAccount(
      0,
      old.length == 7 ? old : defaults(),
      options,
      defaults,
      allowFullCode: true,
      lockProject: lockProject,
    );
  }

  Future<void> _choose(
    String title,
    Map items,
    String now,
    ValueChanged<String> change,
  ) async {
    var filter = '';
    final picked = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final entries = items.entries
              .where(
                (e) => '${e.key} ${e.value[0]}'.toLowerCase().contains(filter),
              )
              .toList();
          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 530),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    PopupHeading(
                      title: title,
                      onClose: () => Navigator.pop(ctx),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: uiOpt('البحث بالرمز أو الاسم'),
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (s) =>
                          update(() => filter = s.trim().toLowerCase()),
                      onSubmitted: (_) {
                        if (entries.isNotEmpty) {
                          Navigator.pop(ctx, entries.first.key);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    if (entries.isEmpty) Text(ui('لا توجد نتائج')),
                    Expanded(
                      child: ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (_, i) {
                          final e = entries[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: WorkspaceOption(
                              label: '${e.key}   ${e.value[0]}',
                              selected: now == e.key,
                              onPressed: () => Navigator.pop(ctx, e.key),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (picked != null && mounted) setState(() => change(picked));
  }

  Widget _picker(
    String label,
    Map items,
    String selected,
    ValueChanged<String>? onChange, {
    double width = 200,
  }) {
    return SizedBox(
      width: width,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        onPressed: onChange == null
            ? null
            : () => _choose(label, items, selected, onChange),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ui(label),
                    style: const TextStyle(fontSize: 13, color: mutedInk),
                  ),
                  Text(
                    selected == ''
                        ? ui('اختر')
                        : '$selected   ${items[selected]?[0] ?? ui("معطّل")}',
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (onChange != null) const Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _text(
    String label,
    String value,
    ValueChanged<String> onChange, {
    double width = 270,
    bool numeric = false,
    bool locked = false,
    bool autofocus = false,
    int max = 160,
  }) {
    return SizedBox(
      width: width,
      child: TextFormField(
        key: ValueKey(label),
        initialValue: value,
        autofocus: autofocus,
        readOnly: locked,
        maxLength: max,
        textDirection: numeric ? TextDirection.ltr : null,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: uiOpt(label),
          counterText: '',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
        onChanged: (v) {
          onChange(v);
          if (numeric) setState(() {});
        },
      ),
    );
  }

  Widget _panel(
    String title,
    List<Widget> fields, {
    String? hint,
    Widget? tools,
  }) {
    final heading = Container(
      padding: const EdgeInsetsDirectional.only(start: 10),
      decoration: const BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: financeOlive, width: 3),
        ),
      ),
      child: Text(
        ui(title),
        style: const TextStyle(
          color: financeOliveDark,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
      ),
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: workspaceCard,
      padding: const EdgeInsets.all(1),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: ExpansionTile(
          // Keep expansion state separate from the register's scroll offset.
          key: PageStorageKey<String>(title),
          shape: shape,
          collapsedShape: shape,
          maintainState: true,
          initiallyExpanded: true,
          title: tools == null
              ? heading
              : Wrap(
                  spacing: 18,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [heading, tools],
                ),
          subtitle: hint == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    ui(hint),
                    style: const TextStyle(color: mutedInk, fontSize: 14),
                  ),
                ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          // Inner scrollables would otherwise write their pixel offset to
          // the same PageStorage key that ExpansionTile uses for a bool.
          children: [
            PageStorage(
              bucket: PageStorageBucket(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: fields,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<String>?> _selectAccount(
    int index,
    List<String> initial,
    Map Function(int) codes,
    List<String> Function() defaults, {
    bool allowFullCode = false,
    bool lockProject = false,
  }) async {
    var temp = [...initial];
    bool full = false;
    String? issue;
    String? validate(List<String> parts) {
      if (parts.length != segmentNames.length || parts.contains('')) {
        return 'أدخل المقاطع السبعة كاملة وافصل بينها بشرطة.';
      }
      if (parts.first != initial.first) {
        return 'رمز الشركة يجب أن يطابق وحدة الأعمال.';
      }
      for (var i = 0; i < parts.length; i++) {
        if (!codes(i).containsKey(parts[i])) {
          return 'اختر رمزاً تفصيلياً مفعّلاً لمقطع ${segmentLabels[i]}.';
        }
      }
      return null;
    }

    final result = await showDialog<List<String>>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void select(int i) =>
              _choose(segmentLabels[i], codes(i), temp[i], (v) {
                if (ctx.mounted) refresh(() => temp[i] = v);
              });
          Widget segment(int i) {
            final fixed = i == 0 || (i == 4 && lockProject);
            final name = codes(i)[temp[i]]?[0] as String? ?? '';
            final label = Text(
              ui(segmentLabels[i]),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: financeOliveDark,
              ),
            );
            final control = OutlinedButton(
              key: ValueKey('segment-$i'),
              onPressed: fixed ? null : () => select(i),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                disabledForegroundColor: ink,
                disabledBackgroundColor: financeSoft,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      ui(temp[i].isEmpty ? 'اختر' : temp[i]),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  Icon(
                    fixed ? Icons.lock_outline : Icons.arrow_drop_down,
                    size: 20,
                  ),
                ],
              ),
            );
            final detail = Text(name, style: const TextStyle(color: ink));
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: LayoutBuilder(
                builder: (context, c) {
                  if (c.maxWidth < 450 ||
                      MediaQuery.textScalerOf(context).scale(16) > 21) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        label,
                        control,
                        if (name.isNotEmpty) detail,
                        const Divider(),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      SizedBox(width: 135, child: label),
                      SizedBox(width: 142, child: control),
                      const SizedBox(width: 14),
                      Expanded(child: detail),
                    ],
                  );
                },
              ),
            );
          }

          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 16,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620, maxHeight: 680),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PopupHeading(
                      title: lockProject
                          ? bi('Project account', 'حساب المشروع')
                          : 'الحساب  ·  سطر ${index + 1}',
                      onClose: () => Navigator.pop(ctx),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              ui(
                                'ترتبط الشركة بوحدة الأعمال. اختر الرموز التفصيلية للقيود.',
                              ),
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                            if (allowFullCode)
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: OutlinedButton.icon(
                                  onPressed: () => refresh(() {
                                    full = !full;
                                    issue = null;
                                  }),
                                  icon: Icon(
                                    full
                                        ? Icons.view_list_outlined
                                        : Icons.keyboard_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    ui(
                                      full
                                          ? 'عرض المقاطع'
                                          : 'إدخال الحساب كاملاً',
                                    ),
                                  ),
                                ),
                              ),
                            if (full) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                autofocus: true,
                                key: const ValueKey('full-account'),
                                initialValue: temp.contains('')
                                    ? ''
                                    : temp.join('-'),
                                textDirection: TextDirection.ltr,
                                decoration: InputDecoration(
                                  labelText: uiOpt('رمز الحساب الكامل'),
                                  helperText: uiOpt(
                                    'افصل المقاطع بشرطة (-) واحتفظ بالأصفار في بداية كل رمز.',
                                  ),
                                  helperMaxLines: 3,
                                  errorText: uiOpt(issue),
                                  errorMaxLines: 3,
                                ),
                                onChanged: (value) => refresh(() {
                                  final parts = western(
                                    value,
                                  ).split('-').map((v) => v.trim()).toList();
                                  issue = validate(parts);
                                  if (issue == null) temp = parts;
                                }),
                              ),
                              if (issue == null && validate(temp) == null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Text(codes(2)[temp[2]][0]),
                                ),
                            ] else ...[
                              for (int i = 0; i < segmentLabels.length; i++)
                                segment(i),
                              _code(
                                temp.map((c) => c == '' ? '…' : c).join('-'),
                              ),
                            ],
                            const SizedBox(height: 12),
                            _wrap([
                              if (!full)
                                OutlinedButton.icon(
                                  onPressed: () => select(2),
                                  icon: const Icon(Icons.search),
                                  label: Text(ui('بحث عن حساب')),
                                ),
                              OutlinedButton(
                                onPressed: () => refresh(() {
                                  temp = defaults();
                                  issue = null;
                                  full = false;
                                }),
                                child: Text(ui('إعادة ضبط')),
                              ),
                            ]),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                    ActionFooter(
                      actions: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(ui('إلغاء')),
                        ),
                        FilledButton(
                          onPressed: issue != null || validate(temp) != null
                              ? null
                              : () => Navigator.pop(ctx, temp),
                          child: Text(ui('موافق')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    return result;
  }
}
