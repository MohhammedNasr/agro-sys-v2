part of 'catalog_entry.dart';

String _registerTitle(bool asset) => asset
    ? bi('Asset register', 'سجل الأصول')
    : bi('Item register', 'سجل الأصناف');

class _CatalogRegister extends StatefulWidget {
  const _CatalogRegister({
    super.key,
    required this.asset,
    required this.manager,
    required this.details,
    required this.request,
    required this.open,
    required this.back,
  });
  final bool asset, manager, details;
  final CatalogRequest request;
  final Future<bool> Function(bool asset, {Data? row, Data? variant}) open;
  final VoidCallback back;
  @override
  State<_CatalogRegister> createState() => _CatalogRegisterState();
}

Future<List<Data>> fetchCatalogExport(
  CatalogRequest request,
  bool asset, [
  Data criteria = const {},
]) async {
  final result = <Data>[];
  int? before;
  while (true) {
    final page = await request('register', {
      'kind': asset ? 'asset' : 'item',
      'limit': 200,
      ...criteria,
      'before': ?before,
    });
    if (page == null || page['more'] is! bool) {
      throw StateError('Invalid response');
    }
    final rows = (page['rows'] as List).cast<Data>();
    for (final row in rows) {
      final id = row['id'] as int;
      if (before != null && id >= before) throw StateError('Invalid cursor');
      before = id;
      result.add(row);
    }
    if (page['more'] == false) return result;
    if (rows.isEmpty) throw StateError('Incomplete export');
  }
}

class _CatalogRegisterState extends State<_CatalogRegister> {
  final query = TextEditingController();
  final scroll = ScrollController();
  Timer? debounce;
  List<Data> rows = [];
  List<int?> cursors = [null];
  bool loading = true, exporting = false, more = false;
  String status = '', error = '';
  int revision = 0;
  Map<String, String> filters = {};
  int count = 0;
  num total = 0;
  void toggleExport(bool value) => setState(() => exporting = value);
  bool get asset => widget.asset;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({List<int?>? pages, bool reset = false}) async {
    debounce?.cancel();
    final seq = ++revision;
    final target = reset ? <int?>[null] : pages ?? cursors;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final data = await widget.request('register', {
        'kind': asset ? 'asset' : 'item',
        'search': query.text.trim(),
        'status': status,
        'before': ?target.last,
        'limit': 25,
        if (filters.isNotEmpty) 'filters': filters,
      });
      if (!mounted || seq != revision) return;
      final result = (data!['rows'] as List).cast<Data>();
      if (result.isEmpty && target.length > 1) {
        await load(pages: target.sublist(0, target.length - 1));
        return;
      }
      setState(() {
        rows = result;
        count = data['count'] ?? result.length;
        total = data['quantity'] ?? 0;
        more = data['more'] == true;
        cursors = target;
        loading = false;
      });
      if (scroll.hasClients && (reset || pages != null)) scroll.jumpTo(0);
    } catch (e) {
      if (mounted && seq == revision) {
        setState(() {
          error = context.errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> export({bool filtered = false}) async {
    if (exporting) return;
    setState(() => exporting = true);
    try {
      final all = await fetchCatalogExport(
        widget.request,
        asset,
        filtered ? criteria : {},
      );
      if (filtered && filters.isNotEmpty) {
        for (final r in all) {
          if (r['purchases'] is List) {
            r['purchases'] = (r['purchases'] as List)
                .where((l) => matchesPurchase(l, filters))
                .toList();
          }
        }
      }
      if (!mounted) return;
      if (all.isEmpty) {
        showFeedback(
          context,
          bi('No entries to export', 'لا توجد سجلات للتصدير'),
        );
        return;
      }
      final ok = await saveCatalogFile(
        'AgroNova-${asset ? 'assets' : 'items'}.csv',
        catalogCsv(all, asset),
      );
      if (ok && mounted) {
        showFeedback(
          context,
          bi('Exported ${all.length} rows', 'تم تصدير ${all.length} سجل'),
        );
      }
    } catch (_) {
      if (mounted) {
        showFeedback(
          context,
          bi('Export failed. Retry.', 'تعذّر التصدير. حاول مرة أخرى.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> open({Data? row, Data? variant}) async {
    final saved = await widget.open(asset, row: row, variant: variant);
    if (!mounted) return;
    if (saved && row == null) {
      query.clear();
      filters.clear();
      status = '';
    }
    await load(reset: saved && row == null);
  }

  Widget badge(String state) {
    final (bg, fg) = switch (state) {
      'active' => (financeSelection, financeOliveDark),
      'pending' => (const Color(0xfffff1cd), const Color(0xff764300)),
      'rejected' => (const Color(0xffffe9e5), const Color(0xff9d3022)),
      _ => (paper, mutedInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        catalogStatus(state),
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }

  Widget record(Data row, bool wide) {
    final p = row['payload'] as Data;
    final state = row['status'] as String;
    final value = labelValue(p, asset);
    final canEdit =
        row['editable'] as bool? ?? (state == 'pending' || state == 'rejected');
    final id = (p[asset ? 'number' : 'code'] ?? '').toString();
    final gaps = <String>[
      if ((p['category'] ?? '') == '') bi('Category', 'التصنيف'),
      if ((p['type'] ?? '') == '') bi('Type', 'النوع'),
      if (asset && (p['condition'] ?? '') == '') bi('Condition', 'الحالة'),
      if (widget.manager) ...[
        if ((row['purchases'] as List? ?? []).isEmpty)
          bi('Purchase', 'الشراء')
        else
          for (final e in {
            'supplier': 'المورد',
            'invoice': 'الفاتورة',
            'purchaseDate': 'التاريخ',
            'price': 'السعر',
          }.entries)
            if ((row['purchases'] as List).any((l) => (l[e.key] ?? '') == ''))
              e.value,
      ],
    ];
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          catalogName(p, asset),
          style: const TextStyle(fontWeight: FontWeight.w700, color: ink),
        ),
        Text(
          [
            id,
            p[asset ? 'location' : 'category'],
          ].whereType<String>().join(' · '),
          style: const TextStyle(color: mutedInk),
        ),
        if (widget.details) ...[
          Text(
            [
              p['type'],
              p['material'],
              p['room'],
              p['employee'],
              if (row['quantity'] != null)
                '${row['quantity']} ${asset ? 'وحدة' : p['uom']}',
              if (row['missing'] == true)
                bi('Missing ', 'ناقص ') + gaps.join('، '),
            ].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
            style: const TextStyle(color: financeOliveDark),
          ),
          if (!asset && row['available'] != null)
            Text(
              "متاح ${row['available']} · محجوز ${row['reserved']} · منتهي ${row['expired']} · قرب الانتهاء ${row['expiring']}",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (widget.manager && (row['purchases'] as List? ?? []).isEmpty)
            Text(
              bi('Purchase price not recorded', 'سعر الشراء غير مسجل'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (widget.manager && (row['purchases'] as List? ?? []).isNotEmpty)
            Text(
              [
                for (final l in row['purchases'])
                  if (matchesPurchase(l, filters))
                    "${bi('Purchase price', 'سعر الشراء')}  ${l['price'] ?? '—'} ${l['currency']} × ${l['quantity']} · ${l['supplier'] ?? '—'}",
              ].join('  /  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ],
    );
    final barcode = Text(
      value,
      textDirection: TextDirection.ltr,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final actions = Wrap(
      spacing: 7,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (widget.details && widget.manager)
          IconButton(
            onPressed: () => recordTools(row),
            tooltip: bi('Documents and history', 'المرفقات وسجل التعديلات'),
            icon: const Icon(Icons.folder_open_outlined),
          ),
        if (canEdit)
          OutlinedButton.icon(
            key: ValueKey('edit-${row['id']}'),
            onPressed: () => open(row: row),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: Text(bi('Edit', 'تعديل')),
          ),
        OutlinedButton.icon(
          key: ValueKey('print-${row['id']}'),
          onPressed: () => showCatalogLabel(context, p, asset),
          icon: const Icon(Icons.print_outlined, size: 17),
          label: Text(bi('Barcode', 'الباركود')),
        ),
        if (!asset)
          IconButton.outlined(
            key: ValueKey('variant-${row['id']}'),
            tooltip: bi(
              'Add another color or specification',
              'إضافة لون أو مواصفات',
            ),
            onPressed: () => open(variant: row),
            icon: const Icon(Icons.content_copy_outlined, size: 18),
          ),
      ],
    );
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: wide
          ? _columns(words, barcode, badge(state), actions)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: words),
                    const SizedBox(width: 6),
                    badge(state),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: barcode,
                ),
                const SizedBox(height: 10),
                actions,
              ],
            ),
    );
  }

  Widget _columns(
    Widget name,
    Widget code,
    Widget state,
    Widget actions,
  ) => Row(
    children: [
      Expanded(flex: 4, child: name),
      const SizedBox(width: 12),
      Expanded(
        flex: 3,
        child: Align(alignment: AlignmentDirectional.centerStart, child: code),
      ),
      const SizedBox(width: 10),
      SizedBox(
        width: 144,
        child: Align(alignment: AlignmentDirectional.centerStart, child: state),
      ),
      SizedBox(width: 310, child: actions),
    ],
  );

  @override
  Widget build(BuildContext context) => WorkspaceBackScope(
    onBack: widget.back,
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: widget.back),
        title: Text(_registerTitle(asset)),
        actions: [
          IconButton(
            tooltip: bi('Refresh', 'تحديث'),
            onPressed: loading ? null : () => load(),
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: LayoutBuilder(
              builder: (context, c) {
                final wide =
                    c.maxWidth >= 950 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 19;
                return ListView(
                  controller: scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => open(),
                          icon: const Icon(Icons.add),
                          label: Text(_title(asset)),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('copy-register-link'),
                          onPressed: () => copyPageLink(
                            context,
                            asset ? PageLinks.assets : PageLinks.items,
                          ),
                          icon: const Icon(Icons.link, size: 20),
                          label: Text(bi('Copy link', 'نسخ الرابط')),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('catalog-export'),
                          onPressed: exporting ? null : export,
                          icon: const Icon(Icons.download_outlined),
                          label: Text(
                            exporting
                                ? bi('Preparing…', 'جارٍ التجهيز…')
                                : bi('Export all CSV', 'تصدير الكل CSV'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: math.min(430.0, c.maxWidth - 32),
                          child: TextField(
                            controller: query,
                            maxLength: 160,
                            decoration: InputDecoration(
                              counterText: '',
                              prefixIcon: const Icon(Icons.search),
                              labelText: bi(
                                'Search name, code or barcode',
                                'ابحث بالاسم أو الكود أو الباركود',
                              ),
                            ),
                            onChanged: (s) {
                              revision++;
                              debounce?.cancel();
                              debounce = Timer(
                                const Duration(milliseconds: 280),
                                () => load(reset: true),
                              );
                            },
                            onSubmitted: (_) => load(reset: true),
                          ),
                        ),
                        if (widget.details) ...[
                          OutlinedButton.icon(
                            key: const ValueKey('catalog-filter'),
                            onPressed: filterDialog,
                            icon: const Icon(Icons.filter_list),
                            label: Text(
                              filters.isEmpty
                                  ? bi('Filters', 'تصفية')
                                  : bi('Filters applied', 'فلاتر مفعلة'),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: exporting || loading ? null : breakdown,
                            icon: const Icon(Icons.summarize_outlined),
                            label: Text(bi('Summary', 'ملخص النتائج')),
                          ),
                          OutlinedButton.icon(
                            onPressed: exporting || loading
                                ? null
                                : () => export(filtered: true),
                            icon: const Icon(Icons.download_outlined),
                            label: Text(
                              bi('Export results CSV', 'تصدير النتائج CSV'),
                            ),
                          ),
                        ],
                        if (!widget.manager)
                          SizedBox(
                            width: 210,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('status-$status'),
                              initialValue: status,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: bi('Status', 'الحالة'),
                              ),
                              items: [
                                for (final s in [
                                  '',
                                  'pending',
                                  'active',
                                  'rejected',
                                  if (!asset) 'disabled',
                                ])
                                  DropdownMenuItem(
                                    value: s,
                                    child: Text(catalogStatus(s)),
                                  ),
                              ],
                              onChanged: (s) {
                                if (s != null) {
                                  status = s;
                                  load(reset: true);
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                    if (widget.details) ...[
                      const SizedBox(height: 12),
                      Text(
                        '${bi('Records', 'عدد السجلات')}  $count${asset ? '     ${bi('Units', 'إجمالي الوحدات')}  $total' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 3,
                      child: loading ? const LinearProgressIndicator() : null,
                    ),
                    if (error.isNotEmpty) ...[
                      Text(error),
                      OutlinedButton(
                        onPressed: () => load(reset: true),
                        child: Text(bi('Retry', 'إعادة المحاولة')),
                      ),
                    ] else if (rows.isEmpty && !loading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Text(
                            query.text.trim().isNotEmpty ||
                                    filters.isNotEmpty ||
                                    status.isNotEmpty
                                ? bi(
                                    'No results. Try another search or clear the filters.',
                                    'لا توجد نتائج. غيّر البحث أو امسح الفلاتر.',
                                  )
                                : asset
                                ? bi(
                                    'No assets yet. Choose Add asset.',
                                    'لا توجد أصول مسجلة. اضغط «إضافة أصل» للبدء.',
                                  )
                                : bi(
                                    'No items yet. Choose Add item.',
                                    'لا توجد أصناف مسجلة. اضغط «إضافة صنف» للبدء.',
                                  ),
                          ),
                        ),
                      )
                    else ...[
                      if (wide)
                        Container(
                          color: financeSelection,
                          padding: const EdgeInsets.all(14),
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: financeOliveDark,
                            ),
                            child: _columns(
                              Text(
                                asset
                                    ? bi('Asset', 'الأصل')
                                    : bi('Item', 'الصنف'),
                              ),
                              Text(
                                asset
                                    ? bi('Serial / label', 'المسلسل أو الملصق')
                                    : bi('Barcode', 'الباركود'),
                              ),
                              Text(bi('Status', 'الحالة')),
                              Text(bi('Actions', 'الإجراءات')),
                            ),
                          ),
                        ),
                      for (final row in rows) record(row, wide),
                      if (cursors.length > 1 || more)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: bi('Previous', 'السابق'),
                                onPressed: loading || cursors.length == 1
                                    ? null
                                    : () => load(
                                        pages: cursors.sublist(
                                          0,
                                          cursors.length - 1,
                                        ),
                                      ),
                                icon: const Icon(Icons.arrow_back),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Text('${cursors.length}'),
                              ),
                              IconButton(
                                tooltip: bi('Next', 'التالي'),
                                onPressed: loading || !more || rows.isEmpty
                                    ? null
                                    : () => load(
                                        pages: [...cursors, rows.last['id']],
                                      ),
                                icon: const Icon(Icons.arrow_forward),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
