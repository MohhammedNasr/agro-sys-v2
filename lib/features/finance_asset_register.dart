part of 'finance.dart';

const _assetViews = {
  'asset',
  'source',
  'inquiry',
  'event',
  'category',
  'book',
  ..._events,
};
typedef _AssetEdit = ({String form, Data? row, List<Data> contextRows});
typedef _AssetResult = ({String destination, String message});

/// Cursors belong to one book, view and filter combination. Keep just the
/// current page of rows. Opening a dialog does not tear down the list.
extension _AssetPages on _OperationsState {
  bool get pending => view == 'asset' || view == 'source';

  void resetAssetPage() {
    assetDebounce?.cancel();
    assetRevision++;
    searching = advanced = false;
    pageKeys = [null];
    nextPage = null;
    assetRows = [];
    filterKey++;
  }

  Future<void> loadAssetPage(List<Object?> keys) async {
    assetDebounce?.cancel();
    final rev = ++assetRevision;
    final response =
        await host.widget.request('op_list', {
              'assetView': view,
              'book': scope,
              'search': query.trim(),
              'queue': queue,
              'filters': {...filters},
              'limit': registerPageSize,
              if (keys.last != null) 'cursor': keys.last,
            })
            as Data;
    if (!mounted || rev != assetRevision) return;
    final page = (response['rows'] as List).cast<Data>();
    if (page.length > registerPageSize) throw StateError('Invalid asset page');
    if (page.isEmpty && keys.length > 1) {
      // A changed scope or removed final page must not trigger a scan back through previous pages.
      await loadAssetPage([null]);
      return;
    }
    final books = (response['books'] as List).cast<Data>();
    scopeTo(response['book'] as String);
    all = [...books, ...page.where((r) => r['kind'] != 'book')];
    assetRows = page;
    pageKeys = keys;
    nextPage = response['next'];
    searching = false;
  }

  void changeAssetPage(int index) {
    final keys = index < pageKeys.length
        ? pageKeys.take(index + 1).toList()
        : [...pageKeys, nextPage];
    run(() async {
      await loadAssetPage(keys);
      if (mounted) top();
    });
  }

  void filterAssets({bool immediately = false}) {
    assetDebounce?.cancel();
    assetRevision++;
    updateForm(() {
      searching = true;
      pageKeys = [null];
      nextPage = null;
      error = message = '';
    });
    assetDebounce = Timer(
      immediately ? Duration.zero : const Duration(milliseconds: 300),
      () async {
        final expected = assetRevision + 1;
        try {
          await loadAssetPage([null]);
        } catch (_) {
          if (!mounted || expected != assetRevision) return;
          error = bi(
            'Search failed. Refresh to retry.',
            'تعذر البحث. اضغط تحديث للمحاولة مرة تانية.',
          );
          assetRows = [];
        }
        if (mounted && expected == assetRevision) {
          updateForm(() => searching = false);
        }
      },
    );
  }

  Future<void> openAssetEditor(String action, Data? row) async {
    if (busy || searching || editorKey.currentState != null) return;
    final contextRows = [...all];
    if (const {'prepare', 'migration', 'upload', 'add'}.contains(action)) {
      await run(() async {
        final categories =
            await host.widget.request('op_list', {'assetMetadata': scope})
                as List;
        contextRows.addAll(categories.cast<Data>());
      });
      if (!mounted || error.isNotEmpty) return;
    }
    if (action == 'category' && row != null) {
      updateForm(() => lastCategoryId = row['id']);
    }
    final oldView = view;
    final result = await showWorkspaceDialog<_AssetResult>(
      context: context,
      builder: (_) => _Operations(
        key: editorKey,
        host: host,
        editorRequest: (form: action, row: row, contextRows: contextRows),
      ),
    );
    if (!mounted || view != oldView) return;
    if (result != null) {
      await run(() async {
        // Editing a pending line must return to the same filtered page.
        if (result.destination != view &&
            !(pending && result.destination == 'source')) {
          go(result.destination);
        } else if (action == 'category' && row != null && query.isNotEmpty) {
          query = row['code'];
          filterKey++;
          pageKeys = [null];
        }
        message = result.message;
        await refresh();
      });
    }
    if (mounted && action == 'category' && row != null) _restoreCategoryFocus();
  }

  Widget assetEditorDialog() {
    final title = editingCategory
        ? bi('Edit asset category', 'تعديل فئة الأصول')
        : opLabel(form);
    void close() {
      if (busy) return;
      if (migrationReview != null) {
        editMigrationInputs();
      } else if (form == 'book') {
        cancelBook();
      } else {
        Navigator.of(context).pop();
      }
    }

    return PopScope(
      canPop:
          !busy && migrationReview == null && !(form == 'book' && bookEdited),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Dialog(
        key: const ValueKey('asset-operation-editor'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(title: title, onClose: busy ? null : close),
                if (busy) const LinearProgressIndicator(),
                Flexible(
                  child: AbsorbPointer(
                    absorbing: busy,
                    child: SingleChildScrollView(
                      controller: scroll,
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (error.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  error,
                                  style: const TextStyle(
                                    color: _financeError,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          KeyedSubtree(key: ValueKey(form), child: editor()),
                        ],
                      ),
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

  List<Widget> assetPageContents() {
    final setup = view == 'book' || view == 'category';
    final filterCount = filters.length;
    return [
      if (view == 'book') bookLedger(),
      KeyedSubtree(
        key: ValueKey((view, scope, filterKey)),
        child: _wrap([
          _text(bi('Search all fields', 'بحث في كل الحقول'), query, (v) {
            query = v;
            filterAssets();
          }, width: 302),
          if (pending || view == 'book' || view == 'inquiry')
            _filter(
              bi('Status', 'الحالة'),
              queue,
              {
                '': bi('All', 'الكل'),
                for (final k
                    in pending
                        ? [..._queues, 'exception']
                        : view == 'book'
                        ? ['draft', 'active']
                        : ['posted', 'retired'])
                  k: opLabel(k),
              },
              (v) {
                queue = v;
                filterAssets(immediately: true);
              },
              width: 190,
            ),
          if (pending || view == 'inquiry')
            OutlinedButton.icon(
              onPressed: () => updateForm(() => advanced = !advanced),
              icon: Icon(advanced ? Icons.expand_less : Icons.tune, size: 18),
              label: Text(
                bi('Filters', 'تصفية') +
                    (filterCount == 0 ? '' : ' ($filterCount)'),
              ),
            ),
          if (query.isNotEmpty || queue.isNotEmpty || filters.isNotEmpty)
            button(bi('Clear search', 'مسح البحث'), () {
              query = queue = '';
              filters.clear();
              filterKey++;
              filterAssets(immediately: true);
            }),
          if (admin && setup)
            button(
              '${bi('Create', 'إنشاء')} · ${opLabel(view)}',
              () => edit(view),
              primary: true,
            ),
          if (view == 'book' && scope.isNotEmpty) link('category'),
          if (pending || view == 'inquiry') ...[
            if (!host._hasAssetRegister)
              button(opLabel('add'), () => edit('add'), primary: true),
            button(opLabel('upload'), () => edit('upload')),
            if (admin) button(opLabel('migration'), () => edit('migration')),
          ],
          if (!searching) ...batchActions(assetRows),
        ]),
      ),
      if (advanced)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: KeyedSubtree(
            key: ValueKey(filterKey),
            child: _wrap([
              for (final e in {
                'po': bi('PO number', 'رقم أمر الشراء'),
                'supplier': bi('Supplier', 'المورد'),
                'invoice': bi('Invoice number', 'رقم الفاتورة'),
                'project': bi('Project', 'المشروع'),
              }.entries)
                _text(e.value, filters[e.key] ?? '', (v) {
                  if (v.trim().isEmpty) {
                    filters.remove(e.key);
                  } else {
                    filters[e.key] = v.trim();
                  }
                  filterAssets();
                }, width: 210),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      if (searching)
        const LinearProgressIndicator()
      else if (!busy && assetRows.isEmpty && error.isEmpty)
        Container(
          decoration: workspaceCard,
          padding: const EdgeInsets.all(24),
          child: Text(
            query.isNotEmpty || queue.isNotEmpty || filters.isNotEmpty
                ? bi('No matching records.', 'لا توجد نتائج مطابقة.')
                : pending
                ? bi(
                    'No pending additions in this book.',
                    'لا توجد إضافات معلقة في الدفتر ده.',
                  )
                : _events.contains(view)
                ? bi(
                    'No posted assets in this book yet.',
                    'لم يتم ترحيل أصول في هذا الدفتر بعد.',
                  )
                : bi('No records to display.', 'لا توجد سجلات للعرض.'),
          ),
        )
      else if (assetRows.isNotEmpty) ...[
        if (pending && assetRows.any((r) => assetQueue(r) == 'exception'))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              bi(
                'Check the FA period and account segments before posting.',
                'راجع فتح فترة الأصول وتفعيل الحسابات قبل الترحيل.',
              ),
              style: const TextStyle(color: _financeWarning),
            ),
          ),
        assetTable(),
      ],
    ];
  }

  Future<void> assetJournal(int id) async {
    Data? entry;
    await run(() async {
      entry =
          await host.widget.request('op_list', {'assetJournal': id}) as Data;
    });
    if (!mounted || entry == null) return;
    final Data doc = entry!['document'];
    await showWorkspaceDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: '${bi('Journal', 'القيد')} #$id',
                  onClose: () => Navigator.pop(ctx),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _wrap([
                          RecordValue(
                            label: bi('Reference', 'المرجع'),
                            value: doc['ref'] ?? '—',
                            identifier: true,
                          ),
                          RecordValue(
                            label: bi('Posting date', 'تاريخ القيد'),
                            value: doc['day'],
                            identifier: true,
                          ),
                          RecordValue(
                            label: bi('Status', 'الحالة'),
                            value: opLabel(
                              entry!['status'] == 'final' ? 'posted' : 'draft',
                            ),
                          ),
                          RecordValue(
                            label: bi('Description', 'الوصف'),
                            value: doc['description'] ?? '—',
                          ),
                        ]),
                        const Divider(),
                        _amounts(
                          total(doc['lines'], 'dr'),
                          total(doc['lines'], 'cr'),
                          scale,
                        ),
                        for (final line in doc['lines']) ...[
                          const Divider(),
                          Text(
                            cfg['values']['2'][line['codes'][2]]?[0] ?? '—',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          _code(line['codes'].join('-')),
                          if ((line['note'] ?? '') != '') Text(line['note']),
                          _amounts(
                            BigInt.parse(line['dr']),
                            BigInt.parse(line['cr']),
                            scale,
                          ),
                        ],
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

  Future<void> showAssetSummary(Data row) async {
    final Data b = row['body'];
    await showWorkspaceDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: bi('Details', 'التفاصيل'),
                  onClose: () => Navigator.pop(ctx),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 12),
                    child: _wrap([
                      RecordValue(
                        label: bi('Reference', 'الكود'),
                        value: b['number'] ?? row['code'],
                        identifier: true,
                      ),
                      if (view == 'event')
                        RecordValue(
                          label: bi('Action', 'الحركة'),
                          value: opLabel(b['action'] ?? ''),
                        ),
                      for (final key in [
                        'description',
                        'category',
                        'unit',
                        'day',
                        'startDate',
                        'units',
                        'life',
                        'location',
                        'employee',
                        'comments',
                        'cost',
                        'accumulated',
                        'minCost',
                        'minUnits',
                        ..._bookAccounts.keys,
                      ])
                        if (b[key] != null && b[key] != '')
                          RecordValue(
                            label: switch (key) {
                              'startDate' => bi('Start date', 'تاريخ البدء'),
                              'minCost' => bi('Minimum cost', 'أقل تكلفة'),
                              'minUnits' => bi(
                                'Minimum units',
                                'أقل عدد وحدات',
                              ),
                              'unit' => bi('Business unit', 'وحدة الأعمال'),
                              'accumulated' => bi(
                                'Accumulated depreciation',
                                'مجمع الإهلاك',
                              ),
                              _ => fieldName(key),
                            },
                            value: b[key] is List
                                ? b[key].join('-')
                                : key == 'life'
                                ? assetLifeYears(b[key])
                                : [
                                    'cost',
                                    'accumulated',
                                    'minCost',
                                  ].contains(key)
                                ? fmt(b[key])
                                : b[key].toString(),
                          ),
                      if (row['journal_id'] != null)
                        RecordValue(
                          label: bi('Journal', 'القيد'),
                          value:
                              '#${row['journal_id']} · ${opLabel(row['journal_status'] == 'final' ? 'posted' : 'draft')}',
                        ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget assetActions(Data r) {
    final Data b = r['body'];
    if (view == 'category') {
      if (!admin) {
        return button(bi('Details', 'التفاصيل'), () => showAssetSummary(r));
      }
      return OutlinedButton(
        focusNode: lastCategoryId != null && lastCategoryId == r['id']
            ? categoryEditButton
            : null,
        onPressed: r['state'] == 'active' && !busy
            ? () => edit('category', r)
            : null,
        child: Text(bi('Edit', 'تعديل')),
      );
    }
    if (view == 'book' || view == 'event') {
      if (admin && r['kind'] == 'book_draft' && r['state'] == 'draft') {
        return button(bi('Edit draft', 'تعديل المسودة'), () => edit('book', r));
      }
      return _wrap([
        button(bi('Details', 'التفاصيل'), () => showAssetSummary(r)),
        if (view == 'event' && r['journal_id'] != null) journal(r),
      ]);
    }
    if (pending) {
      if (assetQueue(r) == 'ready' && admin) {
        return button(
          opLabel('post'),
          () => submit(
            'post',
            row: r,
            body: {},
            after: 'inquiry',
            warning: bi(
              'Capitalize ${b["number"]} for ${fmt(b["cost"])} ${host.currency} and create a draft FA journal?',
              'ترحيل الأصل ${b["number"]} بمبلغ ${fmt(b["cost"])} ${host.currency} وإنشاء مسودة قيد؟',
            ),
          ),
          primary: true,
        );
      }
      if (isWarehouseDraft(r)) {
        return _wrap([
          button(bi('Edit draft', 'تعديل المسودة'), () => edit('prepare', r)),
          if (admin && r['state'] != 'hold')
            button(
              bi('Migrate draft', 'ترحيل المسودة'),
              () => edit('migration', r),
            ),
        ]);
      }
      return button(opLabel('prepare'), () => edit('prepare', r));
    }
    return _wrap([
      if (r['journal_status'] == 'draft' && admin)
        finalButton(r)
      else if (view == 'depreciation' &&
          b['months'] == int.tryParse('${b["life"]}'))
        Text(bi('Fully depreciated', 'مُهلك بالكامل'))
      else if (_events.contains(view) && admin)
        button(opLabel(view), () => edit(view, r))
      else
        button(bi('Details', 'التفاصيل'), () => edit('details', r)),
      if (b['origin'] == 'Migration')
        button(opLabel('historical_depreciation'), () => edit('details', r))
      else if (r['journal_id'] != null)
        journal(r),
    ]);
  }

  Widget assetTable() => LayoutBuilder(
    builder: (context, c) {
      final width = c.maxWidth / MediaQuery.textScalerOf(context).scale(1);
      final compact = width < 850;
      final book = view == 'book';
      final category = view == 'category';
      final history = view == 'event';
      final serial = width >= 1100 && !book && !category && !history;
      final valueLabel = category
          ? bi('Life in years', 'العمر بالسنوات')
          : book
          ? bi('Start date', 'تاريخ البدء')
          : history
          ? bi('Date', 'التاريخ')
          : '${bi('Cost', 'التكلفة')} (${host.currency})';
      final codeLabel = book || category
          ? bi('Code', 'الكود')
          : bi('Asset number', 'رقم الأصل');
      final statusLabel = history
          ? bi('Transaction', 'الحركة')
          : bi('Status', 'الحالة');
      final titleLabel = book || category
          ? bi('Description', 'الوصف')
          : bi('Asset', 'الأصل');
      Widget columns(List<Widget> children) => Row(
        children: [
          for (final (i, child) in children.indexed)
            Expanded(
              flex: [14, 22, if (serial) 16, 12, 13, 25][i],
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: child,
              ),
            ),
        ],
      );
      Widget line(Data r) {
        final Data b = r['body'];
        final number = '${b["number"] ?? r["code"] ?? ""}';
        final label = (b['description'] ?? '').toString().trim();
        final name = label.isNotEmpty
            ? label
            : history
            ? opLabel(b['action'] ?? '')
            : bi('Details', 'التفاصيل');
        final state = history
            ? opLabel(b['action'] ?? '')
            : opLabel(r['kind'] == 'asset' ? assetQueue(r) : r['state']);
        final price = category
            ? assetLifeYears(b['life'])
            : book
            ? (b['startDate'] ?? '—')
            : history
            ? (b['day'] ?? '—')
            : fmt(b['cost']);
        final action = assetActions(r);
        final title = Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: ValueKey('open-asset-${r['id']}'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 5),
              minimumSize: const Size(40, 40),
              alignment: AlignmentDirectional.centerStart,
              backgroundColor: Colors.transparent,
              side: BorderSide.none,
            ),
            onPressed: () {
              if (book || category || history) {
                showAssetSummary(r);
              } else {
                edit(pending ? 'prepare' : 'details', r);
              }
            },
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: financeOliveDark,
                decoration: TextDecoration.underline,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
        final status = Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const ['hold', 'exception'].contains(r['state'])
                  ? const Color(0xfffff3d9)
                  : financeSoft,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              state,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    _wrap([
                      RecordValue(
                        label: codeLabel,
                        value: number,
                        identifier: true,
                      ),
                      if ((b['serial'] ?? '') != '')
                        RecordValue(
                          label: bi('Serial number', 'الرقم المسلسل'),
                          value: b['serial'],
                          identifier: true,
                        ),
                      RecordValue(
                        label: valueLabel,
                        value: price,
                        identifier: true,
                      ),
                      status,
                    ]),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: action,
                    ),
                  ],
                )
              : columns([
                  Text(
                    number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                  ),
                  title,
                  if (serial)
                    Text(
                      b['serial'] ?? '—',
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                    ),
                  Text(
                    price,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                  ),
                  status,
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: action,
                  ),
                ]),
        );
      }

      return Container(
        decoration: workspaceCard,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              Container(
                color: financeSoft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontSize: 14,
                  ),
                  child: columns([
                    Text(codeLabel, textAlign: TextAlign.center),
                    Text(titleLabel),
                    if (serial)
                      Text(
                        bi('Serial number', 'الرقم المسلسل'),
                        textAlign: TextAlign.center,
                      ),
                    Text(valueLabel, textAlign: TextAlign.center),
                    Text(statusLabel),
                    Text(bi('Actions', 'الإجراءات')),
                  ]),
                ),
              ),
            for (final (i, row) in assetRows.indexed) ...[
              if (i != 0) const Divider(height: 1),
              line(row),
            ],
          ],
        ),
      );
    },
  );
}
