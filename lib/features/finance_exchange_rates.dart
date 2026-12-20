part of 'finance.dart';

String get _fxTitle => bi('Exchange Rates', 'أسعار الصرف');

String _fxError(Object error) {
  final key = error is PostgrestException ? error.message : '';
  return switch (key) {
    'fx_currency' => bi(
      'Enter a three-letter currency code different from the ledger currency.',
      'أدخل رمز عملة من ثلاثة أحرف إنجليزية يختلف عن عملة الدفتر.',
    ),
    'fx_rate' => bi(
      'Enter a positive rate with up to 12 decimal places.',
      'أدخل سعر صرف موجباً بحد أقصى ١٢ منزلة عشرية.',
    ),
    'fx_base' => bi(
      'The ledger currency changed. Reopen Finance.',
      'تغيّرت عملة الدفتر. افتح المالية من جديد.',
    ),
    'stale' => bi(
      'This rate changed. Close this window and refresh before editing.',
      'تغيّر السعر. أغلق النافذة وحدّث الصفحة قبل التعديل.',
    ),
    'access_denied' => bi(
      'You do not have access to this action.',
      'ليست لديك صلاحية لهذا الإجراء.',
    ),
    _ => bi(
      'Could not complete the request. Refresh to check the saved rates.',
      'تعذّر إتمام الطلب. حدّث الصفحة للتحقق من الأسعار المحفوظة.',
    ),
  };
}

class _ExchangeRates extends StatefulWidget {
  const _ExchangeRates({required this.host});
  final _FinancePageState host;
  @override
  State<_ExchangeRates> createState() => _ExchangeRatesState();
}

class _ExchangeRatesState extends State<_ExchangeRates>
    with _FinanceFields<_ExchangeRates>, _FinanceTable {
  _FinancePageState get host => widget.host;
  String get base => host.currency;
  late String year, month;
  String get period => '$year-$month';
  bool get valid => RegExp(r'^(19[0-9]{2}|2[0-9]{3})$').hasMatch(year);
  List<Data> rates = [];
  bool busy = false, history = false;
  String error = '', message = '';
  int requestId = 0;

  @override
  void initState() {
    super.initState();
    final today = dayKey(DateTime.now());
    year = today.substring(0, 4);
    month = today.substring(5, 7);
    load();
  }

  Future<List<Data>> request(String action, [Data? values]) async {
    final result = await host.widget.request(action, {
      'base': base,
      'month': period,
      ...?values,
    });
    return (result as List).cast<Data>();
  }

  Future<void> load() async {
    // Ignore stale responses if the user changes months while loading.
    final id = ++requestId;
    setState(() {
      busy = valid;
      rates = [];
      message = '';
      error = '';
    });
    if (!valid) return;
    try {
      final rows = await request('fx_list');
      if (mounted && id == requestId) setState(() => rates = rows);
    } catch (e) {
      if (mounted && id == requestId) setState(() => error = _fxError(e));
    } finally {
      if (mounted && id == requestId) setState(() => busy = false);
    }
  }

  Future<void> edit([Data? row]) async {
    final changed = await showDialog<List<Data>>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => _RateEditor(
        month: period,
        base: base,
        row: row,
        currencies: rates.map((r) => r['currency'] as String).toSet(),
        save: (data) => request('fx_save', data),
      ),
    );
    if (!mounted || changed == null) return;
    setState(() {
      rates = changed;
      message = bi(
        'Rate saved for $period.',
        'تم حفظ سعر الصرف للفترة $period.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final latest = <String, int>{};
    for (final r in rates) {
      latest.putIfAbsent(r['currency'], () => r['version']);
    }
    final visible = rates.where(
      (r) => history || r['version'] == latest[r['currency']],
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _wrap([
          OutlinedButton.icon(
            onPressed: host._back,
            icon: const Icon(Icons.arrow_back),
            label: Text(bi('Back', 'رجوع')),
          ),
          Text(
            _fxTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: financeOliveDark,
              fontWeight: FontWeight.w700,
            ),
          ),
          OutlinedButton.icon(
            onPressed: busy || !valid ? null : load,
            icon: const Icon(Icons.refresh),
            label: Text(bi('Refresh', 'تحديث')),
          ),
          if (host.widget.admin)
            FilledButton.icon(
              onPressed: busy || !valid || error.isNotEmpty
                  ? null
                  : () => edit(),
              icon: const Icon(Icons.add),
              label: Text(bi('Add rate', 'إضافة سعر صرف')),
            ),
        ]),
        const SizedBox(height: 16),
        _panel(bi('Accounting period', 'الفترة المحاسبية'), [
          _wrap([
            RecordValue(
              label: bi('Ledger', 'دفتر الأستاذ'),
              value: host.config['ledger']['name'],
            ),
            RecordValue(
              label: bi('Ledger currency', 'عملة الدفتر'),
              value: base,
            ),
            _text(
              bi('Year', 'السنة'),
              year,
              (v) {
                year = western(v);
                load();
              },
              width: 132,
              max: 4,
              numeric: true,
            ),
            _filter(
              bi('Month', 'الشهر'),
              month,
              {
                for (int i = 1; i <= 12; i++)
                  i.toString().padLeft(2, '0'): i.toString().padLeft(2, '0'),
              },
              (v) {
                month = v;
                load();
              },
              width: 135,
            ),
          ]),
          const SizedBox(height: 12),
          if (!valid)
            Text(
              bi(
                'Enter a year from 1900 to 2999.',
                'أدخل سنة من ١٩٠٠ إلى ٢٩٩٩.',
              ),
              style: const TextStyle(color: _financeError),
            )
          else
            Text(
              bi(
                'Each rate is the value of one foreign currency unit in $base for the whole month.',
                'يمثل السعر قيمة وحدة واحدة من العملة الأجنبية بعملة الدفتر $base طوال الشهر المحدد.',
              ),
            ),
        ]),
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty || message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error.isEmpty ? message : error,
                style: TextStyle(
                  color: error.isEmpty ? financeOliveDark : _financeError,
                ),
              ),
            ),
          ),
        if (valid && !busy && error.isEmpty)
          _panel(bi('Rates for $period', 'أسعار الفترة $period'), [
            _wrap([
              if (!host.widget.admin) Text(bi('View only', 'للاطلاع فقط')),
              FilterChip(
                label: Text(bi('Show revision history', 'عرض سجل التعديلات')),
                selected: history,
                onSelected: (v) => setState(() => history = v),
              ),
            ]),
            const SizedBox(height: 12),
            _table(
              [
                bi('Currency', 'العملة'),
                bi('Rate in $base', 'السعر بعملة $base'),
                if (host.widget.admin) bi('Action', 'الإجراء'),
                bi('Version', 'الإصدار'),
                bi('Saved on', 'تاريخ الحفظ'),
                bi('Source / notes', 'المصدر أو الملاحظات'),
              ],
              [
                for (final r in visible)
                  [
                    _code(r['currency']),
                    _code(r['rate']),
                    if (host.widget.admin)
                      if (r['version'] == latest[r['currency']])
                        _link(bi('Edit rate', 'تعديل السعر'), () => edit(r))
                      else
                        Text(bi('Previous', 'سابق')),
                    Text('${r['version']}'),
                    _code(
                      DateTime.parse(
                        r['created_at'],
                      ).toLocal().toString().substring(0, 16),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: Text(r['note']),
                    ),
                  ],
              ],
            ),
          ]),
      ],
    );
  }
}

class _RateEditor extends StatefulWidget {
  const _RateEditor({
    required this.month,
    required this.base,
    required this.row,
    required this.currencies,
    required this.save,
  });
  final String month, base;
  final Data? row;
  final Set<String> currencies;
  final Future<List<Data>> Function(Data) save;
  @override
  State<_RateEditor> createState() => _RateEditorState();
}

class _RateEditorState extends State<_RateEditor> {
  late String code, rate, note;
  String error = '';
  bool saving = false;
  bool get editing => widget.row != null;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    code = widget.row?['currency'] ?? '';
    rate = widget.row?['rate'] ?? '';
    note = widget.row?['note'] ?? '';
  }

  Future<void> submit() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      final result = await widget.save({
        'currency': code,
        'rate': rate,
        'version': widget.row?['version'] ?? 0,
        'note': note.trim(),
      });
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = _fxError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.base;
    final disabled = saving;
    final close = disabled ? null : () => Navigator.of(context).pop();
    return PopScope(
      canPop: !saving,
      child: Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 530),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(
                    title: editing
                        ? bi('Edit rate', 'تعديل السعر')
                        : bi('Add rate', 'إضافة سعر صرف'),
                    onClose: close,
                  ),
                  RecordValue(
                    label: bi('Period', 'الفترة'),
                    value: widget.month,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    autofocus: !editing,
                    initialValue: code,
                    readOnly: editing || saving,
                    textDirection: TextDirection.ltr,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: bi('Foreign currency', 'العملة الأجنبية'),
                      hintText: 'USD',
                      errorMaxLines: 4,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    onChanged: (s) =>
                        setState(() => code = s.trim().toUpperCase()),
                    validator: (_) {
                      if (!RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
                          code == base) {
                        return bi(
                          'Use three letters and a currency other than $base.',
                          'أدخل ثلاثة أحرف إنجليزية لعملة تختلف عن $base.',
                        );
                      }
                      if (!editing && widget.currencies.contains(code)) {
                        return bi(
                          'This currency already has a rate. Use Edit rate.',
                          'يوجد سعر لهذه العملة. استخدم تعديل السعر.',
                        );
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    autofocus: editing,
                    initialValue: rate,
                    readOnly: saving,
                    textDirection: TextDirection.ltr,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: bi(
                        'Exchange rate in $base',
                        'سعر الصرف بعملة $base',
                      ),
                      errorMaxLines: 4,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    onChanged: (s) => setState(() => rate = western(s)),
                    validator: (_) {
                      if (!RegExp(
                            r'^[0-9]{1,12}(\.[0-9]{1,12})?$',
                          ).hasMatch(rate) ||
                          !RegExp('[1-9]').hasMatch(rate)) {
                        return bi(
                          'Enter a positive number with up to 12 decimal places.',
                          'أدخل رقماً موجباً بحد أقصى ١٢ منزلة عشرية.',
                        );
                      }
                      return null;
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '1 ${code.isEmpty ? "…" : code} = ${rate.isEmpty ? "…" : rate} $base',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontSize: 18,
                        color: financeOliveDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextFormField(
                    initialValue: note,
                    readOnly: saving,
                    maxLength: 200,
                    decoration: InputDecoration(
                      labelText: bi('Source / notes', 'المصدر أو الملاحظات'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    onChanged: (v) => note = v,
                  ),
                  if (error != '')
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: const TextStyle(color: _financeError),
                      ),
                    ),
                  if (saving) const LinearProgressIndicator(),
                  ActionFooter(
                    actions: [
                      OutlinedButton(
                        onPressed: close,
                        child: Text(bi('Cancel', 'إلغاء')),
                      ),
                      FilledButton(
                        onPressed: disabled ? null : submit,
                        child: Text(bi('Save rate', 'حفظ السعر')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
