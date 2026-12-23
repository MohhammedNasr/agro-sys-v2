import '../core/paging.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/design.dart';
import 'installations.dart';

typedef _Json = Map<String, dynamic>;

const _all = 'الكل';
const _groups = {
  'ug': 'UG',
  'tanta': 'طنطا',
  'eldeeb': 'الديب',
  'international': 'الدولية',
};
const _metrics = {
  'assigned': 'القواعد المسندة',
  'received': 'النقاط المستلمة من مستقبل مصر',
  'installed': 'المركّب',
  'remaining': 'المتبقي من النقاط المسجلة',
  'dry': 'الاختبار الجاف',
  'wet': 'الاختبار المائي',
  'handover': 'محاضر مستقبل مصر الموقّعة',
  'coico_signed': 'توقيع COICO',
  'electricity_pending': 'بانتظار الكهرباء',
  'held': 'موقوف بتوجيه مستقبل مصر',
  'undated_installation': 'تركيب يحتاج تأكيد التاريخ',
};

int _count(_Json row, String key) => (row[key] as num?)?.toInt() ?? 0;

List<_Json> _rows(_Json data, String key) =>
    (data[key] as List? ?? const []).cast<_Json>();

String _number(BuildContext context, num value) => NumberFormat.decimalPattern(
  Localizations.localeOf(context).toString(),
).format(value);

String _iso(DateTime date) => DateFormat('yyyy-MM-dd', 'en').format(date);
String _date(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatCompactDate(date);

class InstallationReports extends StatefulWidget {
  const InstallationReports({
    super.key,
    required this.contractId,
    required this.client,
    required this.report,
    this.heading,
    this.employeeId,
  });

  final String contractId;
  final SupabaseClient client;
  final String report;
  final Widget? heading;
  final String? employeeId;

  @override
  State<InstallationReports> createState() => _InstallationReportsState();
}

class _InstallationReportsState extends State<InstallationReports> {
  final _tableScroll = ScrollController();
  DateTime? _from;
  DateTime? _to;
  String? _zone;
  String? _contractor;
  late Future<_Json> _result;

  bool _filtersExpanded = false;

  bool get _summary => widget.report == 'summary';
  bool get _handover => widget.report == 'handover';
  bool get _period => _from != null || _to != null;

  @override
  void initState() {
    super.initState();
    _result = _load();
  }

  @override
  void didUpdateWidget(covariant InstallationReports oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contractId != widget.contractId ||
        oldWidget.client != widget.client ||
        oldWidget.report != widget.report) {
      _zone = _contractor = null;
      _from = _to = null;
      _filtersExpanded = false;
      _result = _load();
    }
  }

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  _Json get _params => {
    'p_contract_id': widget.contractId,
    'p_report': widget.report,
    'p_zone': _zone,
    'p_contractor': _contractor,
    'p_from': _from == null ? null : _iso(_from!),
    'p_to': _to == null ? null : _iso(_to!),
  };

  Future<_Json> _load() async =>
      (await widget.client.rpc('installation_report', params: _params))
          as _Json;

  void _change(VoidCallback update) {
    setState(() {
      update();
      _result = _load();
    });
  }

  Future<void> _pickDate(DateTime now, {required bool from}) async {
    final date = await showWorkspaceDialog<DateTime>(
      context: context,
      builder: (context) => WorkspaceDateDialog(
        title: from ? 'تاريخ البداية' : 'تاريخ النهاية',
        firstDate: from ? DateTime(2000) : (_from ?? DateTime(2000)),
        lastDate: from ? (_to ?? now) : now,
        initialDate: from ? (_from ?? _to ?? now) : (_to ?? now),
      ),
    );
    if (!mounted || date == null) return;
    _change(() {
      if (from) {
        _from = date;
      } else {
        _to = date;
      }
    });
  }

  Future<void> _drill(
    String metric,
    String title, {
    String? zone,
    String? contractor,
    bool entireContract = false,
  }) {
    final params = _params;
    params['p_zone'] = zone ?? _zone;
    params['p_contractor'] = contractor ?? _contractor;
    if (entireContract) {
      params['p_zone'] = null;
      params['p_contractor'] = null;
      params['p_from'] = null;
      params['p_to'] = null;
    }
    return showWorkspaceDialog<void>(
      context: context,
      builder: (context) => _ReportPoints(
        client: widget.client,
        params: {...params, 'p_metric': metric},
        title: title,
        scope: [
          params['p_zone'],
          params['p_contractor'],
          if (!entireContract && _from != null) 'من ${_date(context, _from!)}',
          if (!entireContract && _to != null) 'إلى ${_date(context, _to!)}',
        ].whereType<String>().join(' · '),
      ),
    );
  }

  Widget _select(
    String label,
    String? value,
    List<String> options,
    ValueChanged<String?> onChanged,
    double width,
  ) => SizedBox(
    width: width,
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: options.contains(value) ? value : null,
      isExpanded: true,
      hint: const Text(_all),
      decoration: InputDecoration(labelText: uiOpt(label)),
      items: [
        const DropdownMenuItem<String>(child: Text(_all)),
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: Text(ui(option), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
  );

  Widget _dateFilter(String label, DateTime? date, VoidCallback action) =>
      OutlinedButton.icon(
        onPressed: action,
        icon: const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text(
          ui(date == null ? label : '$label · ${_date(context, date)}'),
        ),
      );

  Widget _filters(_Json data, double width) {
    final today =
        DateTime.tryParse(data['report_date'] as String? ?? '') ??
        DateUtils.dateOnly(DateTime.now());
    final zones = (data['zones'] as List? ?? const []).cast<String>();
    final contractors = (data['contractors'] as List? ?? const [])
        .cast<String>();
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        WorkspaceFilterToggle(
          expanded: _filtersExpanded,
          count: [
            _zone,
            _contractor,
            _from,
            _to,
          ].where((v) => v != null).length,
          onPressed: () => setState(() => _filtersExpanded = !_filtersExpanded),
        ),
        if (_filtersExpanded) ...[
          _select(
            'الزون',
            _zone,
            zones,
            (zone) => _change(() => _zone = zone),
            width,
          ),
          _select(
            _handover ? 'مجموعة المقاولين' : 'المقاول',
            _contractor,
            contractors,
            (contractor) => _change(() => _contractor = contractor),
            width,
          ),
          _dateFilter('من تاريخ', _from, () => _pickDate(today, from: true)),
          _dateFilter('إلى تاريخ', _to, () => _pickDate(today, from: false)),
          OutlinedButton(
            onPressed: () => _quickPeriod(today, month: false),
            child: Text(ui('اليوم')),
          ),
          OutlinedButton(
            onPressed: () => _quickPeriod(today, month: true),
            child: Text(ui('هذا الشهر')),
          ),
          if (_period || _zone != null || _contractor != null)
            OutlinedButton(
              onPressed: () => _change(() {
                _from = _to = null;
                _zone = _contractor = null;
              }),
              child: Text(ui('مسح التصفيات')),
            ),
        ],
        if (!_filtersExpanded &&
            (_zone != null || _contractor != null || _period))
          Text(
            ui(
              [
                ?_zone,
                ?_contractor,
                if (_from != null) 'من ${_date(context, _from!)}',
                if (_to != null) 'إلى ${_date(context, _to!)}',
              ].join('  ·  '),
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        CompactIconAction(
          icon: Icons.refresh_rounded,
          tooltip: uiOpt('تحديث التقرير'),
          onPressed: () => _change(() {}),
        ),
      ],
    );
  }

  void _quickPeriod(DateTime today, {required bool month}) {
    _change(() {
      _from = month ? DateTime(today.year, today.month) : today;
      _to = today;
    });
  }

  Future<void> _editMappings(_Json data) async {
    final saved = await showWorkspaceDialog<bool>(
      context: context,
      builder: (context) => _ContractorMapping(
        client: widget.client,
        contractId: widget.contractId,
        names: (data['unmapped_names'] as List? ?? const []).cast<String>(),
        mappings: (data['group_mappings'] as _Json? ?? {})
            .cast<String, String>(),
      ),
    );
    if (mounted && saved == true) _change(() => _contractor = null);
  }

  Widget _value(
    int count,
    String metric,
    String title, {
    String? zone,
    String? contractor,
  }) => OutlinedButton(
    style: workspaceDataLinkStyle(context),
    onPressed: count == 0
        ? null
        : () => _drill(metric, title, zone: zone, contractor: contractor),
    child: Semantics(
      label: uiOpt('$title · ${_number(context, count)}'),
      excludeSemantics: true,
      child: Text(_number(context, count)),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FutureBuilder<_Json>(
      future: _result,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final data = snapshot.data ?? const <String, dynamic>{};
        final generated = DateTime.tryParse(
          data['report_date'] as String? ?? '',
        );
        final heading = switch (widget.report) {
          'summary' => 'ملخص التركيبات',
          'handover' => 'ملخص التركيب والتسليم',
          _ => 'مصفوفة التركيب حسب الزون والمقاول',
        };
        return ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 18, 32),
          children: [
            if (widget.heading case final banner?) ...[
              banner,
              const SizedBox(height: 16),
            ],
            Wrap(
              spacing: 18,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  ui(heading),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (_summary)
                  InstallationEntryButton(
                    client: widget.client,
                    contractId: widget.contractId,
                    employeeId: widget.employeeId,
                    onChanged: () => _change(() {}),
                  ),
              ],
            ),
            if (generated != null)
              Text(
                ui('تاريخ عرض الرصيد · ${_date(context, generated)}'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: mutedInk),
              ),
            const SizedBox(height: 16),
            if (snapshot.hasData)
              _filters(data, math.min(constraints.maxWidth - 36, 240)),
            if (!ready)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LinearProgressIndicator(),
              ),
            if (ready && snapshot.hasError)
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(ui('تعذّر تحميل تقرير التركيبات')),
                  OutlinedButton(
                    onPressed: () => _change(() {}),
                    child: Text(ui('إعادة المحاولة')),
                  ),
                ],
              ),
            if (ready && snapshot.hasData) ...[
              const SizedBox(height: 18),
              if (_period)
                Text(
                  ui(
                    _summary
                        ? 'تُحسب أحداث التنفيذ والتسليم والاختبارات المؤرخة ضمن الفترة. مؤشرات الرصيد تعرض الحالة الحالية.'
                        : 'أعداد الفترة تعتمد على تاريخ التركيب الفعلي وتاريخ المحضر الموقّع.',
                  ),
                ),
              if (_summary)
                _summaryContent(data, constraints.maxWidth - 36)
              else ...[
                if (_handover &&
                    data['can_map'] == true &&
                    (data['unmapped_names'] as List? ?? const []).isNotEmpty)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: () => _editMappings(data),
                      child: Text(ui('ربط أسماء المقاولين بالمجموعات')),
                    ),
                  ),
                _matrix(data),
              ],
            ],
          ],
        );
      },
    ),
  );

  Widget _summaryContent(_Json data, double width) {
    final totals = data['totals'] as _Json? ?? const <String, dynamic>{};
    final progress = data['progress'] as _Json? ?? const <String, dynamic>{};
    final target = _count(progress, 'target');
    final registered = _count(progress, 'registered');
    final installed = _count(progress, 'installed');
    final contractScope = _zone != null || _contractor != null || _period
        ? ' · العقد بالكامل'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          ui('تقدّم التركيب$contractScope'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 10,
          children: [
            SizedBox(
              width: width > 660 ? (width - 16) / 2 : width,
              child: _progress(
                'من مستهدف العقد',
                installed,
                target,
                contractual: true,
              ),
            ),
            SizedBox(
              width: width > 660 ? (width - 16) / 2 : width,
              child: _progress('من النقاط المسجلة', installed, registered),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          ui('إجماليات النقاط'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        Table(
          columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth()},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: const TableBorder(
            horizontalInside: BorderSide(color: hairline),
          ),
          children: [
            for (final metric in _metrics.entries)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8),
                    child: Text(metric.value),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: _value(
                      _count(totals, metric.key),
                      metric.key,
                      metric.value,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          ui('التركيب بالزون والمقاول'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        _stacked(data),
      ],
    );
  }

  Widget _progress(
    String label,
    int value,
    int total, {
    bool contractual = false,
  }) {
    final ratio = total == 0 ? null : value / total;
    final percent = ratio == null
        ? ''
        : NumberFormat(
            '0.0%',
            Localizations.localeOf(context).toString(),
          ).format(ratio);
    final valueText = _number(context, value);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(ui(label), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  style: workspaceDataLinkStyle(context),
                  onPressed: value == 0
                      ? null
                      : () => _drill(
                          'installed',
                          'المركّب في العقد',
                          entireContract: true,
                        ),
                  child: Text(
                    valueText,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      decoration: TextDecoration.underline,
                      decorationThickness: 1,
                    ),
                  ),
                ),
                if (contractual)
                  Text(
                    ui(
                      total == 0
                          ? 'المستهدف غير محدد'
                          : 'من ${_number(context, total)}',
                    ),
                  )
                else
                  OutlinedButton(
                    style: workspaceDataLinkStyle(context),
                    onPressed: total == 0
                        ? null
                        : () => _drill(
                            'registered',
                            'النقاط المسجلة في العقد',
                            entireContract: true,
                          ),
                    child: Text(ui('من ${_number(context, total)}')),
                  ),
                if (ratio != null) Text(percent),
              ],
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              minHeight: 5,
              value: ratio?.clamp(0.0, 1.0) ?? 0,
              semanticsLabel: label,
              borderRadius: BorderRadius.circular(8),
            ),
          ],
        ),
      ),
    );
  }

  static const _chartColors = [
    Color(0xff32674c),
    Color(0xff496692),
    Color(0xff95703b),
    Color(0xff855470),
    Color(0xff48878d),
    Color(0xff875243),
    Color(0xff606f35),
    Color(0xff68658d),
  ];

  Widget _stacked(_Json data) {
    final zones = _rows(
      data,
      'zone_totals',
    ).where((row) => _count(row, 'installed') > 0).toList();
    final contractors = _rows(data, 'contractor_totals')
        .where((row) => _count(row, 'installed') > 0)
        .map((row) => row['contractor'] as String)
        .toList();
    if (zones.isEmpty) return Text(ui('لا توجد تركيبات ضمن التصفية الحالية'));
    final cells = {
      for (final row in _rows(data, 'cells'))
        (row['zone'], row['contractor']): _count(row, 'installed'),
    };
    final maxValue = zones
        .map((row) => _count(row, 'installed'))
        .reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _horizontal(
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final row in zones)
                SizedBox(
                  width: 106,
                  child: Column(
                    children: [
                      _value(
                        _count(row, 'installed'),
                        'installed',
                        'المركّب في ${row['zone']}',
                        zone: row['zone'] as String,
                      ),
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: Column(
                          children: [
                            for (final (index, contractor)
                                in contractors.indexed)
                              if ((cells[(row['zone'], contractor)] ?? 0) > 0)
                                Tooltip(
                                  message:
                                      '$contractor · ${_number(context, cells[(row['zone'], contractor)]!)}',
                                  child: SizedBox(
                                    width: 54,
                                    height:
                                        180 *
                                        cells[(row['zone'], contractor)]! /
                                        maxValue,
                                    child: ColoredBox(
                                      color:
                                          _chartColors[index %
                                              _chartColors.length],
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          row['zone'] as String,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          _tableScroll,
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            for (final (index, contractor) in contractors.indexed)
              OutlinedButton(
                onPressed: () => _drill(
                  'installed',
                  'المركّب · $contractor',
                  contractor: contractor,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 12,
                      child: ColoredBox(
                        color: _chartColors[index % _chartColors.length],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: Text(contractor)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _horizontal(Widget child, ScrollController controller) => Scrollbar(
    controller: controller,
    thumbVisibility: true,
    notificationPredicate: (notification) =>
        notification.metrics.axis == Axis.horizontal,
    child: SingleChildScrollView(
      controller: controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 14),
      child: child,
    ),
  );

  Widget _matrix(_Json data) {
    final zones = _rows(data, 'zone_totals');
    final contractors = _rows(data, 'contractor_totals');
    if (zones.isEmpty) return Text(ui('لا توجد نقاط ضمن التصفية الحالية'));
    final totals = data['totals'] as _Json;
    final cells = {
      for (final row in _rows(data, 'cells'))
        (row['zone'], row['contractor']): row,
    };
    const eventLabels = {
      'installed': 'المركّب',
      'handover': 'المسلّم (Commissioned)',
    };
    final events = _handover ? ['installed', 'handover'] : ['installed'];
    return _horizontal(
      DataTable(
        columnSpacing: 18,
        headingRowHeight: _handover
            ? 72 * MediaQuery.textScalerOf(context).scale(1)
            : null,
        dataRowMinHeight: 56,
        dataRowMaxHeight: double.infinity,
        border: const TableBorder(
          verticalInside: BorderSide(color: hairline),
          horizontalInside: BorderSide(color: hairline),
        ),
        columns: [
          DataColumn(label: Text(ui('الزون'))),
          for (final contractor in contractors)
            for (final event in events)
              DataColumn(
                label: Text(
                  ui(
                    _handover
                        ? "${contractor['contractor']}\n${eventLabels[event]}"
                        : contractor['contractor'] as String,
                  ),
                ),
              ),
          for (final event in events)
            DataColumn(
              label: Text(
                ui(_handover ? 'الإجمالي\n${eventLabels[event]}' : 'الإجمالي'),
              ),
            ),
        ],
        rows: [
          for (final zoneTotal in [...zones, totals])
            DataRow(
              color: identical(zoneTotal, totals)
                  ? const WidgetStatePropertyAll(controlFill)
                  : null,
              cells: [
                DataCell(Text(ui(zoneTotal['zone'] as String? ?? 'الإجمالي'))),
                for (final contractorTotal in contractors)
                  for (final event in events)
                    DataCell(
                      _value(
                        _count(
                          identical(zoneTotal, totals)
                              ? contractorTotal
                              : cells[(
                                      zoneTotal['zone'],
                                      contractorTotal['contractor'],
                                    )] ??
                                    const <String, dynamic>{},
                          event,
                        ),
                        event,
                        [
                          eventLabels[event],
                          zoneTotal['zone'],
                          contractorTotal['contractor'],
                        ].whereType<String>().join(' · '),
                        zone: zoneTotal['zone'] as String?,
                        contractor: contractorTotal['contractor'] as String,
                      ),
                    ),
                for (final event in events)
                  DataCell(
                    _value(
                      _count(zoneTotal, event),
                      event,
                      [
                        eventLabels[event],
                        zoneTotal['zone'],
                      ].whereType<String>().join(' · '),
                      zone: zoneTotal['zone'] as String?,
                    ),
                  ),
              ],
            ),
        ],
      ),
      _tableScroll,
    );
  }
}

class _ReportPoints extends StatefulWidget {
  const _ReportPoints({
    required this.client,
    required this.params,
    required this.title,
    required this.scope,
  });

  final SupabaseClient client;
  final _Json params;
  final String title;
  final String scope;

  @override
  State<_ReportPoints> createState() => _ReportPointsState();
}

class _ReportPointsState extends State<_ReportPoints> {
  static const _pageSize = registerPageSize;
  int _page = 0;
  late Future<_Json> _result = _load();

  Future<_Json> _load() async =>
      (await widget.client.rpc(
            'installation_report_points',
            params: {
              ...widget.params,
              'p_offset': _page * _pageSize,
              'p_limit': _pageSize,
            },
          ))
          as _Json;

  void _showPage(int page) => setState(() {
    _page = page;
    _result = _load();
  });

  @override
  Widget build(BuildContext context) => Dialog(
    child: SafeArea(
      minimum: const EdgeInsets.all(12),
      child: SizedBox(
        width: 570,
        height: math.min(MediaQuery.sizeOf(context).height * .75, 640),
        child: FutureBuilder<_Json>(
          future: _result,
          builder: (context, snapshot) {
            final data = snapshot.data ?? const <String, dynamic>{};
            final points = _rows(data, 'points');
            final total = _count(data, 'total');
            final loading = snapshot.connectionState != ConnectionState.done;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ui(widget.title),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    CompactIconAction(
                      icon: Icons.close_rounded,
                      tooltip: uiOpt('إغلاق'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                if (widget.scope.isNotEmpty) Text(widget.scope),
                if (!loading && snapshot.hasData)
                  Text(ui('عدد النقاط · ${_number(context, total)}')),
                if (loading) const LinearProgressIndicator(),
                Expanded(child: _pointList(context, snapshot, points)),
                if (snapshot.hasData && !snapshot.hasError)
                  Center(
                    child: WorkspacePager(
                      page: _page,
                      totalPages: (total / _pageSize).ceil(),
                      hasNext: (_page + 1) * _pageSize < total,
                      enabled: !loading,
                      onChanged: _showPage,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _pointList(
    BuildContext context,
    AsyncSnapshot<_Json> snapshot,
    List<_Json> points,
  ) {
    if (snapshot.hasError) {
      return Center(
        child: Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(ui('تعذّر تحميل النقاط')),
            OutlinedButton(
              onPressed: () => _showPage(_page),
              child: Text(ui('إعادة المحاولة')),
            ),
          ],
        ),
      );
    }
    if (points.isEmpty && snapshot.connectionState == ConnectionState.done) {
      return Center(child: Text(ui('لا توجد نقاط مطابقة')));
    }
    return ListView.separated(
      key: ValueKey(_page),
      itemCount: points.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final point = points[index];
        final date = DateTime.tryParse(point['event_on'] as String? ?? '');
        return ListTile(
          title: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SelectableText(
              point['code'] as String,
              textDirection: TextDirection.ltr,
            ),
          ),
          subtitle: Text(
            [
              point['zone'],
              point['contractor'],
              if (date != null) _date(context, date),
            ].whereType<String>().join(' · '),
          ),
        );
      },
    );
  }
}

class _ContractorMapping extends StatefulWidget {
  const _ContractorMapping({
    required this.client,
    required this.contractId,
    required this.names,
    required this.mappings,
  });

  final SupabaseClient client;
  final String contractId;
  final List<String> names;
  final Map<String, String> mappings;

  @override
  State<_ContractorMapping> createState() => _ContractorMappingState();
}

class _ContractorMappingState extends State<_ContractorMapping> {
  String? _name;
  String? _group;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    if (_saving || _name == null) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.client.rpc<void>(
        'install_set_contractor_group',
        params: {
          'p_contract': widget.contractId,
          'p_contractor': _name,
          'p_group': _group,
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ui('ربط مقاول بمجموعة'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  CompactIconAction(
                    icon: Icons.close_rounded,
                    tooltip: uiOpt('إغلاق'),
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: uiOpt('اسم المقاول في السجل'),
                ),
                isExpanded: true,
                initialValue: _name,
                items: [
                  for (final name in widget.names)
                    DropdownMenuItem(
                      value: name,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (name) => setState(() {
                        _name = name;
                        _group = widget.mappings[name];
                      }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(_name),
                decoration: InputDecoration(
                  labelText: uiOpt('المجموعة المعتمدة'),
                ),
                isExpanded: true,
                initialValue: _group,
                items: [
                  DropdownMenuItem(child: Text(ui('عرض الاسم كما في السجل'))),
                  for (final group in _groups.entries)
                    DropdownMenuItem(
                      value: group.key,
                      child: Text(group.value),
                    ),
                ],
                onChanged: _saving || _name == null
                    ? null
                    : (group) => setState(() => _group = group),
              ),
              if (_failed)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(ui('تعذّر حفظ الربط. أعد المحاولة.')),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: Text(ui('إلغاء')),
                  ),
                  FilledButton(
                    onPressed: _saving || _name == null ? null : _save,
                    child: Text(ui(_saving ? 'جارٍ الحفظ' : 'حفظ')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
