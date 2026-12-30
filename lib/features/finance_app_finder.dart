part of 'finance.dart';

typedef _AppResult = (String, String, HomeTask);

class _AppFinder extends StatefulWidget {
  const _AppFinder(this.entries);
  final List<_AppResult> entries;
  @override
  State<_AppFinder> createState() => _AppFinderState();
}

class _AppFinderState extends State<_AppFinder> {
  String query = '';

  String normalize(String s) => western(s)
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll(RegExp('[\u064b-\u065fـ]'), '');

  @override
  Widget build(BuildContext context) {
    final words = normalize(query).trim().split(RegExp(r'\s+'));
    final hits = widget.entries.where((row) {
      final label = normalize(
        '${row.$1} ${row.$2} ${ui(row.$3.label)} ${row.$3.label}',
      );
      final keywords = row.$1 == 'FA' && row.$3.label == _assetRegisterLabel
          ? '$label ${normalize(companyAssetKeywords)}'
          : label;
      return words.every(keywords.contains);
    }).toList();
    void choose(_AppResult hit) => Navigator.pop(context, hit);
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 610, maxHeight: 610),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PopupHeading(
                title: bi('Find an app or action', 'البحث عن تطبيق أو إجراء'),
                onClose: () => Navigator.pop(context),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('app-search-input'),
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  labelText: bi('Search', 'بحث'),
                ),
                onChanged: (s) => setState(() => query = s),
                onSubmitted: (_) {
                  if (hits.isNotEmpty) choose(hits.first);
                },
              ),
              const SizedBox(height: 12),
              Expanded(
                child: hits.isEmpty
                    ? Center(
                        child: Text(
                          bi('No matching tasks', 'لا توجد مهام مطابقة'),
                        ),
                      )
                    : ListView.separated(
                        key: ValueKey(query),
                        itemCount: hits.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final row = hits[index];
                          return WorkspaceOption(
                            label: ui(row.$3.label),
                            icon: row.$3.icon,
                            detail: Text(
                              row.$2,
                              style: const TextStyle(color: mutedInk),
                            ),
                            onPressed: () => choose(row),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
