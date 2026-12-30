part of 'catalog_entry.dart';

String _registerTitle(bool asset) => asset
    ? bi('Asset register', 'سجل الأصول')
    : bi('Item register', 'سجل الأصناف');

class _CatalogRegister extends StatefulWidget {
  const _CatalogRegister({
    super.key,
    this.standalone = false,
    this.accounting,
    this.accountingTools,
    this.canCreate = true,
    this.forStore,
    required this.asset,
    required this.manager,
    required this.details,
    required this.request,
    required this.open,
    required this.back,
  });
  final bool asset, manager, details, standalone, canCreate;
  final Future<bool> Function(Data row)? accounting;
  final VoidCallback? accountingTools;
  final CatalogRequest Function(int store)? forStore;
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
      ...criteria,
      'paged': true,
      'limit': registerPageSize,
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
  bool trash = false, confirming = false;
  int revision = 0;
  Map<String, String> filters = {};
  int count = 0;
  num total = 0;
  void toggleExport(bool value) => setState(() => exporting = value);
  bool get asset => widget.asset;
  bool get unified => asset && widget.accounting != null;
  CatalogRequest requestFor(Data row) =>
      row['store'] is int && widget.forStore != null
      ? widget.forStore!(row['store'])
      : widget.request;

  Future<void> accounting(Data row) async {
    if (loading || !unified) return;
    final changed = await widget.accounting!(row);
    if (mounted && changed) await load();
  }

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
        if (trash) 'trash': true,
        'before': ?target.last,
        // Recount on a manual refresh or save without losing the current page.
        // The page cursor and limit stay in place for both query modes.
        if (pages != null || target.last == null) 'paged': true,
        'limit': registerPageSize,
        if (filters.isNotEmpty) 'filters': filters,
      });
      if (!mounted || seq != revision) return;
      final result = (data!['rows'] as List).cast<Data>();
      if (result.isEmpty && target.length > 1) {
        await load(reset: true);
        return;
      }
      setState(() {
        rows = result;
        count = data['count'] ?? (target.length == 1 ? result.length : count);
        total = data['quantity'] ?? (target.length == 1 ? 0 : total);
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

  bool get hasCriteria =>
      query.text.trim().isNotEmpty || status.isNotEmpty || filters.isNotEmpty;

  Future<void> export() async {
    if (exporting || loading || trash) return;
    final filtered = hasCriteria
        ? await showWorkspaceDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 16,
              ),
              scrollable: true,
              title: PopupHeading(
                title: bi('Export CSV', 'تصدير CSV'),
                onClose: () => Navigator.pop(d),
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WorkspaceOption(
                      key: const ValueKey('catalog-export-results'),
                      label: bi('Export results CSV', 'تصدير النتائج CSV'),
                      icon: Icons.filter_list,
                      detail: Text(
                        bi(
                          '$count matching records on all pages',
                          'عدد السجلات المطابقة في كل الصفحات  $count',
                        ),
                      ),
                      onPressed: count == 0
                          ? null
                          : () => Navigator.pop(d, true),
                    ),
                    const SizedBox(height: 10),
                    WorkspaceOption(
                      key: const ValueKey('catalog-export-all'),
                      label: bi('Export all CSV', 'تصدير الكل CSV'),
                      icon: Icons.table_view_outlined,
                      detail: Text(
                        bi(
                          'Ignore search and filters',
                          'كل السجلات بدون بحث أو تصفية',
                        ),
                      ),
                      onPressed: () => Navigator.pop(d, false),
                    ),
                  ],
                ),
              ),
            ),
          )
        : false;
    if (filtered == null || !mounted || exporting || loading) return;
    final selectedFilters = {...filters};
    setState(() => exporting = true);
    try {
      final all = await fetchCatalogExport(
        widget.request,
        asset,
        filtered
            ? {
                ...criteria,
                if (selectedFilters.isNotEmpty) 'filters': selectedFilters,
              }
            : {},
      );
      if (filtered && selectedFilters.isNotEmpty) {
        for (final r in all) {
          if (r['purchases'] is List) {
            r['purchases'] = (r['purchases'] as List)
                .where((l) => matchesPurchase(l, selectedFilters))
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
    if (saved) await load(reset: row == null);
  }

  void switchList() {
    trash = !trash;
    rows = [];
    count = 0;
    total = 0;
    query.clear();
    filters.clear();
    load(reset: true);
  }

  Future<void> changeVisibility(Data row) async {
    if (confirming || loading || !widget.manager) return;
    confirming = true;
    try {
      final changed = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _CatalogVisibilityDialog(
          asset: asset,
          restoring: trash,
          row: row,
          request: requestFor(row),
        ),
      );
      if (!mounted || changed != true) return;
      showFeedback(
        context,
        trash
            ? bi('Record restored', 'تم استرجاع السجل')
            : bi('Moved to Deleted', 'تم النقل إلى المحذوفات'),
      );
      await load();
    } finally {
      confirming = false;
    }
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

  Widget itemRecord(Data row, bool wide) {
    final p = row['payload'] as Data;
    final state = trash ? 'deleted' : row['status'] as String;
    final value = labelValue(p, false);
    final canEdit =
        row['editable'] as bool? ?? (state == 'pending' || state == 'rejected');
    final gaps = <String>[
      if ((p['category'] ?? '') == '') bi('Category', 'التصنيف'),
      if ((p['type'] ?? '') == '') bi('Type', 'النوع'),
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
          catalogName(p, false),
          style: const TextStyle(fontWeight: FontWeight.w700, color: ink),
        ),
        Text(
          [p['code'], p['category']].whereType<String>().join(' · '),
          style: const TextStyle(color: mutedInk),
        ),
        if ((p['notes'] as String? ?? '').isNotEmpty)
          Text(p['notes'], maxLines: 2, overflow: TextOverflow.ellipsis),
        if (widget.details) ...[
          Text(
            [
              p['type'],
              p['material'],
              p['room'],
              p['employee'],
              if (row['quantity'] != null) '${row['quantity']} ${p['uom']}',
              if (row['missing'] == true)
                bi('Missing ', 'ناقص ') + gaps.join('، '),
            ].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
            style: const TextStyle(color: financeOliveDark),
          ),
          if (row['available'] != null)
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
    final stateView = badge(state);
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
        if (!trash) ...[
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
            onPressed: () => showCatalogLabel(context, p, false),
            icon: const Icon(Icons.print_outlined, size: 17),
            label: Text(bi('Barcode', 'الباركود')),
          ),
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
        if (widget.manager && row['linked'] != true && row['financeId'] == null)
          OutlinedButton.icon(
            key: ValueKey("${trash ? 'restore' : 'delete'}-${row['id']}"),
            onPressed: loading ? null : () => changeVisibility(row),
            style: trash
                ? null
                : OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(
                        context,
                      ).colorScheme.error.withValues(alpha: .45),
                    ),
                  ),
            icon: Icon(
              trash ? Icons.restore_from_trash_outlined : Icons.delete_outline,
              size: 18,
            ),
            label: Text(trash ? bi('Restore', 'استرجاع') : bi('Delete', 'حذف')),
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
          ? _columns(words, barcode, stateView, actions)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: words),
                    const SizedBox(width: 6),
                    Flexible(child: stateView),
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
      SizedBox(width: 412, child: actions),
    ],
  );

  @override
  Widget build(BuildContext context) => WorkspaceBackScope(
    onBack: trash ? switchList : widget.back,
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: trash ? switchList : widget.back),
        title: Text(
          trash
              ? asset
                    ? bi('Deleted assets', 'الأصول المحذوفة')
                    : bi('Deleted items', 'الأصناف المحذوفة')
              : _registerTitle(asset),
        ),
        actions: [
          if (widget.standalone)
            GuideButton(showLabel: MediaQuery.sizeOf(context).width > 720),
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
                    c.maxWidth >= 1050 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 19;

                final toolbar = <Widget>[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!trash) ...[
                            if (widget.canCreate)
                              FilledButton.icon(
                                onPressed: () => open(),
                                icon: const Icon(Icons.add),
                                label: Text(_title(asset)),
                              ),
                            if (widget.accountingTools != null)
                              OutlinedButton.icon(
                                key: const ValueKey('asset-accounting-tools'),
                                onPressed: widget.accountingTools,
                                icon: const Icon(
                                  Icons.account_balance_outlined,
                                  size: 19,
                                ),
                                label: Text(
                                  bi('Accounting tools', 'أدوات المحاسبة'),
                                ),
                              ),
                            OutlinedButton.icon(
                              key: const ValueKey('catalog-export'),
                              onPressed: exporting || loading ? null : export,
                              icon: const Icon(Icons.download_outlined),
                              label: Text(
                                exporting
                                    ? bi('Preparing…', 'جارٍ التجهيز…')
                                    : bi('Export CSV', 'تصدير CSV'),
                              ),
                            ),
                          ],
                          if (widget.manager)
                            OutlinedButton.icon(
                              key: const ValueKey('catalog-trash'),
                              onPressed: switchList,
                              icon: Icon(
                                trash ? Icons.arrow_back : Icons.delete_outline,
                              ),
                              label: Text(
                                trash
                                    ? _registerTitle(asset)
                                    : bi('Deleted', 'المحذوفات'),
                              ),
                            ),
                        ],
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: math.min(374.0, c.maxWidth - 32),
                            child: TextField(
                              controller: query,
                              maxLength: 160,
                              decoration: InputDecoration(
                                counterText: '',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: query.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: bi(
                                          'Clear search',
                                          'مسح البحث',
                                        ),
                                        icon: const Icon(Icons.close, size: 18),
                                        onPressed: () {
                                          query.clear();
                                          load(reset: true);
                                        },
                                      ),
                                labelText: bi(
                                  'Search name, description or code',
                                  'ابحث بالاسم أو الوصف أو الكود أو الباركود',
                                ),
                              ),
                              onChanged: (s) {
                                revision++;
                                setState(() => loading = true);
                                debounce?.cancel();
                                debounce = Timer(
                                  const Duration(milliseconds: 280),
                                  () => load(reset: true),
                                );
                              },
                              onSubmitted: (_) => load(reset: true),
                            ),
                          ),
                          if (widget.details &&
                              !trash &&
                              (!unified ||
                                  widget.manager && widget.canCreate)) ...[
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
                              onPressed: exporting || loading
                                  ? null
                                  : breakdown,
                              icon: const Icon(Icons.summarize_outlined),
                              label: Text(bi('Summary', 'ملخص النتائج')),
                            ),
                          ],
                          if (!widget.manager && !unified)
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
                    ],
                  ),
                  if (widget.details) ...[
                    const SizedBox(height: 10),
                    Text(
                      '${bi('Records', 'عدد السجلات')}  $count${asset ? '     ${bi('Units', 'إجمالي الوحدات')}  $total' : ''}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: mutedInk,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 3,
                    child: loading ? const LinearProgressIndicator() : null,
                  ),

                  if (error.isEmpty && rows.isNotEmpty) ...[
                    if (wide && asset)
                      assetHeader()
                    else if (wide)
                      Container(
                        color: financeSelection,
                        padding: const EdgeInsets.all(14),
                        child: DefaultTextStyle.merge(
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: financeOliveDark,
                          ),
                          child: _columns(
                            Text(bi('Item', 'الصنف')),
                            Text(bi('Barcode', 'الباركود')),
                            Text(bi('Status', 'الحالة')),
                            Text(bi('Actions', 'الإجراءات')),
                          ),
                        ),
                      ),
                  ],
                ];
                final content = <Widget>[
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
                          hasCriteria
                              ? bi(
                                  'No results. Try another search or clear the filters.',
                                  'لا توجد نتائج. غيّر البحث أو امسح الفلاتر.',
                                )
                              : trash
                              ? bi('No deleted records', 'لا توجد سجلات محذوفة')
                              : !widget.canCreate
                              ? bi(
                                  'No assets recorded yet.',
                                  'لا توجد أصول مسجلة حتى الآن.',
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
                  else
                    for (final row in rows)
                      asset ? assetRecord(row, wide) : itemRecord(row, wide),
                ];
                final pager = Center(
                  child: WorkspacePager(
                    page: cursors.length - 1,
                    totalPages:
                        count > 0 &&
                            count > (cursors.length - 1) * registerPageSize
                        ? (count / registerPageSize).ceil()
                        : null,
                    enabled: !loading,
                    hasNext: more && rows.isNotEmpty,
                    onChanged: (page) => load(
                      pages: page < cursors.length
                          ? cursors.sublist(0, page + 1)
                          : [...cursors, rows.last['id']],
                    ),
                  ),
                );
                // Keep the headings and page controls in reach on a desktop.
                // Small or zoomed windows get one scrollable surface instead.
                final pinned = wide && c.maxHeight >= 560;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (pinned) ...toolbar,
                      Expanded(
                        child: ListView(
                          controller: scroll,
                          padding: const EdgeInsets.only(bottom: 80),
                          children: [
                            if (!pinned) ...toolbar,
                            ...content,
                            if (error.isEmpty && c.maxHeight < 180) pager,
                          ],
                        ),
                      ),
                      if (error.isEmpty && c.maxHeight >= 180) pager,
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

class _CatalogVisibilityDialog extends StatefulWidget {
  const _CatalogVisibilityDialog({
    required this.asset,
    required this.restoring,
    required this.row,
    required this.request,
  });
  final bool asset, restoring;
  final Data row;
  final CatalogRequest request;

  @override
  State<_CatalogVisibilityDialog> createState() =>
      _CatalogVisibilityDialogState();
}

class _CatalogVisibilityDialogState extends State<_CatalogVisibilityDialog> {
  bool saving = false;
  String? problem;

  Future<void> submit() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final result = await widget
          .request(widget.restoring ? 'restore' : 'delete', {
            'kind': widget.asset ? 'asset' : 'item',
            'id': widget.row['id'],
            'version': widget.row['version'],
          });
      if (result?['saved'] != true) throw StateError('Change unconfirmed');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        problem = switch (e is PostgrestException ? e.message : '') {
          'catalog_stock_link' => bi(
            'This item has warehouse transactions. Check its movement history. Use Edit to correct its details.',
            'الصنف له حركات مخزن مسجلة، فلا يمكن حذفه. راجع سجل الحركات أو اضغط «تعديل» لتصحيح البيانات.',
          ),
          'catalog_accounting_link' => _linkedMessage,
          'stale' => bi(
            'This record changed. Close and refresh the register.',
            'السجل اتغيّر. اقفل النافذة وحدّث السجل.',
          ),
          _ => context.errorText(e),
        };
      });
    }
  }

  String get _linkedMessage => bi(
    'This record is linked to accounting or purchasing. Check with Accounts before changing it.',
    'السجل مرتبط بالحسابات أو المشتريات، فلا يمكن حذفه. راجع قسم الحسابات.',
  );

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    final restoring = widget.restoring;
    final p = widget.row['payload'] as Data;
    final message =
        problem ?? (widget.row['linked'] == true ? _linkedMessage : null);
    final title = restoring
        ? asset
              ? bi('Restore asset', 'استرجاع الأصل')
              : bi('Restore item', 'استرجاع الصنف')
        : asset
        ? bi('Delete asset', 'حذف الأصل')
        : bi('Delete item', 'حذف الصنف');
    void close() => Navigator.pop(context, false);
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        scrollable: true,
        title: PopupHeading(title: title, onClose: saving ? null : close),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RecordValue(
                label: asset
                    ? bi('Asset name', 'اسم الأصل')
                    : bi('Item name', 'اسم الصنف'),
                value: catalogName(p, asset),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  RecordValue(
                    label: bi('Code', 'الكود'),
                    value: p[asset ? 'number' : 'code'],
                    identifier: true,
                  ),
                  if (asset)
                    RecordValue(
                      label: bi('Units in this record', 'عدد القطع في السجل'),
                      value: p['units'] ?? '1',
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (message != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                )
              else if (restoring)
                Text(
                  bi(
                    'The record will return with its original code and barcode.',
                    'السجل هيرجع بنفس الكود والباركود وكل بياناته.',
                  ),
                )
              else ...[
                if (asset && (int.tryParse(p['units'] ?? '') ?? 1) > 1)
                  Text(
                    bi(
                      'This removes every unit in this record. To reduce the quantity, use Edit.',
                      'الحذف يشمل كل القطع في السجل. لتقليل الكمية فقط، اضغط «تعديل».',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                Text(
                  bi(
                    'You can restore it from Deleted. Its code and barcode will stay reserved.',
                    'تقدر تسترجع السجل من «المحذوفات». الكود والباركود هيفضلوا محجوزين.',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            autofocus: true,
            onPressed: saving ? null : close,
            child: Text(
              message == null ? bi('Cancel', 'إلغاء') : bi('Close', 'إغلاق'),
            ),
          ),
          if (message == null)
            FilledButton.icon(
              key: const ValueKey('catalog-confirm'),
              style: restoring
                  ? null
                  : FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    ),
              onPressed: saving ? null : submit,
              icon: saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      restoring
                          ? Icons.restore_from_trash_outlined
                          : Icons.delete_outline,
                    ),
              label: Text(
                restoring
                    ? bi('Restore', 'استرجاع')
                    : bi('Confirm deletion', 'تأكيد الحذف'),
              ),
            ),
        ],
      ),
    );
  }
}
