part of 'installations.dart';

class _InstallationDetail extends StatefulWidget {
  const _InstallationDetail({
    required this.contractId,
    required this.client,
    required this.id,
    required this.code,
    this.initialIssueId,
    required this.canEdit,
    required this.onUpload,
    required this.onOpenDocument,
  });

  final String contractId, id, code;
  final String? initialIssueId;
  final SupabaseClient client;
  final bool canEdit;
  final InstallationDocumentUpload? onUpload;
  final InstallationDocumentOpen? onOpenDocument;

  @override
  State<_InstallationDetail> createState() => _InstallationDetailState();
}

class _InstallationDetailState extends State<_InstallationDetail> {
  _Record? _detail;
  Object? _error;
  bool _loading = false;
  bool _busy = false;
  bool _changed = false;

  _Record get _pivot => _record(_detail?['pivot']);
  bool get _canEdit => _detail?['can_edit'] as bool? ?? widget.canEdit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = _record(
        await widget.client.rpc(
          'install_detail',
          params: {'p_contract': widget.contractId, 'p_id': widget.id},
        ),
      );
      if (!mounted) return;
      if (_record(detail['pivot']).isEmpty) {
        throw StateError('Missing installation pivot.');
      }
      setState(() => _detail = detail);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _close() => Navigator.of(context).pop(_changed);

  Future<void> _openUpdate() async {
    if (_busy || !_canEdit) return;
    _busy = true;
    try {
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _PivotEdit(
          client: widget.client,
          contractId: widget.contractId,
          pivot: _pivot,
        ),
      );
      if (!mounted || saved != true) return;
      _changed = true;
      await _load();
      if (mounted) showFeedback(context, 'حُفظ تحديث النقطة.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _openIssue([_Record? issue]) async {
    if (_busy || !_canEdit) return;
    _busy = true;
    try {
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _IssueEdit(
          client: widget.client,
          contractId: widget.contractId,
          pivotId: widget.id,
          issue: issue,
        ),
      );
      if (!mounted || saved != true) return;
      _changed = true;
      await _load();
      if (mounted) showFeedback(context, 'حُفظ بند المتابعة.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _upload(bool coico) async {
    if (_busy || !_canEdit || widget.onUpload == null) return;
    setState(() => _busy = true);
    try {
      await widget.onUpload!(widget.id, widget.code, coico);
      if (!mounted) return;
      _changed = true;
      await _load();
    } catch (error) {
      if (mounted) {
        showFeedback(
          context,
          _installationError(error, 'تعذّر إرفاق المستند.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDocument(String id) async {
    if (_busy || widget.onOpenDocument == null) return;
    setState(() => _busy = true);
    try {
      await widget.onOpenDocument!(id);
    } catch (error) {
      if (mounted) {
        showFeedback(
          context,
          _installationError(error, 'تعذّر فتح المستند.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _issues() {
    final issues = _records(_detail?['issues']);
    final selectedIndex = issues.indexWhere(
      (issue) => issue['id'] == widget.initialIssueId,
    );
    if (selectedIndex > 0) issues.insert(0, issues.removeAt(selectedIndex));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_canEdit)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _loading || _busy ? null : _openIssue,
              icon: const Icon(Icons.add),
              label: Text(ui('إضافة بند متابعة')),
            ),
          ),
        if (issues.isEmpty) const EmptyNotice('لا توجد بنود متابعة.'),
        for (final issue in issues)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ui(_display(issue['title'])),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        RecordValue(
                          label: 'موعد المتابعة',
                          value: _issueDateLabel(context, issue),
                        ),
                        RecordValue(
                          label: 'الحالة',
                          value: issue['resolved'] == true
                              ? 'مغلق'
                              : _issuePriority(issue),
                        ),
                      ],
                    ),
                    if (_canEdit && issue['resolved'] != true) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _loading || _busy
                            ? null
                            : () => _openIssue(issue),
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: Text(ui('تعديل أو إغلاق')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _documents() {
    final docs = _records(_detail?['documents']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_canEdit && widget.onUpload != null)
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed:
                    !_busy && !_loading && _value(_pivot['foe_on']).isNotEmpty
                    ? () => _upload(false)
                    : null,
                icon: const Icon(Icons.attach_file),
                label: Text(ui('إرفاق محضر مستقبل مصر')),
              ),
              OutlinedButton.icon(
                onPressed: _busy || _loading ? null : () => _upload(true),
                icon: const Icon(Icons.attach_file),
                label: Text(ui('إرفاق شهادة COICO موقّعة')),
              ),
            ],
          ),
        if (_canEdit &&
            widget.onUpload != null &&
            _value(_pivot['foe_on']).isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(ui('سجّل تاريخ المحضر الموقّع لإرفاق ملفه.')),
          ),
        if (docs.isEmpty) const EmptyNotice('لا توجد مستندات مرفقة.'),
        for (final doc in docs) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RecordValue(
                label: doc['kind'] == 'coico'
                    ? 'شهادة COICO'
                    : 'محضر مستقبل مصر',
                value: _display(doc['filename']),
              ),
              if (widget.onOpenDocument != null)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _openDocument(_value(doc['id'])),
                  icon: const Icon(Icons.description_outlined),
                  label: Text(ui('فتح المستند')),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _events() {
    final history = _records(_detail?['events']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (history.isEmpty) const EmptyNotice('لا توجد تحديثات مسجلة.'),
        for (final event in history)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                RecordValue(
                  label: 'الإجراء',
                  value: _eventLabel(event['kind']),
                ),
                if (_value(event['actor_name']).isNotEmpty)
                  RecordValue(
                    label: 'سجّله',
                    value: _value(event['actor_name']),
                  ),
                RecordValue(
                  label: 'تاريخ الإدخال',
                  value: _dateLabel(context, event['created_at']),
                ),
                if (_value(event['source']).isNotEmpty)
                  RecordValue(label: 'المصدر', value: _value(event['source'])),
                if (_value(event['event_on']).isNotEmpty)
                  RecordValue(
                    label: 'تاريخ الواقعة',
                    value: _dateLabel(context, event['event_on']),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pivot = _pivot;
    final data = _record(pivot['data']);
    final rawDates = _record(data['date_review']);
    final unresolvedDates = _updateFields
        .where(
          (field) =>
              field.type == _FieldType.date &&
              _fieldValue(pivot, field.key) == null &&
              rawDates.containsKey(field.key),
        )
        .toList();
    final handoverInProgress =
        _value(_record(data['raw'])['Q']).toLowerCase() == 'inprogress';
    return PopScope<bool>(
      canPop: !_busy && !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _changed) _close();
      },
      child: _InstallationDialog(
        title: 'ملف نقطة التركيب',
        onClose: _busy ? null : _close,
        actions: [
          if (_canEdit && _detail != null)
            FilledButton.icon(
              onPressed: _busy || _loading ? null : _openUpdate,
              icon: const Icon(Icons.edit_outlined),
              label: Text(ui('تسجيل تحديث الموقع')),
            ),
          OutlinedButton(
            onPressed: _busy ? null : _close,
            child: Text(ui('إغلاق')),
          ),
        ],
        children: [
          RecordValue(
            label: 'كود النقطة',
            value: widget.code,
            identifier: true,
            selectable: true,
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(
                semanticsLabel: 'جارٍ تحميل ملف النقطة',
              ),
            ),
          if (_error case final error?) ...[
            EmptyNotice(_installationError(error, 'تعذّر تحميل ملف النقطة.')),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _load,
                child: Text(ui('إعادة المحاولة')),
              ),
            ),
          ],
          if (_detail != null) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 24,
              runSpacing: 12,
              children: [
                RecordValue(
                  label: 'الزون',
                  value: _display(pivot['zone']),
                  identifier: true,
                ),
                RecordValue(label: 'القطاع', value: _display(pivot['sector'])),
                RecordValue(
                  label: 'رقم القاعدة',
                  value: _display(pivot['pad']),
                  identifier: true,
                ),
                RecordValue(
                  label: 'السيريال',
                  value: _display(pivot['serial']),
                  identifier: true,
                  selectable: true,
                ),
                RecordValue(
                  label: 'المقاول',
                  value: _display(pivot['contractor']),
                ),
                RecordValue(
                  label: 'التركيب والكهرباء',
                  value: _installationStatus(pivot),
                ),
                RecordValue(
                  label: 'تاريخ التركيب',
                  value: _dateLabel(context, pivot['installed_on']),
                ),
                RecordValue(
                  label: 'محضر مستقبل مصر',
                  value: pivot['foe_on'] == null && handoverInProgress
                      ? 'قيد التنفيذ'
                      : _dateLabel(context, pivot['foe_on'] ?? data['foe_on']),
                ),
                RecordValue(
                  label: 'COICO',
                  value: pivot['coico_signed'] == true
                      ? 'موقّعة'
                      : _display(pivot['coico_status'] ?? data['coico_status']),
                ),
              ],
            ),
            if (unresolvedDates.isNotEmpty)
              _InstallationSection(
                title: 'تواريخ واردة تحتاج مراجعة',
                children: [
                  if (data['install_date_review'] == true)
                    Text(
                      ui(
                        'استكمل تاريخ التركيب من دليل يحدد اليوم والشهر والسنة.',
                      ),
                    ),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      for (final field in unresolvedDates)
                        RecordValue(
                          label: field.label,
                          value: _display(rawDates[field.key]),
                        ),
                    ],
                  ),
                ],
              ),
            const SizedBox(height: 16),
            if (widget.initialIssueId != null)
              _InstallationSection(
                title: 'بنود المتابعة',
                children: [_issues()],
              ),
            _InstallationSection(
              title: 'القاعدة والنقل والتنفيذ',
              children: _readFields(context, pivot, _siteFields),
            ),
            _InstallationSection(
              title: 'الفحوص والاختبارات والتسليم',
              children: _readFields(context, pivot, _handoverFields),
            ),
            for (final stage in _intakeStages)
              if (stage.fields.any(
                (f) =>
                    !_updateFields.any((old) => old.key == f.key) &&
                    _record(pivot['data'])[f.key] != null,
              ))
                _InstallationSection(
                  title: stage.title,
                  children: _readFields(
                    context,
                    pivot,
                    stage.fields
                        .where((f) => _record(pivot['data']).containsKey(f.key))
                        .toList(),
                  ),
                ),
            if (widget.initialIssueId == null)
              _InstallationSection(
                title: 'بنود المتابعة',
                children: [_issues()],
              ),
            _InstallationSection(title: 'المستندات', children: [_documents()]),
            _InstallationSection(title: 'سجل التعديلات', children: [_events()]),
          ],
        ],
      ),
    );
  }
}

String _eventLabel(Object? kind) => switch (kind) {
  'updated' || 'update' || 'pivot_update' => 'تحديث النقطة',
  'created' || 'create' || 'pivot_create' => 'إضافة النقطة',
  'issue_opened' || 'issue_created' => 'فتح بند متابعة',
  'issue_rescheduled' || 'issue_updated' => 'تعديل بند متابعة',
  'issue' => 'تحديث بند متابعة',
  'issue_closed' || 'issue_resolved' => 'إغلاق بند متابعة',
  'document_attached' || 'attachment' => 'إرفاق مستند',
  'import' || 'imported' => 'استيراد الرصيد التاريخي',
  _ => 'تحديث مسجّل',
};

class _InstallationDialog extends StatelessWidget {
  const _InstallationDialog({
    required this.title,
    required this.onClose,
    required this.children,
    required this.actions,
  });

  final String title;
  final VoidCallback? onClose;
  final List<Widget> children, actions;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 730, maxHeight: 740),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: PopupHeading(title: title, onClose: onClose),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          ActionFooter(actions: actions),
        ],
      ),
    ),
  );
}

class _InstallationSection extends StatelessWidget {
  const _InstallationSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 20),
      Semantics(
        header: true,
        child: Text(
          ui(title),
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 8),
      ...children,
      const SizedBox(height: 4),
    ],
  );
}

enum _FieldType { text, date, flag, notes }

typedef _FieldSpec = ({String key, String label, _FieldType type});

const _executionFields = <_FieldSpec>[
  (key: 'installed', label: 'تأكيد التركيب الميكانيكي', type: _FieldType.flag),
  (key: 'installed_on', label: 'تاريخ التركيب الفعلي', type: _FieldType.date),
  (key: 'electrical', label: 'تأكيد الكهرباء', type: _FieldType.flag),
  (key: 'held', label: 'إيقاف بتوجيه مستقبل مصر', type: _FieldType.flag),
  (key: 'serial', label: 'السيريال', type: _FieldType.text),
  (key: 'contractor', label: 'المقاول', type: _FieldType.text),
];

const _siteFields = <_FieldSpec>[
  (key: 'pad_exists', label: 'القاعدة موجودة', type: _FieldType.flag),
  (key: 'pad_fit', label: 'القاعدة صالحة للتركيب', type: _FieldType.flag),
  (key: 'pad_notes', label: 'ملاحظات القاعدة', type: _FieldType.notes),
  (
    key: 'transport_on',
    label: 'تاريخ وصول أجزاء البيفوت',
    type: _FieldType.date,
  ),
  (key: 'prepared', label: 'تم التجهيز', type: _FieldType.flag),
  (key: 'cage', label: 'تم التقفيص', type: _FieldType.flag),
  (key: 'axle', label: 'تمت الدنجلة', type: _FieldType.flag),
  (key: 'out_of_scope', label: 'خارج نطاق تركيب الشركة', type: _FieldType.flag),
  (key: 'remarks', label: 'ملاحظات الموقع', type: _FieldType.notes),
];

const _handoverFields = <_FieldSpec>[
  (key: 'checklist', label: 'حالة Checklist', type: _FieldType.text),
  (key: 'checklist_on', label: 'تاريخ Checklist', type: _FieldType.date),
  (key: 'supervisor', label: 'المشرف', type: _FieldType.text),
  (key: 'checklist_notes', label: 'ملاحظات Checklist', type: _FieldType.notes),
  (key: 'zimmatic', label: 'موقف التسليم لزيماتك', type: _FieldType.text),
  (key: 'zimmatic_on', label: 'تاريخ التسليم لزيماتك', type: _FieldType.date),
  (key: 'dry_on', label: 'تاريخ الاختبار الجاف', type: _FieldType.date),
  (key: 'wet_on', label: 'تاريخ الاختبار المائي', type: _FieldType.date),
  (
    key: 'foe_on',
    label: 'تاريخ محضر مستقبل مصر الموقّع',
    type: _FieldType.date,
  ),
  (key: 'committee', label: 'أقسام اللجنة', type: _FieldType.text),
  (key: 'ug_members', label: 'ممثلو UG', type: _FieldType.text),
  (key: 'zimmatic_members', label: 'ممثلو زيماتك', type: _FieldType.text),
  (key: 'foe_notes', label: 'ملاحظات ونواقص المحضر', type: _FieldType.notes),
  (key: 'coico_status', label: 'حالة دفعة COICO', type: _FieldType.text),
  (key: 'coico_sent_on', label: 'تاريخ إرسال COICO', type: _FieldType.date),
];

const _updateFields = [..._executionFields, ..._siteFields, ..._handoverFields];

Object? _fieldValue(_Record record, String key) =>
    record.containsKey(key) ? record[key] : _record(record['data'])[key];

String _fieldLabel(BuildContext context, _FieldSpec field, Object? value) =>
    switch (field.type) {
      _FieldType.date => _dateLabel(context, value),
      _FieldType.flag =>
        value == null
            ? 'غير مسجّل'
            : value == true
            ? 'نعم'
            : 'لا',
      _ => _display(value),
    };

List<Widget> _readFields(
  BuildContext context,
  _Record record,
  List<_FieldSpec> fields,
) => [
  Wrap(
    spacing: 24,
    runSpacing: 12,
    children: [
      for (final field in fields)
        if (_fieldValue(record, field.key) case final value?)
          RecordValue(
            label: field.label,
            value: _fieldLabel(context, field, value),
          ),
    ],
  ),
  if (fields.every((field) => _fieldValue(record, field.key) == null))
    const EmptyNotice('لا توجد بيانات مسجلة.'),
];

const _auditFields = <_FieldSpec>[
  (
    key: 'source',
    label: 'مصدر التحديث (مثل مرجع رسالة واتساب)',
    type: _FieldType.text,
  ),
  (key: 'event_on', label: 'تاريخ الواقعة', type: _FieldType.date),
];
const _holdReleaseFields = <_FieldSpec>[
  (
    key: 'hold_release_on',
    label: 'تاريخ إذن استئناف التركيب',
    type: _FieldType.date,
  ),
  (
    key: 'hold_release_reference',
    label: 'مرجع إذن مستقبل مصر',
    type: _FieldType.text,
  ),
];

bool _identifierField(String key) =>
    const {'code', 'zone', 'pad', 'serial'}.contains(key);
String _normalizeDigits(String input) =>
    input.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
      final code = match[0]!.codeUnitAt(0);
      return (code >= 0x06f0 ? code - 0x06f0 : code - 0x0660).toString();
    });

DateTime? _parseDate(String text) {
  try {
    final normalized = _normalizeDigits(text.trim());
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(normalized)) return null;
    final date = DateFormat('yyyy-MM-dd', 'en').parseStrict(normalized);
    return date.year >= 1900 && date.year <= 2100 ? date : null;
  } on FormatException {
    return null;
  }
}

class _PivotEdit extends StatefulWidget {
  const _PivotEdit({
    this.draftOnly = false,
    required this.client,
    required this.contractId,
    this.pivot,
    this.source,
    this.eventOn,
  });

  final SupabaseClient client;
  final String contractId;
  final _Record? pivot;
  final bool draftOnly;
  final String? source, eventOn;

  @override
  State<_PivotEdit> createState() => _PivotEditState();
}

class _PivotEditState extends State<_PivotEdit> {
  final _form = GlobalKey<FormState>();
  final _intakeBody = GlobalKey<_IntakeBodyState>();
  String? _certificateBytes;
  final _patch = <String, dynamic>{};
  final _controllers = <String, TextEditingController>{};
  late final FormDraftAutosave _draft;
  late String _requestId = const Uuid().v4();
  late _Record _pivot = widget.pivot ?? {};
  _Record? _latest, _latestEvent, _submitted;
  int? _baseVersion;
  bool _loading = true;
  bool _saving = false;
  bool _conflict = false;
  bool _legacyRetry = false;
  String? _error;

  bool get _create => widget.pivot == null;
  bool get _releasing => _pivot['held'] == true && _patch['held'] == false;
  List<_FieldSpec> get _fields => _create
      ? [for (final stage in _intakeStages) ...stage.fields]
      : _updateFields;

  @override
  void initState() {
    super.initState();
    final user = widget.client.auth.currentUser;
    _baseVersion = _versionOf(_pivot);
    _draft = FormDraftAutosave(
      user == null
          ? null
          : FormDraftKey(
              userId: user.id,
              companyId: widget.contractId,
              entity: 'installation_pivot',
              recordId: _create ? null : _value(_pivot['id']),
            ),
    );
    _restore();
  }

  int? _versionOf(_Record row) => (row['version'] as num?)?.toInt();

  Future<void> _restore() async {
    final restored = await _draft.restore();
    if (!mounted) return;
    setState(() {
      if (restored != null) {
        _requestId = restored.id;
        _patch.addAll(restored.values);
        _submitted = _patch.remove('_submitted') as _Record?;
        _legacyRetry =
            _create &&
            _patch.remove('_intakeVersion') == null &&
            _submitted != null;
        if (_submitted != null) _error = _unconfirmedWrite;
        _baseVersion = restored.version;
      }
      _loading = false;
    });
  }

  @override
  void dispose() {
    _draft.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Object? _initialValue(String key) => switch (key) {
    'source' => widget.source,
    'event_on' => widget.eventOn,
    _ => _fieldValue(_pivot, key),
  };
  Object? _currentValue(String key) =>
      _patch.containsKey(key) ? _patch[key] : _initialValue(key);

  void _stage() => _draft.stage(
    FormDraft(
      id: _requestId,
      version: _baseVersion,
      values: {
        ..._patch,
        if (_create && !_legacyRetry) '_intakeVersion': 1,
        if (_submitted != null) '_submitted': _submitted,
      },
    ),
  );

  TextEditingController _controller(String key) => _controllers.putIfAbsent(
    key,
    () => TextEditingController(text: _value(_currentValue(key))),
  );

  void _change(String key, Object? input) {
    if (_saving || _loading || _submitted != null) return;
    setState(() {
      if (input == _initialValue(key) ||
          (input == '' && _initialValue(key) == null)) {
        _patch.remove(key);
      } else {
        _patch[key] = input;
      }
      if (!_conflict) _error = null;
    });
    _stage();
  }

  Future<void> _close() async {
    if (_saving) return;
    if (_patch.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    final result = await _confirmInstallationDraft(
      context,
      pending: _submitted != null,
    );
    if (!mounted || result == null) return;
    final ok = result ? await _draft.flush() : await _draft.clear();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _error = 'تعذّر تحديث المسودة على هذا الجهاز.');
    }
  }

  Future<void> _save() async {
    if (widget.draftOnly ||
        _saving ||
        _loading ||
        _conflict ||
        (_submitted == null && _form.currentState?.validate() != true)) {
      return;
    }
    if (_patch.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final patch =
        _submitted ??
        <String, dynamic>{
          if (widget.source != null) 'source': widget.source,
          if (widget.eventOn != null) 'event_on': widget.eventOn,
          for (final entry in _patch.entries)
            if (_releasing ||
                !_holdReleaseFields.any((field) => field.key == entry.key))
              entry.key: entry.value is String
                  ? _optional(entry.value as String)
                  : entry.value,
        };
    for (final field in [..._fields, ..._auditFields, ..._holdReleaseFields]) {
      if (field.type == _FieldType.date && patch[field.key] != null) {
        patch[field.key] = _iso(_parseDate(patch[field.key] as String)!);
      }
    }
    _submitted = patch;
    _stage();
    await _draft.flush();
    try {
      if (_create) {
        final metadata = _record(patch['_certificate']);
        final fields = Map.of(patch)..remove('_certificate');
        // A saved legacy identity-only submission may already have reached the server.
        if (_legacyRetry) {
          await widget.client.rpc(
            'install_create',
            params: {
              'p_contract': widget.contractId,
              'p_request': _requestId,
              for (final k in [
                'code',
                'zone',
                'sector',
                'pad',
                'contractor',
                'serial',
              ])
                'p_$k': fields[k],
            },
          );
        } else {
          await widget.client.rpc(
            'install_intake',
            params: {
              'p_contract': widget.contractId,
              'p_request': _requestId,
              'p_fields': fields,
              'p_certificate': metadata.isEmpty
                  ? null
                  : {
                      'filename': metadata['filename'],
                      'mime': metadata['mime'],
                      'pivots': _record(metadata['covered']).keys.toList(),
                      'base64': _certificateBytes,
                    },
            },
          );
        }
      } else {
        await widget.client.rpc(
          'install_save',
          params: {
            'p_contract': widget.contractId,
            'p_id': _pivot['id'],
            'p_version': _baseVersion,
            'p_request': _requestId,
            'p_patch': patch,
          },
        );
      }
      await _draft.clear();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final needsMigration =
          _create && error is PostgrestException && error.code == 'PGRST202';
      if (needsMigration || _rejectedInstallationWrite(error)) {
        _submitted = null;
        _legacyRetry = false;
        _stage();
      }
      if (!_create && _staleInstallation(error)) {
        _conflict = true;
        await _loadLatest();
      } else {
        setState(() {
          _error =
              _create && error is PostgrestException && error.code == '23505'
              ? 'كود النقطة مسجّل في هذا العقد. افتحها من السجل أو استخدم كودًا آخر.'
              : needsMigration
              ? 'يلزم تفعيل الحفظ على خادم العقد. يمكنك الاحتفاظ بمسودتك على هذا الجهاز.'
              : _submitted != null
              ? _unconfirmedWrite
              : _installationError(error, 'تعذّر حفظ التحديث.');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _loadLatest() async {
    try {
      final detail = _record(
        await widget.client.rpc(
          'install_detail',
          params: {'p_contract': widget.contractId, 'p_id': _pivot['id']},
        ),
      );
      if (!mounted) return;
      final latest = _record(detail['pivot']);
      if (latest.isEmpty) {
        throw StateError('Missing current installation pivot.');
      }
      setState(() {
        _latest = latest;
        _latestEvent = _records(
          detail['events'],
        ).where((event) => event['kind'] == 'updated').firstOrNull;
        _error = 'تغيّرت بيانات النقطة. قارن القيم ثم أكّد المراجعة.';
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'تعذّر تحميل القيم الحالية للمقارنة.');
      }
    }
  }

  void _acceptLatest() {
    final latest = _latest;
    if (latest == null) return;
    setState(() {
      _pivot = latest;
      _baseVersion = _versionOf(latest);
      _requestId = const Uuid().v4();
      for (final entry in _controllers.entries) {
        if (!_patch.containsKey(entry.key)) {
          entry.value.text = _value(_initialValue(entry.key));
        }
      }
      _latest = null;
      _conflict = false;
      _error = null;
      _patch.removeWhere((key, value) => value == _initialValue(key));
    });
    _stage();
  }

  Widget _field(_FieldSpec field) {
    final key = field.key;
    final required =
        _create && key == 'code' ||
        _releasing && _holdReleaseFields.any((field) => field.key == key);
    if (field.type == _FieldType.flag) {
      const unset = 'unset';
      final value = _currentValue(key);
      final canUnset = !_executionFields.any((field) => field.key == key);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey((key, _baseVersion)),
          isExpanded: true,
          initialValue: value == null && canUnset
              ? unset
              : (value == true).toString(),
          decoration: _installationInput(field.label),
          items: [
            if (canUnset)
              DropdownMenuItem(value: unset, child: Text(ui('غير مسجّل'))),
            DropdownMenuItem(value: 'true', child: Text(ui('نعم'))),
            DropdownMenuItem(value: 'false', child: Text(ui('لا'))),
          ],
          onChanged: _saving || _submitted != null
              ? null
              : (value) =>
                    _change(key, value == unset ? null : value == 'true'),
        ),
      );
    }
    return _InstallationInput(
      field: field,
      controller: _controller(key),
      enabled: !_saving && _submitted == null,
      required: required,
      onChange: (value) => _change(key, value),
    );
  }

  Widget _group(
    String title,
    List<_FieldSpec> fields, {
    bool expanded = false,
  }) => ExpansionTile(
    title: Text(ui(title)),
    initiallyExpanded: expanded,
    maintainState: true,
    tilePadding: EdgeInsets.zero,
    children: [for (final field in fields) _field(field)],
  );

  String? _validateAllDates() {
    for (final field in [..._fields, ..._auditFields, ..._holdReleaseFields]) {
      if (field.type != _FieldType.date) continue;
      if (!_releasing &&
          _holdReleaseFields.any((item) => item.key == field.key)) {
        continue;
      }
      final value = _value(_patch[field.key]);
      if (value.isNotEmpty && _parseDate(value) == null) {
        return 'أدخل ${field.label} بصيغة سنة-شهر-يوم.';
      }
    }
    if (_releasing &&
        (_value(_patch['hold_release_on']).isEmpty ||
            _value(_patch['hold_release_reference']).isEmpty)) {
      return 'أدخل تاريخ إذن الاستئناف ومرجعه.';
    }
    return null;
  }

  ({int stage, String message})? _intakeProblem() {
    if (_value(_currentValue('code')).isEmpty) {
      return (stage: 0, message: 'أدخل كود النقطة أو الزون ورقم الجهاز.');
    }
    for (var i = 0; i < _intakeStages.length; i++) {
      for (final field in _intakeStages[i].fields.where(
        (f) => f.type == _FieldType.date,
      )) {
        final value = _value(_currentValue(field.key));
        if (value.isEmpty) continue;
        final parsed = _parseDate(value);
        if (parsed == null || _iso(parsed).compareTo(_iso(_siteNow())) > 0) {
          return (
            stage: i,
            message: 'راجع ${field.label}. أدخل تاريخًا صحيحًا حتى اليوم.',
          );
        }
      }
    }
    final arrival = _currentValue('transported');
    final arrivedOn = _value(_currentValue('transport_on')).isNotEmpty;
    if ((arrival == true && !arrivedOn) || (arrival == false && arrivedOn)) {
      return (stage: 2, message: 'راجع حالة النقل وتاريخ وصول الأجزاء.');
    }
    final installed = _currentValue('installed') == true;
    if (installed != _value(_currentValue('installed_on')).isNotEmpty ||
        installed && _currentValue('held') == true) {
      return (stage: 3, message: 'أكّد التركيب وسجّل تاريخه بعد رفع الإيقاف.');
    }
    for (final pair in [(5, 'zim'), (6, 'foe')]) {
      for (final kind in ['dry', 'wet']) {
        if (_currentValue('${pair.$2}_$kind') == false &&
            _value(_currentValue('${pair.$2}_${kind}_on')).isNotEmpty) {
          return (stage: pair.$1, message: 'راجع حالة الاختبار وتاريخه.');
        }
      }
    }
    final foe = _value(_currentValue('foe_on'));
    final sent = _value(_currentValue('coico_sent_on'));
    if ((_currentValue('coico_status') != null ||
            _currentValue('coico_batch') != null ||
            sent.isNotEmpty ||
            _patch['_certificate'] != null) &&
        foe.isEmpty) {
      return (
        stage: 6,
        message: 'أدخل تاريخ محضر الاستلام الموقّع قبل تسجيل COICO.',
      );
    }
    if (_currentValue('coico_status') == 'Sent' && sent.isEmpty ||
        sent.isNotEmpty &&
            _iso(_parseDate(sent)!).compareTo(_iso(_parseDate(foe)!)) < 0) {
      return (stage: 7, message: 'راجع تاريخ إرسال COICO وتاريخ المحضر.');
    }
    if (_patch['_certificate'] != null && _certificateBytes == null) {
      return (stage: 7, message: 'أعد اختيار ملف الشهادة لاستكمال المسودة.');
    }
    return null;
  }

  Future<void> _keepDraft() async {
    if (_saving || _loading) return;
    setState(() => _saving = true);
    _stage();
    final saved = _draft.key != null && await _draft.flush();
    if (!mounted) return;
    if (saved) {
      showFeedback(context, 'حُفظت المسودة على هذا الجهاز.');
      Navigator.pop(context, false);
    } else {
      setState(() {
        _saving = false;
        _error = 'تعذّر حفظ المسودة على هذا الجهاز.';
      });
    }
  }

  void _intakeChange(String key, Object? value) {
    final oldAuto =
        '${_value(_currentValue('zone'))}${_normalizeDigits(_value(_currentValue('pad')))}';
    final code = _value(_currentValue('code'));
    _change(key, value);
    if ((key == 'zone' || key == 'pad') && (code.isEmpty || code == oldAuto)) {
      final zone = _value(_currentValue('zone')),
          pad = _normalizeDigits(_value(_currentValue('pad')));
      final generated = zone.isNotEmpty && pad.isNotEmpty ? '$zone$pad' : '';
      _controller('code').text = generated;
      _change('code', generated);
    }
  }

  Widget _intakeField(_FieldSpec f) {
    final editable = !_loading && !_saving && _submitted == null;
    final choices = _intakeChoices[f.key];
    if (f.type == _FieldType.flag || choices != null) {
      final yesNo = switch (f.key) {
        'pad_exists' => ('يوجد', 'لا يوجد'),
        'pad_fit' => ('تصلح للتركيب', 'لا تصلح للتركيب'),
        _ => ('تم', 'لم يتم'),
      };
      return DropdownButtonFormField<String>(
        key: ValueKey((f.key, _requestId)),
        isExpanded: true,
        initialValue: _currentValue(f.key)?.toString() ?? '',
        decoration: _installationInput(f.label),
        items: [
          for (final item in {
            '': 'غير مسجّل',
            ...(choices ?? {'true': yesNo.$1, 'false': yesNo.$2}),
          }.entries)
            DropdownMenuItem(value: item.key, child: Text(item.value)),
        ],
        onChanged: !editable
            ? null
            : (v) => _intakeChange(
                f.key,
                v == null || v.isEmpty
                    ? null
                    : choices == null
                    ? v == 'true'
                    : v,
              ),
      );
    }
    return _InstallationInput(
      field: f,
      options: _intakeSuggestions[f.key],
      controller: _controller(f.key),
      enabled: editable,
      required: f.key == 'code',
      onChange: (value) => _intakeChange(f.key, value),
    );
  }

  Widget _intakeSection(int i) => LayoutBuilder(
    builder: (context, bounds) {
      final two =
          bounds.maxWidth >= 530 &&
          MediaQuery.textScalerOf(context).scale(16) <= 22;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              for (final f in _intakeStages[i].fields)
                SizedBox(
                  width: two && f.type != _FieldType.notes
                      ? (bounds.maxWidth - 14) / 2
                      : bounds.maxWidth,
                  child: _intakeField(f),
                ),
            ],
          ),
          if (i == 7)
            _IntakeCertificate(
              client: widget.client,
              contract: widget.contractId,
              metadata: _record(_patch['_certificate']),
              attached: _certificateBytes != null,
              editable: !_saving && _submitted == null,
              canReselect: !_saving,
              onChange: (data, bytes) {
                if (_submitted != null) {
                  if (bytes != null &&
                      data?['filename'] ==
                          _record(_patch['_certificate'])['filename']) {
                    setState(() => _certificateBytes = bytes);
                  }
                  return;
                }
                setState(() => _certificateBytes = bytes);
                _change('_certificate', data);
              },
            ),
        ],
      );
    },
  );

  Widget _intakeDialog() => Form(
    key: _form,
    child: _IntakeBody(
      key: _intakeBody,
      heading: PopupHeading(
        title: 'إضافة بيفوت',
        guideStep: () {
          if (_saving || _loading) {
            return bi(
              'Please wait for the request to finish.',
              'انتظر اكتمال الطلب.',
            );
          }
          final problem = _intakeProblem();
          if (problem != null) {
            return '${ui(_intakeStages[problem.stage].title)} · ${ui(problem.message)}';
          }
          if (widget.draftOnly) {
            return bi(
              'Keep the draft on this device. The assigned operator can save to the register.',
              'احفظ المسودة على الجهاز. مسؤولة التسجيل المعيّنة تستطيع الحفظ في السجل.',
            );
          }
          return bi(
            'Review confirmed stages and save the pivot.',
            'راجع المراحل المؤكدة واحفظ البيفوت.',
          );
        },
        onClose: _saving ? null : _close,
      ),
      feedback: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  ui(_error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (!_loading) _DraftNotice(draft: _draft),
          ],
        ),
      ),
      section: _intakeSection,
      footer: ActionFooter(
        actions: [
          FilledButton(
            onPressed: _saving || _loading || _patch.isEmpty
                ? null
                : widget.draftOnly
                ? _keepDraft
                : _attemptSave,
            child: Text(
              ui(
                _saving
                    ? 'جارٍ الحفظ'
                    : widget.draftOnly
                    ? 'حفظ مسودة على الجهاز'
                    : _submitted != null
                    ? 'إعادة المحاولة'
                    : 'حفظ',
              ),
            ),
          ),
          OutlinedButton(
            onPressed: _saving ? null : _close,
            child: Text(ui('إلغاء')),
          ),
        ],
      ),
    ),
  );
  void _attemptSave() {
    if (_create) {
      final problem = _intakeProblem();
      if (problem != null) {
        setState(() => _error = problem.message);
        _intakeBody.currentState?.go(problem.stage);
        return;
      }
    }
    final validation = _submitted == null ? _validateAllDates() : null;
    if (validation != null) {
      setState(() => _error = validation);
    } else {
      _save();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_saving && _patch.isEmpty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_saving) _close();
    },
    child: _create
        ? _intakeDialog()
        : _InstallationDialog(
            title: 'تسجيل تحديث الموقع',
            onClose: _saving ? null : _close,
            actions: [
              FilledButton(
                onPressed: _loading || _saving || _patch.isEmpty || _conflict
                    ? null
                    : _attemptSave,
                child: Text(
                  ui(
                    _saving
                        ? 'جارٍ الحفظ'
                        : _submitted == null
                        ? 'حفظ'
                        : 'إعادة المحاولة',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: _saving ? null : _close,
                child: Text(ui('إلغاء')),
              ),
            ],
            children: [
              if (_loading)
                const LinearProgressIndicator(
                  semanticsLabel: 'جارٍ استعادة المسودة',
                ),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    ui(error),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_conflict) ...[
                if (_latest case final latest?) ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      RecordValue(
                        label: 'مصدر التحديث الحالي',
                        value: _display(_latestEvent?['source']),
                      ),
                      RecordValue(
                        label: 'مصدر التعديل المقترح',
                        value: _display(_currentValue('source')),
                      ),
                    ],
                  ),
                  for (final field in _fields)
                    if (_patch.containsKey(field.key))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            RecordValue(
                              label: '${field.label} الحالية',
                              value: _fieldLabel(
                                context,
                                field,
                                _fieldValue(latest, field.key),
                              ),
                            ),
                            RecordValue(
                              label: 'التعديل المقترح',
                              value: _fieldLabel(
                                context,
                                field,
                                _patch[field.key],
                              ),
                            ),
                          ],
                        ),
                      ),
                  OutlinedButton(
                    onPressed: _saving ? null : _acceptLatest,
                    child: Text(ui('اعتماد المراجعة')),
                  ),
                ] else
                  OutlinedButton(
                    onPressed: _saving ? null : _loadLatest,
                    child: Text(ui('إعادة تحميل القيم الحالية')),
                  ),
              ],
              if (!_loading) ...[
                _DraftNotice(draft: _draft),
                Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RecordValue(
                        label: 'كود النقطة',
                        value: _display(_pivot['code']),
                        identifier: true,
                      ),
                      const SizedBox(height: 8),
                      _group(
                        'التركيب والكهرباء',
                        _executionFields,
                        expanded: true,
                      ),
                      if (_releasing)
                        for (final field in _holdReleaseFields) _field(field),
                      _group('القاعدة والنقل والتجهيز', _siteFields),
                      _group('الفحوص والاختبارات والتسليم', _handoverFields),
                      _group('بيانات البلاغ', _auditFields),
                    ],
                  ),
                ),
              ],
            ],
          ),
  );
}

InputDecoration _installationInput(String label, {Widget? suffixIcon}) =>
    InputDecoration(
      labelText: uiOpt(label),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      suffixIcon: suffixIcon,
    );

class _InstallationInput extends StatelessWidget {
  const _InstallationInput({
    required this.field,
    required this.controller,
    required this.enabled,
    required this.onChange,
    this.required = false,
    this.options,
  });

  final _FieldSpec field;
  final TextEditingController controller;
  final bool enabled, required;
  final ValueChanged<String> onChange;
  final List<String>? options;

  @override
  Widget build(BuildContext context) {
    final date = field.type == _FieldType.date;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        enabled: enabled,
        textDirection: date || _identifierField(field.key)
            ? TextDirection.ltr
            : null,
        maxLines: field.type == _FieldType.notes ? 3 : 1,
        keyboardType: date ? TextInputType.datetime : null,
        decoration: _installationInput(
          required ? '${field.label} (مطلوب)' : field.label,
          suffixIcon: date
              ? IconButton(
                  tooltip: uiOpt('اختيار ${field.label}'),
                  onPressed: !enabled
                      ? null
                      : () async {
                          final selected = await _pickInstallationDate(
                            context,
                            title: field.label,
                            initial: _parseDate(controller.text),
                          );
                          if (selected == null || !context.mounted) return;
                          controller.text = _iso(selected);
                          onChange(controller.text);
                        },
                  icon: const Icon(Icons.calendar_month_outlined),
                )
              : options == null
              ? null
              : PopupMenuButton<String>(
                  enabled: enabled,
                  tooltip: uiOpt('اختيار ${field.label}'),
                  icon: const Icon(Icons.expand_more),
                  itemBuilder: (_) => [
                    for (final item in options!)
                      PopupMenuItem(value: item, child: Text(ui(item))),
                  ],
                  onSelected: (value) {
                    controller.text = value;
                    onChange(value);
                  },
                ),
        ).copyWith(hintText: date ? 'YYYY-MM-DD' : null),
        onChanged: onChange,
        validator: (value) {
          if (required && _value(value).isEmpty) return 'هذا الحقل مطلوب.';
          if (date && _value(value).isNotEmpty && _parseDate(value!) == null) {
            return 'اكتب التاريخ بصيغة سنة-شهر-يوم.';
          }
          return null;
        },
      ),
    );
  }
}

class _DraftNotice extends StatelessWidget {
  const _DraftNotice({required this.draft});
  final FormDraftAutosave draft;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: draft,
    builder: (context, status, _) {
      final message = switch (status) {
        FormDraftStatus.restored => 'استُعيدت المسودة على هذا الجهاز.',
        FormDraftStatus.saving => 'جارٍ حفظ المسودة على هذا الجهاز.',
        FormDraftStatus.saved => 'المسودة محفوظة على هذا الجهاز.',
        FormDraftStatus.unavailable => 'الحفظ المحلي للمسودة غير متاح.',
        _ => null,
      };
      return message == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(liveRegion: true, child: Text(ui(message))),
            );
    },
  );
}

const _unconfirmedWrite =
    'تعذّر تأكيد الحفظ. أعد المحاولة لاستكمال نفس العملية.';

Future<bool?> _confirmInstallationDraft(
  BuildContext context, {
  bool pending = false,
}) => showWorkspaceDialog<bool>(
  context: context,
  builder: (context) => _InstallationDialog(
    title: 'مسودة التحديث',
    onClose: () => Navigator.of(context).pop(),
    actions: [
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(ui('الاحتفاظ بالمسودة')),
      ),
      if (!pending)
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(ui('تجاهل المسودة')),
        ),
    ],
    children: [
      Text(ui('يمكنك الاحتفاظ بالتعديلات على هذا الجهاز وإكمالها لاحقًا.')),
    ],
  ),
);

class _IssueEdit extends StatefulWidget {
  const _IssueEdit({
    required this.client,
    required this.contractId,
    required this.pivotId,
    this.issue,
  });

  final SupabaseClient client;
  final String contractId, pivotId;
  final _Record? issue;

  @override
  State<_IssueEdit> createState() => _IssueEditState();
}

class _IssueEditState extends State<_IssueEdit> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _due = TextEditingController();
  late final FormDraftAutosave _draft;
  String _request = const Uuid().v4();
  bool _blocking = false;
  bool _resolved = false;
  bool _loading = true;
  bool _saving = false;
  bool _changed = false;
  bool _submitted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final issue = widget.issue;
    _title.text = _value(issue?['title']);
    _blocking = issue?['blocking'] == true;
    _due.text = _value(issue?['due_on'] ?? _suggestedDate());
    final user = widget.client.auth.currentUser;
    _draft = FormDraftAutosave(
      user == null
          ? null
          : FormDraftKey(
              userId: user.id,
              companyId: widget.contractId,
              entity: 'installation_issue',
              recordId: widget.issue == null
                  ? 'new:${widget.pivotId}'
                  : _value(widget.issue?['id']),
            ),
    );
    _restore();
  }

  String _suggestedDate() {
    final now = _siteNow();
    return _iso(DateTime(now.year, now.month, now.day + (_blocking ? 0 : 1)));
  }

  Future<void> _restore() async {
    final restored = await _draft.restore();
    if (!mounted) return;
    setState(() {
      if (restored != null) {
        _request = restored.id;
        _title.text = _value(restored.values['title']);
        _due.text = _value(restored.values['due_on']);
        _blocking = restored.values['blocking'] == true;
        _resolved = restored.values['resolved'] == true;
        _submitted = restored.values['_submitted'] == true;
        if (_submitted) _error = _unconfirmedWrite;
        _changed = true;
      }
      _loading = false;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _due.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _stage() {
    setState(() {
      _changed = true;
      _error = null;
    });
    _writeDraft();
  }

  void _writeDraft() {
    _draft.stage(
      FormDraft(
        id: _request,
        values: {
          'title': _title.text,
          'due_on': _due.text,
          'blocking': _blocking,
          'resolved': _resolved,
          '_submitted': _submitted,
        },
      ),
    );
  }

  Future<void> _close() async {
    if (_saving) return;
    if (!_changed) {
      Navigator.of(context).pop(false);
      return;
    }
    final choice = await _confirmInstallationDraft(
      context,
      pending: _submitted,
    );
    if (choice == null || !mounted) return;
    final ok = choice ? await _draft.flush() : await _draft.clear();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _error = 'تعذّر تحديث المسودة على هذا الجهاز.');
    }
  }

  Future<void> _save() async {
    if (_saving || _loading || _form.currentState?.validate() != true) return;
    setState(() {
      _saving = true;
      _error = null;
      _submitted = true;
    });
    _writeDraft();
    await _draft.flush();
    try {
      await widget.client.rpc(
        'install_issue',
        params: {
          'p_contract': widget.contractId,
          'p_pivot': widget.pivotId,
          'p_request': _request,
          'p_issue': widget.issue?['id'],
          'p_title': _title.text.trim(),
          'p_due': _iso(_parseDate(_due.text)!),
          'p_blocking': _blocking,
          'p_resolve': _resolved,
        },
      );
      await _draft.clear();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        if (_rejectedInstallationWrite(error)) {
          _submitted = false;
          _writeDraft();
        }
        setState(() {
          _error = _submitted
              ? _unconfirmedWrite
              : _installationError(error, 'تعذّر حفظ بند المتابعة.');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_saving && !_changed,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_saving) _close();
    },
    child: _InstallationDialog(
      title: widget.issue == null ? 'إضافة بند متابعة' : 'تعديل بند المتابعة',
      onClose: _saving ? null : _close,
      actions: [
        FilledButton(
          onPressed: _loading || _saving || !_changed ? null : _save,
          child: Text(
            ui(
              _saving
                  ? 'جارٍ الحفظ'
                  : _submitted
                  ? 'إعادة المحاولة'
                  : 'حفظ',
            ),
          ),
        ),
        OutlinedButton(
          onPressed: _saving ? null : _close,
          child: Text(ui('إلغاء')),
        ),
      ],
      children: [
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              ui(error),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_loading)
          const LinearProgressIndicator(semanticsLabel: 'جارٍ استعادة المسودة')
        else ...[
          _DraftNotice(draft: _draft),
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InstallationInput(
                  field: (
                    key: 'title',
                    label: 'النقص أو الإصلاح المطلوب',
                    type: _FieldType.text,
                  ),
                  controller: _title,
                  enabled: !_saving && !_submitted,
                  required: true,
                  onChange: (_) => _stage(),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ui('يعطّل العمل الحالي')),
                  value: _blocking,
                  onChanged: _saving || _submitted
                      ? null
                      : (value) {
                          final oldDefault = _suggestedDate();
                          _blocking = value == true;
                          if (widget.issue == null && _due.text == oldDefault) {
                            _due.text = _suggestedDate();
                          }
                          _stage();
                        },
                ),
                _InstallationInput(
                  field: (
                    key: 'due_on',
                    label: 'موعد المتابعة التالية',
                    type: _FieldType.date,
                  ),
                  controller: _due,
                  enabled: !_saving && !_submitted,
                  required: true,
                  onChange: (_) => _stage(),
                ),
                if (widget.issue != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(ui('إغلاق البند بعد تأكيد الموقع')),
                    value: _resolved,
                    onChanged: _saving || _submitted
                        ? null
                        : (value) {
                            _resolved = value == true;
                            _stage();
                          },
                  ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
