import 'package:flutter/material.dart';
import '../core/design.dart';
import '../core/finance.dart' show Data;
import '../l10n/l10n.dart';

String get assetInboxLabel => bi('Warehouse assets', 'أصول المخزن');

class AssetInbox extends StatefulWidget {
  const AssetInbox({super.key, required this.request, required this.book});
  final Future<dynamic> Function(String, Data) request;
  final String book;
  @override
  State<AssetInbox> createState() => _AssetInboxState();
}

class _AssetInboxState extends State<AssetInbox> {
  final cursors = <int?>[null];
  List<Data> rows = [];
  bool busy = false, direct = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({String? action, int? id}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (action != null) {
        await widget.request('inbox_$action', {
          'id': id,
          'version': rows.firstWhere((r) => r['id'] == id)['version'] ?? 1,
          if (action == 'accept' || action == 'link') 'book': widget.book,
        });
        if (!mounted) return;
        showFeedback(
          context,
          action == 'accept' || action == 'link'
              ? bi('Sent to new additions', 'تم النقل إلى الإضافات الجديدة')
              : bi('Submission declined', 'تم رفض الطلب'),
        );
      }
      while (mounted) {
        final result =
            (await widget.request(direct ? 'inbox_unlinked' : 'inbox_list', {
                      if (cursors.last != null) 'before': cursors.last,
                    })
                    as List)
                .cast<Data>();
        if (!mounted) return;
        if (result.isEmpty && cursors.length > 1) {
          cursors.removeLast();
          continue;
        }
        rows = result;
        break;
      }
    } catch (e) {
      if (mounted) error = context.errorText(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decline(Data row) async {
    final yes = await showWorkspaceDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: PopupHeading(
          title: bi('Decline asset?', 'رفض طلب الأصل؟'),
          onClose: () => Navigator.pop(d),
        ),
        content: Text(row['payload']['description']),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(d),
            child: Text(bi('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(bi('Decline', 'رفض')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await load(action: 'dismiss', id: row['id']);
  }

  Widget details(Data row) {
    final b = row['payload'] as Map;
    final labels = {
      'number': bi('Asset number', 'رقم الأصل'),
      'units': bi('Units', 'عدد الوحدات'),
      'location': bi('Location', 'الموقع'),
      'category': bi('Category', 'الفئة'),
      'serial': bi('Serial number', 'الرقم المسلسل'),
      'tag': bi('Asset tag', 'ملصق الأصل'),
      'manufacturer': bi('Manufacturer', 'الشركة المصنعة'),
      'model': bi('Model', 'الموديل'),
      'employee': bi('Custodian', 'صاحب العهدة'),
      'comments': bi('Notes', 'ملاحظات'),
    };
    return ExpansionTile(
      key: ValueKey(row['id']),
      title: Text(
        b['description'],
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        [
          b['number'],
          row['warehouse'],
          row['author'],
        ].whereType<String>().join(' · '),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.all(14),
      children: [
        for (final entry in labels.entries)
          if ((b[entry.key] ?? '') != '')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      entry.value,
                      style: const TextStyle(color: mutedInk),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      b[entry.key],
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
        for (final l in row['purchases'] as List? ?? [])
          Text(
            "${l['supplier'] ?? '—'} · ${l['price'] ?? '—'} ${l['currency']} × ${l['quantity']}",
          ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (widget.book.isNotEmpty)
              FilledButton(
                onPressed: busy
                    ? null
                    : () => load(
                        action: direct ? 'link' : 'accept',
                        id: row['id'],
                      ),
                child: Text(
                  bi('Add to book · ', 'إضافة إلى دفتر · ') + widget.book,
                ),
              ),
            if (!direct)
              OutlinedButton(
                onPressed: busy ? null : () => decline(row),
                child: Text(bi('Decline', 'رفض الطلب')),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(14),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 660, maxHeight: 660),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PopupHeading(
              title: assetInboxLabel,
              onClose: busy ? null : () => Navigator.pop(context),
            ),
            Wrap(
              spacing: 10,
              children: [
                for (final b in [true, false])
                  ChoiceChip(
                    label: Text(
                      b
                          ? bi('Link to book', 'ربط بالدفتر')
                          : bi('Submissions', 'طلبات المراجعة'),
                    ),
                    selected: b == direct,
                    onSelected: busy
                        ? null
                        : (_) {
                            direct = b;
                            rows = [];
                            cursors
                              ..clear()
                              ..add(null);
                            load();
                          },
                  ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error.isNotEmpty) ...[
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              OutlinedButton(
                onPressed: () => load(),
                child: Text(context.l10n.retry),
              ),
            ],
            if (rows.isEmpty && !busy && error.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  direct
                      ? bi('No unlinked assets', 'لا توجد أصول غير مرتبطة')
                      : bi(
                          'No assets awaiting review',
                          'لا توجد أصول بانتظار المراجعة',
                        ),
                ),
              ),
            if (rows.isNotEmpty && widget.book.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  bi(
                    'Activate an asset book to accept submissions.',
                    'فعّل دفتر أصول أولًا لقبول الطلبات.',
                  ),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [for (final row in rows.take(20)) details(row)],
                ),
              ),
            ),
            if (rows.length > 20 || cursors.length > 1)
              Wrap(
                spacing: 12,
                children: [
                  if (cursors.length > 1)
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () {
                              cursors.removeLast();
                              load();
                            },
                      child: Text(bi('Previous', 'السابق')),
                    ),
                  if (rows.length > 20)
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () {
                              cursors.add(rows[19]['id']);
                              load();
                            },
                      child: Text(bi('Next', 'التالي')),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
