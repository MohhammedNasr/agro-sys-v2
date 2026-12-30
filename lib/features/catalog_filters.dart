part of 'catalog_entry.dart';

extension _CatalogTools on _CatalogRegisterState {
  Map<String, dynamic> get criteria => {
    'search': query.text.trim(),
    'status': status,
    if (filters.isNotEmpty) 'filters': filters,
  };
  Future<void> filterDialog() async {
    final f = {...filters};
    final form = GlobalKey<FormState>();
    final kind = asset ? 'asset' : 'item';
    int offset = 0;
    bool more = false, pending = false;
    final revisions = <String, int>{};
    final labels = {
      'category': bi('Category', 'التصنيف'),
      'type': bi('Type', 'النوع'),
      'material': bi('Material', 'الخامة'),
      'shape': bi('Shape', 'الشكل'),
      ..._dimensions,
      'color': bi('Color', 'اللون'),
      'brand': bi('Brand', 'الماركة'),
      'model': bi('Model', 'الموديل'),
      if (asset) ...{
        'location': 'الموقع',
        'building': 'المبنى',
        'room': 'الغرفة',
        'department': 'الإدارة',
        'employee': 'صاحب العهدة',
        'condition': 'حالة الأصل',
      },
      if (widget.manager) ...{
        'supplier': 'المورد',
        'invoice': 'رقم الفاتورة',
        if (!asset) 'lot': 'رقم الدفعة',
        'from': 'الشراء من',
        'to': 'الشراء إلى',
      },
      for (final field in f.keys.where((k) => k.startsWith('extra:')))
        field: _propertyTitle(field),
    };
    final pickers = <String, Set<String>>{
      'category': {...(asset ? _assetFamilies : _itemFamilies).keys},
      'type': {
        for (final family in (asset ? _assetFamilies : _itemFamilies).values)
          ...family,
      },
      for (final e in _starter.entries) e.key: e.value.toSet(),
    };
    Future<void> properties() async {
      try {
        final result = await widget.request('choices', {
          'kind': kind,
          'field': 'property',
          'limit': registerPageSize,
          'offset': offset,
        });
        final rows = (result?['rows'] as List? ?? const []).cast<Data>();
        offset += rows.length;
        more = result?['more'] == true && rows.isNotEmpty;
        for (final row in rows) {
          if (row['field'] == 'property')
            labels[row['label']] = _propertyTitle(row['label']);
        }
      } catch (_) {
        // Static filters are still available offline.
      }
    }

    await properties();
    if (!mounted) return;
    Future<Iterable<String>> searchOptions(
      String key,
      TextEditingValue input,
    ) async {
      final revision = revisions.update(key, (v) => v + 1, ifAbsent: () => 1);
      final term = _norm(input.text.trim());
      final matches = <String>{
        for (final v in pickers[key] ?? const <String>{})
          if (_norm(v).contains(term)) v,
      };
      await Future<void>.delayed(const Duration(milliseconds: 240));
      if (!mounted ||
          form.currentContext?.mounted != true ||
          revisions[key] != revision)
        return const [];
      try {
        final result = await widget.request('choices', {
          'kind': kind,
          'field': key,
          'limit': registerPageSize,
          'search': term,
        });
        for (final row in (result?['rows'] as List? ?? const []).cast<Data>()) {
          if (row['field'] == key) matches.add(row['label']);
        }
      } catch (_) {}
      return matches.take(registerPageSize);
    }

    final chosen = await showWorkspaceDialog<Map<String, String>>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, change) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 18,
          ),
          title: PopupHeading(
            title: bi('Filters', 'تصفية السجل'),
            onClose: () => Navigator.pop(d),
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in {
                      'missing': bi('Incomplete records', 'بيانات ناقصة'),
                      if (asset)
                        'warrantyDue': 'الضمان منتهٍ أو ينتهي خلال 30 يومًا',
                      if (!asset)
                        'stockDue': 'رصيد منتهي أو ينتهي خلال 30 يومًا',
                      if (!asset && widget.manager)
                        'expiry': 'مشتريات منتهية أو تنتهي خلال 30 يومًا',
                    }.entries)
                      CheckboxListTile(
                        value: f.containsKey(entry.key),
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        onChanged: (b) => change(() {
                          if (b == true) {
                            f[entry.key] = 'true';
                          } else {
                            f.remove(entry.key);
                          }
                        }),
                      ),
                    DropdownButtonFormField(
                      initialValue: f['measure'] ?? 'cm',
                      decoration: InputDecoration(
                        labelText: bi('Measurement unit', 'وحدة القياس'),
                      ),
                      items: [
                        for (final e in _measures.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => f['measure'] = v!,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 12,
                      runSpacing: 14,
                      children: [
                        for (final e in labels.entries)
                          SizedBox(
                            width: 250,
                            child:
                                !_numericField(e.key) &&
                                    !_dateField(e.key) &&
                                    !const [
                                      'from',
                                      'to',
                                      'invoice',
                                      'lot',
                                    ].contains(e.key)
                                ? Autocomplete<String>(
                                    initialValue: TextEditingValue(
                                      text: f[e.key] ?? '',
                                    ),
                                    optionsBuilder: (t) =>
                                        searchOptions(e.key, t),
                                    onSelected: (v) => f[e.key] = v,
                                    fieldViewBuilder:
                                        (d, controller, node, onSubmit) =>
                                            TextFormField(
                                              controller: controller,
                                              focusNode: node,
                                              maxLength: 160,
                                              decoration: InputDecoration(
                                                labelText: e.value,
                                                counterText: '',
                                                suffixIcon: const Icon(
                                                  Icons.search,
                                                  size: 18,
                                                ),
                                              ),
                                              onChanged: (v) =>
                                                  f[e.key] = v.trim(),
                                              onFieldSubmitted: (_) =>
                                                  onSubmit(),
                                            ),
                                  )
                                : TextFormField(
                                    initialValue: f[e.key],
                                    maxLength: 160,
                                    decoration: InputDecoration(
                                      labelText: e.value,
                                      counterText: '',
                                      hintText: ['from', 'to'].contains(e.key)
                                          ? 'YYYY-MM-DD'
                                          : null,
                                    ),
                                    onChanged: (v) => f[e.key] =
                                        _numericField(e.key) ||
                                            _dateField(e.key) ||
                                            ['from', 'to'].contains(e.key)
                                        ? western(v)
                                        : v.trim(),
                                    validator: (v) {
                                      if ((v ?? '').trim().isEmpty) return null;
                                      if (_dimensions.containsKey(e.key) &&
                                          !RegExp(
                                            r'^[0-9]{1,8}(\.[0-9]{1,4})?$',
                                          ).hasMatch(western(v!))) {
                                        return 'راجع المقاس';
                                      }
                                      if (['from', 'to'].contains(e.key) &&
                                          !_validDate(western(v!))) {
                                        return 'YYYY-MM-DD';
                                      }
                                      if (e.key == 'to' &&
                                          (f['from'] ?? '').compareTo(
                                                western(v!),
                                              ) >
                                              0) {
                                        return 'راجع الفترة';
                                      }
                                      return null;
                                    },
                                  ),
                          ),
                        if (more)
                          OutlinedButton(
                            onPressed: pending
                                ? null
                                : () async {
                                    change(() => pending = true);
                                    await properties();
                                    if (d.mounted)
                                      change(() => pending = false);
                                  },
                            child: Text(bi('More fields', 'عرض خصائص أخرى')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(d, <String, String>{}),
              child: Text(bi('Clear', 'مسح الفلاتر')),
            ),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                f.removeWhere((k, v) => v.isEmpty);
                if (!_dimensions.keys.any(f.containsKey)) f.remove('measure');
                Navigator.pop(d, f);
              },
              child: Text(bi('Apply', 'تطبيق')),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      filters = chosen;
      await load(reset: true);
    }
  }

  Future<void> recordTools(Data row) async {
    final request = requestFor(row);
    final files = (row['files'] as List? ?? []);
    final p = row['payload'] as Data;
    int historyPage = 0;
    Future<Data?> requestHistory() => request('history', {
      'id': row['id'],
      'offset': historyPage * registerPageSize,
    });
    var history = requestHistory();
    bool saving = false;
    String warning = '';
    final changed = await showWorkspaceDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, change) {
          Future<void> file(String category, bool upload) async {
            if (saving) return;
            change(() {
              saving = true;
              warning = '';
            });
            try {
              final input = {'id': row['id'], 'category': category};
              if (upload) {
                final pick = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: [
                    if (category != 'photo') 'pdf',
                    'png',
                    'jpg',
                    'jpeg',
                  ],
                  withData: true,
                );
                if (pick == null) return;
                if (pick.files.single.size > 2097152) {
                  warning = 'الحد الأقصى للملف 2 MB';
                  return;
                }
                final result = await request('attach', {
                  ...input,
                  'version': row['version'],
                  'data': base64Encode(pick.files.single.bytes!),
                });
                if (result?['saved'] != true) throw StateError('upload');
                if (d.mounted) Navigator.pop(d, true);
              } else {
                final result = await request('document', input);
                final bytes = base64Decode(
                  (result!['data'] as String).replaceAll(RegExp(r'\s'), ''),
                );
                await saveCatalogFile(
                  'AgroNova-${row['id']}-$category.${result['extension']}',
                  bytes,
                );
              }
            } catch (_) {
              warning = bi(
                'Check file and refresh record',
                'راجع الملف وحدّث السجل ثم حاول مرة أخرى.',
              );
            } finally {
              if (d.mounted) change(() => saving = false);
            }
          }

          return PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: PopupHeading(
                title: catalogName(p, asset),
                translateTitle: false,
                onClose: saving ? null : () => Navigator.pop(d),
              ),
              content: SizedBox(
                width: 540,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        bi(
                          'Private documents · 2 MB per file',
                          'المرفقات الخاصة · 2 MB لكل ملف',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final e in {
                        'photo': 'صورة',
                        'invoice': 'فاتورة',
                        'ownership': 'ملكية',
                        'warranty': 'ضمان',
                      }.entries)
                        Row(
                          children: [
                            Expanded(child: Text(e.value)),
                            if (files.contains(e.key))
                              TextButton(
                                onPressed: saving
                                    ? null
                                    : () => file(e.key, false),
                                child: const Text('تنزيل'),
                              ),
                            OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => file(e.key, true),
                              icon: const Icon(Icons.upload_file, size: 17),
                              label: Text(
                                files.contains(e.key) ? 'استبدال' : 'رفع',
                              ),
                            ),
                          ],
                        ),
                      if (saving) const LinearProgressIndicator(),
                      if (warning != '')
                        Text(
                          warning,
                          style: TextStyle(
                            color: Theme.of(d).colorScheme.error,
                          ),
                        ),
                      const Divider(),
                      Text(
                        bi('Change history', 'سجل التعديلات'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      FutureBuilder<Data?>(
                        key: ValueKey(historyPage),
                        future: history,
                        builder: (_, s) {
                          if (s.hasError) return const Text('تعذّر عرض السجل');
                          if (!s.hasData) {
                            return const LinearProgressIndicator();
                          }
                          return Column(
                            children: [
                              for (final h in (s.data?['rows'] as List? ?? []))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    [
                                      h['author'],
                                      h['saved_at']
                                          ?.toString()
                                          .split('.')
                                          .first
                                          .replaceFirst('T', ' '),
                                    ].whereType<String>().join(' · '),
                                  ),
                                  subtitle: Text(
                                    [
                                      for (final k in [
                                        'location',
                                        'department',
                                        'room',
                                        'employee',
                                        'condition',
                                        'units',
                                      ])
                                        if ((h[k] ?? '') != '') h[k],
                                      for (final l
                                          in (h['purchases'] as List? ?? []))
                                        '${l['supplier'] ?? ''} · ${l['price'] ?? '—'} ${l['currency']} × ${l['quantity']}',
                                    ].join(' · '),
                                  ),
                                ),
                              WorkspacePager(
                                page: historyPage,
                                hasNext: s.data?['more'] == true,
                                onChanged: (page) => change(() {
                                  historyPage = page;
                                  history = requestHistory();
                                }),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (changed == true && mounted) {
      showFeedback(context, bi('File saved', 'تم حفظ المرفق'));
      await load();
    }
  }

  Future<void> breakdown() async {
    if (exporting) return;
    toggleExport(true);
    try {
      final matched = await fetchCatalogExport(widget.request, asset, criteria);
      if (!mounted) return;
      final groups = <String, num>{};
      for (final row in matched) {
        final p = row['payload'];
        final group = asset
            ? [
                for (final k in [
                  'location',
                  'building',
                  'department',
                  'room',
                  'employee',
                  'condition',
                ])
                  (p[k] ?? '') == '' ? '—' : p[k],
              ].join(' · ')
            : p['uom'] as String;
        groups[group] = (groups[group] ?? 0) + (row['quantity'] ?? 0);
      }
      final costs = <String, BigInt>{};
      var unknown = 0, unlinked = 0;
      for (final row in matched) {
        if (asset && row['linked'] != true) unlinked++;
        final lines = (row['purchases'] as List? ?? []);
        if (lines.isEmpty) unknown++;
        for (final l in lines) {
          if (!matchesPurchase(l, filters)) continue;
          final amount = _purchaseTotal(l['price'] ?? '', l['quantity'] ?? '');
          if (amount == '') {
            unknown++;
            continue;
          }
          final group = '${l['supplier'] ?? '—'} · ${l['currency']}';
          costs[group] =
              (costs[group] ?? BigInt.zero) +
              BigInt.parse(amount.replaceAll('.', ''));
        }
      }
      await showWorkspaceDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 18,
          ),
          title: PopupHeading(
            title: bi('Results summary', 'ملخص النتائج'),
            onClose: () => Navigator.pop(d),
          ),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    asset
                        ? 'الموقع · المبنى · الإدارة · الغرفة · العهدة · الحالة'
                        : 'الرصيد حسب وحدة القياس',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final e in groups.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.key),
                      trailing: Text(e.value.toString()),
                    ),
                  if (widget.manager) ...[
                    const Divider(),
                    const Text(
                      'المشتريات حسب المورد والعملة',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final e in costs.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.key),
                        trailing: Text(money(e.value, 2)),
                      ),
                    Text('بدون سعر مؤكد  $unknown'),
                    if (asset) Text('غير مرتبطة بدفتر الأصول  $unlinked'),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) showFeedback(context, context.errorText(e), error: true);
    } finally {
      if (mounted) toggleExport(false);
    }
  }
}

bool matchesPurchase(Map line, Map<String, String> f) {
  for (final key in ['supplier', 'lot', 'invoice']) {
    if (f.containsKey(key) && _norm(line[key] ?? '') != _norm(f[key]!)) {
      return false;
    }
  }
  final date = (line['purchaseDate'] ?? '') as String;
  if (f.containsKey('from') && date.compareTo(f['from']!) < 0) return false;
  if (f.containsKey('to') && (date == '' || date.compareTo(f['to']!) > 0)) {
    return false;
  }
  if (f.containsKey('expiry')) {
    final d = DateTime.tryParse(line['expiryDate'] ?? '');
    if (d == null || d.isAfter(DateTime.now().add(const Duration(days: 30)))) {
      return false;
    }
  }
  return true;
}
