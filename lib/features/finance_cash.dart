part of 'finance.dart';

extension _CashWorkArea on _OperationsState {
  String bankLabel(Data r) => '${r["code"]} · ${r["body"]["description"]}';

  Widget institutionPicker() => choice('institution', 'Bank *', 'البنك *', {
    for (final r in rows('institution')) r['code']: bankLabel(r),
  }, change: (_) => fields['branchCode'] = '');

  void openStatement(Data statement) {
    scopeTo(statement['body']['bank']);
    go('statement_line');
    statementId = statement['id'];
  }

  void autoMatch(String code) => submit(
    'auto',
    body: {'bank': code},
    warning: bi(
      'Match all open statements for $code? Only unique dates, references and signed amounts are matched.',
      'مطابقة جميع كشوف الحساب $code المفتوحة؟ تتم مطابقة السطور الفريدة حسب التاريخ والمرجع والمبلغ بإشارته.',
    ),
  );

  Widget cashFilter(
    String k,
    String label,
    Map<String, String> choices, {
    double width = 195,
  }) => _filter(
    label,
    filters[k] ?? choices.keys.first,
    choices,
    (v) => updateForm(() => filters[k] = v),
    width: width,
  );

  Widget cashSearch() => _text(
    bi('Search', 'بحث'),
    query,
    (v) => updateForm(() => query = v),
    width: 215,
  );
  bool containsQuery(String value) =>
      value.toLowerCase().contains(query.trim().toLowerCase());

  Widget moreRows() => button(
    bi('Show more', 'عرض المزيد'),
    () => updateForm(() => limit += 40),
  );

  List<Widget> bankSetup() {
    final banks = rows('institution').toList();
    final branches = rows('branch').toList();
    final accounts = rows('bank').toList();
    final bank = filters['institution'] ?? '';
    final branch = filters['branch'] ?? '';
    final subset = branches.where(
      (r) => bank.isEmpty || r['body']['institution'] == bank,
    );
    final results = accounts.where((r) {
      final Data b = r['body'];
      return (bank.isEmpty || bank == b['institution']) &&
          (branch.isEmpty || branch == b['branchCode']) &&
          containsQuery('${bankLabel(r)} ${b.values.join(' ')}');
    }).toList();
    final allLabel = bi('All', 'الكل');
    return [
      if (admin)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _wrap([
            button(
              opLabel('institution'),
              () => edit('institution'),
              primary: banks.isEmpty,
            ),
            button(
              opLabel('branch'),
              banks.isEmpty
                  ? null
                  : () {
                      edit('branch');
                      if (bank != '') fields['institution'] = bank;
                    },
              primary: banks.isNotEmpty && branches.isEmpty,
            ),
            button(
              bi('Create bank account', 'إنشاء حساب بنكي'),
              branches.isEmpty
                  ? null
                  : () {
                      edit('bank');
                      if (bank != '') fields['institution'] = bank;
                      if (branch != '') {
                        fields['institution'] = find(
                          'branch',
                          branch,
                        )!['body']['institution'];
                        fields['branchCode'] = branch;
                      }
                    },
              primary: branches.isNotEmpty,
            ),
          ]),
        ),
      _panel(bi('1. Banks', '١. البنوك'), [
        _table(
          [
            bi('Bank code', 'رمز البنك'),
            bi('Bank name', 'اسم البنك'),
            bi('Country', 'الدولة'),
            bi('Branches', 'الفروع'),
          ],
          [
            for (final r in banks.take(limit))
              [
                _code(r['code']),
                Text(r['body']['description']),
                Text(r['body']['country'] ?? '—'),
                Text(
                  '${branches.where((b) => b["parent_id"] == r["id"]).length}',
                ),
              ],
          ],
        ),
        if (banks.length > limit) moreRows(),
      ]),
      _panel(bi('2. Bank branches', '٢. فروع البنوك'), [
        _wrap([
          _filter(
            bi('Bank', 'البنك'),
            bank,
            {'': allLabel, for (final r in banks) r['code']: bankLabel(r)},
            (v) => updateForm(() {
              filters['institution'] = v;
              filters.remove('branch');
            }),
            width: 265,
          ),
        ]),
        const SizedBox(height: 12),
        _table(
          [
            bi('Bank', 'البنك'),
            bi('Branch code', 'رمز الفرع'),
            bi('Branch name', 'اسم الفرع'),
            bi('City', 'المدينة'),
            opLabel('bank'),
          ],
          [
            for (final r in subset.take(limit))
              [
                _code(r['body']['institution']),
                _code(r['code']),
                Text(r['body']['description']),
                Text(r['body']['city'] ?? '—'),
                Text(
                  '${accounts.where((b) => b["parent_id"] == r["id"]).length}',
                ),
              ],
          ],
        ),
        if (subset.length > limit) moreRows(),
      ]),
      _panel(bi('3. Bank accounts', '٣. الحسابات البنكية'), [
        _wrap([
          cashFilter('branch', bi('Bank branch', 'فرع البنك'), {
            '': allLabel,
            for (final r in subset) r['code']: bankLabel(r),
          }),
          cashSearch(),
        ]),
        const SizedBox(height: 12),
        _table(
          [
            opLabel('bank'),
            bi('Bank', 'البنك'),
            bi('Branch', 'الفرع'),
            bi('Actions', 'إجراءات'),
            bi('Last 4', 'آخر ٤ أرقام'),
            bi('Business unit', 'وحدة الأعمال'),
            bi('Target', 'المستهدف'),
            bi('Group', 'المجموعة'),
            bi('GL account', 'حساب الأستاذ'),
          ],
          [
            for (final r in results.take(limit))
              [
                _code(bankLabel(r)),
                Text(r['body']['institution'] ?? bi('Unassigned', 'غير مرتبط')),
                Text(r['body']['branch'] ?? '—'),
                if (admin)
                  button(
                    r['parent_id'] == null
                        ? bi('Assign branch', 'ربط بفرع')
                        : opLabel('bank_details'),
                    branches.isEmpty ? null : () => edit('bank_details', r),
                  )
                else
                  const Text('—'),
                _code(r['body']['last4'] ?? '—'),
                _code(r['body']['unit']),
                Text(fmt(r['body']['balanceTarget'] ?? '0')),
                Text(r['body']['group'] ?? '—'),
                _code(r['body']['account'].join('-')),
              ],
          ],
        ),
        if (results.length > limit) moreRows(),
      ]),
    ];
  }

  Widget manualLines() => _panel(bi('Statement lines', 'سطور الكشف'), [
    KeyedSubtree(
      key: ValueKey(upload.length),
      child: _wrap([
        dateField('Date · YYYY-MM-DD', 'التاريخ · YYYY-MM-DD'),
        field('lineRef', 'Transaction reference', 'مرجع الحركة', max: 100),
        field('lineAmount', 'Signed amount', 'المبلغ بإشارته'),
        button(
          bi('Add line', 'إضافة سطر'),
          upload.length >= 1000
              ? null
              : () => run(() async {
                  final day = western(fields['day'].toString().trim());
                  final date = DateTime.tryParse(day);
                  final ref = (fields['lineRef'] ?? '').toString().trim();
                  final amount = _minorUnits(
                    fields['lineAmount'] ?? '',
                    scale,
                    signed: true,
                  );
                  if (date == null ||
                      dayKey(date) != day ||
                      ref.isEmpty ||
                      amount == '0') {
                    throw FormatException(
                      bi(
                        'Enter a date, reference and nonzero amount.',
                        'أدخل التاريخ والمرجع ومبلغاً لا يساوي صفراً.',
                      ),
                    );
                  }
                  upload.add({'day': day, 'ref': ref, 'amount': amount});
                  fields.remove('lineRef');
                  fields.remove('lineAmount');
                }),
        ),
      ]),
    ),
    const SizedBox(height: 12),
    _table(
      [
        bi('Date', 'التاريخ'),
        bi('Reference', 'المرجع'),
        bi('Amount', 'المبلغ'),
        bi('Actions', 'إجراءات'),
      ],
      [
        for (final r in upload)
          [
            _code(r['day']),
            Text(r['ref']),
            Text(fmt(r['amount'])),
            button(
              bi('Remove', 'حذف'),
              () => updateForm(() => upload.remove(r)),
            ),
          ],
      ],
    ),
    RecordValue(
      label: bi('Net movement', 'صافي الحركة'),
      value: fmt(total(upload, 'amount')),
    ),
  ]);

  bool withinRange(String k, String day) {
    final days = int.tryParse(filters[k] ?? '');
    if (days == null) return true;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - days + 1);
    return day.compareTo(dayKey(from)) >= 0 && day.compareTo(dayKey(now)) <= 0;
  }

  Widget range(String k, String label) => cashFilter(k, label, {
    '': bi('All dates', 'كل التواريخ'),
    '7': bi('Last 7 days', 'آخر ٧ أيام'),
    '45': bi('Last 45 days', 'آخر ٤٥ يوماً'),
    '90': bi('Last 90 days', 'آخر ٩٠ يوماً'),
  }, width: 220);

  String processTime(Data r) =>
      DateTime.tryParse(
        r['created_at'] ?? '',
      )?.toLocal().toString().substring(0, 16) ??
      '—';

  List<Widget> noAccounts() => [
    if (scope.isEmpty)
      _panel(bi('Get started', 'ابدأ هنا'), [
        Text(
          bi(
            'Use Bank Creation on the CM home page to set up a bank account first.',
            'استخدم «إنشاء البنوك» في الصفحة الرئيسية لإدارة النقدية لإعداد حساب بنكي أولاً.',
          ),
        ),
      ]),
  ];

  List<Widget> reconciliation() {
    final overview = cashOverview;
    if (overview == null) return [];
    final isComplete = queue == 'complete';
    final problems = overview.summaries
        .where(
          (s) =>
              s.exceptions > 0 &&
              withinRange(
                'warningDays',
                processTime(s.record).split(' ').first,
              ),
        )
        .toList();
    final results = overview.summaries
        .where(
          (s) =>
              (s.open == 0) == isComplete &&
              withinRange('endDays', s.endDay) &&
              ((filters['bank'] ?? '').isEmpty || s.bank == filters['bank']) &&
              containsQuery('${s.bank} ${s.code} ${s.endDay}'),
        )
        .toList();
    final processes = rows('cm_process')
        .where(
          (r) =>
              withinRange('processDays', processTime(r).split(' ').first) &&
              ((filters['process'] ?? '').isEmpty ||
                  filters['process'] == r['body']['action']),
        )
        .toList();
    final imports = {
      for (final r in rows('cm_process'))
        if (r['body']['action'] == 'statement') r['body']['statement']: r['id'],
    };
    final date = bi('Process date', 'تاريخ المعالجة');
    final id = bi('Request ID', 'رقم الطلب');
    final name = bi(
      'Bank account and statement ID',
      'الحساب البنكي ورقم الكشف',
    );
    final status = bi('Status', 'الحالة');
    String processLabel(String op) =>
        op == 'statement' ? bi('Statement import', 'إدخال كشف') : opLabel(op);
    Widget open(StatementSummary s) =>
        _link('${s.bank} · ${s.code}', () => openStatement(s.record));
    return [
      ...noAccounts(),
      _panel(bi('Processing Warnings and Errors', 'تحذيرات وأخطاء المعالجة'), [
        _wrap([
          range('warningDays', bi('Process date range', 'نطاق تاريخ المعالجة')),
        ]),
        const SizedBox(height: 12),
        _table(
          [name, date, id, status],
          [
            for (final s in problems.take(limit))
              [
                open(s),
                _code(processTime(s.record)),
                Text('${imports[s.code] ?? "—"}'),
                Text(
                  [
                    if (s.noMatch > 0)
                      bi(
                        '${s.noMatch} without an exact GL match',
                        '${s.noMatch} بلا تطابق تام في الأستاذ',
                      ),
                    if (s.ambiguous > 0)
                      bi(
                        '${s.ambiguous} ambiguous',
                        '${s.ambiguous} مطابقة غير فريدة',
                      ),
                  ].join(' · '),
                  style: const TextStyle(color: _financeWarning),
                ),
              ],
          ],
        ),
        if (problems.length > limit) moreRows(),
      ]),
      _panel(bi('Bank Statement Reconciliation', 'تسوية كشوف البنك'), [
        _wrap([
          button(
            bi('Incomplete', 'غير مكتمل'),
            () => updateForm(() => queue = ''),
            primary: !isComplete,
          ),
          button(
            bi('Complete', 'مكتمل'),
            () => updateForm(() => queue = 'complete'),
            primary: isComplete,
          ),
        ]),
        const SizedBox(height: 12),
        _wrap([
          cashSearch(),
          cashFilter('bank', opLabel('bank'), {
            '': bi('All accounts', 'كل الحسابات'),
            for (final r in rows('bank')) r['code']: bankLabel(r),
          }),
          range(
            'endDays',
            bi('Statement end date range', 'نطاق تاريخ نهاية الكشف'),
          ),
        ]),
        const SizedBox(height: 12),
        _table(
          [
            name,
            bi('Statement end date', 'تاريخ نهاية الكشف'),
            bi('Unreconciled', 'غير مطابق'),
            bi('Reconciled', 'مطابق'),
            bi('Total', 'الإجمالي'),
            bi('Exceptions', 'الاستثناءات'),
            bi('Closing balance', 'الرصيد الختامي'),
          ],
          [
            for (final s in results.take(limit))
              [
                open(s),
                _code(s.endDay),
                Text('${s.open}'),
                Text('${s.matched}'),
                Text('${s.open + s.matched}'),
                Text('${s.exceptions}'),
                Text(fmt(s.closing)),
              ],
          ],
        ),
        if (results.length > limit) moreRows(),
      ]),
      _panel(bi('Process Monitor', 'متابعة العمليات'), [
        _wrap([
          cashFilter('process', bi('Process', 'العملية'), {
            '': bi('All', 'الكل'),
            for (final action in ['statement', 'match', 'unmatch', 'auto'])
              action: processLabel(action),
          }),
          range('processDays', bi('Time range', 'الفترة الزمنية')),
        ]),
        const SizedBox(height: 12),
        _table(
          [
            bi('Process name', 'اسم العملية'),
            id,
            status,
            date,
            opLabel('bank'),
            bi('Statement', 'الكشف'),
            bi('Lines', 'السطور'),
          ],
          [
            for (final r in processes.take(limit))
              [
                Text(processLabel(r['body']['action'])),
                Text('${r["id"]}'),
                Text(bi('Completed', 'مكتمل')),
                _code(processTime(r)),
                _code(r['body']['bank']),
                Text(r['body']['statement'] ?? '—'),
                Text('${r["body"]["count"]}'),
              ],
          ],
        ),
        if (processes.length > limit) moreRows(),
      ]),
    ];
  }

  Widget cashColumns(List<Widget> children, {double minWidth = 190}) =>
      LayoutBuilder(
        builder: (context, c) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final count = c.maxWidth >= children.length * scale * minWidth
              ? children.length
              : 1;
          return Wrap(
            children: [
              for (final item in children)
                SizedBox(
                  width: c.maxWidth / count,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: item,
                  ),
                ),
            ],
          );
        },
      );

  Widget measure(String label, String value, {bool warning = false}) => Column(
    children: [
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      SelectableText(
        value,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: warning ? _financeError : financeOliveDark,
          fontSize: 23,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );

  List<Widget> balances() {
    final overview = cashOverview;
    if (overview == null) return [];
    final groups = {
      for (final r in rows('bank'))
        if ((r['body']['group'] ?? '') != '') r['body']['group'] as String,
    }.toList()..sort();
    final status = filters['coverage'] ?? '';
    final group = filters['group'] ?? '';
    final bank = filters['institution'] ?? '';
    final sort = filters['sort'] ?? 'variance';
    final results =
        overview.balances.where((r) {
          final Data b = r.account['body'];
          return (group.isEmpty || b['group'] == group) &&
              (bank.isEmpty || b['institution'] == bank) &&
              (status.isEmpty ||
                  (status == 'missing') == (r.statement == null)) &&
              containsQuery(
                '${bankLabel(r.account)} ${b["branch"] ?? ""} ${b["last4"] ?? ""}',
              );
        }).toList()..sort((a, b) {
          if (sort != 'account') {
            if (a.statement == null && b.statement != null) return 1;
            if (b.statement == null && a.statement != null) return -1;
            if (a.statement != null && b.statement != null) {
              final byValue = switch (sort) {
                'date' => b.statement!.endDay.compareTo(a.statement!.endDay),
                'balance' => b.statement!.closing.compareTo(
                  a.statement!.closing,
                ),
                _ => b.variance!.compareTo(a.variance!),
              };
              if (byValue != 0) return byValue;
            }
          }
          return a.code.compareTo(b.code);
        });
    final covered = results.where((r) => r.statement != null).toList();
    final missing = results.length - covered.length;
    String sum(BigInt Function(CashBalance) value) => covered.isEmpty
        ? '—'
        : fmt(covered.fold<BigInt>(BigInt.zero, (n, r) => n + value(r)));
    final expanded = filters['show'] == 'yes';
    final balance = bi('Bank statement balance', 'رصيد كشف البنك');
    final target = bi('Target', 'المستهدف');
    final variance = bi('Variance', 'الفرق');
    final currency = host.currency;
    void draft(String action) {
      edit('cash');
      fields['action'] = action;
    }

    return [
      DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: cashColumns([
          measure(
            bi(
              'Overall cash balance · $currency',
              'إجمالي الرصيد النقدي · $currency',
            ),
            sum((r) => r.statement!.closing),
          ),
          measure(
            bi('Total variance · $currency', 'إجمالي الفرق · $currency'),
            sum((r) => r.variance!),
          ),
          measure(
            bi('Accounts missing statements', 'حسابات بلا كشوف'),
            '$missing',
            warning: missing > 0,
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Text(
        bi(
          'Totals use the latest statement for each filtered account. Accounts without statements are excluded from both amounts.',
          'تُحسب الإجماليات من أحدث كشف لكل حساب بعد التصفية. تُستبعد الحسابات بلا كشوف من المبلغين.',
        ),
      ),
      const SizedBox(height: 14),
      ...noAccounts(),
      _wrap([
        cashFilter(
          'group',
          bi('Bank account group', 'مجموعة الحسابات البنكية'),
          {'': bi('All groups', 'كل المجموعات'), for (final g in groups) g: g},
        ),
        button(
          expanded
              ? bi('Hide filters', 'إخفاء المرشحات')
              : bi('Show filters', 'إظهار المرشحات'),
          () => updateForm(() => filters['show'] = expanded ? 'no' : 'yes'),
        ),
        if (scope.isNotEmpty) ...[
          button(bi('Make a payment', 'تسجيل دفعة'), () => draft('withdrawal')),
          button(
            bi('Transfer funds', 'تحويل أموال'),
            rows('bank').any(
                  (r) =>
                      r['code'] != scope &&
                      r['body']['unit'] == find('bank', scope)?['body']['unit'],
                )
                ? () => draft('transfer')
                : null,
          ),
          button(
            bi('View cash position', 'عرض المركز النقدي'),
            () => go('position'),
          ),
        ],
        cashFilter('sort', bi('Sort by', 'ترتيب حسب'), {
          'variance': variance,
          'balance': balance,
          'account': opLabel('bank'),
          'date': bi('Statement date', 'تاريخ الكشف'),
        }),
      ]),
      if (expanded)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _wrap([
            cashSearch(),
            cashFilter('institution', bi('Bank', 'البنك'), {
              '': bi('All banks', 'كل البنوك'),
              for (final r in rows('institution')) r['code']: bankLabel(r),
            }),
            cashFilter('coverage', bi('Statements', 'الكشوف'), {
              '': bi('All', 'الكل'),
              'missing': bi('Missing', 'غير متوفر'),
              'covered': bi('Available', 'متوفر'),
            }),
            button(
              bi('Reset filters', 'إعادة ضبط المرشحات'),
              () => go('balances'),
            ),
          ]),
        ),
      const SizedBox(height: 12),
      if (results.isEmpty && scope != '')
        Text(bi('No matching accounts.', 'لا توجد حسابات مطابقة.')),
      for (final r in results.take(limit))
        DecoratedBox(
          decoration: BoxDecoration(
            color: r.code == scope ? financeSoft : Colors.white,
            border: const Border(bottom: BorderSide(color: hairline)),
          ),
          child: cashColumns([
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _link(
                  bankLabel(r.account),
                  () => updateForm(() => scopeTo(r.code)),
                ),
                if (r.statement == null)
                  Text(
                    bi('No statement', 'لا يوجد كشف'),
                    style: const TextStyle(color: _financeWarning),
                  )
                else
                  _link(
                    '${r.statement!.code} · ${r.statement!.endDay}',
                    () => openStatement(r.statement!.record),
                  ),
              ],
            ),
            RecordValue(label: balance, value: fmt(r.statement?.closing)),
            RecordValue(label: target, value: fmt(r.target)),
            RecordValue(label: variance, value: fmt(r.variance)),
          ], minWidth: 159),
        ),
      if (results.length > limit) moreRows(),
    ];
  }
}
