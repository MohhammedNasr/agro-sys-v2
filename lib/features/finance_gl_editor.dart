part of 'finance.dart';

String _periodLabel(String key, int start) {
  final n = (int.parse(key.substring(5)) - start) % 12 + 1;
  return '$key   ·   الفترة $n';
}

class _GlEditor extends _Editor {
  const _GlEditor({
    super.key,
    required super.source,
    required super.kind,
    required super.setup,
    required super.admin,
    required super.row,
    required super.save,
    required super.periods,
    required super.records,
    required super.cancel,
  });
  @override
  State<_Editor> createState() => _GlEditorState();
}

class _GlEditorState extends _EditorState {
  static const frequencies = {'1': 'شهري', '3': 'ربع سنوي', '12': 'سنوي'};
  String batch = '', batchNote = '', category = 'عام';
  int lineIndex = 0;
  bool wholeLedger = false;
  String get currency => widget.setup['ledger']['currency'];
  late Map<String, List<BigInt>> balances;
  @override
  void initState() {
    super.initState();
    final doc = widget.row?['document'];
    batch = doc?['batch'] ?? '';
    batchNote = doc?['batchDescription'] ?? '';
    category = doc?['category'] ?? 'عام';
    _recalculate();
  }

  void _recalculate() {
    balances = postedBalances(
      wholeLedger
          ? widget.records
          : filterJournals(
              widget.records,
              from: '$period-01',
              to: '$period-31',
            ),
    );
  }

  @override
  Data _metadata(bool completed) => {
    'batch': batch.trim().isEmpty ? ref.trim() : batch.trim(),
    'batchDescription': batchNote.trim(),
    'category': category,
    'completed': completed,
  };

  Future<void> _account(int index) async {
    setState(() => lineIndex = index);
    if (unit.isEmpty) {
      await _choose('وحدة الأعمال', units, unit, _setUnit);
      if (!mounted || unit.isEmpty) return;
    }
    final line = lines[index];
    final result = await _selectAccount(
      index,
      line.codes,
      codes,
      () => _blank().codes,
      allowFullCode: true,
    );
    if (mounted && result != null) setState(() => line.codes.setAll(0, result));
  }

  void _setUnit(String value) {
    unit = value;
    for (final l in lines) {
      l.codes[0] = company;
    }
  }

  final _collapsed = <String>{};
  final _expanded = <String>{};
  bool linesOnly = false;
  final _formScroll = ScrollController();
  final _rowKeys = <_Line, GlobalKey>{};

  @override
  void dispose() {
    _formScroll.dispose();
    super.dispose();
  }

  // Keep field state and focus targets alive when folding a section.
  Widget _section(
    String title,
    List<Widget> fields, {
    List<Widget> tools = const [],
    List<Widget> details = const [],
    bool flush = false,
  }) {
    final open = !_collapsed.contains(title);
    final more = _expanded.contains(title);
    final action = OutlinedButton.styleFrom(
      foregroundColor: financeOliveDark,
      backgroundColor: Colors.white,
      side: const BorderSide(color: Color(0xffa7b48c)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      minimumSize: const Size(40, 32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      textStyle: TextStyle(
        fontFamily: arabicFont,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              color: financeSoft,
              border: BorderDirectional(
                start: BorderSide(width: 3, color: financeOlive),
              ),
            ),
            child: OutlinedButtonTheme(
              data: OutlinedButtonThemeData(style: action),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    expanded: open,
                    child: OutlinedButton.icon(
                      key: ValueKey('fold-$title'),
                      icon: Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                      ),
                      label: Text(
                        ui(title),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      onPressed: () => setState(() {
                        if (open) {
                          _collapsed.add(title);
                        } else {
                          _collapsed.remove(title);
                        }
                      }),
                    ),
                  ),
                  if (open && details.isNotEmpty)
                    OutlinedButton(
                      key: ValueKey('more-$title'),
                      onPressed: () => setState(() {
                        if (more) {
                          _expanded.remove(title);
                        } else {
                          _expanded.add(title);
                        }
                      }),
                      child: Text(ui(more ? 'عرض أقل' : 'عرض المزيد')),
                    ),
                  if (open) ...tools,
                ],
              ),
            ),
          ),
          Visibility(
            visible: open,
            maintainState: true,
            child: Padding(
              padding: flush
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...fields,
                  if (more) ...[const Divider(height: 18), ...details],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // The desktop sheet has two aligned field columns. Stack labels above
  // controls on phones, or when the user enlarges the text.
  Widget _fields(List<(String, Widget)> entries) => LayoutBuilder(
    builder: (ctx, c) {
      final normal = MediaQuery.textScalerOf(ctx).scale(16) <= 18;
      final paired = c.maxWidth >= 670 && normal;
      final width = paired ? (c.maxWidth - 24) / 2 : c.maxWidth;
      Widget field(String label, Widget child) {
        final name = Text(
          ui(label),
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: mutedInk,
          ),
        );
        return SizedBox(
          width: width,
          child: width < 310 || !normal
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [name, const SizedBox(height: 4), child],
                )
              : Row(
                  children: [
                    SizedBox(width: 112, child: name),
                    const SizedBox(width: 6),
                    Expanded(child: child),
                  ],
                ),
        );
      }

      return Wrap(
        spacing: 24,
        runSpacing: paired ? 5 : 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [for (final (name, control) in entries) field(name, control)],
      );
    },
  );

  static const _control = InputDecoration(
    isDense: true,
    counterText: '',
    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
  );
  Widget _entry(
    String label,
    String value,
    ValueChanged<String> update, {
    required int max,
    bool locked = false,
    bool numeric = false,
    bool inline = false,
  }) => Semantics(
    label: uiOpt(label),
    child: TextFormField(
      key: ValueKey(label),
      initialValue: value,
      readOnly: locked,
      maxLength: max,
      style: const TextStyle(
        fontSize: 15,
        height: 1.45,
        fontWeight: FontWeight.w500,
      ),
      textDirection: numeric ? TextDirection.ltr : null,
      textAlign: numeric ? TextAlign.end : TextAlign.start,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      textInputAction: TextInputAction.next,
      decoration: _control.copyWith(
        labelText: uiOpt(inline ? label : null),
        fillColor: locked ? financeSoft : Colors.white,
      ),
      onChanged: (v) {
        update(v);
        if (numeric || problem.isNotEmpty) setState(() => problem = '');
      },
    ),
  );

  Widget _choice(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> pick,
  ) => Semantics(
    label: uiOpt(label),
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: value,
      isExpanded: true,
      decoration: _control,
      items: [
        for (final e in options.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(
              ui(e.value),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: ink),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) pick(v);
      },
    ),
  );

  Widget _lookup(
    String label,
    String value,
    IconData icon,
    VoidCallback? tap,
  ) => Semantics(
    label: uiOpt(label),
    child: OutlinedButton(
      onPressed: tap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        minimumSize: const Size(40, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        disabledForegroundColor: ink,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 15),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Icon(icon, size: 18),
        ],
      ),
    ),
  );

  Widget _value(String text) => Text(
    ui(text),
    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
  );

  Widget _batch() {
    final start = widget.setup['ledger']['start'] as int;
    final periodTitle = series ? 'فترة أول قيد' : 'الفترة المحاسبية';
    final source = opening
        ? 'أرصدة افتتاحية'
        : recurring
        ? 'متكرر'
        : 'يدوي';
    final completion = widget.row?['document']?['completed'] == true
        ? 'مكتمل عند الحفظ'
        : 'غير مكتمل';
    return _section(
      'دفعة القيود',
      [
        _fields([
          (
            'اسم الدفعة',
            _entry('اسم الدفعة', batch, (v) => batch = v, max: 160),
          ),
          ('المصدر', _value(source)),
          (
            'وصف الدفعة',
            _entry('وصف الدفعة', batchNote, (v) => batchNote = v, max: 400),
          ),
          ('نوع الرصيد', _value('فعلي')),
          (
            periodTitle,
            occurrence || opening
                ? _value(_periodLabel(period, start))
                : _choice(
                    periodTitle,
                    period,
                    {
                      period: _periodLabel(period, start),
                      for (final p in widget.periods)
                        p['month']: _periodLabel(p['month'], start),
                    },
                    (key) => setState(() {
                      if (key != period) {
                        day = '$key-01';
                        _recalculate();
                      }
                    }),
                  ),
          ),
          ('حالة الفترة في GL', _value(opened ? 'مفتوحة' : 'غير مفتوحة')),
        ]),
        if (!opened && !series)
          Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              ui(
                'يمكن حفظ مسودة الآن. يلزم فتح فترة القيد في GL قبل الترحيل النهائي.',
              ),
              style: TextStyle(color: _financeWarning, fontSize: 14),
            ),
          ),
      ],
      tools: [
        Text(
          ui('غير مرحّلة'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: financeOliveDark,
          ),
        ),
      ],
      details: [
        _wrap([
          RecordValue(label: 'حالة الدفعة', value: ui('غير مرحّلة')),
          RecordValue(label: 'حالة الإكمال', value: completion),
          RecordValue(
            label: 'شهر بداية السنة المالية',
            value: start.toString(),
            identifier: true,
          ),
          if (widget.row != null)
            RecordValue(
              label: 'رقم القيد',
              value: widget.row!['id'].toString(),
              identifier: true,
            ),
        ]),
        Text(ui('إذا تركت اسم الدفعة فارغاً يُستخدم مرجع القيد عند الحفظ.')),
      ],
    );
  }

  Future<void> _changeDate() async {
    final v = await _pickDate(context, day);
    if (!mounted || v == null) return;
    setState(() {
      day = v;
      _recalculate();
    });
  }

  Widget _dateButton() => OutlinedButton.icon(
    onPressed: opening ? null : _changeDate,
    icon: const Icon(Icons.calendar_today_outlined, size: 18),
    label: Text(ui('تاريخ أول قيد   \u2066$day\u2069')),
  );
  Future<void> _previewSchedule() async {
    final List<String> dates;
    try {
      dates = schedule;
    } on FormatException catch (e) {
      setState(() => problem = e.message);
      return;
    }
    final openMonths = widget.periods.map((p) => p['month']).toSet();
    final reference = ref.trim();
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 590, maxWidth: 580),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: 'معاينة المواعيد',
                  onClose: () => Navigator.pop(ctx),
                ),
                const SizedBox(height: 8),
                Text(
                  ui(
                    '${frequencies[frequency]}   ·   عدد القيود ${dates.length}',
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.separated(
                    itemCount: dates.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (_, i) {
                      final date = dates[i];
                      final open = openMonths.contains(date.substring(0, 7));
                      return _wrap([
                        Text(
                          ui('قيد ${i + 1}'),
                          style: const TextStyle(
                            color: financeOliveDark,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (reference.isNotEmpty) _code('$reference/${i + 1}'),
                        Text(date, textDirection: TextDirection.ltr),
                        Text(
                          ui(open ? 'فترة مفتوحة' : 'فترة غير مفتوحة'),
                          style: TextStyle(
                            color: open ? financeOlive : _financeWarning,
                          ),
                        ),
                      ]);
                    },
                  ),
                ),
                ActionFooter(
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(ui('رجوع للقيد')),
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

  Widget _schedulePanel() {
    if (occurrence) {
      final doc = widget.row!['document'];
      return _section('جدول التكرار', [
        _wrap([
          RecordValue(label: 'التكرار', value: frequencies[frequency]!),
          RecordValue(
            label: 'القيد',
            value: "${doc['occurrence']} من ${doc['count']}",
          ),
          RecordValue(label: 'تاريخ القيد', value: day, identifier: true),
        ]),
        const SizedBox(height: 8),
        Text(
          ui('يسري التعديل على هذه المسودة فقط. يظل التاريخ والمرجع ثابتين.'),
        ),
      ]);
    }
    String? last, error;
    try {
      last = schedule.last;
    } on FormatException catch (e) {
      error = e.message;
    }
    return _section('جدول التكرار', [
      _wrap([
        _dateButton(),
        _filter(
          'التكرار',
          frequency,
          frequencies,
          (v) => setState(() {
            frequency = v;
            problem = '';
          }),
        ),
        _text(
          'عدد القيود',
          count,
          (v) {
            count = v;
            problem = '';
          },
          numeric: true,
          width: 150,
          max: 3,
        ),
        if (last != null)
          RecordValue(label: 'تاريخ آخر قيد', value: last, identifier: true),
      ]),
      const SizedBox(height: 10),
      if (error != null)
        Text(ui(error), style: const TextStyle(color: _financeError))
      else
        Text(
          ui(
            'تُنشأ جميع القيود كمسودات. راجع كل قيد ورحّله على حدة بعد فتح فترته.',
          ),
        ),
    ]);
  }

  Widget _header() {
    final List? entity = widget.setup['values']['0'][company];
    return _section(
      'القيد',
      [
        _fields([
          (
            'المرجع',
            _entry(
              'المرجع',
              ref,
              (v) => ref = v,
              max: series ? 95 : 100,
              locked: occurrence,
            ),
          ),
          ('دفتر الأستاذ', _value(widget.setup['ledger']['name'])),
          (
            'وصف القيد',
            _entry('وصف القيد', description, (v) => description = v, max: 400),
          ),
          (
            'الكيان القانوني',
            _value(entity == null ? 'اختر وحدة الأعمال' : entity.first),
          ),
          (
            'وحدة الأعمال',
            _lookup(
              'وحدة الأعمال',
              unit == '' ? 'اختر' : '$unit   ${units[unit]?[0] ?? "معطّل"}',
              Icons.arrow_drop_down,
              () => _choose('وحدة الأعمال', units, unit, _setUnit),
            ),
          ),
          ('العملة', _value(currency)),
          if (!recurring)
            (
              'تاريخ القيد',
              _lookup(
                'تاريخ القيد',
                '\u2066$day\u2069',
                Icons.calendar_today_outlined,
                opening ? null : _changeDate,
              ),
            ),
          (
            'الفئة',
            _choice('الفئة', category, {
              for (final c in {
                'عام',
                'افتتاحي',
                'تسوية',
                'استحقاق',
                'إعادة تصنيف',
                'إقفال',
                category,
              })
                c: c,
            }, (v) => setState(() => category = v)),
          ),
        ]),
      ],
      details: [
        _wrap([
          if (entity != null) ...[
            RecordValue(
              label: 'الشركة',
              value: '$company   ${codes(0)[company]?[0] ?? ""}',
            ),
            if (entity.length > 1)
              RecordValue(
                label: 'معرّف الكيان',
                value: entity[1],
                identifier: true,
              ),
            if (entity.length > 2)
              RecordValue(label: 'الدولة', value: entity[2]),
          ],
          RecordValue(label: 'المنازل العشرية', value: scale.toString()),
        ]),
      ],
    );
  }

  Widget _projection() {
    final line = lines[lineIndex];
    final key = line.codes.join('-');
    final posted = balances[key] ?? [BigInt.zero, BigInt.zero];
    Widget net(String label, BigInt amount) => RecordValue(
      label: '$label  ${amount.isNegative ? "دائن" : "مدين"}',
      value: '${money(amount.abs(), scale)} $currency',
      identifier: true,
    );
    List<Widget> figures() {
      try {
        var change = BigInt.zero;
        for (final l in lines.where((l) => l.codes.join('-') == key)) {
          change += minor(l.dr, scale) - minor(l.cr, scale);
        }
        final prior = posted[0] - posted[1];
        return [
          _value(widget.setup['values']['2'][line.codes[2]][0]),
          _code(key),
          const Divider(height: 20),
          net('المرحّل', prior),
          const SizedBox(height: 10),
          net('أثر القيد', change),
          const SizedBox(height: 10),
          ColoredBox(
            color: financeSelection,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: net('المتوقع', prior + change),
            ),
          ),
        ];
      } on FormatException catch (e) {
        return [
          Text(ui(e.message), style: const TextStyle(color: _financeError)),
        ];
      }
    }

    return _section('الأرصدة المتوقعة', [
      _value('${series ? "القيد الأول   ·   " : ""}السطر ${lineIndex + 1}'),
      const SizedBox(height: 8),
      _choice(
        'النطاق',
        wholeLedger ? 'all' : 'period',
        {'period': 'الفترة  \u2066$period\u2069', 'all': 'كل الفترات'},
        (v) => setState(() {
          wholeLedger = v == 'all';
          _recalculate();
        }),
      ),
      const SizedBox(height: 12),
      if (line.codes.contains(''))
        Text(
          ui('حدّد حساب السطر لعرض الرصيد المتوقع.'),
          style: TextStyle(fontSize: 14, color: mutedInk),
        )
      else
        ...figures(),
    ]);
  }

  Widget _columns(
    Widget number,
    Widget account,
    Widget dr,
    Widget cr,
    Widget note,
  ) => Row(
    spacing: 8,
    children: [
      SizedBox(width: 42, child: number),
      Expanded(flex: 9, child: account),
      Expanded(flex: 4, child: dr),
      Expanded(flex: 4, child: cr),
      Expanded(flex: 6, child: note),
    ],
  );

  Widget _gridRow(int i, bool wide) {
    final l = lines[i];
    final account = OutlinedButton(
      key: ValueKey('account-$i'),
      style: OutlinedButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(42, 38),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      ),
      onPressed: () => _account(i),
      child: Row(
        children: [
          Expanded(
            child: l.codes.contains('')
                ? Text(ui('اختيار الحساب'))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.codes.join('-'),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontSize: 14,
                          fontFamily: bundledLatinFont,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        widget.setup['values']['2'][l.codes[2]][0],
                        style: const TextStyle(color: ink),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
          ),
          const Icon(Icons.manage_search),
        ],
      ),
    );
    final number = OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(38, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: i == lineIndex ? financeOlive : Colors.white,
        foregroundColor: i == lineIndex ? Colors.white : financeOliveDark,
        padding: const EdgeInsets.all(4),
      ),
      onPressed: () => setState(() => lineIndex = i),
      child: Text('${i + 1}'),
    );

    final dr = _entry(
      'مدين',
      l.dr,
      (v) => l.dr = v,
      max: 20,
      numeric: true,
      inline: !wide,
    );
    final cr = _entry(
      'دائن',
      l.cr,
      (v) => l.cr = v,
      max: 20,
      numeric: true,
      inline: !wide,
    );
    final note = _entry(
      'بيان السطر',
      l.note,
      (v) => l.note = v,
      max: 250,
      inline: !wide,
    );
    return Container(
      key: _rowKeys.putIfAbsent(l, GlobalKey.new),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: i == lineIndex ? financeSelection : Colors.white,
        border: const Border(bottom: BorderSide(color: hairline)),
      ),
      child: Focus(
        onFocusChange: (focus) {
          if (focus && mounted && lineIndex != i) setState(() => lineIndex = i);
        },
        canRequestFocus: false,
        child: wide
            ? _columns(number, account, dr, cr, note)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      number,
                      const SizedBox(width: 8),
                      Expanded(child: account),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _wrap([
                    SizedBox(width: 145, child: dr),
                    SizedBox(width: 145, child: cr),
                  ]),
                  const SizedBox(height: 12),
                  note,
                ],
              ),
      ),
    );
  }

  Widget _sumRow(bool wide) {
    if (!wide) return _totals();
    try {
      final dr = lines.fold(BigInt.zero, (sum, l) => sum + minor(l.dr, scale));
      final cr = lines.fold(BigInt.zero, (sum, l) => sum + minor(l.cr, scale));
      Widget amount(BigInt value) => Text(
        money(value, scale),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.end,
        style: const TextStyle(
          fontFamily: bundledLatinFont,
          fontWeight: FontWeight.bold,
          color: financeOliveDark,
        ),
      );
      return _columns(
        const SizedBox.shrink(),
        _value('الإجمالي  ·  $currency'),
        amount(dr),
        amount(cr),
        Text(
          ui(
            dr == cr && dr > BigInt.zero
                ? 'متوازن'
                : 'الفرق  ${money((dr - cr).abs(), scale)}',
          ),
          style: TextStyle(
            color: dr == cr ? financeOliveDark : _financeWarning,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    } on FormatException catch (e) {
      return Text(ui(e.message), style: const TextStyle(color: _financeError));
    }
  }

  void _insert({bool copy = false}) {
    final source = lines[lineIndex];
    setState(() {
      lineIndex = copy ? lineIndex + 1 : lines.length;
      lines.insert(
        lineIndex,
        copy ? _Line([...source.codes], note: source.note) : _blank(),
      );
    });
    final added = lines[lineIndex];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = _rowKeys[added]?.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 0.45);
    });
  }

  Widget _grid() => _section(
    'سطور القيد',
    [
      LayoutBuilder(
        builder: (ctx, c) {
          final wide =
              c.maxWidth >= 660 && MediaQuery.textScalerOf(ctx).scale(16) <= 18;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: hairline)),
                  ),
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: financeOliveDark,
                      fontFamily: arabicFont,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      height: 1.3,
                    ),
                    child: _columns(
                      Text(ui('سطر')),
                      Text(ui('الحساب')),
                      Text(ui('مدين ($currency)')),
                      Text(ui('دائن ($currency)')),
                      Text(ui('البيان')),
                    ),
                  ),
                ),
              for (int i = 0; i < lines.length; i++) _gridRow(i, wide),
              Container(
                color: financeSoft,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                child: _sumRow(wide),
              ),
            ],
          );
        },
      ),
    ],
    flush: true,
    tools: [
      OutlinedButton.icon(
        onPressed: lines.length >= 200 ? null : () => _insert(),
        icon: const Icon(Icons.add, size: 17),
        label: Text(ui('إضافة سطر')),
      ),
      OutlinedButton.icon(
        onPressed: lines.length >= 200 ? null : () => _insert(copy: true),
        icon: const Icon(Icons.copy_outlined, size: 16),
        label: Text(ui('نسخ الحساب والبيان')),
      ),
      OutlinedButton.icon(
        onPressed: lines.length <= 2
            ? null
            : () => setState(() {
                _rowKeys.remove(lines.removeAt(lineIndex));
                lineIndex = math.min(lineIndex, lines.length - 1);
              }),
        icon: const Icon(Icons.remove_circle_outline, size: 16),
        label: Text(ui('حذف السطر ${lineIndex + 1}')),
      ),
      OutlinedButton.icon(
        onPressed: () => setState(() {
          if (_formScroll.hasClients) _formScroll.jumpTo(0);
          linesOnly = !linesOnly;
          _collapsed.remove('سطور القيد');
        }),
        icon: Icon(
          linesOnly ? Icons.fullscreen_exit : Icons.fullscreen,
          size: 18,
        ),
        label: Text(ui(linesOnly ? 'عرض القيد' : 'توسيع الجدول')),
      ),
    ],
  );
  Widget _actions() {
    Widget button(String label, VoidCallback? tap) =>
        FilledButton(onPressed: tap, child: Text(ui(label)));
    return _wrap([
      button(series ? 'إنشاء المسودات' : 'حفظ كمسودة', () => _save(false)),
      if (series)
        OutlinedButton.icon(
          onPressed: _previewSchedule,
          icon: const Icon(Icons.date_range_outlined),
          label: Text(ui('معاينة المواعيد')),
        )
      else
        button('إكمال', () => _save(false, complete: true)),
      if (widget.admin && !recurring && !opening)
        button('ترحيل نهائي', opened ? () => _save(true) : null),
      OutlinedButton(onPressed: widget.cancel, child: Text(ui('إلغاء'))),
    ]);
  }

  Widget _toolbar() {
    final title = widget.row != null
        ? 'تعديل المسودة'
        : series
        ? 'إنشاء قيود متكررة'
        : 'إنشاء قيد يدوي';
    return Material(
      color: Colors.white,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: financeOlive, width: 4),
            bottom: BorderSide(color: hairline),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _wrap([
                  OutlinedButton.icon(
                    onPressed: widget.cancel,
                    icon: const Icon(Icons.arrow_back, size: 17),
                    label: Text(ui('رجوع')),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          ui(title),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        'GL   ·   ${widget.setup['ledger']['name']}',
                        style: const TextStyle(color: mutedInk, fontSize: 13),
                      ),
                    ],
                  ),
                ]),
                _actions(),
              ],
            ),
            if (problem != '')
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    problem,
                    style: const TextStyle(
                      color: _financeError,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, c) {
      final scale = MediaQuery.textScalerOf(context).scale(16);
      final pin = c.maxWidth >= 730 && c.maxHeight >= 480 && scale <= 18;
      final side = pin && c.maxWidth >= 940;
      final sheet = SingleChildScrollView(
        controller: _formScroll,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!pin) _toolbar(),
            Visibility(
              visible: !linesOnly,
              maintainState: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _batch(),
                  const SizedBox(height: 8),
                  _header(),
                  if (recurring) ...[
                    const SizedBox(height: 8),
                    _schedulePanel(),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
            _grid(),
            if (!side) ...[const SizedBox(height: 8), _projection()],
          ],
        ),
      );
      if (!pin) return sheet;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (side)
                  SizedBox(
                    width: 220,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsetsDirectional.only(
                        start: 10,
                        top: 8,
                        bottom: 12,
                      ),
                      child: _projection(),
                    ),
                  ),
                Expanded(child: sheet),
              ],
            ),
          ),
        ],
      );
    },
  );
}
