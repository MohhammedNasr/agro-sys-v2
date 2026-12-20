part of 'finance.dart';

String _usdText(Object cents) => GroupedAmount.display(money(cents, 2));
String _fxType(String? code) => switch (code) {
  '540001' => bi('Realized FX loss', 'خسارة صرف محققة'),
  '430001' => bi('Realized FX gain', 'ربح صرف محقق'),
  _ => bi('No FX difference', 'لا يوجد فرق صرف'),
};
List<Widget> _fxBasisInfo(Data input) => [
  RecordValue(
    label: bi('Invoice (USD)', 'الفاتورة بالدولار'),
    value: _usdText(input['usd']),
    identifier: true,
  ),
  RecordValue(
    label: bi('Invoice rate (EGP/USD)', 'سعر الإثبات بالجنيه لكل دولار'),
    value: input['invoiceRate'],
    identifier: true,
  ),
];
List<Widget> _fxJournalInfo(Data d, int scale) {
  final x = d['ap_fx'] as Data;
  return [
    RecordValue(
      label: bi('Supplier invoice', 'فاتورة المورد'),
      value: d['ap_number'],
      identifier: true,
    ),
    ..._fxBasisInfo(x),
    RecordValue(
      label: bi('Payment (USD)', 'الدفعة بالدولار'),
      value: _usdText(x['paid']),
      identifier: true,
    ),
    RecordValue(
      label: bi('Payment rate (EGP/USD)', 'سعر الدفع بالجنيه لكل دولار'),
      value: x['rate'],
      identifier: true,
    ),
    RecordValue(
      label: _fxType(d['ap_account']),
      value:
          '${GroupedAmount.display(
            money(BigInt.parse(d['ap_difference']).abs(), scale),
          )} EGP',
      identifier: true,
    ),
  ];
}

extension _ApInvoiceFx on _PayablesState {
  Widget _fxInvoiceInput() {
    final enabled = body['usd'] != null;
    void recalc() {
      try {
        body['total'] = amount(
          apFxAmount(minor(body['usd'], 2), body['invoiceRate'], scale),
        );
      } on FormatException {
        body['total'] = '';
      }
    }

    return _panel(bi('Invoice currency', 'عملة الفاتورة'), [
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(bi('Supplier invoice in USD', 'فاتورة المورّد بالدولار')),
        value: enabled,
        onChanged: (v) => _updateInvoice(() {
          if (v) {
            body['usd'] = '';
            body['invoiceRate'] = '';
            body['total'] = '';
          } else {
            body.remove('usd');
            body.remove('invoiceRate');
          }
        }),
      ),
      if (enabled) ...[
        _grid([
          _numberField(
            bi('Invoice total (USD)', 'إجمالي الفاتورة بالدولار'),
            body['usd'],
            (s) {
              body['usd'] = s;
              recalc();
            },
          ),
          _numberField(
            bi('Invoice rate (EGP/USD)', 'سعر الإثبات بالجنيه لكل دولار'),
            body['invoiceRate'],
            (s) {
              body['invoiceRate'] = s;
              recalc();
            },
            rate: true,
          ),
          RecordValue(
            label: bi('Calculated total (EGP)', 'الإجمالي المحسوب بالجنيه'),
            value: body['total'] == ''
                ? '—'
                : GroupedAmount.display(body['total']),
            identifier: true,
          ),
        ]),
        Text(
          bi(
            'Enter distributions and taxes in EGP. After posting, open this invoice to apply USD payments.',
            'أدخل التوزيعات والضريبة بالجنيه. بعد الترحيل افتح الفاتورة لتسجيل الدفعات بالدولار.',
          ),
        ),
      ],
    ]);
  }
}

class ApFxSettlement extends StatefulWidget {
  const ApFxSettlement({
    super.key,
    required this.invoice,
    required this.setup,
    required this.request,
    required this.review,
    required this.confirm,
  });
  final Data invoice, setup;
  final Future<dynamic> Function(String, Data) request;
  final ValueChanged<int> review;
  final Future<bool> Function(String, String, String) confirm;
  @override
  State<ApFxSettlement> createState() => _ApFxSettlementState();
}

class _ApFxSettlementState extends State<ApFxSettlement>
    with FinanceFields<ApFxSettlement> {
  Data get bill => widget.invoice['body'];
  int get scale => widget.setup['ledger']['scale'];
  String get id => widget.invoice['id'].toString();
  String _egp(Object n) => GroupedAmount.display(money(n, scale));
  List<Data>? history;
  Data? draft;
  bool loading = false;
  String usd = '',
      invoiceRate = '',
      payment = '',
      rate = '',
      bank = '',
      day = '',
      error = '';
  int revision = 0;
  BigInt previous = BigInt.zero;
  BigInt released = BigInt.zero;
  Map get accounts => enabledValues(widget.setup, 2);
  Map get banks => {
    for (final e in accounts.entries)
      if (e.value[1] == 'Asset') e.key: e.value,
  };
  bool get fixedBasis => bill['usd'] != null || previous > BigInt.zero;

  Future<void> _run(Future<void> Function() work) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      await work();
    } on PostgrestException catch (e) {
      error =
          _messages[e.message] ??
          bi(
            'Cannot load or save the payment. Refresh the invoice.',
            'تعذّر تحميل أو حفظ السداد. حدّث الفاتورة.',
          );
    } catch (_) {
      error = bi(
        'Check your connection and refresh payments.',
        'تحقق من الاتصال وحدّث الدفعات.',
      );
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> _load() async {
    final rows =
        (await widget.request('ap_fx_history', {'invoice': id}) as List)
            .cast<Data>();
    if (!mounted) return;
    final posted = rows.where((r) => r['status'] == 'final');
    previous = posted.fold<BigInt>(
      BigInt.zero,
      (n, r) => n + BigInt.parse(r['input']['paid']),
    );
    released = posted.fold<BigInt>(
      BigInt.zero,
      (n, r) => n + BigInt.parse(r['released']),
    );
    draft = rows.where((r) => r['status'] == 'draft').firstOrNull;
    final input = draft?['input'];
    final basis = bill['usd'] != null ? bill : rows.firstOrNull?['input'];
    usd = basis == null ? '' : money(basis['usd'], 2);
    invoiceRate = basis?['invoiceRate'] ?? '';
    payment = input != null
        ? money(input['paid'], 2)
        : basis == null
        ? ''
        : money(BigInt.parse(basis['usd']) - previous, 2);
    rate = input?['rate'] ?? '';
    bank = input?['bank'] ?? '';
    day = input?['day'] ?? dayKey(DateTime.now());
    history = rows;
    revision++;
  }

  Future<void> _save(ApFxQuote quote) async {
    final request = <String, dynamic>{
      'input': {
        'invoice': id,
        'usd': minor(usd, 2).toString(),
        'invoiceRate': western(invoiceRate),
        'previous': previous.toString(),
        'paid': minor(payment, 2).toString(),
        'rate': western(rate),
        'day': day,
        'bank': bank,
      },
      'expectedCash': quote.cash.toString(),
      'expectedReleased': quote.released.toString(),
      if (draft != null) ...{'id': draft!['id'], 'version': draft!['version']},
    };
    final ok = await widget.confirm(
      bi('Review USD payment', 'مراجعة سداد الدولار'),
      '${bill['number']}    ${_usdText(request['input']['paid'])} USD\n${_egp(quote.cash)} EGP    ${bi('Bank', 'البنك')} $bank\n${_fxType(quote.account)}  ${quote.account ?? ''}  ${_egp(quote.loss.abs())} EGP\n${bi(
            'Confirm the balance has no unlinked payments or outstanding manual FX adjustments. This saves a draft only.',
            'تأكد من عدم وجود دفعات خارج هذه الشاشة أو فروق إعادة تقييم يدوية غير معكوسة على الرصيد. سيُحفظ قيد مسودة فقط.',
          )}',
      bi('Save draft', 'حفظ المسودة'),
    );
    if (!ok || !mounted) return;
    final result = await widget.request('ap_fx_save', request);
    if (mounted) widget.review(result['id']);
  }

  Widget _field(
    String label,
    String value,
    ValueChanged<String> change, {
    bool isRate = false,
  }) => SizedBox(
    width: 255,
    child: TextFormField(
      key: ValueKey((revision, label)),
      initialValue: isRate ? value : GroupedAmount.display(value),
      inputFormatters: isRate ? null : const [GroupedAmount()],
      textDirection: TextDirection.ltr,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      onChanged: (v) => setState(() {
        error = '';
        change(isRate ? v : GroupedAmount.raw(v));
      }),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = history;
    final gross = BigInt.parse(bill['total']);
    final paidOff = rows != null && gross == released;
    ApFxQuote? quote;
    String? warning;
    if (!paidOff &&
        payment.isNotEmpty &&
        rate.isNotEmpty &&
        usd.isNotEmpty &&
        invoiceRate.isNotEmpty) {
      try {
        quote = ApFxQuote(
          usd: minor(usd, 2),
          invoiceRate: invoiceRate,
          gross: gross,
          previous: previous,
          paid: minor(payment, 2),
          paymentRate: rate,
          scale: scale,
        );
        final code = quote.account;
        if (code != null &&
            accounts[code]?[1] != (code == '540001' ? 'Expense' : 'Revenue')) {
          warning = bi(
            'Enable detail account $code with type ${code == '540001' ? 'Expense' : 'Revenue'} in GL.',
            'فعّل الحساب التفصيلي $code في الأستاذ العام بنوع ${code == '540001' ? 'مصروف' : 'إيراد'}.',
          );
        }
      } on FormatException catch (e) {
        warning = switch (e.message) {
          'fx_basis' => bi(
            'USD × invoice rate must equal the booked invoice total.',
            _messages['fx_basis']!,
          ),
          'fx_excess' => bi(
            'Payment exceeds the open USD balance.',
            _messages['fx_excess']!,
          ),
          _ => bi(
            'Check amounts, rates and decimal places.',
            _messages['fx_amount']!,
          ),
        };
      }
    }
    final q = quote;
    return _panel(
      bi('USD payment and exchange difference', 'سداد بالدولار وفروق الصرف'),
      [
        if (bill['usd'] != null) _wrap(_fxBasisInfo(bill)),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: _financeError)),
        if (loading) const LinearProgressIndicator(),
        if (rows == null)
          OutlinedButton.icon(
            key: const ValueKey('fx-open'),
            onPressed: loading ? null : () => _run(_load),
            icon: const Icon(Icons.payments_outlined),
            label: Text(
              bi(
                'Apply or review USD payments',
                'تسجيل أو مراجعة دفعات الدولار',
              ),
            ),
          )
        else ...[
          _wrap([
            RecordValue(
              label: bi('Posted payments (USD)', 'الدفعات المرحّلة بالدولار'),
              value: _usdText(previous),
              identifier: true,
            ),
            if (fixedBasis)
              RecordValue(
                label: bi('Open (USD)', 'المتبقي بالدولار'),
                value: _usdText(minor(usd, 2) - previous),
                identifier: true,
              ),
            RecordValue(
              label: bi('Open payable (EGP)', 'رصيد المورّد بالجنيه'),
              value: _egp(gross - released),
              identifier: true,
            ),
            OutlinedButton.icon(
              onPressed: loading ? null : () => _run(_load),
              icon: const Icon(Icons.refresh),
              label: Text(
                bi('Reload saved payments', 'إعادة تحميل الدفعات المحفوظة'),
              ),
            ),
          ]),
          for (final r in rows)
            OutlinedButton(
              onPressed: loading ? null : () => widget.review(r['id']),
              child: Text(
                [
                  r['status'] == 'final'
                      ? bi('Posted', 'مرحّل')
                      : bi('Draft', 'مسودة'),
                  r['input']['day'],
                  '${_usdText(r['input']['paid'])} USD',
                  '${_egp(r['cash'])} EGP',
                  _fxType(r['code']),
                  r['code'] ?? '',
                  '${_egp(BigInt.parse(r['difference']).abs())} EGP',
                ].join('   '),
              ),
            ),
          if (paidOff)
            Text(
              bi('Fully settled', 'تم سداد الفاتورة بالكامل'),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: financeOliveDark,
              ),
            )
          else ...[
            if (!fixedBasis) ...[
              Text(
                bi(
                  'This invoice was recorded in EGP. Supply its original USD amount and rate. The conversion must match the posted total.',
                  'الفاتورة مسجلة بالجنيه. أدخل أصل المبلغ بالدولار وسعر إثباته لمطابقته مع الإجمالي المرحّل.',
                ),
              ),
              _wrap([
                _field(
                  bi('Original invoice (USD)', 'أصل الفاتورة بالدولار'),
                  usd,
                  (v) => usd = v,
                ),
                _field(
                  bi('Invoice rate (EGP/USD)', 'سعر الإثبات بالجنيه لكل دولار'),
                  invoiceRate,
                  (v) => invoiceRate = v,
                  isRate: true,
                ),
              ]),
            ] else if (bill['usd'] == null)
              _wrap(_fxBasisInfo(rows.first['input'])),
            if (draft != null)
              Text(
                bi(
                  'An existing payment draft will be updated.',
                  'سيتم تحديث مسودة الدفعة الحالية.',
                ),
              ),
            _wrap([
              _field(
                bi('Amount paid (USD)', 'المبلغ المسدد بالدولار'),
                payment,
                (v) => payment = v,
              ),
              _field(
                bi('Payment rate (EGP/USD)', 'سعر الدفع بالجنيه لكل دولار'),
                rate,
                (v) => rate = v,
                isRate: true,
              ),
              _picker(
                bi('EGP bank account', 'حساب البنك بالجنيه'),
                banks,
                bank,
                (v) => bank = v,
                width: 255,
              ),
              OutlinedButton.icon(
                onPressed: loading
                    ? null
                    : () async {
                        final selected = await _pickDate(context, day);
                        if (selected != null && mounted) {
                          setState(() => day = selected);
                        }
                      },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(bi('Payment date  $day', 'تاريخ السداد  $day')),
              ),
            ]),
            if (q != null)
              _wrap([
                RecordValue(
                  label: bi('Debit AP (EGP)', 'المورّد مدين بالجنيه'),
                  value: _egp(q.released),
                  identifier: true,
                ),
                RecordValue(
                  label: bi('Credit bank (EGP)', 'البنك دائن بالجنيه'),
                  value: _egp(q.cash),
                  identifier: true,
                ),
                RecordValue(
                  label: _fxType(q.account),
                  value: q.account == null
                      ? '0.00 EGP'
                      : '${q.account}   ${q.loss.isNegative ? bi('Cr', 'دائن') : bi('Dr', 'مدين')}   ${_egp(q.loss.abs())} EGP',
                ),
              ]),
            if (warning != null)
              Text(warning, style: const TextStyle(color: _financeError)),
            FilledButton.icon(
              key: const ValueKey('fx-save'),
              onPressed:
                  loading ||
                      q == null ||
                      warning != null ||
                      !banks.containsKey(bank)
                  ? null
                  : () => _run(() => _save(q)),
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(bi('Review payment draft', 'مراجعة مسودة السداد')),
            ),
          ],
        ],
      ],
    );
  }
}
