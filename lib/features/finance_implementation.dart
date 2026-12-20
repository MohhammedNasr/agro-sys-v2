part of 'finance.dart';

enum _Step {
  hub('تنفيذ دفتر الأستاذ', Icons.dashboard_outlined),
  enterprise('الهيكل المؤسسي', Icons.business_outlined),
  ledger('إعداد دفتر الأستاذ', Icons.menu_book_outlined),
  chart('دليل الحسابات', Icons.view_week_outlined),
  segmentValues('قيم المقاطع', Icons.table_chart_outlined),
  tree('بناء التسلسل الهرمي', Icons.account_tree_outlined),
  review('المراجعة والاعتماد', Icons.fact_check_outlined);

  const _Step(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _Implementation extends StatefulWidget {
  const _Implementation({
    super.key,
    required this.company,
    required this.active,
    required this.version,
    required this.request,
    required this.back,
    required this.activated,
    required this.confirm,
    required this.summary,
  });
  final String company;
  final Data? active;
  final int version;
  final Future<dynamic> Function(String, Data) request;
  final VoidCallback back;
  final void Function(Data, int) activated;
  final Future<bool> Function(String, String, String) confirm;
  final List<Widget> Function(Data) summary;
  @override
  State<_Implementation> createState() => _ImplementationState();
}

class _ImplementationState extends State<_Implementation> {
  var step = _Step.hub;
  late FinanceDraft draft;
  Data? approved;
  bool busy = false,
      dirty = false,
      connected = false,
      stored = false,
      stale = false,
      agreed = false;
  int revision = 0, segment = 2, limit = 50;
  String problem = '', query = '', filter = '', level = '';
  final collapsed = <int>{};
  final search = TextEditingController();
  bool get locked => approved != null;
  bool get writable => !locked && !stale;
  bool canDelete = false;
  Data numbering = {};
  List<Data> get numberHistory =>
      (numbering['history'] as List? ?? const []).cast<Data>();
  String get numberReserved => bi(
    'This number belongs to another account or is reserved for its history.',
    'الرقم مخصّص لحساب آخر أو محجوز للحفاظ على تاريخه.',
  );
  bool _live(int pos, String code) =>
      widget.active != null &&
      (widget.active!['hierarchy']?['$pos']?[code] != null ||
          widget.active!['values']['$pos'][code] != null);
  bool _protected(String table, String code) =>
      !canDelete &&
      widget.active != null &&
      (table == 'Legal Entities'
          ? _live(0, code)
          : widget.active!['units'][code] != null);
  Data get version => {'revision': revision, 'base': widget.version};
  @override
  void initState() {
    super.initState();
    draft = widget.active == null
        ? FinanceDraft.empty()
        : FinanceDraft.fromConfig(widget.active!);
    _run(_restore);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = '';
    });
    try {
      await task();
    } on FormatException catch (e) {
      problem = e.message == 'number_reserved' ? numberReserved : e.message;
    } on PostgrestException catch (e) {
      problem = switch (e.message) {
        'number_reserved' => numberReserved,
        _ when e.code == 'PGRST202' => bi(
          'The required database update is not installed.',
          'تحديث قاعدة البيانات المطلوب غير مثبّت.',
        ),
        _ =>
          _messages[e.message] ??
              'تعذّر الاتصال بخدمة مسودات التنفيذ. أعد المحاولة أو صدّر الملف لحفظ نسخة.',
      };
      if (e.message == 'stale') stale = true;
      if (e.message == 'deletion_locked') canDelete = false;
    } catch (_) {
      problem = 'تعذّر إتمام العملية. تحقق من الاتصال والملف ثم أعد المحاولة.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restore() async {
    final data = await widget.request('draft_load', {});
    if (!mounted) return;
    revision = data['revision'];
    numbering = data['numbering'] ?? <String, dynamic>{};
    canDelete = data['has_journals'] == false;
    connected = true;
    if (data['version'] != widget.version) {
      stale = true;
      return;
    }
    if (data['draft'] != null) {
      stored = true;
      stale = data['base'] != widget.version;
      approved = data['approved'];
      draft = approved == null
          ? FinanceDraft.decode(data['draft'])
          : FinanceDraft.fromConfig(approved!);
    }
    dirty = false;
    _clearView();
  }

  Future<void> _save({bool notify = true}) async {
    final result = await widget.request('draft_save', {
      ...version,
      'draft': draft.encode(),
    });
    if (!mounted) return;
    revision = result['revision'];
    dirty = false;
    stored = true;
    approved = null;
    agreed = false;
    if (notify) showFeedback(context, 'حُفظت مسودتك لهذه الشركة');
  }

  Future<void> _approve() async {
    final snapshot = draft.configuration(
      active: widget.active,
      canDelete: canDelete,
    );
    if (!agreed ||
        !await widget.confirm(
          'اعتماد نسخة للمراجعة النهائية',
          'سيُقفل التعديل على هذه النسخة لشركة ${widget.company}. يتطلب التفعيل تأكيداً منفصلاً.',
          'اعتماد المسودة',
        ) ||
        !mounted) {
      return;
    }
    if (dirty || !stored) await _save(notify: false);
    if (!mounted) return;
    final response = await widget.request('draft_approve', {
      ...version,
      'draft': draft.encode(),
      'setup': snapshot,
    });
    if (!mounted) return;
    revision = response['revision'];
    approved = snapshot;
    agreed = false;
  }

  Future<void> _activate() async {
    if (!locked ||
        !await widget.confirm(
          'تفعيل الهيكل المالي',
          'تفعيل نسخة ${widget.company} المعتمدة برقم $revision؟ ستسري التغييرات على القيود الجديدة والمسودات والتقارير.',
          'تأكيد التفعيل',
        ) ||
        !mounted) {
      return;
    }
    final response = await widget.request('draft_activate', version);
    if (mounted) widget.activated(approved!, response['version']);
  }

  void _change(VoidCallback apply) {
    if (!writable) return;
    setState(() {
      apply();
      dirty = true;
      agreed = false;
      problem = '';
    });
  }

  void _clearView() {
    limit = 50;
    collapsed.clear();
    query = filter = level = '';
    search.clear();
    agreed = false;
  }

  void _open(_Step page, {int? target}) {
    setState(() {
      _clearView();
      step = page;
      problem = '';
      if (target != null) segment = target;
    });
  }

  Future<void> _back() async {
    if (step != _Step.hub) {
      _open(_Step.hub);
      return;
    }
    if (dirty &&
        !await widget.confirm(
          'مغادرة التنفيذ',
          'لديك تغييرات لم تُحفظ. هل تريد الخروج دون حفظها؟',
          'خروج دون حفظ',
        )) {
      return;
    }
    if (mounted) widget.back();
  }

  Future<void> _pick({bool single = false}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (result == null || !mounted) return;
    try {
      final sheets = readSheets(
        result.files.single.bytes!,
        singleSegment: single,
      );
      if (single) {
        final n = draft.appendValues(sheets, segment);
        _change(_clearView);
        showFeedback(context, 'أُضيفت $n قيمة للمراجعة');
      } else {
        final candidate = FinanceDraft.fromRows(sheets);
        // Replacing cells must never silently re-enable existing codes.
        candidate.disabled.addAll(draft.disabled);
        candidate.disabled.addAll(
          (widget.active?['disabled'] as Map? ?? {}).keys.cast<String>(),
        );
        if ((dirty || stored) &&
            !await widget.confirm(
              'معاينة ملف جديد',
              'ستحل بيانات الملف محل العرض الحالي. تبقى المسودة المحفوظة حتى تحفظ التغييرات.',
              'متابعة المعاينة',
            )) {
          return;
        }
        if (!mounted) return;
        _change(() => draft = candidate);
      }
      _open(_Step.tree);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'تعذّر قراءة الملف. استخدم ملف xlsx صالحاً دون وحدات ماكرو.',
      );
    }
  }

  Future<void> _export({bool blank = false}) async {
    final bytes = blank
        ? Uint8List.sublistView(await rootBundle.load(template))
        : implementationXlsx(draft);
    if (!mounted) return;
    await FilePicker.platform.saveFile(
      fileName: blank
          ? 'AgroNova-GL-Hierarchy.xlsx'
          : 'AgroNova-GL-Review-${dayKey(DateTime.now())}.xlsx',
      bytes: bytes,
    );
  }

  Widget _card(List<Widget> children, {Color color = Colors.white}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
  Widget _heading(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      ui(s),
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
  Widget _action(String label, IconData icon, VoidCallback? tap) =>
      OutlinedButton.icon(
        onPressed: tap,
        icon: Icon(icon, size: 18),
        label: Text(ui(label)),
      );
  Widget _primary(String label, IconData icon, VoidCallback? tap) =>
      FilledButton.icon(
        onPressed: tap,
        icon: Icon(icon, size: 19),
        label: Text(ui(label)),
      );
  Widget _option(String label, String hint, IconData icon, VoidCallback tap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: WorkspaceOption(
          icon: icon,
          label: label,
          detail: Text(ui(hint)),
          onPressed: tap,
        ),
      );
  Widget _next(_Step target) =>
      _primary(target.title, target.icon, () => _open(target));
  Widget _summary() {
    final label = stale
        ? 'نسخة قديمة'
        : locked
        ? 'معتمد بانتظار التفعيل'
        : dirty
        ? 'مسودة غير محفوظة'
        : stored
        ? 'مسودة محفوظة'
        : widget.active != null
        ? 'الإعداد المفعّل'
        : 'مسودة جديدة';
    return _card([
      _wrap([
        Text(
          widget.company,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        _tag(label, locked ? financeOliveDark : financeOlive),
        if (stored) Text(ui('نسخة $revision')),
        Text(ui('الإصدار المفعّل ${widget.version}')),
      ]),
      if (stale)
        Text(
          ui(
            'تغيّرت النسخة. صدّر عملك قبل المغادرة ثم حدّث صفحة المالية وأعد فتح المسودة.',
          ),
        ),
      if (!connected && !busy)
        Text(
          ui(
            'الحفظ والاعتماد غير متاحين حتى استعادة الاتصال. يمكنك المعاينة والتصدير.',
          ),
        ),
      const SizedBox(height: 9),
      _wrap([
        if (!connected)
          _action(
            'استعادة الاتصال',
            Icons.refresh,
            () => _run(() async {
              if (!dirty ||
                  await widget.confirm(
                    'استعادة المسودة',
                    'ستحل النسخة المحفوظة محل التغييرات المحلية.',
                    'استعادة',
                  )) {
                await _restore();
              }
            }),
          ),
        if (writable)
          _action(
            'حفظ المسودة',
            Icons.save_outlined,
            dirty && connected ? () => _run(_save) : null,
          ),
        if (stale && stored && widget.active != null)
          _action(
            'البدء من الإصدار المفعّل',
            Icons.restart_alt,
            () => _run(() async {
              if (await widget.confirm(
                    'بدء مسودة جديدة',
                    'صدّر النسخة القديمة أولاً للاحتفاظ بها. ستبقى محفوظة حتى تحفظ المسودة الجديدة.',
                    'بدء مسودة',
                  ) &&
                  mounted) {
                approved = null;
                draft = FinanceDraft.fromConfig(widget.active!);
                stale = false;
                dirty = true;
                _open(_Step.hub);
              }
            }),
          ),
        if (locked && !stale)
          _action(
            'إعادة فتح للتعديل',
            Icons.edit_outlined,
            () => _run(() async {
              if (await widget.confirm(
                    'إلغاء الاعتماد',
                    'سيُلزم اعتماد النسخة مجدداً قبل التفعيل.',
                    'إعادة فتح',
                  ) &&
                  mounted) {
                await _save();
              }
            }),
          ),
        _action(
          'تصدير Excel',
          Icons.download_outlined,
          () => _run(() => _export()),
        ),
        if (step != _Step.review) _next(_Step.review),
      ]),
    ], color: financeSoft);
  }

  Widget _tag(String label, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      border: Border.all(color: color.withValues(alpha: .32)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        ui(label),
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    ),
  );
  List<Widget> _hub() => [
    if (writable)
      _card([
        _heading('استيراد الإعداد أو إدخاله يدوياً'),
        Text(
          ui(
            'يمكنك ترك الرمز الأب ونوع القيمة فارغين للمساعدة في بناء الشجرة. تظل الاقتراحات ضمن المسودة حتى الاعتماد والتفعيل.',
          ),
        ),
        const SizedBox(height: 10),
        _wrap([
          _primary(
            'اختيار ملف للمعاينة',
            Icons.upload_file_outlined,
            () => _run(() => _pick()),
          ),
          _action(
            'تنزيل قالب Excel',
            Icons.download_outlined,
            () => _run(() => _export(blank: true)),
          ),
        ]),
      ]),
    _option(
      _Step.tree.title,
      'اقتراح الروابط وتعديل الشجرة بالسحب أو باختيار الأب',
      _Step.tree.icon,
      () => _open(_Step.tree),
    ),
    _option(
      _Step.enterprise.title,
      'الكيانات القانونية ووحدات الأعمال',
      _Step.enterprise.icon,
      () => _open(_Step.enterprise),
    ),
    _option(
      _Step.ledger.title,
      'العملة والمنازل العشرية وشهر بداية السنة',
      _Step.ledger.icon,
      () => _open(_Step.ledger),
    ),
    _option(
      _Step.chart.title,
      'أطوال المقاطع السبعة وقواعد الاقتراح',
      _Step.chart.icon,
      () => _open(_Step.chart),
    ),
    _option(
      _Step.segmentValues.title,
      'إضافة الرموز والأوصاف أو استيراد مقطع واحد',
      _Step.segmentValues.icon,
      () => _open(_Step.segmentValues),
    ),
  ];
  Future<List<String>?> _form(
    String title,
    List<String> labels,
    List<String> values, {
    Map<int, Map<String, String>> options = const {},
    Map<int, String> hints = const {},
    bool lockCode = false,
    String? submitLabel,
  }) async {
    final result = [...values];
    return showDialog<List<String>>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        title: PopupHeading(title: title, onClose: () => Navigator.pop(ctx)),
        content: SizedBox(
          width: 490,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < labels.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 9),
                    child: options.containsKey(i)
                        ? _filter(
                            labels[i],
                            options[i]!.containsKey(values[i]) ? values[i] : '',
                            {
                              ...options[i]!,
                              if (!options[i]!.containsKey(values[i]))
                                '': 'اختر',
                            },
                            (v) => result[i] = v,
                          )
                        : TextFormField(
                            readOnly: lockCode && i == 0,
                            autofocus: i == (lockCode ? 1 : 0),
                            initialValue: values[i],
                            maxLength: 250,
                            decoration: InputDecoration(
                              labelText: uiOpt(labels[i]),
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              helperText: uiOpt(hints[i]),
                              helperMaxLines: 4,
                              counterText: '',
                            ),
                            onChanged: (v) => result[i] = v.trim(),
                          ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ui('إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, result),
            child: Text(submitLabel ?? ui('تطبيق')),
          ),
        ],
      ),
    );
  }

  Future<void> _master(String sheet, [int? id]) async {
    const labels = {
      'Ledger': [
        'اسم الدفتر',
        'رمز العملة',
        'المنازل العشرية',
        'شهر بداية السنة',
      ],
      'Business Units': ['رمز الوحدة', 'اسم وحدة الأعمال', 'رمز الشركة'],
      'Legal Entities': [
        'رمز الشركة',
        'اسم الكيان القانوني',
        'المعرّف',
        'الدولة',
        'العنوان',
        'المدينة',
        'المنطقة',
        'الرمز البريدي',
        'رقم التسجيل',
      ],
    };
    final table = draft.sheets[sheet]!;
    final fields = labels[sheet]!;
    final values = await _form(
      sheet,
      fields,
      table[id] ?? List.filled(fields.length, ''),
      hints: sheet == 'Ledger'
          ? {1: 'مثل EGP', 2: 'من 0 إلى 3', 3: 'من 1 إلى 12'}
          : {},
    );
    if (values == null || !mounted) return;
    _change(() {
      table[id ?? draft.next(sheet)] = values;
      if (sheet == 'Legal Entities') draft.syncCompanies();
    });
  }

  List<Widget> _masterList(String table, String title) => [
    _card([
      _heading(title),
      if (writable) _wrap([_action('إضافة', Icons.add, () => _master(table))]),
      for (final e in draft.sheets[table]!.entries)
        if (e.key != 1) ...[
          const Divider(),
          _wrap([
            RecordValue(label: 'الرمز', value: e.value[0], identifier: true),
            RecordValue(label: 'الاسم', value: e.value[1]),
            if (writable)
              _action(
                'تعديل',
                Icons.edit_outlined,
                () => _master(table, e.key),
              ),
            if (writable && !_protected(table, e.value[0]))
              _action(
                'إزالة',
                Icons.remove_circle_outline,
                () => _remove(table, e.key),
              ),
          ]),
          Text(e.value.skip(2).where((a) => a != '').join(' • ')),
        ],
    ]),
  ];
  Future<void> _remove(String table, int id) async {
    final row = draft.sheets[table]![id]!;
    if (table == valueSheet
        ? !canDelete && _live(segment, row[1])
        : _protected(table, row[0])) {
      return;
    }
    if (await widget.confirm(
          'إزالة من المسودة',
          'سيُزال ${row[0]} ${row[1]} من المسودة فقط. راجع الروابط التابعة له.',
          'إزالة',
        ) &&
        mounted) {
      _change(() {
        if (table == valueSheet) {
          draft.remove(id);
        } else {
          draft.sheets[table]!.remove(id);
        }
      });
    }
  }

  List<Widget> _ledger() {
    final l = draft.sheets['Ledger']![2]!;
    return [
      _card([
        _heading('بيانات دفتر الأستاذ'),
        _wrap([
          for (final e in [
            'اسم الدفتر',
            'العملة',
            'المنازل العشرية',
            'شهر البداية',
          ].indexed)
            RecordValue(
              label: e.$2,
              value: l[e.$1].isEmpty ? ui('غير محدد') : l[e.$1],
            ),
        ]),
        if (writable)
          _wrap([
            _action(
              'تعديل الدفتر',
              Icons.edit_outlined,
              () => _master('Ledger', 2),
            ),
          ]),
      ]),
      _wrap([_next(_Step.chart)]),
    ];
  }

  List<Widget> _chart() => [
    Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Text(
        ui(
          'يضبط طول الرمز قبل التفعيل الأول. لكل مقطع طريقة مستقلة لاقتراح الأب.',
        ),
      ),
    ),
    for (int i = 0; i < 7; i++)
      _card([
        _heading('${i + 1}. ${segmentLabels[i]}'),
        _wrap([
          RecordValue(
            label: 'عدد الأرقام',
            value: draft.sheets['Segments']![i + 2]![2],
            identifier: true,
          ),
          RecordValue(
            label: 'قاعدة الاقتراح',
            value: hierarchyRules[draft.rules[i]]!,
          ),
          if (writable)
            _action('ضبط المقطع', Icons.tune, () async {
              final r = draft.sheets['Segments']![i + 2]!;
              final v = await _form(
                segmentLabels[i],
                ['عدد الأرقام', 'قاعدة الاقتراح'],
                [r[2], draft.rules[i]],
                options: {1: hierarchyRules},
                hints: {0: 'من 1 إلى 18'},
              );
              if (mounted && v != null) {
                _change(() {
                  r[2] = v[0];
                  draft.rules[i] = v[1];
                  draft.generate(i);
                });
              }
            }),
          _action(
            'فتح الشجرة',
            Icons.account_tree_outlined,
            () => _open(_Step.tree, target: i),
          ),
        ]),
      ]),
    _wrap([_next(_Step.segmentValues)]),
  ];
  Future<void> _editDescription(int id) async {
    final row = draft.rows[id]!;
    final code = row[1];
    final form = GlobalKey<FormState>();
    var description = row[2];
    final value = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) {
        void apply() {
          if (form.currentState!.validate()) {
            Navigator.pop(ctx, description.trim());
          }
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          scrollable: true,
          title: PopupHeading(
            title: bi('Edit description', 'تعديل الوصف'),
            onClose: () => Navigator.pop(ctx),
          ),
          content: SizedBox(
            width: 490,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RecordValue(
                    label: segmentLabels[segment],
                    value: code,
                    identifier: true,
                    selectable: true,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const ValueKey('segment-description'),
                    initialValue: row[2],
                    maxLength: 250,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => apply(),
                    onChanged: (s) => description = s,
                    validator: (s) =>
                        (s ?? '').trim().isEmpty ||
                            (s ?? '').trim().runes.length > 250
                        ? bi(
                            'Enter a description of 1 to 250 characters.',
                            'أدخل وصفًا من حرف واحد إلى ٢٥٠ حرفًا.',
                          )
                        : null,
                    decoration: InputDecoration(
                      labelText: bi('Description', 'الوصف'),
                      errorMaxLines: 3,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                  ),
                  Text(
                    segment == 0
                        ? bi(
                            'Only the company segment description will change. The legal entity name stays the same.',
                            'يتغير وصف مقطع الشركة فقط. يبقى اسم الكيان القانوني كما هو.',
                          )
                        : bi(
                            'The new description appears after activation. The code, parent and balances stay the same.',
                            'يظهر الوصف الجديد بعد التفعيل. يبقى الرمز والأب والأرصدة كما هي.',
                          ),
                  ),
                ],
              ),
            ),
          ),
          actionsPadding: EdgeInsets.zero,
          actions: [
            ActionFooter(
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(ui('إلغاء')),
                ),
                FilledButton(
                  onPressed: apply,
                  child: Text(bi('Apply to draft', 'تطبيق على المسودة')),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (!mounted || value == null || value == row[2]) return;
    _change(() {
      draft.editDescription(id, value);
      if (query.isNotEmpty && !'$code $value'.toLowerCase().contains(query)) {
        search.text = query = code;
      }
    });
  }

  Iterable<String> get _reservedNumbers => [
    ...(numbering['numbers'] as Map? ?? {}).keys.cast<String>(),
    ...(numbering['reserved'] as List? ?? []).cast<String>(),
  ];

  String _addParentLabel(int level) =>
      bi('Add Parent $level', 'إضافة أب $level');

  Future<void> _addParentUnder(int parentId, int level) async {
    final parent = draft.rows[parentId]!;
    final width = draft.sheets['Segments']![segment + 2]![2];
    final form = GlobalKey<FormState>();
    var code = '', description = '';
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.pop(ctx, true);
          }
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          scrollable: true,
          title: PopupHeading(
            title: _addParentLabel(level),
            onClose: () => Navigator.pop(ctx),
          ),
          content: SizedBox(
            width: 490,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RecordValue(
                    label: _parentLabel(level - 1),
                    value: '\u2066${parent[1]}\u2069 · ${parent[2]}',
                  ),
                  if (segment == 2) ...[
                    const SizedBox(height: 8),
                    RecordValue(label: 'نوع الحساب', value: parent[3]),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const ValueKey('new-parent-code'),
                    autofocus: true,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: bi('New parent code', 'رمز الأب الجديد'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      helperText: bi('$width digits', '$width أرقام'),
                      errorMaxLines: 5,
                    ),
                    onChanged: (s) => code = western(s),
                    validator: (_) {
                      if (code.length != int.tryParse(width) ||
                          !RegExp(r'^[0-9]+$').hasMatch(code)) {
                        return bi('Enter $width digits.', 'أدخل $width أرقام.');
                      }
                      if (draft
                          .inSegment(segment)
                          .any((i) => draft.rows[i]![1] == code)) {
                        return bi(
                          'This code is already in use.',
                          'هذا الرمز مستخدم بالفعل.',
                        );
                      }
                      if (segment == 2 && _reservedNumbers.contains(code)) {
                        return numberReserved;
                      }
                      if (segment == 0 &&
                          draft.sheets['Legal Entities']!.entries.any(
                            (e) => e.key != 1 && e.value[0] == code,
                          )) {
                        return bi(
                          'This code belongs to a legal entity.',
                          'هذا الرمز يخص كيانًا قانونيًا.',
                        );
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('new-parent-description'),
                    maxLength: 250,
                    textInputAction: TextInputAction.done,
                    onChanged: (s) => description = s.trim(),
                    onFieldSubmitted: (_) => submit(),
                    validator: (_) =>
                        description.isEmpty || description.runes.length > 250
                        ? bi(
                            'Enter a description of 1 to 250 characters.',
                            'أدخل وصفًا من حرف واحد إلى ٢٥٠ حرفًا.',
                          )
                        : null,
                    decoration: InputDecoration(
                      labelText: ui('الوصف'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      errorMaxLines: 4,
                    ),
                  ),
                  Text(_reportOnly),
                ],
              ),
            ),
          ),
          actionsPadding: EdgeInsets.zero,
          actions: [
            ActionFooter(
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(ui('إلغاء')),
                ),
                FilledButton(
                  onPressed: submit,
                  child: Text(bi('Add to draft', 'إضافة إلى المسودة')),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) return;
    _change(() {
      draft.edit(draft.next(valueSheet), [
        parent[0],
        code,
        description,
        parent[3],
        parent[1],
        'Parent',
      ]);
      _clearView();
      search.text = query = code;
    });
  }

  Future<void> _addChild(int parentId) async {
    final parent = draft.rows[parentId]!;
    final code = draft.nextChildCode(parentId, reserved: _reservedNumbers);
    if (code == null) {
      throw FormatException(
        bi(
          'No free number matches this parent. Review the numbering range.',
          'لا يوجد رقم متاح يتبع هذا الأب. راجع نطاق الترقيم.',
        ),
      );
    }
    final input = await _form(
      bi('Add child account · $code', 'إضافة حساب تابع · $code'),
      ['الوصف'],
      [''],
      hints: {
        0: bi(
          'Parent ${parent[1]} · ${parent[2]} · ${parent[3]}',
          'الأب ${parent[1]} · ${parent[2]} · ${parent[3]}',
        ),
      },
      submitLabel: bi('Add to draft', 'إضافة إلى المسودة'),
    );
    if (!mounted || input == null) return;
    if (input.single.isEmpty) {
      throw FormatException(
        bi('Enter the account description.', 'أدخل وصف الحساب.'),
      );
    }
    _change(() {
      draft.edit(draft.next(valueSheet), [
        segmentNames[2],
        code,
        input.single,
        parent[3],
        parent[1],
        'Detail',
      ]);
      _clearView();
      search.text = query = code;
    });
  }

  Future<void> _edit({int? id, bool group = false}) async {
    final name = segmentNames[segment];
    final old = id == null
        ? [name, '', '', '', '', group ? 'Parent' : 'Detail', '']
        : draft.rows[id]!;
    final natural = segment == 2;
    final labels = [
      'الرمز',
      'الوصف',
      'نوع القيمة',
      'الرمز الأب',
      if (natural) 'نوع الحساب',
    ];
    final choice = await _form(
      id != null
          ? 'تعديل الرمز'
          : group
          ? 'إضافة مستوى تجميع'
          : 'إضافة قيمة',
      labels,
      [old[1], old[2], old[5], old[4], if (natural) old[3]],
      lockCode: id != null && natural && _live(segment, old[1]),
      options: {
        2: {'Parent': 'أب للتقارير', 'Detail': 'تفصيلي للقيود'},
        if (natural) 4: {for (final t in accountTypes) t: t},
      },
      hints: {
        0: '${draft.sheets['Segments']![segment + 2]![2]} أرقام',
        3: 'اتركه فارغاً للمستوى الأعلى أو لقيمة مستقلة.',
      },
    );
    if (!mounted || choice == null) return;
    _change(() {
      final code = western(choice[0]);
      if (id != null &&
          old[1] != code &&
          old[1].isNotEmpty &&
          draft
                  .inSegment(segment)
                  .where((key) => draft.rows[key]![1] == old[1])
                  .length ==
              1) {
        for (final key in draft.inSegment(segment)) {
          final row = draft.rows[key]!;
          if (row[4] == old[1]) {
            row[4] = code;
            draft.edit(key, row);
          }
        }
      }
      draft.edit(id ?? draft.next(valueSheet), [
        name,
        code,
        choice[1],
        natural ? choice[4] : '',
        western(choice[3]),
        choice[2],
      ]);
      _clearView();
    });
  }

  void _move(int id, int? parent) {
    try {
      _change(() {
        draft.move(id, parent);
        if (parent != null) collapsed.remove(parent);
      });
    } on FormatException catch (e) {
      setState(() => problem = e.message);
    }
  }

  Future<void> _chooseParent(int id) async {
    final r = draft.rows[id]!;
    final ids = draft.inSegment(segment).where((key) {
      final p = draft.rows[key]!;
      return key != id && p[5] == 'Parent' && p[3] == r[3];
    });
    var q = '';
    final selected = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => StatefulBuilder(
        builder: (_, update) {
          final matches = ids
              .where(
                (key) => draft.rows[key]!
                    .sublist(1, 3)
                    .join(' ')
                    .toLowerCase()
                    .contains(q),
              )
              .toList();
          return AlertDialog(
            insetPadding: const EdgeInsets.all(12),
            title: PopupHeading(
              title: 'اختيار الأب للرمز ${r[1]}',
              onClose: () => Navigator.pop(ctx),
            ),
            content: SizedBox(
              width: 480,
              height: 410,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: uiOpt('بحث بالرمز أو الوصف'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    onChanged: (v) => update(() => q = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: matches.length + 1,
                      itemBuilder: (_, i) {
                        if (i == 0) {
                          return WorkspaceOption(
                            label: 'المستوى الأعلى أو قيمة مستقلة',
                            selected: r[4] == '',
                            onPressed: () => Navigator.pop(ctx, 0),
                          );
                        }
                        final key = matches[i - 1], p = draft.rows[key]!;
                        return Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: WorkspaceOption(
                            label: '${p[1]}   ${p[2]}',
                            selected: r[4] == p[1],
                            onPressed: () => Navigator.pop(ctx, key),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(ui('إلغاء')),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && selected != null) _move(id, selected == 0 ? null : selected);
  }

  Widget _badge(String state) {
    const colors = {
      'valid': financeOliveDark,
      'suggested': Color(0xff875000),
      'error': _financeError,
      'manual': financeOlive,
      'unassigned': Color(0xff535b66),
    };
    return _tag(builderStates[state]!, colors[state]!);
  }

  Widget _node(int id, DraftAnalysis a, {required bool tree}) {
    final r = draft.rows[id]!;
    final key = '$segment:${r[1]}';
    final disabled = draft.disabled.contains(key);
    final live = _live(segment, r[1]);
    final protected = live && !canDelete;
    final canLink =
        !live ||
        widget.active?['hierarchy']?['$segment']?[r[1]]?['parent'] == '';
    final status = a.status(id);
    final group = r[5] == 'Parent';
    final level = a.depth[id] ?? 1;
    final canAdd =
        group && !disabled && !a.errors.containsKey(id) && level < 64;
    final count = a.children[id]?.length ?? 0;
    final label = '${r[1]}   ${r[2]}';
    final parent = a.index[(r[0], r[4])];
    final reason =
        a.errors[id] ??
        (draft.unresolved.contains(id)
            ? 'اختر أباً أو عيّن القيمة مستقلة.'
            : draft.suggestions[id]);
    Widget card(bool hovering) => Container(
      key: ValueKey('node-$id'),
      padding: const EdgeInsets.all(11),
      margin: EdgeInsetsDirectional.only(
        start: tree ? math.min(56, (level - 1) * 14).toDouble() : 0,
        bottom: 7,
      ),
      decoration: BoxDecoration(
        color: hovering
            ? financeSelection
            : group
            ? financeSoft
            : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hovering
              ? financeOlive
              : status == 'error'
              ? _financeError
              : hairline,
          width: hovering ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (tree &&
                  count > 0 &&
                  query == '' &&
                  filter == '' &&
                  this.level == '')
                IconButton.outlined(
                  tooltip: uiOpt(collapsed.contains(id) ? 'توسيع' : 'طي'),
                  onPressed: () => setState(() {
                    if (!collapsed.remove(id)) collapsed.add(id);
                  }),
                  icon: Icon(
                    collapsed.contains(id)
                        ? Icons.chevron_left
                        : Icons.expand_more,
                  ),
                ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: group ? financeOlive : ink,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              if (writable && tree && canLink)
                Draggable<int>(
                  data: id,
                  feedback: Material(
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(r[1]),
                    ),
                  ),
                  child: Tooltip(
                    message: uiOpt('اسحب إلى الأب الجديد'),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_indicator, color: financeOlive),
                    ),
                  ),
                ),
            ],
          ),
          _wrap([
            _badge(status),
            if (disabled) _tag('معطّل', _financeError),
            if (group) ...[
              _tag(_parentLabel(level), financeOliveDark),
              Text(
                _reportOnly,
                style: const TextStyle(
                  color: financeOliveDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                bi(
                  count == 1 ? '1 child' : '$count children',
                  'عدد الأبناء $count',
                ),
              ),
            ] else ...[
              Text(ui('تفصيلي')),
              Text(ui('المستوى $level')),
            ],
            if (r[3] != '') Text(r[3]),
            if (r[4] != '')
              Text(
                '${bi("Parent", "الأب")} ${r[4]} ${parent == null ? '' : draft.rows[parent]![2]}',
              ),
            if (draft.reviewed.contains(id)) Text(ui('تمت المراجعة')),
          ]),
          if (reason != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(ui(reason)),
            ),
          if (writable) ...[
            const SizedBox(height: 7),
            _wrap([
              if (canAdd)
                _action(
                  _addParentLabel(level + 1),
                  Icons.create_new_folder_outlined,
                  () => _addParentUnder(id, level + 1),
                ),
              if (status == 'suggested')
                _action(
                  'قبول الاقتراح',
                  Icons.check,
                  () => _change(() => draft.accept([id])),
                ),
              if (tree && canLink)
                _action(
                  'اختيار الأب',
                  Icons.account_tree_outlined,
                  () => _chooseParent(id),
                ),
              if (live)
                _action(
                  bi('Edit description', 'تعديل الوصف'),
                  Icons.edit_outlined,
                  () => _editDescription(id),
                )
              else
                _action('تعديل', Icons.edit_outlined, () => _edit(id: id)),
              if (segment == 2 && canAdd)
                _action(
                  bi('Add child account', 'إضافة حساب تابع'),
                  Icons.add,
                  () => _run(() => _addChild(id)),
                ),
              if (r[1].isNotEmpty)
                _action(
                  disabled ? 'إعادة تفعيل' : 'تعطيل',
                  disabled ? Icons.check_circle_outline : Icons.block_outlined,
                  () => _change(() {
                    if (disabled) {
                      draft.disabled.remove(key);
                    } else {
                      draft.disabled.add(key);
                    }
                  }),
                ),
              if (!tree && !protected)
                _action(
                  'إزالة',
                  Icons.remove_circle_outline,
                  () => _remove(valueSheet, id),
                ),
            ]),
          ],
        ],
      ),
    );
    if (!tree || !group || !writable || disabled) return card(false);
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != id,
      onAcceptWithDetails: (details) => _move(details.data, id),
      builder: (_, candidates, _) => card(candidates.isNotEmpty),
    );
  }

  List<Widget> _values(bool tree, DraftAnalysis a) {
    final ids = draft.inSegment(segment);
    if (segment == 2) {
      int compare(int x, int y) =>
          draft.rows[x]![1].compareTo(draft.rows[y]![1]);
      ids.sort(compare);
      if (tree) {
        for (final id in ids) {
          a.children[id]?.sort(compare);
        }
      }
    }
    final ordered = <int>[];
    final filtering = query.isNotEmpty || filter != '' || level != '';
    void visit(int key) {
      if ((filter == '' || a.status(key) == filter) &&
          (level == '' || '${a.depth[key]}' == level) &&
          draft.rows[key]!
              .sublist(1, 3)
              .join(' ')
              .toLowerCase()
              .contains(query)) {
        ordered.add(key);
      }
      if (tree && (filtering || !collapsed.contains(key))) {
        for (final sub in a.children[key] ?? <int>[]) {
          visit(sub);
        }
      }
    }

    for (final key in ids) {
      if (!tree || a.roots.contains(key)) visit(key);
    }
    final pending = ids.where((i) => a.status(i) == 'suggested').toList();
    final levels = ids.map((i) => a.depth[i]!).toSet().toList()..sort();
    final errors = ids.where((id) => a.errors.containsKey(id)).length;
    final unassigned = ids.where(draft.unresolved.contains).length;
    return [
      _card([
        if (segment == 2 && numberHistory.isNotEmpty)
          Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                bi('Account code history', 'سجل تغييرات رموز الحسابات'),
              ),
              children: [
                for (final h in numberHistory)
                  ListTile(
                    title: Text(
                      '${h['old']} → ${h['new']}',
                      textDirection: TextDirection.ltr,
                    ),
                    subtitle: Text(
                      '${h['actor'] ?? "—"} · ${DateTime.parse(h['time']).toLocal().toString().substring(0, 16)}\n${h['reason']}',
                    ),
                  ),
              ],
            ),
          ),
        if (widget.active != null && connected)
          Text(
            ui(
              canDelete
                  ? 'لم يُنشأ أي قيد بعد. يمكنك إزالة القيم من القائمة قبل إنشاء أول قيد، مع مراعاة الروابط القائمة.'
                  : 'يوجد قيد واحد على الأقل. لا يمكن إزالة القيم المفعّلة حتى لو كان القيد مسودة. يمكنك تعطيلها أو إعادة تفعيلها.',
            ),
          ),
        Text(
          ui(
            'يسري التعطيل بعد الاعتماد والتفعيل. تبقى الأرصدة والتقارير السابقة محفوظة، ولا يتعطل الأبناء تلقائياً.',
          ),
        ),
        const SizedBox(height: 10),
        _wrap([
          _filter('المقطع', '$segment', {
            for (int i = 0; i < 7; i++) '$i': segmentLabels[i],
          }, (v) => _open(step, target: int.parse(v))),
          if (tree && writable)
            _filter(
              'طريقة الاقتراح',
              draft.rules[segment],
              hierarchyRules,
              (v) => _change(() {
                draft.rules[segment] = v;
                draft.generate(segment);
                _clearView();
              }),
            ),
          _action(
            tree ? 'عرض كقائمة' : 'عرض الشجرة',
            tree ? Icons.view_list_outlined : Icons.account_tree_outlined,
            () => _open(tree ? _Step.segmentValues : _Step.tree),
          ),
          _primary(
            'إضافة أب',
            Icons.create_new_folder_outlined,
            writable ? () => _edit(group: true) : null,
          ),
        ]),
        const SizedBox(height: 9),
        if (!writable)
          Text(
            stale
                ? bi(
                    'This version is out of date. Export your work and refresh Finance before adding a parent.',
                    'هذه النسخة قديمة. صدّر عملك وحدّث صفحة المالية قبل إضافة أب.',
                  )
                : bi(
                    'This draft is approved. Choose Reopen for editing to add a parent. You will need to approve the draft again.',
                    'المسودة معتمدة. اختر «إعادة فتح للتعديل» لإضافة أب. يلزم اعتماد المسودة مرة أخرى.',
                  ),
          ),
        if (writable && tree) ...[
          Text(
            ui(
              draft.rules[segment] == 'code'
                  ? 'يُقترح أقرب أب له نفس بداية الرمز. تبقى الروابط المدخلة يدوياً كما هي.'
                  : 'تعمل مطابقة الأوصاف محلياً بالعربية والإنجليزية. راجع كل اقتراح.',
            ),
          ),
          Text(
            ui(
              'اسحب الرمز من المقبض إلى الأب الجديد أو استخدم زر اختيار الأب.',
            ),
          ),
        ],
        if (writable && !tree)
          Text(
            ui(
              'يمكن إضافة ملف لمقطع واحد بأعمدة Code وDescription وAccount Type. اترك نوع الحساب فارغاً للمقاطع الأخرى.',
            ),
          ),
        if (writable)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _wrap([
              if (tree)
                _action(
                  'توليد الاقتراحات',
                  Icons.auto_awesome_outlined,
                  draft.rules[segment] == 'manual'
                      ? null
                      : () => _change(() {
                          draft.generate(segment);
                          _clearView();
                        }),
                ),
              if (!tree)
                _action(
                  'استيراد قيم المقطع',
                  Icons.upload_file_outlined,
                  () => _run(() => _pick(single: true)),
                ),
              _action('إضافة قيمة', Icons.add, () => _edit()),
              if (pending.isNotEmpty)
                _primary(
                  'قبول مقترحات المقطع (${pending.length})',
                  Icons.done_all,
                  () async {
                    if (await widget.confirm(
                          'مراجعة مقترحات المقطع',
                          'سيتم قبول ${pending.length} اقتراحاً في مقطع ${segmentLabels[segment]} بأكمله، بما فيها الصفوف خارج البحث. يبقى التفعيل خطوة منفصلة.',
                          'قبول المقترحات',
                        ) &&
                        mounted) {
                      _change(() => draft.accept(pending));
                    }
                  },
                ),
            ]),
          ),
      ]),
      _card([
        TextField(
          controller: search,
          decoration: InputDecoration(
            labelText: uiOpt('بحث بالرمز أو الوصف'),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() {
            query = v.trim().toLowerCase();
            limit = 50;
          }),
        ),
        const SizedBox(height: 12),
        _wrap([
          _filter(
            'الحالة',
            filter,
            {'': 'جميع الحالات', ...builderStates},
            (v) => setState(() {
              filter = v;
              limit = 50;
            }),
          ),
          if (tree)
            _filter(
              'المستوى',
              level,
              {'': 'كل المستويات', for (final k in levels) '$k': 'المستوى $k'},
              (v) => setState(() {
                level = v;
                limit = 50;
              }),
            ),
          if (tree)
            _action(
              'توسيع الكل',
              Icons.unfold_more,
              () => setState(_clearView),
            ),
          if (tree)
            _action(
              'طي الكل',
              Icons.unfold_less,
              () => setState(() {
                _clearView();
                collapsed.addAll(ids);
              }),
            ),
        ]),
        const SizedBox(height: 9),
        _wrap([
          Text(ui('${ids.length} قيمة')),
          Text(ui('أخطاء $errors')),
          Text(ui('غير معيّن $unassigned')),
          Text(ui('مقترح ${pending.length}')),
        ]),
      ]),
      if (ordered.isEmpty) Text(ui('لا توجد قيم مطابقة.')),
      for (final i in ordered.take(limit)) _node(i, a, tree: tree),
      if (ordered.length > limit)
        _action(
          'عرض المزيد',
          Icons.more_horiz,
          () => setState(() => limit += 50),
        ),
    ];
  }

  Widget _changes(Data next, Data active) {
    final rows = <String>[];
    for (int i = 0; i < 7; i++) {
      final before = segmentNodes(active, i), after = segmentNodes(next, i);
      for (final code in {...before.keys, ...after.keys}) {
        final off = disabledCode(next, i, code);
        final label =
            '${segmentLabels[i]}  $code  ${(before[code] ?? after[code])!['name']}';
        if (!after.containsKey(code)) {
          final added = after.keys
              .where((k) => !before.containsKey(k))
              .toList();
          if (i == 2 && locked && added.length == 1 && !canDelete) {
            rows.add(
              bi(
                'Code correction · $code → ${added.single} · ${before[code]!['name']}',
                'تصحيح الرمز · $code إلى ${added.single} · ${before[code]!['name']}',
              ),
            );
          } else {
            rows.add('إزالة  ·  $label');
          }
        } else {
          if (before.containsKey(code) &&
              before[code]!['name'] != after[code]!['name']) {
            rows.add(
              '${ui(segmentLabels[i])} · $code\n'
              '${bi("Previous", "السابق")} · ${before[code]!['name']}\n'
              '${bi("New", "الجديد")} · ${after[code]!['name']}',
            );
          }
          if (off != disabledCode(active, i, code)) {
            rows.add('${off ? 'تعطيل' : 'إعادة تفعيل'}  ·  $label');
          }
        }
      }
    }
    return rows.isEmpty
        ? const SizedBox.shrink()
        : _card([
            _heading('تغييرات القيم قبل التفعيل (${rows.length})'),
            for (final row in rows) Text(row),
          ]);
  }

  List<Widget> _review(DraftAnalysis a) {
    Data? checked;
    String issue = '';
    try {
      checked =
          approved ??
          draft.configuration(active: widget.active, canDelete: canDelete);
    } on FormatException catch (e) {
      issue = e.message;
    }
    return [
      _card([
        _heading(locked ? 'نسخة معتمدة بانتظار التفعيل' : 'نتيجة فحص الإعداد'),
        if (issue != '')
          Text(
            ui(issue),
            style: const TextStyle(
              color: _financeError,
              fontWeight: FontWeight.bold,
            ),
          )
        else
          Text(ui('اكتمل فحص الدفتر والشركات والمقاطع السبعة.')),
        const SizedBox(height: 10),
        _wrap([
          Text(ui('أخطاء الروابط ${a.errors.length}')),
          Text(ui('اقتراحات للمراجعة ${draft.pending}')),
          Text(ui('غير معيّن ${draft.unresolved.length}')),
        ]),
      ]),
      if (checked != null && widget.active != null)
        _changes(checked, widget.active!),
      for (var i = 0; i < 7; i++) _reviewSegment(i, a),
      if (checked != null) ...[
        ...widget.summary(checked),
        if (!locked)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: agreed,
            title: Text(
              ui('راجعت بيانات الشركة والدفتر والرموز وعلاقات التجميع.'),
            ),
            onChanged: !connected || stale
                ? null
                : (v) => setState(() => agreed = v ?? false),
          ),
        ActionFooter(
          actions: [
            if (locked && !stale)
              Semantics(
                liveRegion: true,
                child: Text(
                  ui('تم الاعتماد. النسخة بانتظار التفعيل.'),
                  style: const TextStyle(color: financeOliveDark),
                ),
              ),
            if (locked)
              _primary(
                'تفعيل النسخة المعتمدة',
                Icons.play_circle_outline,
                !stale && connected ? () => _run(_activate) : null,
              )
            else
              _primary(
                'اعتماد المسودة',
                Icons.verified_outlined,
                agreed && connected && !stale ? () => _run(_approve) : null,
              ),
          ],
        ),
      ],
    ];
  }

  Widget _reviewSegment(int i, DraftAnalysis a) {
    final ids = draft.inSegment(i);
    int count(String s) => ids.where((id) => a.status(id) == s).length;
    final groups = ids.where((id) => draft.rows[id]![5] == 'Parent').length;
    return _option(
      segmentLabels[i],
      'تجميع $groups • تفصيلي ${ids.length - groups} • مقترح ${count('suggested')} • أخطاء ${count('error')} • غير معيّن ${count('unassigned')}',
      Icons.account_tree_outlined,
      () => _open(_Step.tree, target: i),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = switch (step) {
      _Step.hub => _hub(),
      _Step.enterprise => [
        ..._masterList('Legal Entities', 'الكيانات القانونية'),
        ..._masterList('Business Units', 'وحدات الأعمال'),
        _wrap([_next(_Step.ledger)]),
      ],
      _Step.ledger => _ledger(),
      _Step.chart => _chart(),
      _Step.segmentValues ||
      _Step.tree => _values(step == _Step.tree, draft.analyze()),
      _Step.review => _review(draft.analyze()),
    };
    return WorkspaceBackScope(
      onBack: () {
        if (!busy) _back();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
            child: _wrap([
              _action('رجوع', Icons.arrow_back, busy ? null : _back),
              Text(
                ui(step.title),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ]),
          ),
          if (busy && (ModalRoute.isCurrentOf(context) ?? true))
            const LinearProgressIndicator(),
          if (problem.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(9),
              color: const Color(0xffffeeee),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .22,
              ),
              child: SingleChildScrollView(
                child: Text(
                  problem,
                  style: const TextStyle(color: _financeError),
                ),
              ),
            ),
          Expanded(
            child: AbsorbPointer(
              absorbing: busy,
              child: ListView(
                key: ValueKey((step, segment, locked)),
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 32),
                children: [_summary(), ...items],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
