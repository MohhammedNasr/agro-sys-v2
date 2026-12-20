part of 'site_workforce.dart';

int? _caravanNumber(String value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
  return int.tryParse(
    value.trim().split('').map((c) {
      final i = arabic.indexOf(c), j = persian.indexOf(c);
      return i >= 0
          ? '$i'
          : j >= 0
          ? '$j'
          : c;
    }).join(),
  );
}

class _CaravanEditor extends StatefulWidget {
  const _CaravanEditor({
    required this.db,
    required this.company,
    required this.site,
    this.unit,
  });
  final SupabaseClient db;
  final String company, site;
  final _Row? unit;
  @override
  State<_CaravanEditor> createState() => _CaravanEditorState();
}

class _CaravanEditorState extends State<_CaravanEditor> {
  final form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> inputs;
  String kind = 'residential', request = const Uuid().v4();
  int? length;
  bool ready = false, busy = false;
  String? error;
  SharedPreferences? prefs;
  String get draftKey =>
      "wf:home:${widget.db.auth.currentUser?.id}:${widget.company}:${widget.site}:${widget.unit?['id'] ?? 'new'}:${widget.unit?['version'] ?? 0}";

  @override
  void initState() {
    super.initState();
    final u = widget.unit;
    kind = u?['use_kind'] ?? 'residential';
    length = u?['length_m'];
    inputs = {
      for (final k in ['name', 'code', 'location', 'capacity', 'bathrooms'])
        k: TextEditingController(text: u?[k]?.toString() ?? ''),
    };
    restore();
  }

  Future<void> restore() async {
    try {
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final saved = prefs!.getString(draftKey);
      if (saved != null) {
        final data = jsonDecode(saved);
        if (data is! Map<String, dynamic>) return;
        if (caravanUses.containsKey(data['use_kind'])) kind = data['use_kind'];
        if ([6, 9, 10, 12].contains(data['length_m'])) {
          length = data['length_m'];
        }
        if (data['request'] is String) request = data['request'];
        for (final item in inputs.entries) {
          if (data[item.key] is String) item.value.text = data[item.key];
        }
      }
    } on FormatException {
      await prefs?.remove(draftKey);
    } finally {
      if (mounted) setState(() => ready = true);
    }
  }

  void changed() {
    request = const Uuid().v4();
    final data = {
      for (final e in inputs.entries) e.key: e.value.text,
      'request': request,
      'use_kind': kind,
      'length_m': length,
    };
    final cache = prefs;
    if (cache != null) unawaited(cache.setString(draftKey, jsonEncode(data)));
  }

  @override
  void dispose() {
    for (final c in inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!ready || busy || form.currentState?.validate() != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    final u = widget.unit;
    try {
      await widget.db.rpc(
        'wf_manage_home',
        params: {
          'p_company': widget.company,
          'p_site': widget.site,
          'p_unit': u?['id'] ?? request,
          'p_request': request,
          'p_action': u == null ? 'create' : 'update',
          'p_version': u?['version'],
          'p_data': {
            for (final k in ['name', 'code', 'location'])
              k: inputs[k]!.text.trim(),
            'use_kind': kind,
            'length_m': length,
            'capacity': kind == 'residential'
                ? _caravanNumber(inputs['capacity']!.text)
                : 0,
            'bathrooms': _caravanNumber(inputs['bathrooms']!.text),
          },
        },
      );
      if (prefs != null) await prefs!.remove(draftKey);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _error(e);
        });
      }
    }
  }

  Widget field(String key, String label, {int? min, int? max, int? chars}) {
    return TextFormField(
      controller: inputs[key],
      enabled: !busy,
      autofocus: key == 'name',
      textInputAction: TextInputAction.next,
      keyboardType: min != null ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: uiOpt(label)),
      onChanged: (_) => changed(),
      validator: (raw) {
        final v = raw?.trim() ?? '';
        if (v.isEmpty) return 'هذا الحقل مطلوب';
        if (chars != null && v.length > chars) {
          return 'الحد الأقصى $chars حرفًا';
        }
        if (min != null) {
          final n = _caravanNumber(v);
          if (n == null || n < min || n > max!) {
            return 'أدخل عددًا من $min إلى $max';
          }
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    void close() {
      if (!busy) Navigator.pop(context);
    }

    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        title: PopupHeading(
          title: u == null ? 'إضافة كرفان' : 'تعديل الكرفان',
          onClose: busy ? null : close,
        ),
        content: SizedBox(
          width: 500,
          child: !ready
              ? const LinearProgressIndicator()
              : Form(
                  key: form,
                  child: LayoutBuilder(
                    builder: (_, bounds) {
                      final half =
                          bounds.maxWidth >= 350 &&
                              MediaQuery.textScalerOf(context).scale(16) < 22
                          ? (bounds.maxWidth - 12) / 2
                          : bounds.maxWidth;
                      final fields = [
                        field('name', 'اسم الوحدة', chars: 120),
                        field('code', 'كود الوحدة', chars: 40),
                        DropdownButtonFormField<String>(
                          initialValue: kind,
                          isExpanded: true,
                          barrierDismissible: false,
                          decoration: InputDecoration(
                            labelText: uiOpt('نوع الاستخدام'),
                          ),
                          items: [
                            popupCloseMenuItem<String>(),
                            for (final e in caravanUses.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(ui(e.value)),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setState(() {
                                      kind = v;
                                      if (v == 'kitchen') length = 10;
                                      changed();
                                    });
                                  }
                                },
                        ),
                        DropdownButtonFormField<int>(
                          key: ValueKey(length),
                          initialValue: length,
                          isExpanded: true,
                          barrierDismissible: false,
                          decoration: InputDecoration(
                            labelText: uiOpt('الطول'),
                          ),
                          items: [
                            popupCloseMenuItem<int>(),
                            for (final n in [6, 9, 10, 12])
                              DropdownMenuItem(
                                value: n,
                                child: Text(ui('$n م')),
                              ),
                          ],
                          validator: (v) => v == null ? 'اختر الطول' : null,
                          onChanged: busy
                              ? null
                              : (v) => setState(() {
                                  length = v;
                                  changed();
                                }),
                        ),
                        if (kind == 'residential')
                          field('capacity', 'عدد السراير', min: 1, max: 1000)
                        else
                          const RecordValue(
                            label: 'التسكين',
                            value: 'غير سكني · ٠ سراير',
                          ),
                        field('bathrooms', 'عدد الحمامات', min: 0, max: 100),
                      ];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 16,
                            children: [
                              for (final f in fields)
                                SizedBox(width: half, child: f),
                            ],
                          ),
                          const SizedBox(height: 16),
                          field('location', 'الموقع داخل المعسكر', chars: 160),
                          if (error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                ui(error!),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          ActionFooter(
            actions: [
              TextButton(
                onPressed: busy ? null : close,
                child: Text(ui('إغلاق')),
              ),
              FilledButton.icon(
                onPressed: busy || !ready ? null : save,
                icon: const Icon(Icons.check),
                label: Text(ui(busy ? 'جارٍ الحفظ' : 'حفظ')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CaravanPlanDialog extends StatefulWidget {
  const _CaravanPlanDialog({
    required this.db,
    required this.company,
    required this.site,
    required this.id,
    required this.edit,
    required this.assign,
  });
  final Future<bool> Function(BuildContext, _Row) edit, assign;
  final SupabaseClient db;
  final String company, site, id;
  @override
  State<_CaravanPlanDialog> createState() => _CaravanPlanState();
}

class _CaravanPlanState extends State<_CaravanPlanDialog> {
  int page = 0;
  late Future<_Row> plan = read();
  final deletion = const Uuid().v4();
  Future<List<_Row>>? pendingNames;
  bool showPending = false;

  Future<List<_Row>> readPending() async => await widget.db
      .from('wf_housing_source')
      .select('source_row,source_name')
      .eq('company_id', widget.company)
      .eq('site_id', widget.site)
      .eq('unit_id', widget.id)
      .isFilter('resolved_id', null)
      .order('source_row')
      .limit(8);

  void togglePending() => setState(() {
    showPending = !showPending;
    if (showPending) pendingNames ??= readPending();
  });

  bool deleting = false;
  String? error;
  Future<_Row> read() async {
    final r = await widget.db.rpc(
      'wf_home_plan',
      params: {
        'p_company': widget.company,
        'p_site': widget.site,
        'p_unit': widget.id,
        'p_page': page,
      },
    );
    if (r == null) throw const FormatException('هذه الوحدة غير متاحة.');
    return Map<String, dynamic>.from(r);
  }

  void turn(int value) => setState(() {
    page = value;
    plan = read();
  });
  Future<void> openEditor(
    _Row u,
    Future<bool> Function(BuildContext, _Row) action,
  ) async {
    if (deleting) return;
    setState(() => deleting = true);
    try {
      if (await action(context, u) && mounted) turn(0);
    } finally {
      if (mounted) setState(() => deleting = false);
    }
  }

  void choose(String action, _Row u) => Navigator.pop(context, (action, u));
  Future<void> remove(_Row u) async {
    if (deleting) return;
    setState(() => deleting = true);
    try {
      final confirm = await showWorkspaceDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: PopupHeading(
            title: 'حذف الكرفان',
            onClose: () => Navigator.pop(ctx),
          ),
          content: Text(
            ui(
              "حذف «${u['name']}» من سجل الموقع؟ يبقى سجل الإقامات السابقة محفوظًا.",
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ui('إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              child: Text(ui('تأكيد الحذف')),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      await widget.db.rpc(
        'wf_manage_home',
        params: {
          'p_company': widget.company,
          'p_site': widget.site,
          'p_unit': widget.id,
          'p_request': deletion,
          'p_version': u['version'],
          'p_action': 'delete',
          'p_data': <String, dynamic>{},
        },
      );
      if (mounted) choose('deleted', u);
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !deleting,
    child: Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: FutureBuilder<_Row>(
          future: plan,
          builder: (_, snap) {
            final u = snap.data?['unit'] as _Row?;
            final residents =
                (snap.data?['residents'] as List?)?.cast<_Row>() ?? [];
            final waiting = snap.connectionState != ConnectionState.done;
            final live = u?['use_kind'] == 'residential',
                occupied = u?['occupied'] as int? ?? 0,
                pending = u?['pending'] as int? ?? 0;
            final count = live && (u?['capacity'] ?? 0) > occupied
                ? u!['capacity'] as int
                : occupied;
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(
                    title: u?['name'] ?? 'مخطط الوحدة',
                    onClose: deleting ? null : () => Navigator.pop(context),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (waiting) const LinearProgressIndicator(),
                          if (snap.hasError) ...[
                            const SizedBox(height: 12),
                            Text(ui(_error(snap.error!))),
                            OutlinedButton(
                              onPressed: () => turn(page),
                              child: Text(ui('إعادة المحاولة')),
                            ),
                          ],
                          if (u != null && !snap.hasError) ...[
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 20,
                              runSpacing: 8,
                              children: [
                                RecordValue(
                                  label: 'كود الوحدة',
                                  value: u['code'] ?? 'غير مسجّل',
                                ),
                                RecordValue(
                                  label: 'نوع الاستخدام',
                                  value: caravanUses[u['use_kind']]!,
                                ),
                                RecordValue(
                                  label: 'الموقع',
                                  value: u['location'] ?? 'غير مسجّل',
                                ),
                                RecordValue(
                                  label: 'الطول',
                                  value: u['length_m'] == null
                                      ? 'غير مسجّل'
                                      : "${u['length_m']} م",
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Text(
                              ui('المخطط الداخلي'),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            if (!waiting)
                              CaravanInterior(
                                unit: u,
                                names: [
                                  for (final r in residents)
                                    r['name'] as String,
                                ],
                                page: page,
                              ),
                            const SizedBox(height: 5),
                            Text(
                              ui(
                                'رسم توضيحي، أماكن التجهيزات والسراير تقريبية.',
                              ),
                              style: Theme.of(
                                context,
                              ).textTheme.bodySmall?.copyWith(color: mutedInk),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 22,
                              runSpacing: 8,
                              children: [
                                RecordValue(
                                  label: 'السراير',
                                  value: "${u['capacity'] ?? 'غير مسجّل'}",
                                ),
                                RecordValue(
                                  label: 'الحمامات',
                                  value: "${u['bathrooms'] ?? 'غير مسجّل'}",
                                ),
                                RecordValue(
                                  label: 'المقيمون المؤكدون',
                                  value: '$occupied',
                                ),
                                if (live)
                                  RecordValue(
                                    label: 'السراير الفاضية',
                                    value: caravanVacancies(u),
                                  ),
                              ],
                            ),
                            if (!live && occupied > 0)
                              Padding(
                                padding: EdgeInsets.only(top: 10),
                                child: Text(
                                  ui(
                                    'يوجد تسكين سابق في وحدة غير سكنية. راجع المقيمين للنقل.',
                                  ),
                                  style: TextStyle(color: Color(0xff8a4716)),
                                ),
                              ),
                            if (!waiting && residents.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Wrap(
                                  spacing: 16,
                                  runSpacing: 6,
                                  children: [
                                    for (final r in residents.indexed)
                                      Text(
                                        "${page * 8 + r.$1 + 1}. ${r.$2['name']} · ${r.$2['code']}",
                                      ),
                                  ],
                                ),
                              ),
                            WorkspacePager(
                              page: page,
                              hasNext: (page + 1) * 8 < count,
                              enabled: !waiting,
                              label:
                                  'الجزء ${page + 1} من ${(count / 8).ceil()}',
                              onChanged: turn,
                            ),
                            if (pending > 0) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: OutlinedButton.icon(
                                  onPressed: togglePending,
                                  icon: Icon(
                                    showPending
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                  ),
                                  label: Text(
                                    ui('أسماء قيد المطابقة ($pending)'),
                                  ),
                                ),
                              ),
                              if (showPending)
                                FutureBuilder<List<_Row>>(
                                  future: pendingNames,
                                  builder: (context, matches) {
                                    if (matches.hasError) {
                                      return OutlinedButton(
                                        onPressed: () => setState(
                                          () => pendingNames = readPending(),
                                        ),
                                        child: Text(ui('إعادة تحميل الأسماء')),
                                      );
                                    }
                                    if (!matches.hasData) {
                                      return const LinearProgressIndicator();
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (final entry in matches.data!)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            child: Text(
                                              "${entry['source_row']}. ${entry['source_name']}",
                                            ),
                                          ),
                                        if (pending > matches.data!.length)
                                          TextButton(
                                            onPressed: () =>
                                                choose('pending', u),
                                            child: Text(ui('عرض بقية الكشف')),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                            ],
                            const Divider(height: 24),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: deleting
                                      ? null
                                      : () => openEditor(u, widget.edit),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: Text(ui('تعديل الكرفان')),
                                ),
                                if (live)
                                  OutlinedButton.icon(
                                    onPressed:
                                        deleting ||
                                            (u['capacity'] != null &&
                                                occupied >= u['capacity'])
                                        ? null
                                        : () => openEditor(u, widget.assign),
                                    icon: const Icon(Icons.person_add_outlined),
                                    label: Text(ui('تسكين عامل هنا')),
                                  ),
                                if (occupied > 0)
                                  OutlinedButton(
                                    onPressed: deleting
                                        ? null
                                        : () => choose('residents', u),
                                    child: Text(ui('عرض المقيمين')),
                                  ),
                                if (pending > 0)
                                  OutlinedButton(
                                    onPressed: deleting
                                        ? null
                                        : () => choose('pending', u),
                                    child: Text(ui('مطابقة الكشف ($pending)')),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: deleting ? null : () => remove(u),
                                  icon: const Icon(Icons.delete_outline),
                                  label: Text(ui('حذف الكرفان')),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Theme.of(
                                      context,
                                    ).colorScheme.error,
                                  ),
                                ),
                              ],
                            ),
                            if (error != null)
                              Text(
                                ui(error!),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                          ],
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
    ),
  );
}
