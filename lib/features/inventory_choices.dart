part of 'finance.dart';

String _cleanChoice(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ');
String _choiceKey(String value) => _cleanChoice(value).toLowerCase();

// The authorized catalog is shared across warehouses in the legal entity.
// Remember explicit additions on this device even if the item form is cancelled.
class _StockChoice extends StatefulWidget {
  const _StockChoice({
    required super.key,
    required this.fieldKey,
    required this.catalog,
    required this.storageKey,
    required this.initial,
    required this.label,
    required this.limit,
    required this.onChanged,
  });

  final Key fieldKey;
  final Map<String, String> catalog;
  final String? storageKey;
  final String initial, label;
  final int limit;
  final ValueChanged<String?> onChanged;

  @override
  State<_StockChoice> createState() => _StockChoiceState();
}

class _StockChoiceState extends State<_StockChoice> {
  final focus = FocusNode();
  final firstChoice = FocusNode();
  late final text = TextEditingController(text: widget.initial);
  final local = <String, String>{};
  bool expanded = false, filter = false, storageError = false;
  Map<String, String> get choices => {...local, ...widget.catalog};
  String get typed => _cleanChoice(text.text);
  String? get match {
    final key = _choiceKey(text.text);
    return widget.catalog[key] ?? local[key];
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final key = widget.storageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final saved = prefs.getStringList(key) ?? [];
      setState(() {
        for (final value in saved) {
          if (value.trim().isNotEmpty && value.length <= widget.limit) {
            local[_choiceKey(value)] = _cleanChoice(value);
          }
        }
      });
      if (match != null) widget.onChanged(match);
    } catch (_) {
      // The user's saved item catalog is still available.
      if (mounted) setState(() => storageError = true);
    }
  }

  void select(String value) {
    text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    widget.onChanged(value);
    setState(() => expanded = false);
  }

  Future<void> add() async {
    final value = typed;
    if (value.isEmpty || match != null) return;
    local[_choiceKey(value)] = value;
    select(value);
    final key = widget.storageKey;
    if (key == null) {
      setState(() => storageError = true);
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setStringList(key, local.values.toList());
      if (mounted) setState(() => storageError = !saved);
    } catch (_) {
      if (mounted) setState(() => storageError = true);
    }
  }

  void open() {
    focus.requestFocus();
    text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.length,
    );
    setState(() {
      filter = false;
      expanded = true;
    });
  }

  @override
  void dispose() {
    firstChoice.dispose();
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = filter ? _choiceKey(typed) : '';
    final results = choices.entries.where((e) => e.key.contains(query)).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final canAdd = typed.isNotEmpty && match == null;
    final hint = bi(
      'Select a match or press + to add this value.',
      'اختر من القائمة أو اضغط + لإضافة القيمة.',
    );
    return TextFieldTapRegion(
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (inside) {
          if (!inside && expanded) setState(() => expanded = false);
          if (!inside && match != null && text.text != match) select(match!);
        },
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape && expanded) {
            setState(() => expanded = false);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
              focus.hasFocus) {
            if (!expanded) {
              open();
            } else if (results.isNotEmpty) {
              firstChoice.requestFocus();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: widget.fieldKey,
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              controller: text,
              focusNode: focus,
              maxLength: widget.limit,
              decoration: InputDecoration(
                labelText: '${widget.label} *',
                counterText: '',
                helperMaxLines: 3,
                errorMaxLines: 2,
                hintText: bi('Search or add', 'ابحث أو أضف'),
                helperText: canAdd
                    ? hint
                    : storageError
                    ? bi(
                        'Save the item to keep this choice.',
                        'احفظ الصنف للاحتفاظ بهذا الاختيار.',
                      )
                    : null,
                suffixIcon: canAdd
                    ? IconButton.filled(
                        tooltip: bi('Add “$typed”', 'إضافة «$typed»'),
                        onPressed: add,
                        icon: const Icon(Icons.add),
                      )
                    : IconButton(
                        tooltip: bi('Show choices', 'عرض الخيارات'),
                        icon: Icon(
                          expanded
                              ? Icons.arrow_drop_up
                              : Icons.arrow_drop_down,
                        ),
                        onPressed: expanded
                            ? () => setState(() => expanded = false)
                            : open,
                      ),
              ),
              onTap: () {
                if (!expanded) open();
              },
              onChanged: (_) {
                widget.onChanged(match);
                setState(() {
                  filter = true;
                  expanded = true;
                });
              },
              onFieldSubmitted: (_) {
                if (match != null) {
                  select(match!);
                }
              },
              validator: (_) => typed.isEmpty
                  ? bi('Required', 'مطلوب')
                  : match == null
                  ? hint
                  : null,
            ),
            if (expanded && results.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView.separated(
                  primary: false,
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 4),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 3),
                  itemBuilder: (_, i) {
                    final value = results[i].value;
                    return WorkspaceOption(
                      focusNode: i == 0 ? firstChoice : null,
                      label: value,
                      selected: value == match,
                      onPressed: () => select(value),
                    );
                  },
                ),
              )
            else if (expanded && typed.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  bi(
                    'Type a name, then press + to add it.',
                    'اكتب الاسم ثم اضغط + لإضافته.',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
