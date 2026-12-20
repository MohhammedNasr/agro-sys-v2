part of 'finance.dart';

String get _bookDateError => bi(
  'Enter a valid start date from 1900 to 2999 in YYYY-MM-DD format.',
  'أدخل تاريخ بدء صحيحاً من ١٩٠٠ إلى ٢٩٩٩ بصيغة YYYY-MM-DD.',
);
String get _bookThresholdError => bi(
  'Enter a non-negative cost and a whole number of units up to 999999.',
  'أدخل تكلفة لا تقل عن صفر وعدد وحدات صحيحاً من صفر إلى ٩٩٩٩٩٩.',
);
String get _bookDuplicateError => bi(
  'A book or draft already uses this code.',
  'الرمز مستخدم بالفعل في دفتر أو مسودة.',
);

const _bookAccounts = {
  'costAccount': ('Asset cost', 'تكلفة الأصل', 'Asset'),
  'clearing': ('Asset clearing', 'تسوية الأصول', 'Asset'),
  'reserve': ('Accumulated depreciation', 'مجمع الإهلاك', 'Asset'),
  'expense': ('Depreciation expense', 'مصروف الإهلاك', 'Expense'),
};

bool _validBookDate(String day) {
  final date = DateTime.tryParse(day);
  return date != null &&
      date.year >= 1900 &&
      date.year <= 2999 &&
      dayKey(date) == day;
}

extension _BookForms on _OperationsState {
  void openBook(Data? draft) {
    if (!admin || draft != null && draft['kind'] != 'book_draft') return;
    final Data b = draft?['body'] ?? {};
    final units = enabledUnits(cfg);
    bookDate.text = b['startDate'] ?? '';
    updateForm(() {
      form = 'book';
      selected = draft;
      bookEdited = false;
      error = message = '';
      fields = {
        'code': draft?['code'] ?? '',
        'description': b['description'] ?? '',
        'unit': b['unit'] ?? (units.length == 1 ? units.keys.first : ''),
        'life': b['life'] ?? '',
        'minCost': b['minCost'] == null ? '' : fmt(b['minCost']),
        'minUnits': b['minUnits'] ?? '',
        for (final key in _bookAccounts.keys)
          if (b[key] is List && b[key].isNotEmpty) key: b[key],
      };
    });
    top();
  }

  Future<void> cancelBook() async {
    if (bookEdited &&
        !await host._confirm(
          bi('Discard changes?', 'تجاهل التغييرات؟'),
          bi(
            'Changes since the last save will be lost.',
            'ستفقد التغييرات منذ آخر حفظ.',
          ),
          bi('Discard', 'تجاهل'),
        )) {
      return;
    }
    if (mounted) {
      updateForm(() {
        form = error = '';
        fields = {};
        selected = null;
      });
    }
  }

  String? bookIssue() {
    final String code = fields['code'].trim();
    if (code.isEmpty) return bi('Enter a book code.', 'أدخل رمز الدفتر.');
    if (all.any(
      (r) =>
          (r['kind'] == 'book' || r['kind'] == 'book_draft') &&
          (selected == null || r['id'] != selected!['id']) &&
          r['code'].toLowerCase() == code.toLowerCase(),
    )) {
      return _bookDuplicateError;
    }
    final company = enabledUnits(cfg)[fields['unit']]?[1];
    if (company == null) {
      return bi('Choose a business unit.', 'اختر وحدة أعمال.');
    }
    if (!_validBookDate(western(bookDate.text))) return _bookDateError;
    final life = western(fields['life']);
    if (life.isNotEmpty && !RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(life)) {
      return bi(
        'Enter a life of 1 to 999 months.',
        'أدخل عمراً من ١ إلى ٩٩٩ شهراً.',
      );
    }
    try {
      minor(fields['minCost'], scale);
    } on FormatException {
      return bi(
        'Enter a non-negative cost with up to $scale decimal places and 15 digits in minor units.',
        'أدخل تكلفة لا تقل عن صفر بحد أقصى $scale منازل عشرية و١٥ رقماً بأصغر وحدة للعملة.',
      );
    }
    final units = western(fields['minUnits']);
    if (units != '' && !RegExp(r'^(0|[1-9][0-9]{0,5})$').hasMatch(units)) {
      return _bookThresholdError;
    }
    final seen = <String>{};
    for (final e in _bookAccounts.entries) {
      final List? codes = fields[e.key];
      if (codes == null) continue;
      if (codes.length != 7 ||
          codes.first != company ||
          enabledValues(cfg, 2)[codes[2]]?[1] != e.value.$3 ||
          codes.asMap().entries.any(
            (entry) => !enabledValues(cfg, entry.key).containsKey(entry.value),
          )) {
        return bi(
          'Review the ${e.value.$1} account.',
          'راجع حساب ${e.value.$2}.',
        );
      }
      if (!seen.add(codes.join('-'))) {
        return bi('Choose distinct accounts.', 'اختر حسابات مختلفة.');
      }
    }
    return null;
  }

  Future<void> saveBook({required bool activate}) {
    final String code = fields['code'].trim();
    final day = western(bookDate.text);
    final life = western(fields['life']);
    final units = western(fields['minUnits']);
    return submit(
      activate ? 'book_activate' : 'book_draft',
      row: selected,
      body: {
        'code': code,
        'description': fields['description'].trim(),
        'bookType': 'corporate',
        'unit': fields['unit'],
        'ledger': cfg['ledger'],
        'startDate': day,
        'minCost': minor(fields['minCost'], scale).toString(),
        'minUnits': units.isEmpty ? '0' : units,
        if (life.isNotEmpty) 'life': life,
        for (final key in _bookAccounts.keys)
          if (fields[key] != null) key: fields[key],
      },
      after: 'book',
      warning: activate
          ? bi(
              'Activate $code from $day in ${cfg["ledger"]["name"]} (${host.currency})? The book will be available for transactions and its settings will be locked.',
              'تفعيل الدفتر \u2066$code\u2069 من \u2066$day\u2069 في ${cfg["ledger"]["name"]} (${host.currency})؟ سيُتاح الدفتر للحركات وتُقفل إعداداته.',
            )
          : null,
    );
  }

  Widget bookLedger() {
    final Data gl = cfg['ledger'];
    final periods = host._periodsFor('FA');
    final day = western(bookDate.text);
    final month = _validBookDate(day) ? day.substring(0, 7) : '';
    return _panel(bi('Ledger and calendar', 'الأستاذ العام والتقويم'), [
      _wrap([
        RecordValue(label: bi('Ledger', 'دفتر الأستاذ'), value: gl['name']),
        RecordValue(
          label: bi('Currency', 'العملة'),
          value: host.currency,
          identifier: true,
        ),
        RecordValue(
          label: bi('First fiscal month', 'شهر بداية السنة المالية'),
          value: gl['start'].toString().padLeft(2, '0'),
          identifier: true,
        ),
        RecordValue(
          label: bi('Latest open FA period', 'آخر فترة مفتوحة للأصول'),
          value: periods.firstOrNull?['month'] ?? bi('None', 'لا توجد'),
          identifier: periods.isNotEmpty,
        ),
        if (form == 'book' && month != '')
          RecordValue(
            label: bi('Start month', 'شهر البدء'),
            value: host._isOpen('FA', month)
                ? opLabel('open')
                : bi('Not open for posting', 'غير مفتوح للترحيل'),
          ),
      ]),
    ]);
  }

  List<String> get missingBookFields => [
    if (fields['description'].trim().isEmpty) bi('description', 'الوصف'),
    if (western(fields['life']).isEmpty) bi('life in months', 'العمر بالشهور'),
    for (final a in _bookAccounts.entries)
      if (fields[a.key] == null) bi(a.value.$1, a.value.$2),
  ];
  Widget bookEditor() {
    final day = western(bookDate.text);
    final issue = bookIssue();
    final missing = missingBookFields;
    final complete = issue == null && missing.isEmpty;
    Widget input(
      String key,
      String en,
      String ar, {
      int max = 160,
      bool numeric = false,
    }) {
      final date = key == 'startDate';
      return SizedBox(
        width: key == 'description' ? 360 : 260,
        child: TextFormField(
          key: ValueKey('book-$key'),
          controller: date ? bookDate : null,
          initialValue: date ? null : fields[key],
          // Web accessibility can emit an empty initial editing value while
          // attaching an autofocused field. Preserve the saved draft on open.
          autofocus: key == 'code' && selected == null,
          maxLength: max,
          textDirection: numeric || date || key == 'code'
              ? TextDirection.ltr
              : null,
          keyboardType: numeric
              ? TextInputType.numberWithOptions(decimal: key == 'minCost')
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: bi(en, ar),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            counterText: '',
            hintText: date ? 'YYYY-MM-DD' : null,
            suffixIcon: date
                ? IconButton.outlined(
                    tooltip: bi('Choose date', 'اختر التاريخ'),
                    icon: const Icon(Icons.calendar_today_outlined),
                    onPressed: () async {
                      final picked = await _pickDate(
                        context,
                        _validBookDate(day) ? day : '',
                      );
                      if (mounted && picked != null) {
                        updateForm(() {
                          bookDate.text = picked;
                          bookEdited = true;
                        });
                      }
                    },
                  )
                : null,
          ),
          onChanged: (v) => updateForm(() {
            if (!date) fields[key] = v;
            bookEdited = true;
          }),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(
          selected == null
              ? bi('New corporate book', 'دفتر مؤسسي جديد')
              : bi('Edit draft', 'تعديل المسودة'),
          [
            _wrap([
              input('code', 'Book code *', 'رمز الدفتر *', max: 50),
              _picker(
                bi('Business unit *', 'وحدة الأعمال *'),
                enabledUnits(cfg),
                fields['unit'],
                (v) {
                  if (v == fields['unit']) return;
                  fields['unit'] = v;
                  resetAccounts();
                  bookEdited = true;
                },
              ),
              input('startDate', 'Start date *', 'تاريخ البدء *', max: 10),
              input('description', 'Description', 'الوصف'),
            ]),
          ],
          hint: bi(
            'Fields marked * are required for a draft. Drafts cannot be used for transactions.',
            'الحقول المميزة بنجمة مطلوبة لحفظ المسودة. لا تُتاح المسودات للحركات.',
          ),
        ),
        bookLedger(),
        _panel(
          bi('Capitalization thresholds', 'حدود الرسملة'),
          [
            _wrap([
              input(
                'minCost',
                'Minimum cost (${host.currency})',
                'أقل تكلفة (${host.currency})',
                numeric: true,
              ),
              input(
                'minUnits',
                'Minimum units',
                'أقل عدد وحدات',
                numeric: true,
              ),
            ]),
          ],
          hint: bi(
            'Leave a limit blank or enter zero to disable it. Every enabled limit must be met.',
            'اترك الحد فارغاً أو أدخل صفراً لإلغائه. يجب استيفاء كل حد مفعّل.',
          ),
        ),
        _panel(
          bi('Depreciation and accounts', 'الإهلاك والحسابات'),
          [
            _wrap([
              input('life', 'Life in months', 'العمر بالشهور', numeric: true),
              for (final e in _bookAccounts.entries)
                account(e.key, e.value.$1, e.value.$2, e.value.$3),
              if (_bookAccounts.keys.any(fields.containsKey))
                button(
                  bi('Clear accounts', 'مسح الحسابات'),
                  () => updateForm(() {
                    resetAccounts();
                    bookEdited = true;
                  }),
                ),
            ]),
          ],
          hint: bi(
            'Monthly straight-line depreciation. Choose three distinct asset accounts and one expense account.',
            'قسط ثابت شهري. اختر ثلاثة حسابات أصول مختلفة وحساب مصروف.',
          ),
        ),
        if (!complete)
          Semantics(
            liveRegion: true,
            child: Text(
              issue ??
                  bi(
                    'To activate, complete ${missing.join(', ')}.',
                    'للتفعيل، أكمل ${missing.join('، ')}.',
                  ),
              style: TextStyle(color: issue == null ? mutedInk : _financeError),
            ),
          ),
        ActionFooter(
          actions: [
            button(bi('Cancel', 'إلغاء'), cancelBook),
            button(
              bi('Save draft', 'حفظ المسودة'),
              issue == null ? () => saveBook(activate: false) : null,
              primary: !complete,
            ),
            button(
              opLabel('book_activate'),
              complete ? () => saveBook(activate: true) : null,
              primary: complete,
            ),
          ],
        ),
      ],
    );
  }

  Widget bookTable(Iterable<Data> results) => _table(
    [
      bi('Book code', 'رمز الدفتر'),
      bi('Status', 'الحالة'),
      if (admin) bi('Action', 'الإجراء'),
      bi('Start date', 'تاريخ البدء'),
      bi('Business unit', 'وحدة الأعمال'),
      bi('Description', 'الوصف'),
      bi('Minimum cost', 'أقل تكلفة'),
      bi('Minimum units', 'أقل عدد وحدات'),
      bi('Life (months)', 'العمر بالشهور'),
      for (final a in _bookAccounts.values) bi(a.$1, a.$2),
    ],
    [
      for (final r in results)
        [
          _code(r['code']),
          Chip(label: Text(opLabel(r['state']))),
          if (admin)
            if (r['kind'] == 'book_draft' && r['state'] == 'draft')
              button(bi('Edit draft', 'تعديل المسودة'), () => edit('book', r))
            else
              const Text('—'),
          _code(r['body']['startDate'] ?? '—'),
          _code(r['body']['unit']),
          Text(r['body']['description'] ?? '—'),
          Text(fmt(r['body']['minCost'])),
          Text(r['body']['minUnits'] ?? '—'),
          Text(r['body']['life'] ?? '—'),
          for (final k in _bookAccounts.keys)
            _code(r['body'][k]?.join('-') ?? '—'),
        ],
    ],
  );
}
