import '../core/paging.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import 'package:uuid/uuid.dart';

import '../core/design.dart';
import '../core/form_drafts.dart';

part 'installation_detail.dart';
part 'installation_entry.dart';
part 'installation_intake.dart';
part 'installation_site_updates.dart';

typedef _Record = Map<String, dynamic>;
typedef InstallationDocumentUpload =
    Future<void> Function(String pivotId, String code, bool coico);
typedef InstallationDocumentOpen = Future<void> Function(String documentId);

const _pageSize = registerPageSize;
const _filters = {
  'all': 'كل النقاط',
  'missing_date': 'مركّب بلا تاريخ',
  'date_review': 'تاريخ تركيب يحتاج مراجعة',
  'electrical_pending': 'بانتظار الكهرباء',
  'held': 'موقوف بتوجيه مستقبل مصر',
  'ready': 'جاهز للتركيب',
  'issues': 'بها بنود مفتوحة',
  'commissioned': 'بمحضر موقّع',
  'installed': 'تم التركيب',
  'coico_signed': 'شهادة COICO موقّعة',
  'dry': 'الاختبار الجاف',
  'wet': 'الاختبار المائي',
  'recorded': 'النقاط المسجلة',
  'remaining': 'بانتظار التركيب',
  'assigned': 'النقاط المسندة',
  'foe_received': 'المستلم من مستقبل مصر',
  'pad_pending': 'بانتظار تأكيد القاعدة',
  'open_issues': 'بنود المتابعة المفتوحة',
};

_Record _record(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<_Record> _records(Object? value) =>
    value is List ? value.whereType<Map>().map(_record).toList() : [];
String _value(Object? value) => value?.toString().trim() ?? '';
String _display(Object? value) => _value(value).isEmpty ? '—' : _value(value);
String? _optional(String input) => input.trim().isEmpty ? null : input.trim();
int _count(Object? value) => (value as num?)?.toInt() ?? 0;
String _number(BuildContext context, int value) => NumberFormat.decimalPattern(
  Localizations.localeOf(context).toString(),
).format(value);
String _iso(DateTime value) => DateFormat('yyyy-MM-dd', 'en').format(value);
final _cairo = (() {
  timezone_data.initializeTimeZones();
  return timezone.getLocation('Africa/Cairo');
})();
DateTime _siteNow() => timezone.TZDateTime.now(_cairo);

String _issueUrgency(Object? raw) {
  final day = _value(raw);
  if (day.isEmpty) return '';
  final today = _iso(_siteNow());
  return day == today
      ? 'اليوم'
      : day.compareTo(today) < 0
      ? 'متأخر'
      : 'قادم';
}

String _issueDateLabel(BuildContext context, _Record issue) {
  final due = issue['due_on'];
  final date = _dateLabel(context, due);
  final urgency = _issueUrgency(due);
  return urgency.isEmpty || issue['resolved'] == true
      ? date
      : '$date · $urgency';
}

String _dateLabel(BuildContext context, Object? raw) {
  final date = DateTime.tryParse(_value(raw));
  return date == null
      ? _display(raw)
      : DateFormat.yMMMMd(
          Localizations.localeOf(context).toString(),
        ).format(date);
}

String _installationError(Object error, String fallback) {
  if (error is PostgrestException) {
    if (error.code == '22023') {
      final errorText = error.message.toLowerCase();
      if (errorText.contains('future')) {
        return 'استخدم تاريخًا فعليًا حتى اليوم.';
      }
      if (errorText.contains('coico')) {
        return 'تاريخ إرسال COICO يبدأ من تاريخ توقيع المحضر.';
      }
      if (errorText.contains('mechanical installation date')) {
        return 'سجّل تاريخ التركيب الفعلي وإذن الاستئناف إن كانت النقطة موقوفة.';
      }
      if (errorText.contains('confirmed mechanical installation')) {
        return 'يجب أن يوافق تاريخ التركيب حالة تأكيد التركيب الميكانيكي.';
      }
      if (errorText.contains('linked document')) {
        return 'تاريخ المحضر مطلوب للمستند المرفق.';
      }
    }
    if (error.code == '42501') return 'صلاحية الحساب لا تسمح بهذا الإجراء.';
    if (_staleInstallation(error)) {
      return 'تغيّرت بيانات النقطة أثناء التعديل. راجع القيم الحالية قبل الحفظ.';
    }
  }
  return fallback;
}

bool _staleInstallation(Object error) =>
    error is PostgrestException &&
    (error.code == '40001' ||
        error.message.contains('This record has changed'));

bool _rejectedInstallationWrite(Object error) =>
    _staleInstallation(error) ||
    error is PostgrestException &&
        const {'22023', '23505', '42501', 'P0002'}.contains(error.code);

class InstallationRegister extends StatefulWidget {
  const InstallationRegister({
    super.key,
    this.heading,
    required this.contractId,
    required this.client,
    this.followups = false,
    this.employeeId,
    this.initialFilter = 'all',
    this.initialZone,
    this.initialContractor,
    this.initialFrom,
    this.initialTo,
    this.onUpload,
    this.onOpenDocument,
  });

  final Widget? heading;
  final String contractId;
  final SupabaseClient client;
  final bool followups;
  final String? employeeId;
  final String initialFilter;
  final String? initialZone, initialContractor;
  final DateTime? initialFrom, initialTo;
  final InstallationDocumentUpload? onUpload;
  final InstallationDocumentOpen? onOpenDocument;

  @override
  State<InstallationRegister> createState() => _InstallationRegisterState();
}

class _InstallationRegisterState extends State<InstallationRegister>
    with VisibleWorkspacePage<InstallationRegister> {
  final _search = TextEditingController();
  final _zone = TextEditingController();
  final _contractor = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  int _request = 0;
  int _page = 0;
  bool _pending = true;
  bool _oldCriteria = false;
  bool _filtersExpanded = false;
  _Record _queueCounts = {};
  bool _opening = false;
  _Record? _result;
  Object? _error;
  late String _filter;
  DateTime? _from, _to;
  bool _unassignedContractor = false;

  bool get _worklist => _filter == 'open_issues';

  @override
  void initState() {
    super.initState();
    _reset();
    _requestPage();
  }

  @override
  void refreshOnReturn() => _requestPage();

  @override
  void didUpdateWidget(covariant InstallationRegister oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contractId != widget.contractId ||
        oldWidget.client != widget.client ||
        oldWidget.followups != widget.followups ||
        oldWidget.initialFilter != widget.initialFilter ||
        oldWidget.initialZone != widget.initialZone ||
        oldWidget.initialContractor != widget.initialContractor ||
        oldWidget.initialFrom != widget.initialFrom ||
        oldWidget.initialTo != widget.initialTo) {
      _result = null;
      _reset();
      _requestPage();
    }
  }

  void _reset() {
    _queueCounts = {};
    _filtersExpanded =
        widget.initialZone != null ||
        widget.initialContractor != null ||
        widget.initialFrom != null ||
        widget.initialTo != null ||
        (!widget.followups && widget.initialFilter != 'all');
    _search.clear();
    _zone.text = widget.initialZone ?? '';
    _unassignedContractor = widget.initialContractor == '';
    _contractor.text = _unassignedContractor
        ? 'غير مسند'
        : widget.initialContractor ?? '';
    _filter = widget.followups && widget.initialFilter == 'all'
        ? 'open_issues'
        : _filters.containsKey(widget.initialFilter)
        ? widget.initialFilter
        : 'all';
    _from = widget.initialFrom;
    _to = widget.initialTo;
    _page = 0;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _zone.dispose();
    _contractor.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _criteriaChanged({bool debounce = false}) {
    _page = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _requestPage(debounce: debounce, criteriaChanged: true);
  }

  void _requestPage({bool debounce = false, bool criteriaChanged = false}) {
    _debounce?.cancel();
    final request = ++_request;
    setState(() {
      _pending = true;
      _oldCriteria = _oldCriteria || criteriaChanged;
      _error = null;
    });
    if (debounce) {
      _debounce = Timer(
        const Duration(milliseconds: 280),
        () => _load(request),
      );
    } else {
      unawaited(_load(request));
    }
  }

  Future<void> _load(int request) async {
    try {
      final params = <String, dynamic>{
        'p_contract': widget.contractId,
        'p_offset': _page * _pageSize,
        'p_limit': _pageSize,
        if (!_worklist) ...{
          'p_search': _optional(_search.text),
          'p_filter': _filter,
          'p_zone': _optional(_zone.text),
          'p_contractor': _unassignedContractor
              ? ''
              : _optional(_contractor.text),
          'p_from': _from == null ? null : _iso(_from!),
          'p_to': _to == null ? null : _iso(_to!),
        },
      };
      final result = _record(
        await widget.client.rpc(
          _worklist ? 'install_worklist' : 'install_page',
          params: params,
        ),
      );
      if (!mounted || request != _request) return;
      final total = _count(result['total']);
      if (_page > 0 && _page * _pageSize >= total) {
        _page = total == 0 ? 0 : (total - 1) ~/ _pageSize;
        _requestPage();
        return;
      }
      setState(() {
        _result = result;
        if (_worklist) {
          _queueCounts = {
            'open_issues': result['total'],
            'missing_date': result['missing_dates'],
            'date_review': result['date_review'],
            'pad_pending': result['pad_pending'],
            'electrical_pending': result['electrical_pending'],
          };
        }
        _oldCriteria = false;
        _pending = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = error;
        _pending = false;
      });
    }
  }

  Future<void> _open(_Record record) async {
    if (_opening) return;
    _opening = true;
    final contract = widget.contractId;
    try {
      final changed = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _InstallationDetail(
          contractId: contract,
          client: widget.client,
          id: _value(record['pivot_id'] ?? record['id']),
          code: _value(record['code']),
          initialIssueId: _worklist ? _value(record['id']) : null,
          canEdit: _result?['can_edit'] == true,
          onUpload: widget.onUpload,
          onOpenDocument: widget.onOpenDocument,
        ),
      );
      if (mounted && contract == widget.contractId && changed == true) {
        _requestPage();
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _siteUpdates() async {
    if (_opening || _result?['can_edit'] != true) return;
    _opening = true;
    final contract = widget.contractId;
    try {
      final changed = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) =>
            _SiteUpdates(client: widget.client, contractId: contract),
      );
      if (mounted && contract == widget.contractId && changed == true) {
        _requestPage();
      }
    } finally {
      _opening = false;
    }
  }

  String get _dateScope => switch (_filter) {
    'commissioned' => 'المحضر',
    'dry' => 'الاختبار الجاف',
    'wet' => 'الاختبار المائي',
    _ => 'التركيب',
  };

  Future<void> _pickRange(bool from) async {
    final date = await _pickInstallationDate(
      context,
      title: from ? 'بداية فترة $_dateScope' : 'نهاية فترة $_dateScope',
      initial: from ? _from : _to,
    );
    if (!mounted || date == null) return;
    if (from && _to != null && date.isAfter(_to!) ||
        !from && _from != null && date.isBefore(_from!)) {
      showFeedback(
        context,
        'بداية الفترة تسبق نهايتها أو توافقها.',
        error: true,
      );
      return;
    }
    if (from) {
      _from = date;
    } else {
      _to = date;
    }
    _criteriaChanged();
  }

  void _selectFilter(String value) {
    _result = null;
    _filter = value;
    _criteriaChanged();
  }

  void _clearFilters() {
    _search.clear();
    _zone.clear();
    _contractor.clear();
    _unassignedContractor = false;
    _from = null;
    _to = null;
    _selectFilter(widget.followups ? 'open_issues' : 'all');
  }

  Widget _criteria() {
    final filters = widget.followups
        ? const [
            'open_issues',
            'missing_date',
            'date_review',
            'pad_pending',
            'electrical_pending',
          ]
        : _filters.keys.where((value) => value != 'open_issues');
    final selections = {...filters, _filter};
    final active = [
      !widget.followups && _filter != 'all',
      _zone.text.isNotEmpty,
      _contractor.text.isNotEmpty,
      _from != null,
      _to != null,
    ].where((value) => value).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.followups) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final filter in selections)
                ChoiceChip(
                  selected: _filter == filter,
                  label: Wrap(
                    spacing: 7,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(_filters[filter]!),
                      if (_queueCounts[filter] case final num count)
                        Text(
                          _number(context, count.toInt()),
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: _filter == filter
                                    ? Theme.of(context).colorScheme.primary
                                    : mutedInk,
                              ),
                        ),
                    ],
                  ),
                  onSelected: (_) => _selectFilter(filter),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!_worklist) ...[
              _queryField(
                _search,
                'بحث بالكود أو السيريال أو القاعدة',
                width: 330,
              ),
              WorkspaceFilterToggle(
                expanded: _filtersExpanded,
                count: active,
                onPressed: () =>
                    setState(() => _filtersExpanded = !_filtersExpanded),
              ),
            ],
            if (_result?['can_edit'] == true)
              OutlinedButton.icon(
                onPressed: _pending ? null : _siteUpdates,
                icon: const Icon(Icons.edit_note, size: 18),
                label: Text(ui('تسجيل تحديثات الموقع')),
              ),
            CompactIconAction(
              icon: Icons.refresh,
              tooltip: uiOpt('تحديث'),
              onPressed: _pending ? null : _requestPage,
            ),
          ],
        ),
        if (_filtersExpanded && !_worklist) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!widget.followups)
                SizedBox(
                  width: 205,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(_filter),
                    isExpanded: true,
                    initialValue: _filter,
                    decoration: InputDecoration(
                      labelText: uiOpt('حالة النقطة'),
                    ),
                    items: [
                      for (final filter in selections)
                        DropdownMenuItem(
                          value: filter,
                          child: Text(_filters[filter]!),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) _selectFilter(value);
                    },
                  ),
                ),
              _queryField(_zone, 'الزون', width: 130),
              _queryField(_contractor, 'المقاول', width: 180),
              for (final start in [true, false])
                OutlinedButton.icon(
                  onPressed: () => _pickRange(start),
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    ui(
                      start
                          ? _from == null
                                ? 'تاريخ $_dateScope من'
                                : 'من ${_dateLabel(context, _iso(_from!))}'
                          : _to == null
                          ? 'تاريخ $_dateScope إلى'
                          : 'إلى ${_dateLabel(context, _iso(_to!))}',
                    ),
                  ),
                ),
              if (active > 0 || _search.text.isNotEmpty)
                TextButton(
                  onPressed: _clearFilters,
                  child: Text(ui('مسح التصفيات')),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _queryField(
    TextEditingController controller,
    String label, {
    required double width,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: uiOpt(label),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          prefixIcon: identical(controller, _search)
              ? const Icon(Icons.search)
              : null,
        ),
        onChanged: (_) {
          if (identical(controller, _contractor)) _unassignedContractor = false;
          _criteriaChanged(debounce: true);
        },
        onSubmitted: (_) => _criteriaChanged(),
      ),
    );
  }

  Widget _code(_Record record) => OutlinedButton(
    style: workspaceDataLinkStyle(context),
    onPressed: _oldCriteria ? null : () => _open(record),
    child: Text(
      _display(record['code']),
      textDirection: TextDirection.ltr,
      softWrap: true,
    ),
  );

  Widget _statusBadge(_Record record) {
    final complete =
        record['installed'] == true &&
        record['electrical'] == true &&
        record['held'] != true;
    final attention =
        record['held'] == true || (record['installed'] == true && !complete);
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: complete
            ? colors.primaryContainer
            : attention
            ? colors.tertiaryContainer
            : controlFill,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          ui(_installationStatus(record)),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: complete
                ? colors.onPrimaryContainer
                : attention
                ? colors.onTertiaryContainer
                : mutedInk,
          ),
        ),
      ),
    );
  }

  Widget _tableRow(_Record? record) {
    final header = record == null;
    final style = header
        ? Theme.of(context).textTheme.labelLarge?.copyWith(
            color: mutedInk,
            fontWeight: FontWeight.w700,
          )
        : null;
    Widget text(String value, {bool identifier = false}) => Text(
      header ? ui(value) : value,
      textDirection: identifier ? TextDirection.ltr : null,
      style: style,
    );
    final columns = _worklist
        ? <Widget>[
            header ? text('النقطة') : _code(record),
            text(header ? 'بند المتابعة' : _display(record['title'])),
            text(header ? 'موعد المتابعة' : _issueDateLabel(context, record)),
            text(header ? 'الأولوية' : _issuePriority(record)),
          ]
        : <Widget>[
            header ? text('النقطة') : _code(record),
            text(
              header ? 'الزون' : _display(record['zone']),
              identifier: !header,
            ),
            text(header ? 'المقاول' : _display(record['contractor'])),
            header ? text('التركيب والكهرباء') : _statusBadge(record),
            text(
              header
                  ? 'تاريخ التركيب'
                  : _dateLabel(context, record['installed_on']),
            ),
            text(
              header
                  ? 'محضر مستقبل مصر'
                  : _dateLabel(context, record['foe_on']),
            ),
          ];
    final widths = _worklist ? const [2, 5, 3, 2] : const [2, 1, 3, 3, 3, 3];
    return Container(
      decoration: BoxDecoration(
        color: header ? financeSoft : Colors.white,
        border: const Border(bottom: BorderSide(color: hairline)),
      ),
      constraints: BoxConstraints(minHeight: header ? 40 : 50),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          for (final (index, child) in columns.indexed)
            Expanded(
              flex: widths[index],
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: child,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _compactRow(_Record record) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _code(record),
            if (_worklist) ...[
              RecordValue(
                label: 'بند المتابعة',
                value: _display(record['title']),
              ),
              RecordValue(
                label: 'موعد المتابعة',
                value: _issueDateLabel(context, record),
              ),
              if (record['blocking'] == true) Text(ui('يعطّل العمل')),
            ] else ...[
              RecordValue(
                label: 'الزون',
                value: _display(record['zone']),
                identifier: true,
              ),
              RecordValue(
                label: 'المقاول',
                value: _display(record['contractor']),
              ),
              RecordValue(
                label: 'التركيب والكهرباء',
                value: _installationStatus(record),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final rows = _records(result?['rows']);
    final total = _count(result?['total']);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 770 ||
            MediaQuery.textScalerOf(context).scale(16) > 22;
        final gutter = mobile ? 16.0 : 24.0;
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.heading case final banner?) ...[
                      banner,
                      const SizedBox(height: 16),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.start,
                        spacing: 12,
                        overflowSpacing: 8,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              ui(
                                widget.followups
                                    ? 'متابعة التركيبات'
                                    : 'سجل نقاط التركيب',
                              ),
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (!widget.followups)
                            InstallationEntryButton(
                              client: widget.client,
                              contractId: widget.contractId,
                              canEdit: _result?['can_edit'] == true,
                              employeeId: widget.employeeId,
                              onChanged: _requestPage,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: hairline),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
                        child: _criteria(),
                      ),
                    ),
                    if (_pending) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: MediaQuery.disableAnimationsOf(context)
                            ? .5
                            : null,
                        semanticsLabel: 'جارٍ تحميل النتائج',
                      ),
                    ],
                    if (_error case final error?) ...[
                      EmptyNotice(
                        _installationError(error, 'تعذّر تحميل النتائج.'),
                      ),
                      OutlinedButton(
                        onPressed: _requestPage,
                        child: Text(ui('إعادة المحاولة')),
                      ),
                    ],
                    if (result != null && _error == null) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Semantics(
                            liveRegion: !_pending,
                            child: Text(
                              _worklist
                                  ? bi(
                                      'Open items · ${_number(context, total)}',
                                      'بنود مفتوحة: ${_number(context, total)}',
                                    )
                                  : bi(
                                      'Pivots · ${_number(context, total)}',
                                      'عدد النقاط: ${_number(context, total)}',
                                    ),
                            ),
                          ),
                        ],
                      ),
                      if (rows.isEmpty && !_pending)
                        EmptyNotice(
                          _worklist
                              ? 'لا توجد بنود متابعة مفتوحة.'
                              : 'لا توجد نقاط مطابقة.',
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (rows.isNotEmpty) ...[
              if (!compact)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverToBoxAdapter(child: _tableRow(null)),
                ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, index) {
                    final row = rows[index];
                    return KeyedSubtree(
                      key: ValueKey(row['id']),
                      child: compact ? _compactRow(row) : _tableRow(row),
                    );
                  },
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 16),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: WorkspacePager(
                      page: _page,
                      hasNext: (_page + 1) * _pageSize < total,
                      totalPages: (total + _pageSize - 1) ~/ _pageSize,
                      enabled: !_pending,
                      onChanged: (page) {
                        _page = page;
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        _requestPage(criteriaChanged: true);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

String _installationStatus(_Record record) {
  if (record['held'] == true) return 'موقوف بتوجيه مستقبل مصر';
  if (record['installed'] == true) {
    return record['electrical'] == true
        ? 'مركّب • الكهرباء مؤكدة'
        : 'مركّب • بانتظار الكهرباء';
  }
  return record['electrical'] == true
      ? 'الكهرباء مؤكدة • بانتظار التركيب'
      : 'بانتظار التركيب';
}

String _issuePriority(_Record record) =>
    record['blocking'] == true ? 'يعطّل العمل' : 'متابعة عادية';

Future<DateTime?> _pickInstallationDate(
  BuildContext context, {
  required String title,
  DateTime? initial,
}) => showWorkspaceDialog<DateTime>(
  context: context,
  builder: (_) => WorkspaceDateDialog(
    title: title,
    firstDate: DateTime(1900),
    lastDate: DateTime(2100, 12, 31),
    initialDate: initial != null && initial.year >= 1900 && initial.year <= 2100
        ? initial
        : null,
  ),
);
