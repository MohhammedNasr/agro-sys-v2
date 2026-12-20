part of 'projects.dart';

Future<String?> _calendar(
  BuildContext context,
  String title,
  String day,
) async {
  final start = DateTime(1900), end = DateTime(2999, 12, 31);
  final date = DateTime.tryParse(western(day));
  final picked = await showWorkspaceDialog<DateTime>(
    context: context,
    useRootNavigator: false,
    builder: (_) => WorkspaceDateDialog(
      title: title,
      firstDate: start,
      lastDate: end,
      initialDate: date != null && !date.isBefore(start) && !date.isAfter(end)
          ? date
          : null,
    ),
  );
  return picked == null ? null : dayKey(picked);
}

Future<String?> _choose(
  BuildContext context,
  String title,
  Map<String, String> options,
  String current,
) async {
  final picked = await _pick(context, title, options, {current});
  return picked?.firstOrNull;
}

Future<Set<String>?> _pick(
  BuildContext context,
  String title,
  Map<String, String> options,
  Set<String> selected, {
  bool multiple = false,
}) {
  int page = 0;
  const limit = 20;
  String search = '';
  final picked = {...selected};
  return showWorkspaceDialog<Set<String>>(
    context: context,
    useRootNavigator: false,
    builder: (dialog) => StatefulBuilder(
      builder: (ctx, update) {
        final result = options.entries
            .where((item) => contractSearchKey(item.value).contains(search))
            .toList();
        void close() => Navigator.pop(dialog);
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 650),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(title: title, onClose: close),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: bi('Search', 'بحث'),
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (value) => update(() {
                      search = contractSearchKey(value.trim());
                      page = 0;
                    }),
                    onSubmitted: (_) {
                      if (!multiple && result.isNotEmpty) {
                        Navigator.pop(dialog, {result.first.key});
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      key: ValueKey((search, page)),
                      children: [
                        if (result.isEmpty)
                          Text(
                            bi('No available results.', 'لا توجد نتائج متاحة.'),
                          ),
                        for (final option
                            in result.skip(page * limit).take(limit))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: WorkspaceOption(
                              key: ValueKey('project-option-${option.key}'),
                              label: option.value,
                              selected: picked.contains(option.key),
                              onPressed: () {
                                if (!multiple) {
                                  Navigator.pop(dialog, {option.key});
                                } else {
                                  update(() {
                                    if (!picked.remove(option.key)) {
                                      picked.add(option.key);
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  WorkspacePager(
                    page: page,
                    hasNext: (page + 1) * limit < result.length,
                    totalPages: (result.length / limit).ceil(),
                    onChanged: (p) => update(() => page = p),
                  ),
                  if (multiple)
                    ActionFooter(
                      actions: [
                        Text(
                          bi(
                            '${picked.length} selected',
                            'المحدد ${picked.length}',
                          ),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialog, picked),
                          child: Text(bi('Apply', 'تطبيق')),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

extension _EditorFields on _ProjectEditorState {
  Widget input(
    String key,
    String label, {
    bool required = true,
    int max = 160,
    bool numeric = false,
    bool grouped = false,
    bool date = false,
    bool code = false,
    bool focus = false,
    bool live = false,
  }) {
    final controller = controllers.putIfAbsent(
      key,
      () => TextEditingController(
        text: grouped ? GroupedAmount.display(value(key)) : value(key),
      ),
    );
    return SizedBox(
      width: max > 160 ? 560 : 298,
      child: TextFormField(
        key: ValueKey('project-field-$key'),
        controller: controller,
        inputFormatters: grouped ? const [GroupedAmount()] : null,
        autofocus: focus,
        maxLength: max,
        minLines: max > 160 ? 2 : 1,
        maxLines: max > 160 ? 5 : 1,
        textDirection: numeric || code || date ? TextDirection.ltr : null,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : null,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          counterText: '',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: date ? 'YYYY-MM-DD' : null,
          errorMaxLines: 3,
          suffixIcon: date
              ? IconButton.outlined(
                  tooltip: bi('Choose date', 'اختر التاريخ'),
                  icon: const Icon(Icons.calendar_today_outlined),
                  onPressed: () async {
                    final day = await _calendar(context, label, value(key));
                    if (day != null && mounted) {
                      controller.text = day;
                      change(() => fields[key] = day);
                    }
                  },
                )
              : null,
        ),
        validator: (s) {
          final raw = s?.trim() ?? '';
          if (raw.isEmpty) return required ? bi('Required', 'مطلوب') : null;
          final v = grouped ? GroupedAmount.raw(raw) : western(raw);
          if (grouped) {
            try {
              if (minor(v, host.scale) > BigInt.zero) return null;
            } on FormatException {
              // Report ledger precision next to the amount before submission.
            }
            return bi(
              'Enter a positive amount with up to ${host.scale} decimal places.',
              'أدخل مبلغًا موجبًا بحد أقصى ${host.scale} منازل عشرية.',
            );
          }
          if (date) {
            final day = DateTime.tryParse(v);
            if (day == null ||
                day.year < 1900 ||
                day.year > 2999 ||
                dayKey(day) != v) {
              return bi('Use YYYY-MM-DD', 'استخدم YYYY-MM-DD');
            }
            if (key == 'end_date' && v.compareTo(value('start_date')) < 0) {
              return bi('End precedes start', 'تاريخ الانتهاء يسبق البدء');
            }
          }
          if (numeric &&
              (!RegExp(r'^\d+(\.\d{1,6})?$').hasMatch(v) ||
                  num.parse(v) <= 0)) {
            return bi(
              'Enter a positive number, up to six decimals.',
              'أدخل عدداً موجباً حتى ست منازل عشرية.',
            );
          }
          return null;
        },
        onChanged: (v) {
          final initialChange = !dirty;
          dirty = true;
          fields[key] = grouped
              ? GroupedAmount.raw(v)
              : date || numeric
              ? western(v)
              : v.trim();
          if (initialChange || live || date) redraw();
        },
      ),
    );
  }

  Widget select(
    String key,
    String label,
    Map<String, String> options, {
    bool optional = false,
    VoidCallback? after,
    String? empty,
  }) {
    final display = options[value(key)];
    return SizedBox(
      width: 298,
      child: OutlinedButton(
        key: ValueKey('project-field-$key'),
        style: OutlinedButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.all(12),
        ),
        onPressed: () async {
          final next = await _choose(context, label, {
            if (optional) '': empty ?? bi('None', 'بدون'),
            ...options,
          }, value(key));
          if (next != null && mounted && next != value(key)) {
            change(() {
              if (next.isEmpty) {
                fields.remove(key);
              } else {
                fields[key] = next;
              }
              after?.call();
            });
          }
        },
        child: Row(
          children: [
            Expanded(
              child: RecordValue(
                label: optional ? label : '$label *',
                value: display ?? empty ?? bi('Choose', 'اختر'),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.expand_more),
          ],
        ),
      ),
    );
  }

  Widget person(String key, {bool manager = true}) => select(key, _label(key), {
    for (final e in host.rows('employees'))
      if (!manager || ['admin', 'manager'].contains(e['role']))
        _str(e['id']): e['name'],
  });

  List<Widget> get dates => [
    for (final k in ['start_date', 'end_date'])
      input(k, _label(k), date: true, max: 10),
  ];
}
