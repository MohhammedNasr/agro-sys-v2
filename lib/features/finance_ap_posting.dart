part of 'finance.dart';

abstract interface class _PostingSource {
  String get module;
  Data get setup;
  bool get admin;
  bool get busy;
  String get parentError;
  Future<dynamic> Function(String, Data) get request;
  Future<bool> Function(String, String, String) get confirm;
  VoidCallback get review;
}

class _LedgerPosting extends StatefulWidget {
  const _LedgerPosting({required this.source, required this.back});
  final _PostingSource source;
  final VoidCallback back;

  @override
  State<_LedgerPosting> createState() => _LedgerPostingState();
}

const _apModes = {'draft': 'مسودة', 'final': 'نهائي'};
const _apEvents = {
  'all': 'جميع القيود المؤهلة',
  'new': 'غير المنقولة',
  'transferred': 'المسودات المنقولة',
};
const _apStyles = {'summary': 'ملخص', 'detail': 'تفصيلي'};
const _yesNo = {'yes': 'نعم', 'no': 'لا'};

class _LedgerPostingState extends State<_LedgerPosting>
    with _FinanceFields<_LedgerPosting> {
  _PostingSource get origin => widget.source;
  String get module => origin.module;
  String get party => module == 'AP' ? 'الموردين' : 'العملاء';
  Data get ledger => origin.setup['ledger'];
  Map<String, String> get kinds => {
    'all': 'كل الفئات',
    ...categories[module]!,
    'opening': 'أرصدة افتتاحية',
  };
  late final Data input = {
    'source': module,
    'ledger': ledger['name'],
    'category': 'all',
    'unit': '',
    'end': dayKey(DateTime.now()),
    'mode': 'draft',
    'events': 'all',
    'report': 'summary',
    'transfer': true,
    'post': false,
    'batch': '',
    'from_batch': '',
    'identifiers': false,
    'notes': '',
    'notify': false,
  };
  bool busy = false, details = false;
  int limit = 25;
  String error = '';
  Data? result;
  List<Data>? history;

  String _effect(Data p) => !p['transfer']
      ? 'تقرير فقط، دون نقل أو ترحيل.'
      : p['post']
      ? 'ترحيل نهائي يؤثر في الأرصدة ولا يمكن تعديله. يجب أن تكون فترة $party مفتوحة لكل قيد.'
      : 'نقل القيود الجديدة إلى دفعة مسودة في الأستاذ العام للمراجعة دون التأثير في الأرصدة.';

  String _total(Data r) =>
      '${money(r['amount'], ledger['scale'])} ${ledger['currency']}';

  void _change(String key, dynamic value) => setState(() {
    error = '';
    input[key] = value;
    input['post'] = input['transfer'] && input['mode'] == 'final';
    if (input['transfer'] &&
        !input['post'] &&
        input['events'] == 'transferred') {
      input['events'] = 'all';
    }
    if (input['events'] != 'transferred') input['from_batch'] = '';
    if (!input['transfer']) input['batch'] = '';
  });

  void _display(Data? report) {
    result = report;
    details = report?['parameters']['report'] == 'detail';
    limit = 25;
    error = '';
  }

  Future<void> _fetch(String action, {int? id}) async {
    if (busy) return;
    final submitting = action == '${module.toLowerCase()}_gl_submit';
    final params = submitting ? result!['parameters'] as Data : {...input};
    if (submitting) {
      final ok = await origin.confirm(
        params['post'] ? 'تأكيد الترحيل النهائي' : 'تأكيد تقديم الطلب',
        'عدد القيود ${result!['count']}، إجمالي المدين ${_total(result!)}.\n${_effect(params)}',
        params['post'] ? 'ترحيل نهائي' : 'تأكيد الطلب',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (action == '${module.toLowerCase()}_gl_history') {
        history = (await origin.request(action, {}) as List).cast<Data>();
        _display(null);
        return;
      }
      final Data response = await origin.request(action, {
        if (id != null) 'id': id else 'parameters': params,
        if (submitting) 'expected': result!['expected'],
      });
      if (!mounted) return;
      _display({'parameters': params, ...response});
      if (submitting && params['notify']) {
        showFeedback(
          context,
          'اكتمل طلب المحاسبة رقم ${response['request_id']}',
        );
      }
    } on PostgrestException catch (e) {
      if (action == '${module.toLowerCase()}_gl_submit') _display(null);
      error =
          _messages[e.message] ??
          'تعذر إتمام طلب المحاسبة (${e.code}). راجع سجل الطلبات.';
    } catch (_) {
      if (action == '${module.toLowerCase()}_gl_submit') _display(null);
      error = 'تعذر الاتصال. تحقق من سجل الطلبات قبل إعادة المحاولة.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _title(String label) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 12),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          ui(label),
          style: const TextStyle(
            color: financeOlive,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    ),
  );

  Widget _button(String label, VoidCallback onPressed) => OutlinedButton(
    style: OutlinedButton.styleFrom(foregroundColor: financeOlive),
    onPressed: onPressed,
    child: Text(ui(label)),
  );

  Widget _primary(String label, VoidCallback? onPressed) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: financeOlive,
      foregroundColor: Colors.white,
    ),
    onPressed: onPressed,
    child: Text(ui(label)),
  );

  Widget _choice(String key, String label, Map<String, String> options) =>
      _filter(label, input[key], options, (v) => _change(key, v), width: 228);

  Widget _flag(String key, String label) => _filter(
    label,
    input[key] ? 'yes' : 'no',
    _yesNo,
    (v) => _change(key, v == 'yes'),
    width: 228,
  );

  List<Widget> _form() {
    final bool transfer = input['transfer'];
    final bool draft = input['mode'] == 'draft';
    return [
      _wrap([
        const RecordValue(label: 'اسم الطلب', value: 'Post to General Ledger'),
        RecordValue(label: 'التنفيذ', value: ui('فور تأكيد الطلب')),
        _button(
          'سجل الطلبات',
          () => _fetch('${module.toLowerCase()}_gl_history'),
        ),
      ]),
      _title('المعايير الأساسية'),
      _wrap([
        RecordValue(
          label: 'الدفتر المساعد',
          value: ui('حسابات $party ($module)'),
        ),
        RecordValue(label: 'دفتر الأستاذ العام', value: input['ledger']),
        RecordValue(label: 'العملة', value: ledger['currency']),
      ]),
      const SizedBox(height: 16),
      _wrap([
        _choice('category', 'فئة العملية', kinds),
        _choice('unit', 'وحدة الأعمال', {
          '': 'جميع الوحدات',
          for (final e in (origin.setup['units'] as Map).entries)
            e.key: '${e.key} · ${e.value[0]}',
        }),
        OutlinedButton.icon(
          onPressed: () async {
            final date = await _pickDate(context, input['end']);
            if (mounted && date != null) _change('end', date);
          },
          icon: const Icon(
            Icons.date_range_outlined,
            color: financeOlive,
            size: 18,
          ),
          label: Text(ui("حتى تاريخ ${input['end']}")),
        ),
        _choice(
          'mode',
          'وضع المحاسبة',
          origin.admin ? _apModes : const {'draft': 'مسودة'},
        ),
        _choice('events', 'القيود المطلوب معالجتها', {
          for (final e in _apEvents.entries)
            if (e.key != 'transferred' || !draft || !transfer) e.key: e.value,
        }),
        if (input['events'] == 'transferred')
          _text(
            'دفعة سابقة (اختياري)',
            input['from_batch'],
            (v) => input['from_batch'] = v,
            width: 228,
            max: 100,
          ),
        _choice('report', 'نمط التقرير', _apStyles),
      ]),
      _title('خيارات الترحيل'),
      _wrap([
        _flag('transfer', 'نقل إلى الأستاذ العام'),
        if (transfer && origin.admin)
          _filter(
            'ترحيل نهائي في الأستاذ العام',
            draft ? 'no' : 'yes',
            _yesNo,
            (v) => _change('mode', v == 'yes' ? 'final' : 'draft'),
            width: 228,
          )
        else
          RecordValue(label: 'ترحيل نهائي في الأستاذ العام', value: ui('لا')),
        if (transfer)
          _text(
            'اسم الدفعة (تلقائي إذا تُرك فارغاً)',
            input['batch'],
            (v) => input['batch'] = v,
            width: 254,
            max: 100,
          ),
        _flag('identifiers', 'تضمين معرّفات المعاملات'),
      ]),
      const SizedBox(height: 12),
      ColoredBox(
        color: financeSelection,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _effect(input),
            style: const TextStyle(color: financeOlive),
          ),
        ),
      ),
      const SizedBox(height: 16),
      _wrap([
        _text(
          'ملاحظات التقديم',
          input['notes'],
          (v) => input['notes'] = v,
          width: 440,
          max: 400,
        ),
        SizedBox(
          width: 315,
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: financeOlive,
            controlAffinity: ListTileControlAffinity.leading,
            value: input['notify'],
            onChanged: (v) => _change('notify', v!),
            title: Text(ui('إشعار داخل التطبيق عند الانتهاء')),
          ),
        ),
      ]),
      ActionFooter(
        actions: [
          _button('إلغاء', widget.back),
          _primary(
            'معاينة القيود',
            () => _fetch('${module.toLowerCase()}_gl_preview'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _report(Data r) {
    final Data p = r['parameters'];
    final preview = r['request_id'] == null;
    final bool transfer = p['transfer'];
    final blocked = r['blocked'] > 0;
    final rows = (r['rows'] as List).cast<Data>();
    final visible = details ? rows : rows.where((row) => row['issue'] != '');
    final String batch = r['batch'] ?? p['batch'];
    return [
      _title(preview ? 'معاينة الطلب' : 'تقرير الطلب رقم ${r['request_id']}'),
      _wrap([
        RecordValue(label: 'الدفتر', value: p['ledger']),
        RecordValue(
          label: 'وضع المحاسبة',
          value: ui(transfer ? _apModes[p['mode']]! : 'تقرير فقط'),
        ),
        RecordValue(label: 'حتى تاريخ', value: p['end'], identifier: true),
        RecordValue(label: 'فئة العملية', value: ui(kinds[p['category']]!)),
        RecordValue(
          label: 'وحدة الأعمال',
          value: p['unit'] == '' ? ui('الكل') : p['unit'],
        ),
        RecordValue(label: 'القيود', value: ui(_apEvents[p['events']]!)),
        if (p['from_batch'] != '')
          RecordValue(label: 'الدفعة السابقة', value: p['from_batch']),
        if (transfer)
          RecordValue(
            label: 'دفعة الأستاذ العام',
            value: batch.isEmpty ? ui('تلقائي') : batch,
            selectable: true,
          ),
        if (p['notes'] != '')
          RecordValue(label: 'ملاحظات التقديم', value: p['notes']),
      ]),
      const SizedBox(height: 12),
      Text(
        ui(
          preview
              ? _effect(p)
              : !transfer
              ? 'تم حفظ التقرير دون نقل أو ترحيل.'
              : p['post']
              ? 'تم الترحيل النهائي في الأستاذ العام.'
              : 'تم نقل الدفعة كمسودة دون التأثير في الأرصدة.',
        ),
      ),
      _title(
        'عدد القيود ${r['count']}  ·  إجمالي المدين والدائن لكل جانب ${_total(r)}',
      ),
      if (rows.isEmpty) Text(ui(_messages['ap_no_entries']!)),
      if (blocked)
        Text(
          ui(
            'قيود بها مشكلات (${r['blocked']})${transfer ? ' — يتوقف نقل الدفعة بالكامل حتى معالجة المشكلات.' : ''}',
          ),
          style: const TextStyle(color: _financeError),
        ),
      if (rows.isNotEmpty)
        _wrap([
          _button(
            details ? 'عرض الملخص' : 'عرض التفاصيل',
            () => setState(() {
              limit = 25;
              details = !details;
            }),
          ),
        ]),
      for (final row in visible.take(limit)) ...[
        const Divider(),
        _wrap([
          RecordValue(
            label: kinds[row['kind']]!,
            value: row['ref'],
            selectable: true,
          ),
          RecordValue(
            label: 'تاريخ القيد',
            value: row['day'],
            identifier: true,
          ),
          RecordValue(label: 'الوحدة', value: row['unit']),
          RecordValue(label: 'المبلغ', value: _total(row), identifier: true),
          if (row['previous_batch'] != null)
            RecordValue(label: 'دفعة سابقة', value: row['previous_batch']),
          if (p['identifiers']) ...[
            RecordValue(
              label: 'رقم القيد',
              value: row['id'].toString(),
              identifier: true,
            ),
            if (row['party'] != null)
              RecordValue(
                label: module == 'AP' ? 'المورد' : 'العميل',
                value: row['party'],
              ),
            if (row['invoice'] != null)
              RecordValue(
                label: module == 'AP' ? 'رقم الفاتورة' : 'رقم المعاملة',
                value: row['invoice'],
              ),
          ],
        ]),
        if (row['issue'] != '')
          Text(
            ui(_messages[row['issue']]!),
            style: const TextStyle(color: _financeError),
          ),
      ],
      if (visible.length > limit)
        _button('عرض المزيد', () => setState(() => limit += 25)),
      const SizedBox(height: 16),
      ActionFooter(
        actions: [
          if (preview) ...[
            _button('إلغاء', widget.back),
            _button('تعديل المعايير', () => setState(() => _display(null))),
            _primary(
              'تقديم الطلب',
              rows.isEmpty || (transfer && blocked)
                  ? null
                  : () => _fetch('${module.toLowerCase()}_gl_submit'),
            ),
          ] else ...[
            _button(
              'رجوع',
              history == null
                  ? widget.back
                  : () => setState(() => _display(null)),
            ),
            _button(
              'سجل الطلبات',
              () => _fetch('${module.toLowerCase()}_gl_history'),
            ),
            if (transfer) _primary('مراجعة قيود $party', origin.review),
          ],
        ],
      ),
    ];
  }

  List<Widget> _history() => [
    _title('آخر ٢٠ طلباً'),
    if (history!.isEmpty) Text(ui('لا توجد طلبات سابقة.')),
    for (final h in history!)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _button(
          "طلب ${h['id']}  ·  ${h['created_at'].toString().substring(0, 10)}  ·  ${h['transfer'] ? '${_apModes[h['mode']]}  ${h['batch']}' : 'تقرير فقط'}  ·  عدد القيود ${h['count']}",
          () => _fetch('${module.toLowerCase()}_gl_report', id: h['id']),
        ),
      ),
    ActionFooter(
      actions: [
        _button(
          'رجوع',
          () => setState(() {
            history = null;
            error = '';
          }),
        ),
      ],
    ),
  ];

  void _back() {
    if (busy || origin.busy) return;
    if (result != null) {
      setState(() => _display(null));
    } else if (history != null) {
      setState(() {
        history = null;
        error = '';
      });
    } else {
      widget.back();
    }
  }

  @override
  Widget build(BuildContext context) => WorkspaceBackScope(
    onBack: _back,
    child: Material(
      color: Colors.white,
      shape: const Border(top: BorderSide(color: financeOlive, width: 5)),
      child: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _wrap([
                  OutlinedButton.icon(
                    onPressed: _back,
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: Text(ui('رجوع')),
                  ),
                  Text(
                    ui('$_postingTitle   ·   $module'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 21,
                      color: financeOliveDark,
                    ),
                  ),
                ]),
              ),
            ),
            if (busy) const LinearProgressIndicator(color: financeOlive),
            Expanded(
              child: AbsorbPointer(
                absorbing: busy || origin.busy,
                child: SingleChildScrollView(
                  key: ValueKey((
                    history != null,
                    result != null,
                    result?['request_id'],
                    error,
                  )),
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error.isNotEmpty || origin.parentError.isNotEmpty)
                        Text(
                          ui(error.isNotEmpty ? error : origin.parentError),
                          style: const TextStyle(color: _financeError),
                        ),
                      if (result != null)
                        ..._report(result!)
                      else if (history != null)
                        ..._history()
                      else
                        ..._form(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
