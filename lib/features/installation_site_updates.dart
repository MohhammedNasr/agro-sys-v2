part of 'installations.dart';

class _SiteUpdates extends StatefulWidget {
  const _SiteUpdates({required this.client, required this.contractId});

  final SupabaseClient client;
  final String contractId;

  @override
  State<_SiteUpdates> createState() => _SiteUpdatesState();
}

class _SiteUpdatesState extends State<_SiteUpdates> {
  final _form = GlobalKey<FormState>();
  final _source = TextEditingController();
  final _date = TextEditingController();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  int _saved = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _source.dispose();
    _date.dispose();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop(_saved > 0);

  Future<void> _openPivot() async {
    if (_busy || _form.currentState?.validate() != true) return;
    final code = _code.text.trim();
    final date = _iso(_parseDate(_date.text)!);
    final source = _source.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _Record? row;
      var offset = 0;
      var total = 1;
      var canEdit = false;
      while (row == null && offset < total) {
        final page = _record(
          await widget.client.rpc(
            'install_page',
            params: {
              'p_contract': widget.contractId,
              'p_search': code,
              'p_filter': 'all',
              'p_zone': null,
              'p_contractor': null,
              'p_from': null,
              'p_to': null,
              'p_offset': offset,
              'p_limit': _pageSize,
            },
          ),
        );
        if (!mounted) return;
        final rows = _records(page['rows']);
        if (rows.isEmpty) break;
        row = rows
            .where(
              (row) => _value(row['code']).toLowerCase() == code.toLowerCase(),
            )
            .firstOrNull;
        offset += rows.length;
        total = _count(page['total']);
        canEdit = page['can_edit'] == true;
      }
      if (row == null) {
        setState(() => _error = 'تعذّر العثور على هذا الكود في نقاط العقد.');
        return;
      }
      final detail = _record(
        await widget.client.rpc(
          'install_detail',
          params: {'p_contract': widget.contractId, 'p_id': row['id']},
        ),
      );
      if (!mounted) return;
      if ((detail['can_edit'] ?? canEdit) != true) {
        setState(() => _error = 'صلاحية الحساب لا تسمح بتعديل النقطة.');
        return;
      }
      final pivot = _record(detail['pivot']);
      if (pivot.isEmpty) throw StateError('Missing installation pivot.');
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _PivotEdit(
          client: widget.client,
          contractId: widget.contractId,
          pivot: pivot,
          source: source,
          eventOn: date,
        ),
      );
      if (!mounted || saved != true) return;
      setState(() {
        _saved++;
        _code.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _codeFocus.requestFocus();
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _installationError(error, 'تعذّر تحميل بيانات النقطة.');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_busy && _saved == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_busy) _close();
    },
    child: _InstallationDialog(
      title: 'تسجيل تحديثات الموقع',
      onClose: _busy ? null : _close,
      actions: [
        FilledButton(
          onPressed: _busy ? null : _openPivot,
          child: Text(ui(_busy ? 'جارٍ فتح النقطة' : 'فتح النقطة للتحديث')),
        ),
        OutlinedButton(
          onPressed: _busy ? null : _close,
          child: Text(ui('إنهاء')),
        ),
      ],
      children: [
        if (_saved > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                ui('التحديثات المحفوظة: ${_number(context, _saved)}'),
              ),
            ),
          ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              ui(error),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InstallationInput(
                field: _auditFields.first,
                controller: _source,
                required: true,
                enabled: !_busy,
                onChange: (_) {},
              ),
              _InstallationInput(
                field: _auditFields.last,
                controller: _date,
                required: true,
                enabled: !_busy,
                onChange: (_) {},
              ),
              TextFormField(
                controller: _code,
                focusNode: _codeFocus,
                enabled: !_busy,
                textDirection: TextDirection.ltr,
                decoration: _installationInput('كود النقطة (مطلوب)'),
                textInputAction: TextInputAction.search,
                onFieldSubmitted: (_) => _openPivot(),
                validator: (value) =>
                    _value(value).isEmpty ? 'أدخل كود النقطة.' : null,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
