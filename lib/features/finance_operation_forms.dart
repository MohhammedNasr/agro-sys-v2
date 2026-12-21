part of 'finance.dart';

const _assetColumns = {
  'number': 'Asset Number',
  'description': 'Description',
  'category': 'Category',
  'cost': 'Cost',
  'units': 'Units',
  'day': 'In Service Date',
  'life': 'Life Months',
  'residual': 'Residual Value',
  'location': 'Location',
  'employee': 'Employee',
  'tag': 'Tag',
  'serial': 'Serial',
  'manufacturer': 'Manufacturer',
  'model': 'Model',
  'project': 'Project',
  'invoice': 'Invoice',
  'supplier': 'Supplier',
  'comments': 'Comments',
};
const _statementColumns = {
  'day': 'Date',
  'ref': 'Reference',
  'amount': 'Signed Amount',
};

String _minorUnits(String input, int scale, {bool signed = false}) {
  final v = western(input.trim());
  return signed && v.startsWith('-')
      ? (-minor(v.substring(1), scale)).toString()
      : minor(v, scale).toString();
}

List<Data> parseOperationsExcel(
  Uint8List bytes, {
  required bool assets,
  required int scale,
}) {
  final cols = assets ? _assetColumns : _statementColumns;
  final tab = assets ? 'Assets' : 'Statement';
  final sheet = readSheets(bytes, headers: {tab: cols.values.toList()})[tab];
  if (sheet == null ||
      sheet[1]?.join('|') != cols.values.join('|') ||
      sheet.length < 2 ||
      sheet.length > (assets ? 201 : 1001)) {
    throw FormatException(
      bi(
        'Use the $tab template with 1–${assets ? 200 : 1000} rows.',
        'استخدم قالب $tab مع ١ إلى ${assets ? 200 : 1000} سطر.',
      ),
    );
  }
  final result = <Data>[];
  final numbers = <String>{};
  for (final row in sheet.entries.where((e) => e.key != 1)) {
    final x = Map<String, String>.fromIterables(cols.keys, row.value);
    try {
      final date = DateTime.tryParse(x['day']!);
      if (date == null || dayKey(date) != x['day'])
        throw const FormatException();
      if (assets) {
        if ([
              'number',
              'description',
              'category',
              'location',
            ].any((k) => x[k]!.isEmpty) ||
            !numbers.add(x['number']!.toLowerCase()) ||
            !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(x['units']!) ||
            x['life'] != '' &&
                !RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(x['life']!))
          throw const FormatException();
        for (final k in ['cost', 'residual']) {
          x[k] = _minorUnits(x[k]!, scale);
        }
        if (BigInt.parse(x['cost']!) <= BigInt.parse(x['residual']!))
          throw const FormatException();
      } else {
        x['amount'] = _minorUnits(x['amount']!, scale, signed: true);
        if (x['amount'] == '0' || x['ref']!.isEmpty)
          throw const FormatException();
      }
    } on FormatException {
      throw FormatException(
        bi(
          'Check row ${row.key} for required values, duplicates, dates and amounts.',
          'راجع الصف ${row.key} والحقول المطلوبة والتكرار والتاريخ والمبلغ.',
        ),
      );
    }
    result.add(x);
  }
  return result;
}

extension _OperationForms on _OperationsState {
  void edit(String k, [Data? row]) {
    if (k == 'book') {
      openBook(row);
      return;
    }
    final Data b = row?['body'] ?? {};
    final defaults = find(scopeKind, scope)?['body'];
    final today = dayKey(DateTime.now());
    final unit =
        b['unit'] ??
        defaults?['unit'] ??
        enabledUnits(cfg).keys.firstOrNull ??
        '';
    selected = row;
    fields = {
      scopeKind: scope,
      'unit': unit,
      'day': today,
      'life': defaults?['life'] ?? '',
      'units': '1',
      'action': 'deposit',
      'type': scope.isEmpty ? 'service' : 'asset',
      if (k == 'order') 'supplier': b['supplier'] ?? '',
      'residual': '0',
      'queue': 'ready',
      if (k == 'branch' || k == 'bank' || k == 'bank_details') ...{
        'institution':
            b['institution'] ??
            (rows('institution').length == 1
                ? rows('institution').first['code']
                : ''),
        'branchCode': b['branchCode'] ?? '',
        'balanceTarget': fmt(b['balanceTarget'] ?? '0'),
        'group': b['group'] ?? '',
      },
      if (k == 'category' && defaults != null)
        for (final name in ['costAccount', 'clearing', 'reserve', 'expense'])
          name: defaults[name],
      if (k == 'receive')
        'units': '${int.parse(b["units"]) - int.parse(b["receivedUnits"])}',
      if (k == 'prepare' || k == 'details' || _events.contains(k)) ...{
        ...b,
        'queue': row?['state'] == 'hold' ? 'hold' : 'ready',
        'cost': b['cost'] == '' ? '' : fmt(b['cost']),
        'residual': fmt(b['residual']),
      },
      if (_events.contains(k)) ...{'day': today, 'action': k, 'comments': ''},
    };
    if (k == 'depreciation') {
      final start = DateTime.parse(b['day']);
      final next = DateTime(
        start.year,
        start.month + (b['months'] as int) + 1,
        0,
      );
      fields['day'] = dayKey(next);
    }
    updateForm(() {
      error = '';
      message = '';
      form = k;
      upload = [];
    });
    top();
  }

  Data payload() {
    final result = Data.from(fields);
    if (purchasing) {
      final issue = purchaseIssue;
      if (issue != null) throw FormatException(issue);
      final name = (result['supplier'] as String?)?.trim() ?? '';
      if (name.isEmpty) {
        result.remove('supplier');
      } else {
        result['supplier'] = name;
      }
    }
    for (final k in [
      'cost',
      'residual',
      'price',
      'amount',
      'opening',
      'closing',
      'balanceTarget',
    ]) {
      if (result[k] == null) continue;
      if (k != 'residual' && result[k].toString().trim().isEmpty)
        throw FormatException(bi('Enter all amounts.', 'أدخل كل المبالغ.'));
      result[k] = _minorUnits(
        result[k].toString(),
        scale,
        signed: k == 'opening' || k == 'closing' || k == 'balanceTarget',
      );
    }
    for (final k in ['life', 'units', 'last4', 'day', 'endDay']) {
      if (result[k] != null) result[k] = western(result[k].toString());
    }
    return result;
  }

  Widget field(
    String key,
    String en,
    String ar, {
    bool number = false,
    bool lock = false,
    int max = 160,
    double width = 232,
  }) => _text(
    bi(en, ar),
    fields[key]?.toString() ?? '',
    (v) => fields[key] = v,
    numeric: number,
    locked: lock,
    max: max,
    width: width,
  );
  Widget choice(
    String key,
    String en,
    String ar,
    Map<String, String> options, {
    void Function(String)? change,
  }) {
    final value = fields[key] ?? '';
    return _filter(
      bi(en, ar),
      value,
      {if (!options.containsKey(value)) '': bi('Select', 'اختر'), ...options},
      (v) => updateForm(() {
        fields[key] = v;
        change?.call(v);
      }),
      width: 235,
    );
  }

  Widget account(String key, String en, String ar, [String? type]) {
    final unit = fields['unit'];
    final company = enabledUnits(cfg)[unit]?[1];
    Map options(int i) => {
      for (final e in enabledValues(cfg, i).entries)
        if ((i != 0 || e.key == company) &&
            (i != 2 || type == null || e.value[1] == type))
          e.key: e.value,
    };
    List<String> defaults() => List.generate(
      7,
      (i) => i == 0
          ? company
          : i != 2 && options(i).length == 1
          ? options(i).keys.first
          : '',
    );
    return SizedBox(
      width: 332,
      child: OutlinedButton(
        onPressed: company == null
            ? null
            : () async {
                final codes = await _selectAccount(
                  0,
                  fields[key] == null
                      ? defaults()
                      : List<String>.from(fields[key]),
                  options,
                  defaults,
                  allowFullCode: true,
                );
                if (mounted && codes != null) {
                  updateForm(() {
                    fields[key] = codes;
                    if (form == 'book') bookEdited = true;
                  });
                }
              },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(bi(en, ar)),
            Text(
              fields[key]?.join('-') ?? bi('Choose account', 'اختيار الحساب'),
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
      ),
    );
  }

  void resetAccounts() {
    for (final k in [
      'expense',
      'costAccount',
      'clearing',
      'reserve',
      'account',
      'offset',
    ]) {
      fields.remove(k);
    }
  }

  Widget dateField(String en, String ar, {bool locked = false}) => _wrap([
    KeyedSubtree(
      key: ValueKey(fields['day']),
      child: field('day', en, ar, lock: locked, width: 190),
    ),
    if (!locked)
      IconButton(
        tooltip: bi('Choose date', 'اختر التاريخ'),
        icon: const Icon(Icons.calendar_today_outlined),
        onPressed: () async {
          final v = await _pickDate(context, fields['day'] ?? '');
          if (v != null && mounted) updateForm(() => fields['day'] = v);
        },
      ),
  ]);
  Widget editor() {
    if (form == 'book') return bookEditor();
    final Data b = selected?['body'] ?? {};
    final po = b['origin'] == 'PO';
    final events = _events.contains(form);
    final manual = form == 'manual_statement';
    final isFile = form == 'upload' || form == 'statement' || manual;
    final unit = _picker(
      bi('Business unit', 'وحدة الأعمال'),
      enabledUnits(cfg),
      fields['unit'],
      (v) => updateForm(() {
        fields['unit'] = v;
        resetAccounts();
      }),
    );
    final code = field('code', 'Reference *', 'المرجع *', max: 50);
    final description = field(
      'description',
      'Description *',
      'الوصف *',
      width: 335,
    );
    final qty = field('units', 'Units *', 'الوحدات *', number: true, lock: po);
    final cost = field(
      'cost',
      'Cost *',
      'التكلفة *',
      number: true,
      lock: po && form != 'adjust',
    );
    final life = field(
      'life',
      'Life in months *',
      'العمر بالشهور *',
      number: true,
    );
    final expense = account(
      'expense',
      'Depreciation expense *',
      'مصروف الإهلاك *',
      'Expense',
    );
    final location = field('location', 'Location *', 'الموقع *');
    final employee = field('employee', 'Employee', 'الموظف');
    final when = dateField(
      'Date · YYYY-MM-DD',
      'التاريخ · YYYY-MM-DD',
      locked: form == 'depreciation',
    );
    final action = events
        ? 'event'
        : manual
        ? 'statement'
        : form;
    final dest = switch (form) {
      'add' || 'upload' || 'prepare' => 'source',
      'order' => 'order',
      'receive' => 'receipt',
      'statement' || 'manual_statement' => 'reconcile',
      'institution' || 'branch' || 'bank' || 'bank_details' => 'bank_setup',
      'cash' || 'pr' || 'category' => form,
      _ => view,
    };
    final String? bookCode = switch (form) {
      'add' || 'upload' || 'prepare' => scope,
      'pr' when fields['type'] == 'asset' => fields['book'],
      'receive' when b['type'] == 'asset' => b['book'],
      _ => null,
    };
    final Data? book = bookCode == null
        ? null
        : find('book', bookCode)?['body'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (book != null && book['startDate'] != null)
          _panel(bi('Book rules', 'قواعد الدفتر'), [
            _wrap([
              RecordValue(
                label: bi('Book', 'الدفتر'),
                value: bookCode!,
                identifier: true,
              ),
              RecordValue(
                label: bi('Start date', 'تاريخ البدء'),
                value: book['startDate'],
                identifier: true,
              ),
              if ((book['minCost'] ?? '0') != '0')
                RecordValue(
                  label: bi('Minimum cost', 'أقل تكلفة'),
                  value: '${fmt(book["minCost"])} ${host.currency}',
                  identifier: true,
                ),
              if ((book['minUnits'] ?? '0') != '0')
                RecordValue(
                  label: bi('Minimum units', 'أقل عدد وحدات'),
                  value: book['minUnits'],
                  identifier: true,
                ),
            ]),
          ]),
        if (selected != null && !purchasing)
          _panel(bi('Source details', 'تفاصيل المصدر'), [
            _wrap([
              for (final k in [
                'number',
                'description',
                'pr',
                'po',
                'receipt',
                'supplier',
                'invoice',
                'units',
                'cost',
                'day',
                'ref',
                'amount',
              ])
                if (b[k] != null && b[k] != '')
                  RecordValue(
                    label: fieldName(k),
                    value: ['cost', 'amount'].contains(k) ? fmt(b[k]) : b[k],
                  ),
            ]),
          ]),
        if (form == 'details') ...[
          _panel(bi('Asset details', 'تفاصيل الأصل'), [
            _wrap([
              for (final k in [
                'book',
                'category',
                'location',
                'employee',
                'tag',
                'serial',
                'manufacturer',
                'model',
                'project',
                'life',
                'residual',
                'expense',
                'costAccount',
                'clearing',
                'reserve',
                'comments',
              ])
                RecordValue(
                  label: fieldName(k),
                  value: k == 'residual'
                      ? fmt(b[k])
                      : b[k] is List
                      ? b[k].join('-')
                      : b[k] ?? '—',
                ),
              if (selected?['state'] != 'retired' &&
                  (BigInt.tryParse('${b['cost']}') ?? BigInt.zero) >
                      BigInt.zero &&
                  (int.tryParse('${b['life']}') ?? 0) > 0 &&
                  DateTime.tryParse('${b['day']}') != null &&
                  BigInt.tryParse('${b['residual']}') != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(bi('Depreciation forecast', 'توقعات الإهلاك')),
                  onPressed: () => showAssetForecast(
                    context,
                    body: b,
                    scale: scale,
                    currency: host.currency,
                  ),
                ),
            ]),
          ]),
        ] else if (form == 'category') ...[
          _panel(opLabel(form), [
            _wrap([code, description, Text(scope), life]),
          ]),
          _panel(
            bi('Default accounts', 'الحسابات الافتراضية'),
            [
              _wrap([
                account(
                  'costAccount',
                  'Asset cost *',
                  'تكلفة الأصل *',
                  'Asset',
                ),
                account(
                  'clearing',
                  'Asset clearing *',
                  'تسوية الأصول *',
                  'Asset',
                ),
                account(
                  'reserve',
                  'Accumulated depreciation *',
                  'مجمع الإهلاك *',
                  'Asset',
                ),
                expense,
              ]),
            ],
            hint: bi(
              'Choose three distinct asset accounts and an expense account.',
              'اختر ثلاثة حسابات أصول مختلفة وحساب مصروف.',
            ),
          ),
        ] else if (purchasing)
          ...purchaseFields(code, description, qty, unit, when)
        else if (form == 'add' || form == 'prepare') ...[
          _panel(bi('Addition', 'الإضافة'), [
            _wrap([
              if (book?['startDate'] == null) Text(scope),
              choice('queue', 'Queue', 'قائمة الانتظار', {
                for (final k in _queues) k: opLabel(k),
              }),
              field('number', 'Asset number *', 'رقم الأصل *', max: 60),
              description,
              cost,
              qty,
              dateField('In service · YYYY-MM-DD', 'بدء الخدمة · YYYY-MM-DD'),
              if (scoped.any((r) => r['kind'] == 'category'))
                choice(
                  'category',
                  'Category *',
                  'الفئة *',
                  {
                    for (final r in scoped.where(
                      (r) => r['kind'] == 'category',
                    ))
                      r['code']: r['code'],
                    if ((fields['category'] ?? '') != '')
                      fields['category']: fields['category'],
                  },
                  change: (v) {
                    final defaults = find('category', v)?['body'];
                    fields['expense'] = defaults?['expense'];
                    fields['life'] = defaults?['life'] ?? '';
                  },
                )
              else
                field('category', 'Category *', 'الفئة *', max: 50),
            ]),
          ]),
          _panel(bi('Descriptive details', 'البيانات الوصفية'), [
            _wrap([
              field('tag', 'Tag number', 'رقم البطاقة'),
              field('serial', 'Serial number', 'الرقم المسلسل'),
              field('manufacturer', 'Manufacturer', 'الشركة المصنعة'),
              field('model', 'Model', 'الطراز'),
              field('project', 'Project', 'المشروع', lock: po),
              field('supplier', 'Supplier', 'المورد', lock: po),
              field('invoice', 'Invoice number', 'رقم الفاتورة', lock: po),
            ]),
          ]),
          _panel(
            bi('Assignments', 'التخصيصات'),
            [
              _wrap([location, employee, expense]),
            ],
            hint: bi(
              'The book expense account applies unless overridden.',
              'يستخدم حساب مصروف الدفتر افتراضياً.',
            ),
          ),
          _panel(
            bi('Financial details', 'البيانات المالية'),
            [
              _wrap([
                KeyedSubtree(key: ValueKey(fields['category']), child: life),
                field(
                  'residual',
                  'Residual value',
                  'القيمة التخريدية',
                  number: true,
                ),
                field('comments', 'Comments', 'تعليقات'),
              ]),
            ],
            hint: bi(
              'Monthly straight-line depreciation from the service month.',
              'قسط ثابت شهري من شهر بدء الخدمة.',
            ),
          ),
        ] else if (events)
          _panel(
            opLabel(form),
            [
              _wrap([
                when,
                if (form == 'adjust') cost,
                if (form == 'move') ...[location, employee, expense],
                if (form == 'disposal')
                  account(
                    'loss',
                    'Loss on retirement',
                    'خسارة الاستبعاد',
                    'Expense',
                  ),
                field('comments', 'Reason / comments', 'السبب أو التعليقات'),
              ]),
            ],
            hint: form == 'disposal'
                ? bi(
                    'Full retirement without proceeds.',
                    'استبعاد كلي دون متحصلات.',
                  )
                : null,
          )
        else if (form == 'institution' || form == 'branch')
          _panel(opLabel(form), [
            _wrap([
              if (form == 'branch') institutionPicker(),
              field(
                'code',
                form == 'institution' ? 'Bank code *' : 'Branch code *',
                form == 'institution' ? 'رمز البنك *' : 'رمز الفرع *',
                max: 50,
              ),
              field(
                'description',
                form == 'institution' ? 'Bank name *' : 'Branch name *',
                form == 'institution' ? 'اسم البنك *' : 'اسم الفرع *',
              ),
              if (form == 'institution')
                field('country', 'Country', 'الدولة', max: 80)
              else
                field('city', 'City', 'المدينة', max: 100),
            ]),
          ])
        else if (form == 'bank' || form == 'bank_details')
          _panel(opLabel(form), [
            _wrap([
              institutionPicker(),
              choice('branchCode', 'Bank branch *', 'فرع البنك *', {
                for (final r in rows('branch'))
                  if (r['body']['institution'] == fields['institution'])
                    r['code']: bankLabel(r),
              }),
              if (form == 'bank') ...[
                field('code', 'Account code *', 'رمز الحساب *', max: 50),
                field('description', 'Account name *', 'اسم الحساب *'),
                unit,
                field('last4', 'Last 4 digits only', 'آخر ٤ أرقام فقط', max: 4),
                account('account', 'Cash account *', 'حساب النقدية *', 'Asset'),
              ] else
                RecordValue(
                  label: opLabel('bank'),
                  value: bankLabel(selected!),
                ),
              field(
                'group',
                'Bank account group',
                'مجموعة الحسابات البنكية',
                max: 80,
              ),
              field('balanceTarget', 'Target balance', 'الرصيد المستهدف'),
            ]),
          ])
        else if (form == 'cash')
          _panel(opLabel(form), [
            Text(
              bi(
                'This creates a draft journal only. No payment instructions are sent to a bank.',
                'هذه العملية تنشئ مسودة قيد فقط. لا ترسل تعليمات دفع إلى البنك.',
              ),
            ),
            _wrap([
              RecordValue(
                label: opLabel('bank'),
                value: bankLabel(find('bank', scope)!),
              ),
              code,
              when,
              description,
              choice(
                'action',
                'Type',
                'النوع',
                {
                  for (final k in [
                    'deposit',
                    'withdrawal',
                    'transfer',
                    'fee',
                    'interest',
                  ])
                    k: opLabel(k),
                },
                change: (_) {
                  resetAccounts();
                  fields.remove('target');
                },
              ),
              field('amount', 'Amount *', 'المبلغ *', number: true),
              if (fields['action'] == 'transfer')
                choice('target', 'Transfer to', 'تحويل إلى', {
                  for (final r in rows('bank'))
                    if (r['code'] != scope &&
                        r['body']['unit'] == fields['unit'])
                      r['code']: r['code'],
                })
              else
                account(
                  'offset',
                  'Offset account *',
                  'الحساب المقابل *',
                  switch (fields['action']) {
                    'fee' => 'Expense',
                    'interest' => 'Revenue',
                    _ => null,
                  },
                ),
            ]),
          ])
        else if (isFile) ...[
          if (form == 'statement' || manual)
            _panel(opLabel(form), [
              _wrap([
                RecordValue(
                  label: opLabel('bank'),
                  value: bankLabel(find('bank', scope)!),
                ),
                code,
                field('opening', 'Opening balance', 'الرصيد الافتتاحي'),
                field('closing', 'Closing balance', 'الرصيد الختامي'),
                field(
                  'endDay',
                  'End date · YYYY-MM-DD',
                  'تاريخ الانتهاء · YYYY-MM-DD',
                ),
              ]),
              Text(
                bi(
                  'Leave the end date blank to use the last transaction date.',
                  'اترك تاريخ الانتهاء فارغاً لاستخدام تاريخ آخر حركة.',
                ),
              ),
            ]),
          if (manual) manualLines() else ...filePanel(form == 'upload'),
        ] else if (form == 'match')
          _panel(opLabel(form), [
            choice('match', 'Posted journal line', 'سطر قيد مرحّل', {
              for (final e in ledger)
                if (e['bank'] == scope &&
                    e['amount'] == b['amount'] &&
                    !rows(
                      'statement_line',
                    ).any((r) => r['body']['match'] == e['key']))
                  e['key']: '${e["ref"]} · ${e["day"]} #${e["key"]}',
            }),
          ]),
        if (form != 'details')
          ActionFooter(
            actions: [
              button(bi('Cancel', 'إلغاء'), () => go(view)),
              button(
                events && form != 'move'
                    ? opLabel('final')
                    : isFile && !manual
                    ? bi('Import', 'استيراد')
                    : bi('Save and close', 'حفظ وإغلاق'),
                isFile && upload.isEmpty
                    ? null
                    : () => submit(
                        action,
                        row: selected,
                        lines: isFile ? upload : null,
                        after: dest,
                        warning: events || isFile
                            ? bi(
                                'Confirm ${opLabel(form)} · $scope ${isFile ? upload.length : b["number"]}?',
                                'تأكيد ${opLabel(form)} · $scope ${isFile ? upload.length : b["number"]}؟',
                              )
                            : null,
                      ),
                primary: true,
              ),
            ],
          ),
      ],
    );
  }

  String fieldName(String key) => bi(
    _assetColumns[key] ??
        switch (key) {
          'day' => 'Date',
          'po' => 'PO',
          'pr' => 'PR',
          'receipt' => 'Receipt',
          'unit' => 'Business unit',
          'costAccount' => 'Cost account',
          'reserve' => 'Accumulated depreciation',
          'expense' => 'Expense account',
          _ => key,
        },
    const {
          'number': 'رقم الأصل',
          'description': 'الوصف',
          'category': 'الفئة',
          'cost': 'التكلفة',
          'units': 'الوحدات',
          'day': 'التاريخ',
          'life': 'العمر بالشهور',
          'residual': 'القيمة التخريدية',
          'location': 'الموقع',
          'employee': 'الموظف',
          'tag': 'البطاقة',
          'serial': 'الرقم المسلسل',
          'manufacturer': 'الشركة المصنعة',
          'model': 'الطراز',
          'project': 'المشروع',
          'supplier': 'المورد',
          'invoice': 'الفاتورة',
          'comments': 'تعليقات',
          'book': 'الدفتر',
          'pr': 'طلب الشراء',
          'unit': 'وحدة الأعمال',
          'po': 'أمر الشراء',
          'ref': 'المرجع',
          'amount': 'المبلغ',
          'receipt': 'الاستلام',
          'expense': 'مصروف الإهلاك',
          'clearing': 'التسوية',
          'reserve': 'مجمع الإهلاك',
          'costAccount': 'تكلفة الأصل',
        }[key] ??
        key,
  );
  List<Widget> filePanel(bool asset) {
    final name = asset ? 'Assets' : 'Statement';
    final cols = asset ? _assetColumns : _statementColumns;
    final instructions = [
      bi(
        'Use text dates YYYY-MM-DD. Paste values only. Currency ${host.currency}.',
        'أدخل التاريخ كنص YYYY-MM-DD والقيم فقط. العملة ${host.currency}.',
      ),
      if (asset)
        bi(
          'Up to 200 assets. Number, description, category, cost, units, date and location are required. Blank life uses the category or book default.',
          'حتى ٢٠٠ أصل. الرقم والوصف والفئة والتكلفة والوحدات والتاريخ والموقع مطلوبة. العمر الافتراضي من الفئة أو الدفتر.',
        )
      else
        bi(
          'Up to 1,000 lines. Positive inflow, negative outflow.',
          'حتى ١٠٠٠ سطر. مبالغ واردة موجبة وصادرة سالبة.',
        ),
    ];
    return [
      _panel('$name · $scope', [
        for (final line in instructions) Text(line),
        _wrap([
          button(
            bi('Download Excel template', 'تنزيل قالب Excel'),
            () => run(() async {
              await FilePicker.platform.saveFile(
                fileName: 'AgroNova-$name.xlsx',
                bytes: operationTemplate(
                  name,
                  cols.values.toList(),
                  instructions,
                ),
              );
            }),
          ),
          button(
            bi('Upload and preview', 'رفع ومعاينة'),
            () => run(() async {
              upload = [];
              final picked = await FilePicker.platform.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['xlsx'],
                withData: true,
              );
              if (picked == null || !mounted) return;
              upload = parseOperationsExcel(
                picked.files.single.bytes!,
                assets: asset,
                scale: scale,
              );
            }),
          ),
        ]),
      ]),
      if (upload.isNotEmpty) ...[
        Text(
          '${upload.length} · ${fmt(upload.fold<BigInt>(BigInt.zero, (n, r) => n + BigInt.parse(r[asset ? "cost" : "amount"])))} ${host.currency}',
        ),
        _table(
          [for (final k in cols.keys) fieldName(k)],
          [
            for (final row in upload.take(limit))
              [
                for (final k in cols.keys)
                  Text(
                    ['amount', 'cost', 'residual'].contains(k)
                        ? fmt(row[k])
                        : row[k],
                  ),
              ],
          ],
        ),
        if (upload.length > limit)
          button(
            bi('Show more', 'عرض المزيد'),
            () => updateForm(() => limit += 40),
          ),
      ],
    ];
  }
}
