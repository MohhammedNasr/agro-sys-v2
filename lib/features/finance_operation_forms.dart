part of 'finance.dart';

const _assetColumns = {
  'number': 'Asset Number',
  'description': 'Description',
  'category': 'Category',
  'cost': 'Cost',
  'units': 'Units',
  'day': 'In Service Date',
  'life': 'Life Years',
  'residual': 'Residual Value',
  'location': 'Location',
  'employee': 'Employee',
  'tag': 'Tag',
  'serial': 'Serial Number',
  'manufacturer': 'Manufacturer',
  'model': 'Model',
  'project': 'Project',
  'invoice': 'Invoice',
  'supplier': 'Supplier',
  'comments': 'Comments',
};
const _migrationColumns = {
  ..._assetColumns,
  'depreciationStart': 'Original Depreciation Start Date',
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
  bool migration = false,
}) {
  final cols = migration
      ? _migrationColumns
      : assets
      ? _assetColumns
      : _statementColumns;
  final tab = migration
      ? 'Asset Migration'
      : assets
      ? 'Assets'
      : 'Statement';
  final sheet = readSheets(bytes, headers: {tab: cols.values.toList()})[tab];
  // Old templates explicitly specify months. Never reinterpret them as years.
  final legacyLife = assets && sheet?[1]?[6] == 'Life Months';
  if (legacyLife) sheet![1]![6] = _assetColumns['life']!;
  // Accept workbooks downloaded before the serial heading was expanded.
  if (assets && sheet?[1]?[11] == 'Serial') {
    sheet![1]![11] = _assetColumns['serial']!;
  }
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
  final serials = <String>{};
  for (final row in sheet.entries.where((e) => e.key != 1)) {
    final x = Map<String, String>.fromIterables(cols.keys, row.value);
    try {
      final date = DateTime.tryParse(x['day']!);
      if (date == null || dayKey(date) != x['day'])
        throw const FormatException();
      if (assets) {
        x['life'] = legacyLife
            ? western(x['life']!)
            : assetLifeMonths(x['life']!) ?? 'invalid';
        if (migration) {
          if (x['residual']!.trim().isEmpty) {
            throw const FormatException();
          }
          final start = DateTime.tryParse(x['depreciationStart']!);
          if (start == null ||
              dayKey(start) != x['depreciationStart'] ||
              start.isBefore(date)) {
            throw const FormatException();
          }
        }
        if ([
              if (migration || x['serial']!.isEmpty) 'number',
              'description',
              'category',
              'location',
            ].any((k) => x[k]!.isEmpty) ||
            (x['number']!.isNotEmpty &&
                !numbers.add(x['number']!.toLowerCase())) ||
            (x['serial']!.isNotEmpty &&
                !serials.add(x['serial']!.toLowerCase())) ||
            !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(x['units']!) ||
            x['life'] != '' && !_validLife(x['life']!))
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

String get _lifeError => bi(
  'Enter years, for example 5 or 2.5. Use whole monthly periods up to 83.25 years.',
  'اكتب العمر بالسنوات، مثل ٥ أو ٢٫٥. لازم يعادل عدد شهور كامل وبحد أقصى ٨٣٫٢٥ سنة.',
);

String get _categoryDescriptionError => bi(
  'Enter a category description of up to 160 characters.',
  'أدخل وصف الفئة بما لا يتجاوز ١٦٠ حرفًا.',
);

bool _validLife(String value) => RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(value);

extension _OperationForms on _OperationsState {
  Iterable<Data> get assetCategories =>
      scoped.where((r) => r['kind'] == 'category' && r['state'] == 'active');

  Data? assetCategory(Object? code) {
    final key = (code ?? '').toString().trim().toLowerCase();
    return assetCategories
        .where((r) => r['code'].toString().toLowerCase() == key)
        .firstOrNull;
  }

  String get selectedLife =>
      assetLifeMonths((fields['life'] ?? '').toString()) ?? 'invalid';

  bool get warehouseDraftEdit =>
      form == 'prepare' &&
      selected?['body']?['origin'] == 'Warehouse' &&
      fields['queue'] != 'ready';

  String? get assetLifeIssue {
    if (form == 'category') return _validLife(selectedLife) ? null : _lifeError;
    if (!['add', 'prepare', 'migration'].contains(form)) return null;
    if (form != 'migration' &&
        fields['queue'] != 'ready' &&
        selectedLife.isEmpty)
      return null;
    if (assetCategory(fields['category']) == null) {
      return bi(
        'Choose a category configured for this book.',
        'اختر فئة معرّفة في هذا الدفتر.',
      );
    }
    return _validLife(selectedLife) ? null : _lifeError;
  }

  Data resolveAssetRow(Data row) {
    final category = assetCategory(row['category']);
    if (category == null) {
      throw FormatException(
        bi(
          'Asset ${row["number"]} needs a category configured for this book.',
          'اختر للأصل ${row["number"]} فئة معرّفة في هذا الدفتر.',
        ),
      );
    }
    final life = (row['life'] ?? '') == ''
        ? category['body']['life']
        : row['life'];
    if (!_validLife('$life')) throw FormatException(_lifeError);
    return {...row, 'category': category['code'], 'life': life};
  }

  void edit(String k, [Data? row]) {
    if (assetPage) {
      openAssetEditor(k, row);
      return;
    }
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
      if (['category', 'add', 'migration'].contains(k)) 'life': '',
      'units': '1',
      'action': 'deposit',
      'type': scope.isEmpty ? 'service' : 'asset',
      if (k == 'order') 'supplier': b['supplier'] ?? '',
      'residual': '0',
      'queue': 'ready',
      if (k == 'migration' || k == 'migration_upload') ...{
        'cutover': defaults?['startDate'] ?? '${today.substring(0, 7)}-01',
        'day': '',
        'depreciationStart': '',
        'drafts': false,
      },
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
      if (k == 'category' && row != null) ...{
        'code': row['code'],
        'description': b['description'] ?? '',
        'life': b['life'],
      },
      if (k == 'category')
        for (final name in ['costAccount', 'clearing', 'reserve', 'expense'])
          name: (row == null ? defaults : b)?[name],
      if (k == 'receive')
        'units': '${int.parse(b["units"]) - int.parse(b["receivedUnits"])}',
      if (k == 'prepare' ||
          k == 'details' ||
          _events.contains(k) ||
          k == 'migration' && row != null) ...{
        ...b,
        'queue': b['origin'] == 'Warehouse'
            ? row!['state']
            : row?['state'] == 'hold'
            ? 'hold'
            : 'ready',
        'cost': b['cost'] == '' ? '' : fmt(b['cost']),
        'residual': b['residual'] == '' ? '' : fmt(b['residual']),
      },
      if (_events.contains(k)) ...{'day': today, 'action': k, 'comments': ''},
    };
    if (k == 'prepare' || k == 'migration' && row != null) {
      final category = assetCategory(b['category']);
      fields['category'] =
          category?['code'] ??
          (b['origin'] == 'Warehouse' ? b['category'] : '');
      if (b['origin'] == 'Warehouse') {
        fields['expense'] ??= category?['body']['expense'];
      } else if (category == null || (b['life'] ?? '') == '') {
        fields['life'] = category?['body']['life'] ?? '';
      }
    }
    if (const {'prepare', 'migration', 'category', 'add'}.contains(k)) {
      fields['life'] = assetLifeYears(fields['life']);
    }
    if (k == 'depreciation') {
      final start = DateTime.parse(b['depreciationStart'] ?? b['day']);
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
      migrationReview = null;
      migrationHistory = null;
      historyOffset = 0;
      migrationIndex = 0;
    });
    top();
    if (k == 'details' && b['origin'] == 'Migration')
      loadMigrationHistory(row!);
  }

  Data payload() {
    final issue = assetLifeIssue;
    if (issue != null) throw FormatException(issue);
    if (form == 'category') {
      final description = (fields['description'] as String? ?? '').trim();
      if (description.isEmpty || description.runes.length > 160) {
        throw FormatException(_categoryDescriptionError);
      }
      return {
        'code': selected?['code'] ?? fields['code'],
        'book': scope,
        'description': description,
        'life': selectedLife,
        for (final key in ['costAccount', 'clearing', 'reserve', 'expense'])
          key: fields[key],
      };
    }
    final result = Data.from(fields);
    if ((form == 'prepare' || form == 'migration') &&
        selected?['body']?['origin'] == 'Warehouse' &&
        !warehouseDraftEdit &&
        (result['residual'] ?? '').toString().trim().isEmpty) {
      throw FormatException(
        bi(
          'Confirm the residual value. Enter 0 if none.',
          'أكّد القيمة التخريدية أو أدخل صفرًا إن لم توجد.',
        ),
      );
    }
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
      if (warehouseDraftEdit &&
          (k == 'cost' || k == 'residual') &&
          result[k].toString().trim().isEmpty) {
        result[k] = '';
        continue;
      }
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
    if (result.containsKey('life') &&
        const {'add', 'prepare', 'migration'}.contains(form)) {
      result['life'] = selectedLife;
    }
    return result;
  }

  Widget field(
    String key,
    String en,
    String ar, {
    bool number = false,
    bool lock = false,
    bool autofocus = false,
    int max = 160,
    double width = 232,
  }) => _text(
    bi(en, ar),
    fields[key]?.toString() ?? '',
    (v) => fields[key] = v,
    numeric: number,
    locked: lock,
    autofocus: autofocus,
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
    if (migrating && migrationReview != null) return migrationPreview();
    final Data b = selected?['body'] ?? {};
    final po = b['origin'] == 'PO';
    final warehouse = b['origin'] == 'Warehouse';
    final physical =
        warehouse &&
        form == 'prepare' &&
        (inRegister || selected?['catalogId'] != null);
    final events = _events.contains(form);
    final manual = form == 'manual_statement';
    final isFile =
        form == 'upload' ||
        form == 'migration_upload' ||
        form == 'statement' ||
        manual;
    final unit = _picker(
      bi('Business unit', 'وحدة الأعمال'),
      enabledUnits(cfg),
      fields['unit'],
      (v) => updateForm(() {
        fields['unit'] = v;
        resetAccounts();
      }),
    );
    final code = form == 'category'
        ? field('code', 'Category code *', 'رمز الفئة *', max: 50)
        : field('code', 'Reference *', 'المرجع *', max: 50);
    final description = field(
      'description',
      'Description *',
      'الوصف *',
      lock: physical,
      autofocus: editingCategory,
      width: 335,
    );
    final qty = field(
      'units',
      'Units *',
      'الوحدات *',
      number: true,
      lock: po || warehouse,
    );
    final cost = field(
      'cost',
      'Cost *',
      'التكلفة *',
      number: true,
      lock: po && form != 'adjust',
    );
    final defaultLife = assetCategory(fields['category'])?['body']['life'];
    final life = field(
      'life',
      form == 'category' ? 'Default life (years) *' : 'Life in years *',
      form == 'category' ? 'العمر الافتراضي بالسنوات *' : 'العمر بالسنوات *',
      number: true,
      lock: form != 'category' && defaultLife == null,
    );
    final expense = account(
      'expense',
      'Depreciation expense *',
      'مصروف الإهلاك *',
      'Expense',
    );
    final location = field(
      'location',
      'Location *',
      'الموقع *',
      lock: physical,
    );
    final employee = field('employee', 'Employee', 'الموظف', lock: physical);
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
      'add' ||
      'upload' ||
      'prepare' ||
      'migration' ||
      'migration_upload' => scope,
      'pr' when fields['type'] == 'asset' => fields['book'],
      'receive' when b['type'] == 'asset' => b['book'],
      _ => null,
    };
    final Data? book = bookCode == null
        ? null
        : find('book', bookCode)?['body'];
    if (book != null &&
        [
          'add',
          'upload',
          'prepare',
          'migration',
          'migration_upload',
        ].contains(form) &&
        assetCategories.isEmpty) {
      return _panel(opLabel('category'), [
        Text(
          bi(
            'Set up a category with a default useful life for $scope before adding assets.',
            'أنشئ فئة وحدّد العمر الإنتاجي الافتراضي للدفتر $scope قبل إضافة الأصول.',
          ),
        ),
        _wrap([
          button(bi('Cancel', 'إلغاء'), () => go(view)),
          if (admin)
            button(
              bi('Create asset category', 'إنشاء فئة أصول'),
              () => inRegister
                  ? Navigator.pop(context, 'category')
                  : edit('category'),
              primary: true,
            )
          else
            Text(
              bi(
                'Ask an administrator to create the category.',
                'اطلب من المسؤول إنشاء الفئة.',
              ),
            ),
        ]),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (migrating) migrationOptions(),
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
        if (selected != null &&
            !purchasing &&
            !editingCategory &&
            !(inRegister && form == 'prepare'))
          _panel(bi('Source details', 'تفاصيل المصدر'), [
            if (b['assetItem'] != null) purchaseItem(b),
            _wrap([
              for (final k in [
                'number',
                'serial',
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
          if (b['origin'] == 'Migration') migrationHistoryPanel(b),
          _panel(bi('Asset details', 'تفاصيل الأصل'), [
            _wrap([
              for (final k in [
                'book',
                'category',
                'location',
                'employee',
                'tag',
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
                  value: k == 'life'
                      ? assetLifeYears(b[k])
                      : k == 'residual'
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
          _panel(bi('Category details', 'بيانات الفئة'), [
            _wrap([
              RecordValue(
                label: bi('Corporate book', 'الدفتر المؤسسي'),
                value: scope,
                identifier: true,
              ),
              if (editingCategory)
                RecordValue(
                  label: bi('Category code', 'رمز الفئة'),
                  value: selected!['code'],
                  identifier: true,
                )
              else
                code,
              description,
              life,
            ]),
            Text(
              editingCategory
                  ? bi(
                      'New additions use these defaults. Saving leaves existing assets, depreciation and journals unchanged.',
                      'تستخدم الإضافات الجديدة هذه الإعدادات. تظل الأصول الحالية والإهلاك والقيود كما هي عند الحفظ.',
                    )
                  : bi(
                      'New assets inherit this useful life. You can override it on an individual asset before posting.',
                      'يرث كل أصل جديد هذا العمر الإنتاجي. يمكنك تعديله لأصل واحد قبل الترحيل.',
                    ),
            ),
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
        else if (form == 'add' || form == 'prepare' || form == 'migration') ...[
          _panel(
            inRegister
                ? bi('Asset and acquisition cost', 'الأصل وتكلفة الشراء')
                : bi('Addition', 'الإضافة'),
            [
              if (warehouse && inRegister)
                Text(
                  bi(
                    'Save a draft until the cost and service date are confirmed. Posting is separate.',
                    'احفظ مسودة لحين تأكيد التكلفة وتاريخ التشغيل. الترحيل خطوة منفصلة.',
                  ),
                )
              else if (warehouse)
                Text(
                  migrating
                      ? bi(
                          'This will complete the existing warehouse draft with historical depreciation. Verify the total cost, original dates and useful life in years.',
                          'سيتم استكمال مسودة المخزن نفسها بالإهلاك التاريخي. راجع إجمالي التكلفة والتواريخ الأصلية والعمر بالسنوات.',
                        )
                      : bi(
                          'Save an incomplete draft while collecting details. Use Ready to post only for a current addition. For earlier depreciation, save the draft and choose Asset migration on this row.',
                          'يمكن حفظ مسودة غير مكتملة. استخدم جاهز للترحيل للإضافات الحالية فقط. للإهلاك السابق احفظ المسودة واختر ترحيل الأصول السابقة لهذا السطر.',
                        ),
                ),
              if (warehouse && selected?['state'] == 'hold')
                Text(
                  bi(
                    'On hold. Confirm the classification before releasing this draft.',
                    'مسودة معلقة. راجع تصنيف الأصل قبل رفع التعليق.',
                  ),
                  style: const TextStyle(color: _financeError),
                ),
              if (warehouse) const SizedBox(height: 18),
              _wrap([
                if (book?['startDate'] == null)
                  RecordValue(
                    label: bi('Book', 'الدفتر'),
                    value: scope,
                    identifier: true,
                  ),
                if (!migrating)
                  choice(
                    'queue',
                    'Queue',
                    inRegister ? 'حالة المحاسبة' : 'قائمة الانتظار',
                    {for (final k in _queues) k: opLabel(k)},
                  ),
                if (form == 'add' ||
                    form == 'prepare' && (b['number'] ?? '') == '')
                  RecordValue(
                    label: inRegister
                        ? bi('Book asset number', 'رقم الأصل بالدفتر')
                        : bi('Asset number', 'رقم الأصل'),
                    value: bi('Assigned on save', 'يُخصّص عند الحفظ'),
                  )
                else
                  field(
                    'number',
                    inRegister ? 'Book asset number' : 'Asset number *',
                    inRegister ? 'رقم الأصل بالدفتر' : 'رقم الأصل *',
                    max: 60,
                    lock: warehouse || form == 'prepare',
                  ),
                field(
                  'serial',
                  'Serial number',
                  'الرقم المسلسل',
                  lock: warehouse,
                ),
                description,
                cost,
                qty,
                dateField(
                  inRegister ? 'In service' : 'In service · YYYY-MM-DD',
                  inRegister ? 'بدء الخدمة' : 'بدء الخدمة · YYYY-MM-DD',
                ),
                if (migrating)
                  migrationDate(
                    'depreciationStart',
                    fieldName('depreciationStart'),
                  ),
                if (warehouse && warehouseDraftEdit)
                  migrationDate(
                    'depreciationStart',
                    bi(
                      'Historical start (optional)',
                      'بدء الإهلاك السابق (اختياري)',
                    ),
                  ),
              ]),
            ],
          ),
          _panel(
            bi('Financial details', 'البيانات المالية'),
            [
              _wrap([
                choice(
                  'category',
                  'Category *',
                  'الفئة *',
                  {
                    if (warehouse &&
                        assetCategory(b['category']) == null &&
                        (b['category'] ?? '') != '')
                      b['category']:
                          '${b["category"]} · ${bi('Unmapped', 'غير مرتبطة')}',
                    for (final r in assetCategories)
                      r['code']: (r['body']['description'] ?? '') == ''
                          ? r['code']
                          : '${r["code"]} · ${r["body"]["description"]}',
                  },
                  change: (v) {
                    final defaults = assetCategory(v)?['body'];
                    fields['expense'] = defaults?['expense'];
                    fields['life'] = assetLifeYears(defaults?['life']);
                    lifeRevision++;
                  },
                ),
                KeyedSubtree(
                  key: ValueKey((fields['category'], lifeRevision)),
                  child: life,
                ),
                if (defaultLife != null)
                  RecordValue(
                    label: bi(
                      'Category default (years)',
                      'عمر الفئة الافتراضي بالسنوات',
                    ),
                    value: assetLifeYears(defaultLife),
                    identifier: true,
                  ),
                if (defaultLife != null && selectedLife != defaultLife)
                  button(
                    bi('Use category life', 'استعادة عمر الفئة'),
                    () => updateForm(() {
                      fields['life'] = assetLifeYears(defaultLife);
                      lifeRevision++;
                    }),
                  ),
                field(
                  'residual',
                  'Residual value',
                  'القيمة التخريدية',
                  number: true,
                ),
              ]),
              Text(
                defaultLife == null
                    ? bi(
                        'Choose a category to fill in the useful life.',
                        'اختر الفئة لتعبئة العمر الإنتاجي.',
                      )
                    : bi(
                        'Changing the life here affects only this asset.',
                        'تعديل العمر هنا يخص هذا الأصل فقط.',
                      ),
              ),
            ],
            hint: bi(
              migrating
                  ? 'Full-month straight-line from the original depreciation start.'
                  : 'Monthly straight-line depreciation from the service month.',
              migrating
                  ? 'قسط ثابت لشهر كامل من تاريخ بدء الإهلاك الأصلي.'
                  : 'قسط ثابت شهري من شهر بدء الخدمة.',
            ),
          ),
          _panel(
            bi('Assignments', 'التخصيصات'),
            [
              _wrap([location, employee, expense]),
            ],
            hint: bi(
              'The category supplies the expense account. You can change it for this asset.',
              'يأتي حساب المصروف من الفئة ويمكن تغييره لهذا الأصل.',
            ),
          ),
          _panel(bi('Descriptive details', 'البيانات الوصفية'), [
            _wrap([
              field('tag', 'Tag number', 'رقم البطاقة', lock: physical),
              field(
                'manufacturer',
                'Manufacturer',
                'الشركة المصنعة',
                lock: physical,
              ),
              field('model', 'Model', 'الطراز', lock: physical),
              field('project', 'Project', 'المشروع', lock: po),
              field('supplier', 'Supplier', 'المورد', lock: po),
              field('invoice', 'Invoice number', 'رقم الفاتورة', lock: po),
              field('comments', 'Comments', 'تعليقات', lock: physical),
            ]),
          ]),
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
          if (manual)
            manualLines()
          else
            ...filePanel(form == 'upload' || migrating),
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
        if (migrating)
          ActionFooter(
            actions: [
              button(bi('Cancel', 'إلغاء'), () => go(view)),
              button(
                bi('Preview depreciation', 'معاينة الإهلاك'),
                isFile && upload.isEmpty ? null : previewMigration,
                primary: true,
              ),
            ],
          )
        else if (form != 'details')
          ActionFooter(
            actions: [
              button(bi('Cancel', 'إلغاء'), () => go(view)),
              button(
                events && form != 'move'
                    ? opLabel('final')
                    : isFile && !manual
                    ? bi('Import', 'استيراد')
                    : warehouseDraftEdit
                    ? bi('Save draft', 'حفظ المسودة')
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
    _migrationColumns[key] ??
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
          'life': 'العمر بالسنوات',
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
          'depreciationStart': 'تاريخ بدء الإهلاك الأصلي',
          'reserve': 'مجمع الإهلاك',
          'costAccount': 'تكلفة الأصل',
        }[key] ??
        key,
  );
  List<Widget> filePanel(bool asset) {
    final name = migrating
        ? 'Asset Migration'
        : asset
        ? 'Assets'
        : 'Statement';
    final cols = migrating
        ? _migrationColumns
        : asset
        ? _assetColumns
        : _statementColumns;
    final instructions = [
      if (migrating)
        bi(
          'Enter the original service and depreciation dates, total cost and residual value (0 if none). For a draft, match its current asset number, serial number and units. Exclude holds. One cutover per file, up to 6,000 prior monthly charges.',
          'أدخل تاريخ الخدمة وبدء الإهلاك الأصليين وإجمالي التكلفة والقيمة التخريدية (صفر إن لم توجد). طابق رقم الأصل الحالي والرقم المسلسل وعدد الوحدات مع المسودة واستبعد المسودات المعلقة. تاريخ تحويل واحد لكل ملف وبحد أقصى ٦٠٠٠ قسط شهري سابق.',
        ),
      if (asset && !migrating)
        bi(
          'For automatic numbering, leave Asset Number blank and enter a unique Serial Number for each row.',
          'للترقيم التلقائي اترك رقم الأصل فارغاً وأدخل رقماً مسلسلاً فريداً لكل سطر.',
        ),
      bi(
        'Use text dates YYYY-MM-DD. Paste values only. Currency ${host.currency}.',
        'أدخل التاريخ كنص YYYY-MM-DD والقيم فقط. العملة ${host.currency}.',
      ),
      if (asset)
        bi(
          'Up to 200 assets. Leave Life Years blank to use the category default, or enter years such as 5 or 2.5. Older Life Months templates still use months.',
          'حتى ٢٠٠ أصل. اترك العمر فارغًا لاستخدام عمر الفئة أو اكتب بالسنوات مثل ٥ أو ٢٫٥. القوالب القديمة التي تحمل عنوان Life Months تظل بالشهور.',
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
              final entries = parseOperationsExcel(
                picked.files.single.bytes!,
                assets: asset,
                scale: scale,
                migration: migrating,
              );
              upload = asset ? entries.map(resolveAssetRow).toList() : entries;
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
                        : k == 'life'
                        ? assetLifeYears(row[k])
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
