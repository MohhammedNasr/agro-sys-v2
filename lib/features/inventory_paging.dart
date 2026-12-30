part of 'finance.dart';

/// The cursor is opaque to the UI. Keep only one page of data in memory.
/// An explicit workbook export walks pages one request at a time.
typedef _InventoryFetch = Future<Data> Function(Data request);

Stream<Data> _exportPages(
  _InventoryFetch fetch,
  int store,
  String view,
) async* {
  Object? cursor;
  do {
    final response = await fetch({
      'store': store,
      'view': view,
      'limit': registerPageSize,
      'cursor': ?cursor,
    });
    final next = response['next'];
    if (response['paged'] != true ||
        (next != null &&
            (jsonEncode(next) == jsonEncode(cursor) ||
                _rows(response, view).isEmpty))) {
      throw StateError('Invalid inventory page');
    }
    yield response;
    cursor = next;
  } while (cursor != null);
}

class _InventoryPicker extends StatefulWidget {
  const _InventoryPicker({
    required this.fetch,
    required this.title,
    required this.request,
    required this.field,
    required this.label,
    this.emptyLabel,
  });
  final _InventoryFetch fetch;
  final String title, field;
  final String? emptyLabel;
  final Data request;
  final String Function(Data) label;
  @override
  State<_InventoryPicker> createState() => _InventoryPickerState();
}

class _InventoryPickerState extends State<_InventoryPicker> {
  final _search = TextEditingController();
  List<Object?> _pages = [null];
  Object? _next;
  List<Data> _options = [];
  bool _busy = true;
  String? _error;
  Timer? _timer;
  int _version = 0;
  @override
  void initState() {
    super.initState();
    _load([null]);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(List<Object?> target) async {
    _timer?.cancel();
    final version = ++_version;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await widget.fetch({
        ...widget.request,
        'limit': registerPageSize,
        'search': _search.text.trim(),
        'cursor': ?target.last,
      });
      if (!mounted || version != _version) return;
      setState(() {
        _pages = target;
        _options = _rows(response, widget.field);
        _next = response['next'];
        _busy = false;
      });
    } catch (e) {
      if (mounted && version == _version)
        setState(() {
          _error = _stockError(e);
          _busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PopupHeading(
      title: widget.title,
      onClose: () => Navigator.pop(context),
    ),
    insetPadding: const EdgeInsets.all(12),
    content: SizedBox(
      width: 470,
      height: 470,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            autofocus: true,
            maxLength: 160,
            decoration: InputDecoration(
              counterText: '',
              labelText: bi('Search', 'بحث'),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (_) {
              _timer?.cancel();
              ++_version;
              setState(() => _busy = true);
              _timer = Timer(
                const Duration(milliseconds: 300),
                () => _load([null]),
              );
            },
            onSubmitted: (_) => _load([null]),
          ),
          SizedBox(
            height: 3,
            child: _busy ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: _error != null
                ? Center(
                    child: OutlinedButton(
                      onPressed: () => _load([null]),
                      child: Text(_error!),
                    ),
                  )
                : _options.isEmpty && !_busy
                ? Center(
                    child: Text(
                      widget.emptyLabel ??
                          bi('No matching options', 'لا توجد نتائج مطابقة'),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey(_pages),
                    itemCount: _options.length,
                    itemBuilder: (ctx, index) {
                      final row = _options[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: WorkspaceOption(
                          label: widget.label(row),
                          translateLabel: false,
                          onPressed: _busy
                              ? null
                              : () => Navigator.pop(context, row),
                        ),
                      );
                    },
                  ),
          ),
          Center(
            child: WorkspacePager(
              page: _pages.length - 1,
              hasNext: _next != null,
              enabled: !_busy,
              onChanged: (p) => _load(
                p < _pages.length
                    ? _pages.sublist(0, p + 1)
                    : [..._pages, _next],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
