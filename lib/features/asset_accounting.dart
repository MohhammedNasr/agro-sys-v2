part of 'finance.dart';

/// Physical recording never depends on the ledger being configured. Resolve
/// the ledger only when an authorized employee asks for accounting work.
extension _AssetWorkspace on _FinancePageState {
  Future<bool> _accountingAvailable() async {
    if (!_hasAssetRegister || busy) return false;
    if (!loaded || setup == null || error.isNotEmpty) await _run(_load);
    if (!mounted || widget.webPath != PageLinks.assets) return false;
    if (error.isEmpty && setup != null) return true;
    showFeedback(
      context,
      error.isNotEmpty
          ? ui(error)
          : bi(
              'Set up the ledger in Settings before completing accounting.',
              'أكمل إعداد الدفتر في الإعدادات أولًا. بيانات الأصل محفوظة.',
            ),
    );
    return false;
  }

  Future<void> _assetTools() async {
    String? group;
    final tool = await showWorkspaceDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final daily = bi('Movements and repairs', 'الحركات والإصلاحات');
          final setup = bi('Books and categories', 'الدفاتر والفئات');
          final options = switch (group) {
            'movements' => const {
              'move': Icons.swap_horiz,
              'adjust': Icons.tune,
              'disposal': Icons.remove_circle_outline,
              'event': Icons.history_outlined,
              'repairs': Icons.build_outlined,
            },
            'setup' => const {
              'book': Icons.menu_book_outlined,
              'category': Icons.category_outlined,
            },
            _ => const {
              'asset': Icons.pending_actions_outlined,
              'inquiry': Icons.fact_check_outlined,
              'depreciation': Icons.trending_down,
              'movements': Icons.swap_horiz,
              'setup': Icons.settings_outlined,
            },
          };
          String label(String key) => switch (key) {
            'movements' => daily,
            'setup' => setup,
            _ => opLabel(key),
          };
          void back() => update(() => group = null);
          return PopScope(
            canPop: group == null,
            onPopInvokedWithResult: (popped, _) {
              if (!popped) back();
            },
            child: Dialog(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PopupHeading(
                        title: group == null
                            ? bi('Accounting tools', 'أدوات المحاسبة')
                            : label(group!),
                        onClose: () => Navigator.pop(ctx),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (group != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: OutlinedButton.icon(
                                      onPressed: back,
                                      icon: const Icon(
                                        Icons.arrow_back_rounded,
                                        size: 17,
                                      ),
                                      label: Text(bi('Back', 'رجوع')),
                                    ),
                                  ),
                                ),
                              for (final e in options.entries) ...[
                                if (e.key == 'movements')
                                  const Padding(
                                    padding: EdgeInsets.only(top: 12),
                                    child: Divider(height: 1),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: WorkspaceOption(
                                    key: ValueKey('asset-tool-${e.key}'),
                                    icon: e.value,
                                    label: label(e.key),
                                    onPressed: () =>
                                        e.key == 'movements' || e.key == 'setup'
                                        ? update(() => group = e.key)
                                        : Navigator.pop(ctx, e.key),
                                  ),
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
        },
      ),
    );
    if (tool == null || !mounted || !await _accountingAvailable()) return;
    _openAssetTool(tool);
  }

  void _openAssetTool(String tool) {
    module = 'FA';
    _fromProcurement = false;
    operations(tool);
  }

  Future<bool> _assetAccounting(Data row) async {
    if (!await _accountingAvailable() || !mounted) return false;
    final result = await showWorkspaceDialog<String>(
      context: context,
      builder: (_) => _Operations(host: this, assetRow: row),
    );
    if (!mounted) return false;
    if (result == 'saved') {
      showFeedback(
        context,
        bi('Accounting details saved', 'تم حفظ بيانات المحاسبة'),
      );
      return true;
    }
    if (result == 'category' || result == 'book') _openAssetTool(result!);
    return false;
  }
}

/// Use the same draft editor and ledger validation as the posting workflow.
/// A new extension is written only on Save, identified by the physical
/// record ID and version. Never match an existing asset by name or amount.
extension _AssetAccounting on _OperationsState {
  void openAccounting() {
    final row = widget.assetRow!;
    final id = row['financeId'];
    if (id != null) {
      final record = rows('asset').where((r) => r['id'] == id).firstOrNull;
      if (record == null ||
          (row['financeOnly'] != true && record['catalogId'] != row['id']) ||
          record['version'] != row['financeVersion'] ||
          (record['catalogVersion'] != null &&
              record['catalogVersion'] != row['version'])) {
        throw FormatException(
          bi(
            'This asset has changed. Refresh the register and open it again.',
            'تم تعديل الأصل. حدّث السجل وافتح الأصل مرة أخرى.',
          ),
        );
      }
      scopeTo(record['body']['book']);
      edit(_queues.contains(record['state']) ? 'prepare' : 'details', record);
      return;
    }
    // Multiple books require a deliberate choice. The last book visited
    // by this user is never a safe default for another asset.
    if (availableScopes.length == 1) startDraft(availableScopes.single['code']);
  }

  void startDraft(String bookCode) {
    scopeTo(bookCode);
    final row = widget.assetRow!;
    final p = row['payload'] as Data;
    final invoices = _rows(row, 'purchases');
    final invoice = invoices.length == 1 ? invoices.single : null;
    final units = int.tryParse('${p["units"]}');
    String cost = '';
    if (invoice != null &&
        invoice['currency'] == host.currency &&
        units != null &&
        units > 0 &&
        num.tryParse('${invoice["quantity"]}') == units &&
        (invoice['price'] ?? '').toString().isNotEmpty) {
      try {
        final amount =
            minor(invoice['price'].toString(), scale) * BigInt.from(units);
        if (amount > BigInt.zero && amount.toString().length <= 15) {
          cost = '$amount';
        }
      } on FormatException {
        // Leave conversion or rounding decisions to the accountant.
      }
    }
    final category = assetCategory(p['category']);
    edit('prepare', {
      'id': row['id'],
      'version': row['version'],
      'state': 'new',
      'body': <String, dynamic>{
        'origin': 'Warehouse',
        'book': bookCode,
        'number': '',
        'serial': labelValue(p, true),
        'day': p['serviceDate'] ?? '',
        'units': p['units'].toString(),
        'category': category?['code'] ?? '',
        'life': category?['body']['life'] ?? '',
        'cost': cost,
        'residual': '',
        'supplier': invoice?['supplier'] ?? '',
        'invoice': invoice?['invoice'] ?? '',
        for (final key in [
          'description',
          'location',
          'employee',
          'tag',
          'manufacturer',
          'model',
          'comments',
        ])
          key: p[key] ?? '',
      },
    });
  }

  Widget accountingDialog() {
    final row = widget.assetRow!;
    final p = row['payload'] as Data;
    final title = bi('Accounting', 'المحاسبة');
    final books = availableScopes.toList();
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: title,
                  onClose: busy ? null : () => Navigator.pop(context),
                ),
                if (busy) const LinearProgressIndicator(),
                Expanded(
                  child: AbsorbPointer(
                    absorbing: busy,
                    child: SingleChildScrollView(
                      controller: scroll,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (error.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                error,
                                style: const TextStyle(
                                  color: _financeError,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          Text(
                            catalogName(p, true),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          _wrap([
                            RecordValue(
                              label: bi('Asset code', 'كود الأصل'),
                              value: p['number'] ?? '—',
                              identifier: true,
                            ),
                            if ((p['category'] ?? '') != '')
                              RecordValue(
                                label: bi('Classification', 'التصنيف'),
                                value: p['category'],
                              ),
                            if (p[estimatedLifeKey] != null &&
                                p[estimatedLifeKey] != '')
                              RecordValue(
                                label: bi(
                                  'Estimated years',
                                  'العمر المتوقع بالسنوات',
                                ),
                                value: p[estimatedLifeKey].toString(),
                              ),
                            RecordValue(
                              label: bi('Currency', 'العملة'),
                              value: host.currency,
                            ),
                          ]),
                          const SizedBox(height: 12),
                          if (form.isNotEmpty)
                            editor()
                          else if (!busy && error.isEmpty && books.isEmpty) ...[
                            Text(
                              bi(
                                'This asset is saved. An active book is required for accounting.',
                                'الأصل محفوظ. يلزم تفعيل دفتر لاستكمال بيانات المحاسبة.',
                              ),
                            ),
                            if (admin)
                              WorkspaceOption(
                                label: opLabel('book'),
                                icon: Icons.menu_book_outlined,
                                onPressed: () => Navigator.pop(context, 'book'),
                              ),
                          ] else if (!busy && error.isEmpty) ...[
                            Text(
                              bi(
                                'Which book should account for this asset?',
                                'اختر دفتر المحاسبة لهذا الأصل',
                              ),
                            ),
                            for (final book in books)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: WorkspaceOption(
                                  label:
                                      '${book["code"]} · ${book["body"]["description"]}',
                                  translateLabel: false,
                                  onPressed: () => startDraft(book['code']),
                                ),
                              ),
                          ],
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
}
