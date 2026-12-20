part of 'finance.dart';

extension _ArForms on _ReceivablesState {
  Widget _heading(String s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      ui(s),
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 17,
        color: financeOliveDark,
      ),
    ),
  );
  Data get _version =>
      current == null ? {} : {'id': record['id'], 'version': record['version']};
  Data get _client => customers[selected]!['profile'];
  bool get _hasBills => _arBills.contains(form['kind']);

  Widget _input(
    String key,
    String label, {
    int max = 60,
    bool amount = false,
    bool locked = false,
    double width = 234,
  }) => _text(
    label,
    form[key] ?? '',
    (v) {
      dirty = true;
      form[key] = v;
    },
    numeric: amount,
    locked: locked,
    width: width,
    max: max,
  );
  Widget _date(String key, String label) => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_today_outlined, size: 17),
    label: Text(ui('$label  \u2066${form[key]}\u2069')),
    onPressed: () async {
      final day = await _pickDate(context, form[key]);
      if (day != null && mounted) {
        _edit(() {
          form[key] = day;
          if (key == 'day' && _hasBills) _dueDate();
        });
      }
    },
  );
  Widget _save(String label, Future<void> Function() action) => ActionFooter(
    actions: [
      FilledButton(onPressed: () => _run(action), child: Text(ui(label))),
      OutlinedButton(onPressed: _back, child: Text(ui('إلغاء'))),
    ],
  );
  String get _unitCode =>
      page == _ArPage.customer ? form['unit'] : _client['unit'];
  List<String> _defaults() => [
    units[_unitCode]?[1] ?? '',
    for (int i = 1; i < 7; i++)
      i == 2
          ? ''
          : enabledValues(widget.setup, i).keys.firstWhere(
              (x) => RegExp('^0+\$').hasMatch(x),
              orElse: () => '',
            ),
  ];
  Widget _account(String key, String label, String type, {bool fixed = false}) {
    final codes = List<String>.from(form[key] ?? _defaults());
    Map choices(int i) {
      final all = enabledValues(widget.setup, i);
      if (i != 2) return all;
      return Map.fromEntries(all.entries.where((e) => e.value[1] == type));
    }

    final natural = choices(2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _wrap([
          OutlinedButton.icon(
            onPressed: fixed || codes.first == ''
                ? null
                : () async {
                    final picked = await _selectAccount(
                      0,
                      codes,
                      choices,
                      _defaults,
                      allowFullCode: true,
                    );
                    if (picked != null && mounted) {
                      _edit(() => form[key] = picked);
                    }
                  },
            icon: const Icon(Icons.manage_search, size: 19),
            label: Text(ui(label)),
          ),
          if (codes[2] != '') Text(ui(natural[codes[2]]?[0] ?? 'حساب معطّل')),
        ]),
        if (!codes.contains('')) _code(codes.join('-')),
        if (natural.isEmpty)
          Text(
            ui(
              'لا توجد حسابات تفصيلية مفعّلة من النوع المطلوب في دليل الحسابات.',
            ),
            style: TextStyle(color: _financeWarning),
          ),
      ],
    );
  }

  String _requiredAmount() {
    final n = minor(form['amount'], scale);
    if (n == BigInt.zero) {
      throw const FormatException('أدخل مبلغاً أكبر من صفر.');
    }
    return n.toString();
  }

  void _customer([Data? client]) {
    form = client == null
        ? {
            'unit': unit != '' ? unit : units.keys.firstOrNull ?? '',
            'code': '',
            'name': '',
            'phone': '',
            'tax': '',
            'terms': '30',
            'limit': '',
            'active': true,
            'sites': <Data>[
              {'name': 'الرئيسي', 'address': ''},
            ],
          }
        : {
            ...client['profile'] as Data,
            'sites': [
              for (final s in client['profile']['sites'])
                Map<String, dynamic>.from(s),
            ],
            'limit': fmt(client['profile']['limit']),
            'terms': '${client['profile']['terms']}',
          };
    _go(_ArPage.customer, client);
  }

  Future<void> _saveCustomer() async {
    final days = int.tryParse(western(form['terms']));
    if (days == null ||
        days < 0 ||
        days > 999 ||
        form['code'].trim() == '' ||
        form['name'].trim() == '' ||
        form['account'] == null) {
      throw FormatException(
        '${_messages['ar_customer']} اختر حساب الذمم المدينة.',
      );
    }
    final sites = [
      for (final s in form['sites'])
        {'name': s['name'].trim(), 'address': s['address'].trim()},
    ];
    if (sites.any((s) => s['name'] == '') ||
        sites.map((s) => s['name'].toLowerCase()).toSet().length !=
            sites.length) {
      throw FormatException(_messages['invalid_site']!);
    }
    await _write('ar_customer_save', {
      ..._version,
      'body': {
        ...form,
        'sites': sites,
        'terms': days,
        'limit': minor(form['limit'], scale).toString(),
      },
    });
  }

  List<Widget> _customerForm() {
    final fixed =
        current != null &&
        documents.any((d) => d['customer_id'] == current!['id']);
    final List sites = form['sites'];
    return [
      _panel('بيانات العميل', [
        _wrap([
          _input('code', 'رمز العميل', max: 40, locked: current != null),
          _input('name', 'اسم العميل', max: 160, width: 312),
          _input('phone', 'رقم الهاتف'),
          _input('tax', 'رقم التسجيل الضريبي'),
          _filter('حالة العميل', form['active'] ? 'yes' : 'no', const {
            'yes': 'نشط',
            'no': 'متوقف',
          }, (v) => _edit(() => form['active'] = v == 'yes')),
        ]),
      ]),
      _panel('الفوترة والائتمان', [
        _wrap([
          _picker(
            'وحدة الأعمال',
            units,
            form['unit'],
            fixed
                ? null
                : (v) => _edit(() {
                    form['unit'] = v;
                    form.remove('account');
                  }),
            width: 248,
          ),
          _input('terms', 'أجل السداد بالأيام', max: 3, amount: true),
          _input('limit', 'حد الائتمان ($currency)', amount: true),
        ]),
        const SizedBox(height: 10),
        _account('account', 'حساب الذمم المدينة', 'Asset', fixed: fixed),
        Text(
          ui(
            fixed
                ? 'وحدة الأعمال وحساب الذمم ثابتان بعد أول معاملة.'
                : 'اترك حد الائتمان فارغاً إذا لم يُحدّد بعد.',
          ),
          style: const TextStyle(color: mutedInk, fontSize: 14),
        ),
      ]),
      _panel('مواقع العميل', [
        for (final Data site in sites)
          Padding(
            key: ObjectKey(site),
            padding: const EdgeInsets.only(bottom: 10),
            child: _wrap([
              _text('اسم الموقع', site['name'], (v) {
                dirty = true;
                site['name'] = v;
              }, max: 100),
              _text(
                'العنوان',
                site['address'],
                (v) {
                  dirty = true;
                  site['address'] = v;
                },
                max: 250,
                width: 370,
              ),
              if (sites.length > 1)
                _link('إزالة الموقع', () => _edit(() => sites.remove(site))),
            ]),
          ),
        if (sites.length < 30)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _link(
              'إضافة موقع',
              () => _edit(
                () => sites.add(<String, dynamic>{'name': '', 'address': ''}),
              ),
            ),
          ),
      ]),
      _save('حفظ العميل', _saveCustomer),
    ];
  }

  void _dueDate() {
    final days = selected == null ? 0 : _client['terms'] as int;
    form['due'] = dayKey(DateTime.parse(form['day']).add(Duration(days: days)));
  }

  void _selectClient(int id) {
    final prior = selected;
    selected = id;
    form['site'] = _client['sites'][0]['name'];
    if (_hasBills) _dueDate();
    if (prior != null && prior != id) {
      form.remove('account');
      if (form.containsKey('deferred')) form['deferred'] = null;
    }
  }

  void _entry(String k, {Data? row, int? client, bool defer = false}) {
    selected = row?['customer_id'];
    form = row != null
        ? {...row['body'] as Data, 'amount': fmt(row['body']['amount'])}
        : {
            'kind': k,
            'number': '',
            'amount': '',
            'day': today,
            'description': '',
            if (_arBills.contains(k)) 'due': today,
            if (k == 'receipt') ...{'batch': '', 'method': 'transfer'},
            if (defer) ...{'deferred': null, 'condition': ''},
          };
    if (row == null) {
      final active = customers.values.where(
        (c) =>
            c['profile']['active'] &&
            (unit == '' || c['profile']['unit'] == unit),
      );
      final id = client ?? (active.length == 1 ? active.first['id'] : null);
      if (id != null) _selectClient(id);
    } else if (!(_client['sites'] as List).any(
      (s) => s['name'] == form['site'],
    )) {
      form['site'] = _client['sites'][0]['name'];
    }
    _go(_ArPage.entry, row);
  }

  Future<void> _saveDocument() async => _write('ar_save', _documentPayload());

  Data _documentPayload() {
    if (selected == null || !_client['active']) {
      throw const FormatException('اختر عميلاً نشطاً.');
    }
    final deferred = form.containsKey('deferred');
    if (form['number'].trim() == '' ||
        form['description'].trim() == '' ||
        form['account'] == null ||
        deferred &&
            (form['deferred'] == null || form['condition'].trim() == '')) {
      throw const FormatException(
        'أدخل رقم المعاملة والبيان واختر الحسابات المطلوبة وشرط التأجيل عند استخدامه.',
      );
    }
    if (_hasBills && (form['due'] as String).compareTo(form['day']) < 0) {
      throw FormatException(_messages['invalid_invoice_date']!);
    }
    return {
      ..._version,
      'customer_id': selected,
      'customer_version': customers[selected]!['version'],
      'body': {...form, 'amount': _requiredAmount()},
    };
  }

  List<Widget> _entryForm() {
    final receipt = form['kind'] == 'receipt';
    final deferred = form.containsKey('deferred');
    final active = {
      for (final c in customers.values)
        if (c['profile']['active'] && units.containsKey(c['profile']['unit']))
          c['profile']['code']: [c['profile']['name'], c['id']],
    };
    if (active.isEmpty) {
      return [
        Text(ui('أضف عميلاً نشطاً بوحدة أعمال مفعلة أولاً.')),
        const SizedBox(height: 14),
        _link('إنشاء عميل', () => _customer()),
      ];
    }
    final invoice = form['kind'] == 'invoice';
    final customer = _wrap([
      _picker(
        'العميل',
        active,
        selected == null ? '' : _client['code'],
        (v) => _edit(() => _selectClient(active[v]![1])),
        width: 270,
      ),
      if (selected != null) ...[
        _filter('الموقع', form['site'], {
          for (final s in _client['sites']) s['name']: s['name'],
        }, (v) => _edit(() => form['site'] = v)),
        RecordValue(label: 'وحدة الأعمال', value: _unitCode, identifier: true),
      ],
    ]);
    final dates = _wrap([
      _input('number', receipt ? 'رقم الإيصال' : 'رقم المعاملة'),
      _date('day', 'تاريخ المعاملة'),
      if (_hasBills) _date('due', 'تاريخ الاستحقاق'),
      if (receipt) ...[
        _filter(
          'طريقة التحصيل',
          form['method'],
          _arMethods,
          (v) => _edit(() => form['method'] = v),
        ),
        _input('batch', 'رقم دفعة التحصيل'),
      ],
      if (invoice) RecordValue(label: 'المصدر', value: ui('يدوي')),
    ]);
    final line = _wrap([
      _input('amount', 'المبلغ ($currency)', amount: true),
      _input('description', 'البيان', width: 385, max: 250),
    ]);
    final distribution = <Widget>[
      if (selected != null) ...[
        RecordValue(
          label: 'ذمم العميل',
          value: (_client['account'] as List).join('-'),
          identifier: true,
        ),
        const SizedBox(height: 12),
        _account(
          'account',
          receipt ? 'حساب البنك أو الصندوق' : 'حساب الإيراد',
          receipt ? 'Asset' : 'Revenue',
        ),
        if (form['kind'] == 'invoice') ...[
          const SizedBox(height: 12),
          _filter(
            'سياسة الإيراد',
            deferred ? 'defer' : 'now',
            const {'now': 'إثبات فوري', 'defer': 'تأجيل لحين تحقق شرط'},
            (v) => _edit(() {
              if (v == 'defer') {
                form['deferred'] = null;
                form['condition'] = '';
              } else {
                form.remove('deferred');
                form.remove('condition');
              }
            }),
            width: 270,
          ),
          if (deferred) ...[
            const SizedBox(height: 12),
            _account('deferred', 'حساب الإيراد المؤجل', 'Liability'),
            const SizedBox(height: 12),
            _input('condition', 'شرط إثبات الإيراد', max: 200, width: 420),
          ],
        ],
      ],
    ];
    return [
      if (invoice) ...[
        _panel(_generalTitle, [dates]),
        _panel(_customersTitle, [customer]),
        _panel(_linesTitle, [
          line,
          if (distribution.isNotEmpty) const Divider(height: 26),
          ...distribution,
        ]),
      ] else ...[
        _panel('بيانات المعاملة', [
          customer,
          const SizedBox(height: 14),
          dates,
          const SizedBox(height: 10),
          line,
        ]),
        if (distribution.isNotEmpty) _panel('التوزيع المحاسبي', distribution),
      ],
      _save('حفظ مسودة المعاملة', _saveDocument),
    ];
  }

  Future<void> _complete() async {
    if (!await _confirm(
          'إكمال المعاملة',
          'سيتم تثبيت المعاملة وإنشاء قيد مسودة بالمبلغ ${fmt(record['body']['amount'])} $currency. يمكن ترحيل القيد لاحقاً من صفحة المحاسبة.',
          'تأكيد الإكمال',
        ) ||
        !mounted) {
      return;
    }
    await _write('ar_complete', _version);
  }

  List<Widget> _documentDetail() {
    final r = record;
    final Data b = r['body'];
    final k = r['kind'];
    final p = profile(r);
    final receipt = k == 'receipt';
    final applications = r['applications'] as List;
    if (k == 'invoice') return [..._invoiceSections(), _documentActions()];
    return [
      _panel('${kind(r)}   ·   \u2066${b['number']}\u2069', [
        _wrap([
          RecordValue(label: 'العميل', value: p['name']),
          RecordValue(label: 'الموقع', value: b['site']),
          RecordValue(
            label: 'وحدة الأعمال',
            value: p['unit'],
            identifier: true,
          ),
          RecordValue(label: 'التاريخ', value: b['day'], identifier: true),
          if (_arBills.contains(k))
            RecordValue(label: 'الاستحقاق', value: b['due'], identifier: true),
          if (b['original'] != null)
            RecordValue(
              label: 'المستند الأصلي',
              value: b['original'],
              identifier: true,
            ),
          if (receipt) ...[
            RecordValue(
              label: 'طريقة التحصيل',
              value: ui(_arMethods[b['method']]!),
            ),
            if (b['batch'] != '')
              RecordValue(
                label: 'دفعة التحصيل',
                value: b['batch'],
                identifier: true,
              ),
          ],
          RecordValue(label: 'الحالة', value: ui(status(r))),
          RecordValue(
            label: 'المبلغ ($currency)',
            value: fmt(b['amount']),
            identifier: true,
          ),
          if (done(r) && (_arBills.contains(k) || _arCredits.contains(k)))
            RecordValue(
              label: 'المتبقي',
              value: fmt(r['remaining']),
              identifier: true,
            ),
        ]),
        const Divider(),
        RecordValue(label: 'البيان', value: b['description']),
      ]),
      _panel('المحاسبة', [
        if (done(r))
          _wrap([
            RecordValue(
              label: 'حالة القيد',
              value: ui(_states[r['journal_status']]!),
            ),
            _link(
              'عرض القيد المرتبط',
              () => widget.reviewJournal(r['journal_id']),
            ),
          ])
        else ...[
          _wrap([
            RecordValue(
              label: 'مدين',
              value: (_arCredits.contains(k) ? b['account'] : p['account'])
                  .join('-'),
              identifier: true,
            ),
            RecordValue(
              label: 'دائن',
              value:
                  (_arCredits.contains(k)
                          ? p['account']
                          : b['deferred'] ?? b['account'])
                      .join('-'),
              identifier: true,
            ),
          ]),
          if (_arBills.contains(k) &&
              minorOf(p, 'limit') > BigInt.zero &&
              _balance(r['customer_id']) + minorOf(b, 'amount') >
                  minorOf(p, 'limit'))
            Text(
              ui('يتجاوز رصيد العميل بعد الإكمال حد الائتمان.'),
              style: TextStyle(color: _financeWarning),
            ),
        ],
      ]),
      if (applications.isNotEmpty) ...[
        _heading('سجل التطبيق'),
        _table(
          ['المستند المقابل', 'المبلغ ($currency)', 'التاريخ', 'الحالة'],
          [
            for (final a in applications)
              [
                _ltr(a['number']),
                _ltr(fmt(a['amount'])),
                _ltr(a['date'].substring(0, 10)),
                Text(ui(a['reversed'] ? 'معكوس' : 'مطبّق')),
              ],
          ],
        ),
      ],
      _documentActions(),
    ];
  }

  Widget _documentActions() {
    final r = record;
    final k = r['kind'];
    final origin = projectOrigin(r);
    return ActionFooter(
      actions: [
        if (k == 'invoice' && done(r))
          _link(
            'عرض القيد المرتبط',
            () => widget.reviewJournal(r['journal_id']),
          ),
        if (!done(r) && origin != null)
          Text(
            bi(
              'Complete this draft in Projects → Financial proposals.',
              'أكمل هذه المسودة من المشاريع ← المقترحات المالية.',
            ),
          ),
        if (!done(r) && origin == null) ...[
          _link('تعديل المسودة', () => _entry(k, row: r)),
          if (widget.admin)
            FilledButton(
              onPressed: () => _run(_complete),
              child: Text(ui('إكمال المعاملة')),
            ),
        ],
        if (widget.admin && done(r)) ...[
          if (_arCredits.contains(k) && open(r))
            FilledButton(
              onPressed: () => _operation(_ArPage.apply),
              child: Text(ui('تطبيق على فاتورة')),
            ),
          if (k == 'receipt' && !r['reversed'])
            _link('عكس التحصيل', () => _operation(_ArPage.reverse)),
          if (minorOf(r, 'deferred') > BigInt.zero)
            FilledButton(
              onPressed: () => _operation(_ArPage.recognize),
              child: Text(ui('إثبات الإيراد')),
            ),
        ],
        _link(
          'كشف حساب العميل',
          () => _statement(customers[r['customer_id']]!),
        ),
      ],
    );
  }

  Iterable<Data> get _eligible => documents.where(
    (d) =>
        d['customer_id'] == record['customer_id'] &&
        _arBills.contains(d['kind']) &&
        open(d),
  );
  BigInt get _available =>
      minorOf(record, page == _ArPage.recognize ? 'deferred' : 'remaining');
  void _operation(_ArPage next) {
    target = '';
    form = {
      'day': today.compareTo(record['body']['day']) < 0
          ? record['body']['day']
          : today,
      'amount': fmt(
        next == _ArPage.recognize
            ? record['deferred']
            : record['body']['amount'],
      ),
      'number': '',
      'description': '',
    };
    _go(next, record);
  }

  Future<void> _submitOperation() async {
    final apply = page == _ArPage.apply, reverse = page == _ArPage.reverse;
    final amount = _requiredAmount();
    final invoice = _eligible
        .where((d) => d['body']['number'] == target)
        .firstOrNull;
    if (apply && (invoice == null || BigInt.parse(amount) > minorOf(invoice))) {
      throw FormatException(_messages['ar_apply']!);
    }
    if (!reverse && BigInt.parse(amount) > _available) {
      throw const FormatException('تجاوز المبلغ الرصيد المتاح.');
    }
    if (!apply &&
        (form['number'].trim() == '' ||
            form['description'].trim() == '' ||
            (form['day'] as String).compareTo(record['body']['day']) < 0)) {
      throw const FormatException(
        'أدخل رقماً جديداً وبياناً وتاريخاً لا يسبق المعاملة الأصلية.',
      );
    }
    final impact = apply
        ? 'سيُخصم المبلغ من رصيد المستند \u2066$target\u2069 دون إنشاء قيد إضافي.'
        : reverse
        ? 'سيتم إلغاء تطبيقات الإيصال وإعادة المبالغ إلى الفواتير وإنشاء مسودة قيد عكسي.'
        : 'أكّد تحقق الشرط لإنشاء مسودة قيد من الإيراد المؤجل إلى الإيراد.';
    if (!await _confirm(
          title,
          '${name(record)}  ·  ${fmt(amount)} $currency\n$impact',
          'تأكيد',
        ) ||
        !mounted) {
      return;
    }
    await _write(
      apply
          ? 'ar_apply'
          : reverse
          ? 'ar_reverse'
          : 'ar_recognize',
      {
        ..._version,
        if (apply) ...{
          'target': invoice!['id'],
          'target_version': invoice['version'],
          'amount': amount,
        } else
          'body': {...form, 'amount': amount},
      },
    );
  }

  List<Widget> _operationForm() {
    final apply = page == _ArPage.apply, reverse = page == _ArPage.reverse;
    final candidates = {
      for (final r in _eligible)
        r['body']['number']: [
          '${fmt(r['remaining'])} $currency  ·  ${r['body']['due']}',
          r,
        ],
    };
    return [
      _panel('${name(record)}  ·  ${record['body']['number']}', [
        if (!reverse)
          RecordValue(
            label: 'الرصيد المتاح ($currency)',
            value: fmt(_available),
            identifier: true,
          ),
        if (page == _ArPage.recognize)
          RecordValue(
            label: 'شرط إثبات الإيراد',
            value: record['body']['condition'],
          ),
        if (apply && candidates.isEmpty)
          Text(
            ui(
              'لا توجد فواتير أو إشعارات مدينة مفتوحة لهذا العميل. يبقى المبلغ على حساب العميل.',
            ),
          )
        else ...[
          const SizedBox(height: 14),
          _wrap([
            if (apply)
              _picker(
                'الفاتورة والرصيد المتبقي',
                candidates,
                target,
                (v) => _edit(() {
                  target = v;
                  final n = minorOf(candidates[v]![1] as Data);
                  form['amount'] = fmt(n < _available ? n : _available);
                }),
                width: 335,
              )
            else ...[
              _input('number', 'رقم المعاملة الجديدة'),
              _date('day', 'تاريخ القيد'),
              _input(
                'description',
                reverse ? 'سبب العكس' : 'بيان تحقق الشرط',
                max: 250,
                width: 350,
              ),
            ],
            if (!apply || target != '')
              KeyedSubtree(
                key: ValueKey(target),
                child: _input(
                  'amount',
                  'المبلغ ($currency)',
                  amount: true,
                  locked: reverse,
                ),
              ),
          ]),
        ],
      ]),
      if (!apply || target != '') _save(title, _submitOperation),
    ];
  }
}
