part of 'finance.dart';

extension _ProjectFinanceRules on _ProjectFinanceState {
  Map<String, String> get triggers => {
    'signed': bi('Contract signature', 'توقيع العقد'),
    'accept': bi('Approved acceptance', 'محضر قبول معتمد'),
    'execute': bi('Approved work', 'تنفيذ معتمد'),
    'period': bi('Contractual date', 'موعد تعاقدي'),
    'milestone': bi('Approved milestone', 'مرحلة معتمدة'),
  };

  Map<String, String> get policies => {
    'none': bi('No recognition', 'بدون إثبات'),
    'deferred': bi('Defer until evidence', 'تأجيل حتى تحقق الشرط'),
    'immediate': bi('With the invoice', 'مع الفاتورة'),
    'asset': bi('Contract asset', 'أصل عقد'),
  };

  Data? get opening => rows('opening')
      .where((r) => r['line_id'] == selection && r['required'] == true)
      .firstOrNull;
  List<Data> get priorInvoices =>
      (opening?['invoices'] as List? ?? const []).cast<Data>();

  List<Widget> openingReview() {
    final selected = List<int>.from(draft['openingDocs']);
    return [
      heading(bi('Opening reconciliation', 'مطابقة الأرصدة الافتتاحية')),
      Text(
        bi(
          'Check only invoices that belong to this line. Leave all unchecked if none apply and record the review reference.',
          'حدّد الفواتير الخاصة بهذا البند فقط. إذا لم توجد فواتير تخصه فاترك الاختيارات فارغة وسجّل مرجع المراجعة.',
        ),
      ),
      const SizedBox(height: 12),
      _wrap([
        RecordValue(
          label: bi('Billing site', 'موقع الفوترة'),
          value: line['site'],
        ),
        RecordValue(
          label: bi('Cutover', 'بدء الاحتساب'),
          value: project['cutover'],
          identifier: true,
        ),
        ruleInput(
          'openingReview',
          bi('Reconciliation reference *', 'مرجع المطابقة *'),
          numeric: false,
        ),
      ]),
      for (final doc in priorInvoices)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CheckboxListTile(
            key: ValueKey("pf-opening-${doc['doc_id']}"),
            value: selected.contains(doc['doc_id']),
            onChanged: (v) => change(() {
              if (v == true) {
                selected.add(doc['doc_id']);
              } else {
                selected.remove(doc['doc_id']);
              }
              draft['openingDocs'] = selected;
            }),
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: controlBorder),
              borderRadius: BorderRadius.circular(8),
            ),
            title: Text(doc['number'], textDirection: TextDirection.ltr),
            subtitle: _wrap([
              RecordValue(
                label: bi('Date', 'التاريخ'),
                value: doc['day'],
                identifier: true,
              ),
              for (final item in {
                'amount': bi('Invoice ($currency)', 'الفاتورة ($currency)'),
                'recognized': bi('Recognized', 'المثبت'),
                'deferred': bi('Deferred', 'المؤجل'),
                'remaining': bi('Outstanding', 'المتبقي'),
              }.entries)
                RecordValue(
                  label: item.value,
                  value: fmt(doc[item.key]),
                  identifier: true,
                ),
            ]),
          ),
        ),
      if (selected.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => change(() => draft['openingDocs'] = <int>[]),
            child: Text(bi('Clear selected invoices', 'مسح اختيار الفواتير')),
          ),
        ),
    ];
  }

  Data newRule([Data? source]) {
    final eligible = workspaceRows(
      'employees',
    ).where((e) => e['role'] == 'admin').toList();
    return {
      'effective': day,
      'billing': 'none',
      'formula': 'percent',
      'repeat': 'once',
      'percent': '100',
      'periods': '1',
      'revenue': 'none',
      'evidence': 'accept',
      'accountant_id': project['accountant_id'],
      'reviewer_id': eligible.length == 1 ? eligible.single['id'] : '',
      'policy': '',
      'tax': false,
      'retention': false,
      'currency': currency,
      ...?source,
      'openingReview': source?['openingReview'] ?? '',
      'openingDocs': List<int>.from(source?['openingDocs'] ?? const []),
      for (final k in ['fixed', 'cap']) k: fmt(source?[k] ?? line['amount']),
    };
  }

  Data rulePayload() {
    final result = Data.from(draft);
    if (opening == null) {
      result.remove('openingDocs');
      result.remove('openingReview');
    } else {
      result['openingReview'] = draft['openingReview'].trim();
      final ids = priorInvoices.map((doc) => doc['doc_id']).toSet();
      if (result['openingReview'].isEmpty ||
          (result['openingDocs'] as List).any((id) => !ids.contains(id))) {
        rulePage = 0;
        throw FormatException(issue('pf_opening'));
      }
    }
    if (draft['billing'] != 'none' && draft['revenue'] == 'none') {
      throw FormatException(
        bi(
          'Choose an approved revenue policy before enabling billing.',
          'اختر سياسة إيراد معتمدة قبل تفعيل الفوترة.',
        ),
      );
    }
    for (final k in ['fixed', 'cap']) {
      result[k] = minor(draft[k], scale).toString();
    }
    for (final k in ['percent', 'periods']) {
      result[k] = western(draft[k].toString());
    }
    result['policy'] = draft['policy'].trim();
    if (result['revenue'] != 'none') {
      if (result['policy'].isEmpty) {
        rulePage = 2;
        throw FormatException(
          bi(
            'Enter the finance policy approval reference.',
            'أدخل مرجع اعتماد السياسة المالية.',
          ),
        );
      }
      if ([
        result['accountant_id'],
        result['reviewer_id'],
      ].any((id) => id == null || id == '')) {
        rulePage = 3;
        throw FormatException(
          bi(
            'Select an accountant and an authorized reviewer.',
            'اختر المحاسب والمراجع المخوّل.',
          ),
        );
      }
      if (result['revenueAccount'] == null ||
          result['revenue'] == 'deferred' &&
              result['deferredAccount'] == null ||
          result['revenue'] == 'asset' && result['assetAccount'] == null) {
        rulePage = 3;
        throw FormatException(issue('pf_account'));
      }
    }
    if (result['billing'] != 'period' && result['evidence'] != 'period') {
      result['periods'] = '1';
    }
    if (result['revenue'] != 'asset') result.remove('assetAccount');
    if (result['revenue'] != 'deferred') result.remove('deferredAccount');
    if (result['revenue'] == 'none') result.remove('revenueAccount');
    return result;
  }

  Widget choice(
    String key,
    String label,
    Map<String, String> options, {
    ValueChanged<String>? after,
  }) {
    final selected = draft[key]?.toString() ?? '';
    return KeyedSubtree(
      key: ValueKey('pf-$key'),
      child: _filter(
        label,
        options.containsKey(selected) ? selected : '',
        {
          if (!options.containsKey(selected)) '': bi('Choose', 'اختر'),
          ...options,
        },
        (v) => change(() {
          draft[key] = v;
          after?.call(v);
        }),
        width: 278,
      ),
    );
  }

  Widget ruleInput(String key, String label, {bool numeric = true}) =>
      KeyedSubtree(
        key: ValueKey('pf-$key'),
        child: _text(
          label,
          draft[key].toString(),
          (v) => draft[key] = v,
          numeric: numeric,
          max: numeric ? 20 : 160,
        ),
      );

  Widget accountPicker(String key, String label, String type) {
    final company = enabledUnits(setup)[project['unit']]?[1];
    Map options(int i) => {
      for (final e in enabledValues(setup, i).entries)
        if ((i != 0 || e.key == company) &&
            (i != 2 || e.value[1] == type) &&
            (i != 4 || e.key == project['segment']))
          e.key: e.value,
    };
    List<String> defaults() => List.generate(7, (i) {
      if (i == 0) return company ?? '';
      if (i == 4) return project['segment'];
      final values = options(i);
      return i != 2 && values.length == 1 ? values.keys.first : '';
    });
    final codes = draft[key] as List?;
    final natural = options(2);
    return _wrap([
      OutlinedButton.icon(
        key: ValueKey('pf-$key'),
        onPressed: company == null || natural.isEmpty
            ? null
            : () async {
                final id = selection;
                final result = await _selectAccount(
                  0,
                  codes == null ? defaults() : List<String>.from(codes),
                  options,
                  defaults,
                  allowFullCode: true,
                );
                if (mounted && selection == id && result != null) {
                  change(() => draft[key] = result);
                }
              },
        icon: const Icon(Icons.manage_search),
        label: Text(label),
      ),
      if (codes != null) ...[
        _code(codes.join('-')),
        Text(natural[codes[2]]?[0] ?? bi('Disabled account', 'حساب معطّل')),
      ],
      if (natural.isEmpty)
        Text(
          bi(
            'No active detail account of this type.',
            'لا يوجد حساب تفصيلي مفعّل من هذا النوع.',
          ),
          style: const TextStyle(color: _financeWarning),
        ),
    ]);
  }

  Data? get effectiveRule => rows('rules')
      .where((v) => v['line_id'] == selection)
      .where(
        (v) =>
            v['state'] == 'approved' &&
            (v['rule']['effective'] as String).compareTo(day) <= 0,
      )
      .firstOrNull;
  List<Widget> ruleEditor() {
    final versions = rows('rules').where((v) => v['line_id'] == selection);
    final effective = effectiveRule;
    if (draft.isEmpty) draft = newRule(effective?['rule']);
    final current = byId('obligations', line['obligation_id']);
    final people = workspaceRows('employees');
    final pages = [
      bi('Measurement', 'القياس'),
      bi('Billing', 'الفوترة'),
      bi('Revenue', 'الإيراد'),
      bi('Journal template', 'قالب القيد'),
    ];
    final active = draft['billing'] != 'none';
    final perUnit = const ['execute', 'accept'].contains(draft['billing']);
    final periodic = draft['billing'] == 'period';
    final revenue = draft['revenue'];
    return [
      if (effective != null)
        Text(
          bi(
            'Approved version ${effective['version']} is active. Save a draft with the same date to replace it under Rule versions before invoicing.',
            'النسخة المعتمدة ${effective['version']} سارية. لاستبدالها قبل الفوترة احفظ مسودة بنفس التاريخ ثم انتقل إلى نسخ القاعدة.',
          ),
        ),
      _wrap([
        dateField(
          bi('Effective from', 'تاريخ السريان'),
          draft['effective'],
          (v) => draft['effective'] = v,
          key: 'pf-effective',
        ),
        OutlinedButton(
          key: const ValueKey('pf-template'),
          onPressed: () => change(() {
            draft.addAll({
              'billing': 'signed',
              'formula': 'percent',
              'percent': '100',
              'repeat': 'once',
              'revenue': 'deferred',
              'evidence': 'accept',
              'cap': fmt(line['amount']),
            });
            rulePage = 1;
          }),
          child: Text(
            bi(
              'Use advance billing and acceptance',
              'استخدام الفوترة المسبقة والإثبات عند القبول',
            ),
          ),
        ),
      ]),
      if (!active && revenue == 'none')
        Text(
          bi(
            'Tracking only. No invoice or journal will be created.',
            'متابعة فقط. لن تُنشأ فاتورة أو قيد.',
          ),
        ),
      const SizedBox(height: 12),
      _wrap([
        for (final (i, label) in pages.indexed)
          ChoiceChip(
            key: ValueKey('pf-section-$i'),
            label: Text(label),
            selected: rulePage == i,
            onSelected: (_) => change(() => rulePage = i),
          ),
      ]),
      const Divider(height: 28),
      KeyedSubtree(
        key: ObjectKey(draft),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rulePage == 0) ...[
              if (opening != null) ...[
                ...openingReview(),
                const Divider(height: 24),
              ],
              _wrap([
                RecordValue(
                  label: bi('Contract quantity', 'الكمية التعاقدية'),
                  value: '${line['quantity']} ${line['uom']}',
                ),
                RecordValue(
                  label: bi('Unit price', 'سعر الوحدة'),
                  value: fmt(line['price']),
                  identifier: true,
                ),
                ...progressMetrics(line),
              ]),
              const SizedBox(height: 8),
              Text(
                bi(
                  'Approved task evidence drives the line. Elapsed time alone does not prove work.',
                  'يعتمد احتساب البند على أدلة المهام المعتمدة. مرور الوقت وحده لا يثبت التنفيذ.',
                ),
              ),
            ],
            if (rulePage == 1)
              _wrap([
                choice(
                  'billing',
                  bi('Billing trigger', 'شرط الفوترة'),
                  {'none': bi('No billing', 'بدون فوترة'), ...triggers},
                  after: (v) {
                    final quantity = const ['execute', 'accept'].contains(v);
                    draft['repeat'] = v == 'period'
                        ? 'period'
                        : quantity
                        ? 'unit'
                        : 'once';
                    draft['formula'] = quantity
                        ? 'units'
                        : v == 'period'
                        ? 'fixed'
                        : 'percent';
                    if ((v == 'none' && draft['revenue'] != 'asset') ||
                        (v == 'period' && draft['revenue'] == 'immediate')) {
                      draft['revenue'] = 'none';
                    }
                    if (draft['revenue'] == 'immediate') draft['evidence'] = v;
                  },
                ),
                if (active) ...[
                  choice(
                    'formula',
                    bi('Calculation', 'طريقة الحساب'),
                    {
                      'fixed': bi('Fixed amount', 'مبلغ ثابت'),
                      'percent': bi('Percentage of line', 'نسبة من البند'),
                      if (perUnit)
                        'units': bi('Units × price', 'وحدات × السعر'),
                    },
                    after: (v) {
                      if (perUnit) {
                        draft['repeat'] = v == 'units' ? 'unit' : 'once';
                      }
                    },
                  ),
                  choice('repeat', bi('Frequency', 'التكرار'), {
                    if (!periodic && draft['formula'] != 'units')
                      'once': bi('Once', 'مرة واحدة'),
                    if (periodic) 'period': bi('Each period', 'لكل فترة'),
                    if (perUnit) 'unit': bi('Each unit', 'لكل وحدة'),
                  }),
                  if (draft['formula'] == 'fixed')
                    ruleInput('fixed', bi('Fixed amount', 'المبلغ الثابت')),
                  if (draft['formula'] == 'percent')
                    ruleInput('percent', bi('Percent (%)', 'النسبة (%)')),
                  if (draft['repeat'] == 'period')
                    ruleInput(
                      'periods',
                      bi('Monthly periods', 'عدد الفترات الشهرية'),
                    ),
                  ruleInput(
                    'cap',
                    bi('Billing cap ($currency)', 'سقف الفوترة ($currency)'),
                  ),
                ],
              ]),
            if (rulePage == 2) ...[
              _wrap([
                RecordValue(
                  label: bi('Performance obligation', 'التزام الأداء'),
                  value: current?['code'] ?? '—',
                ),
                RecordValue(
                  label: bi('Allocated to this line', 'المخصص للبند'),
                  value: fmt(line['amount']),
                  identifier: true,
                ),
                choice(
                  'revenue',
                  bi('Recognition policy', 'سياسة الإثبات'),
                  {
                    for (final e in policies.entries)
                      if ((active || e.key == 'none' || e.key == 'asset') &&
                          !(periodic && e.key == 'immediate'))
                        e.key: e.value,
                  },
                  after: (v) {
                    if (v == 'immediate' && active) {
                      draft['evidence'] = draft['billing'];
                    }
                    if (v == 'asset') draft['evidence'] = 'execute';
                  },
                ),
                if (revenue == 'deferred' || revenue == 'asset')
                  choice(
                    'evidence',
                    bi('Required evidence', 'الدليل المطلوب'),
                    {
                      for (final e in triggers.entries)
                        if (revenue != 'asset' ||
                            ['accept', 'execute', 'milestone'].contains(e.key))
                          e.key: e.value,
                    },
                  ),
                if (draft['evidence'] == 'period' && revenue == 'deferred')
                  ruleInput(
                    'periods',
                    bi('Monthly periods', 'عدد الفترات الشهرية'),
                  ),
                if (revenue != 'none')
                  ruleInput(
                    'policy',
                    bi('Policy approval reference', 'مرجع اعتماد السياسة'),
                    numeric: false,
                  ),
              ]),
              if (revenue == 'asset')
                Text(
                  bi(
                    'Requires separate finance authorization. Billing clears the contract asset without recording revenue again.',
                    'يتطلب تفويضاً مستقلاً من المالية. تخفّض الفوترة أصل العقد دون تكرار الإيراد.',
                  ),
                ),
              if (revenue == 'deferred' && draft['evidence'] == 'period')
                Text(
                  bi(
                    'Recognition is capped at the approved work percentage, even after a due date.',
                    'يبقى الإثبات في حدود نسبة التنفيذ المعتمدة حتى بعد حلول موعد الاستحقاق.',
                  ),
                ),
              if (revenue == 'immediate')
                Text(
                  bi(
                    'Completion records revenue on the invoice journal.',
                    'يُثبت الإيراد في قيد الفاتورة عند إكمالها.',
                  ),
                ),
            ],
            if (rulePage == 3) ...[
              RecordValue(
                label: bi(
                  'Receivables · customer profile',
                  'الذمم المدينة · ملف العميل',
                ),
                value: customer?['account']?.join('-') ?? '—',
                identifier: true,
                selectable: true,
              ),
              if (revenue != 'none') ...[
                Text(
                  bi(
                    'The business unit and project fix segments 1 and 5. Choose the remaining detail codes for each account.',
                    'تحدد وحدة الأعمال والمشروع المقطعين ١ و٥. اختر باقي الرموز التفصيلية لكل حساب.',
                  ),
                ),
                accountPicker(
                  'revenueAccount',
                  bi('Revenue account', 'حساب الإيراد'),
                  'Revenue',
                ),
                if (revenue == 'deferred')
                  accountPicker(
                    'deferredAccount',
                    bi('Deferred revenue account', 'حساب الإيراد المؤجل'),
                    'Liability',
                  ),
                if (revenue == 'asset')
                  accountPicker(
                    'assetAccount',
                    bi('Contract asset account', 'حساب أصل العقد'),
                    'Asset',
                  ),
              ],
              const SizedBox(height: 12),
              _wrap([
                choice('accountant_id', bi('Accountant', 'المحاسب'), {
                  for (final e in people)
                    if (['admin', 'manager'].contains(e['role']))
                      e['id']: e['name'],
                }),
                choice('reviewer_id', bi('Reviewer', 'المراجع'), {
                  for (final e in people)
                    if (e['role'] == 'admin') e['id']: e['name'],
                }),
              ]),
              Text(
                bi(
                  'Assignments do not change access rights.',
                  'التعيين لا يمنح صلاحيات إضافية.',
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text(
        bi(
          'Single ledger currency only. Tax, retention and multi-currency contracts are unsupported.',
          'بعملة الدفتر فقط. لا تتاح عقود الضرائب أو الاحتجاز أو العملات المتعددة.',
        ),
      ),
      ActionFooter(
        actions: [
          OutlinedButton(
            key: const ValueKey('pf-preview'),
            onPressed: () => run(() => preview(simulation: true)),
            child: Text(bi('Try rule', 'جرّب القاعدة')),
          ),
          FilledButton(
            key: const ValueKey('pf-save'),
            onPressed: () => run(
              () => write('pf_rule_save', {
                'line_id': selection,
                'rule': rulePayload(),
              }, bi('Draft version saved.', 'حُفظت نسخة مسودة.')),
            ),
            child: Text(bi('Save draft version', 'حفظ نسخة مسودة')),
          ),
        ],
      ),
      heading(bi('Rule versions', 'نسخ القاعدة')),
      if (versions.isEmpty)
        EmptyNotice(bi('No saved versions.', 'لا توجد نسخ محفوظة.')),
      for (final version in versions) ruleVersion(version),
    ];
  }

  Widget ruleVersion(Data item) {
    final Data rule = item['rule'];
    final approved = item['state'] == 'approved';
    final historical = item['state'] == 'superseded';
    final state = historical
        ? bi('Superseded', 'مستبدلة')
        : approved
        ? bi('Approved', 'معتمدة')
        : bi('Draft', 'مسودة');
    final latest = rows('rules')
        .where((r) => r['line_id'] == selection && r['state'] == 'approved')
        .firstOrNull;
    final replacing =
        item['state'] == 'draft' &&
        latest != null &&
        latest['rule']['effective'] == rule['effective'] &&
        latest['version'] < item['version'];
    final label = replacing
        ? bi('Override approved version', 'استبدال النسخة المعتمدة')
        : bi('Approve version', 'اعتماد النسخة');
    final outdated =
        item['state'] == 'draft' &&
        latest != null &&
        (item['version'] <= latest['version'] ||
            (rule['effective'] as String).compareTo(
                  latest['rule']['effective'],
                ) <
                0);
    final locked =
        replacing &&
        rows('proposals').any(
          (p) =>
              p['line_id'] == selection &&
              ['draft', 'complete', 'completing'].contains(p['state']) &&
              (p['day'] as String).compareTo(rule['effective']) >= 0,
        );
    final pending = replacing
        ? rows('proposals')
              .where(
                (p) =>
                    p['rule_id'] == latest['id'] &&
                    ['reserved', 'review'].contains(p['state']),
              )
              .toList()
        : <Data>[];
    final details = [
      rule['effective'],
      triggers[rule['billing']] ?? bi('No billing', 'بدون فوترة'),
      policies[rule['revenue']],
      rule['policy'],
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _wrap([
          RecordValue(
            label: '${bi('Version', 'النسخة')} ${item['version']} · $state',
            value: details,
          ),
          OutlinedButton(
            onPressed: () => change(() {
              draft = newRule(rule);
              rulePage = 1;
            }),
            child: Text(bi('Copy to editor', 'نسخ إلى المحرر')),
          ),
          if (historical)
            RecordValue(
              label: bi('Override reason', 'سبب الاستبدال'),
              value: item['override_reason'] ?? '—',
            ),
          if (locked)
            Text(
              bi(
                'This line already has an invoice draft or completed document. Choose an effective date after those documents.',
                'توجد مسودة فاتورة أو مستند مكتمل لهذا البند. اختر تاريخ سريان بعد هذه المستندات.',
              ),
            ),
          if (outdated)
            Text(
              bi(
                'Older draft. Copy to the editor to revise.',
                'مسودة قديمة. انسخها إلى المحرر لتعديلها.',
              ),
            ),
          if (item['state'] == 'draft' && widget.admin && !locked && !outdated)
            FilledButton(
              key: ValueKey("pf-approve-${item['id']}"),
              onPressed: () => run(() async {
                String reason = '';
                final reasonKey = GlobalKey<FormFieldState<String>>();
                final ok = await confirm(
                  label,
                  replacing
                      ? bi(
                          "Replace version ${latest['version']} with version ${item['version']} on ${rule['effective']}? The previous version stays in history.",
                          "استبدال النسخة ${latest['version']} بالنسخة ${item['version']} في ${rule['effective']}؟ ستبقى النسخة السابقة في السجل.",
                        )
                      : '$details\n${bi('The saved version takes effect on its start date.', 'تسري النسخة المحفوظة من تاريخ سريانها.')}',
                  validate: replacing
                      ? () => reasonKey.currentState?.validate() == true
                      : null,
                  content: [
                    if (replacing) ...[
                      Text(lineTitle(line)),
                      Text(details),
                      const Divider(),
                      Text(
                        bi(
                          'Pending proposals below will be cancelled and recalculated on their original dates. No invoice or journal will be created.',
                          'ستُلغى المقترحات المعلقة أدناه وتُعاد حساباتها في تواريخها الأصلية. لن تُنشأ فواتير أو قيود.',
                        ),
                      ),
                      for (final p in pending)
                        RecordValue(
                          label: "${kindName(p['kind'])} · ${p['day']}",
                          value: '${fmt(p['amount'])} $currency',
                          identifier: true,
                        ),
                      if (pending.isEmpty)
                        Text(
                          bi('No pending proposals.', 'لا توجد مقترحات معلقة.'),
                        ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: reasonKey,
                        maxLength: 500,
                        decoration: InputDecoration(
                          labelText: bi('Override reason *', 'سبب الاستبدال *'),
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? issue('pf_override_reason')
                            : null,
                        onChanged: (value) => reason = value.trim(),
                      ),
                    ],
                    if (rule['openingReview'] != null) ...[
                      RecordValue(
                        label: bi('Reconciliation reference', 'مرجع المطابقة'),
                        value: rule['openingReview'],
                      ),
                      for (final doc in priorInvoices.where(
                        (d) => rule['openingDocs'].contains(d['doc_id']),
                      ))
                        RecordValue(
                          label: doc['number'],
                          value: fmt(doc['amount']),
                          identifier: true,
                        ),
                    ],
                    if (rule['revenue'] != 'none') ...[
                      _wrap([
                        RecordValue(
                          label: bi('Billing cap', 'سقف الفوترة'),
                          value: '${fmt(rule['cap'])} $currency',
                          identifier: true,
                        ),
                        RecordValue(
                          label: bi('Evidence', 'الدليل'),
                          value: triggers[rule['evidence']] ?? '—',
                        ),
                        RecordValue(
                          label: bi('Reviewer', 'المراجع'),
                          value:
                              byId('employees', rule['reviewer_id'])?['name'] ??
                              '—',
                        ),
                      ]),
                      RecordValue(
                        label: bi('Receivables', 'الذمم المدينة'),
                        value: customer?['account']?.join('-') ?? '—',
                        identifier: true,
                      ),
                      for (final k in {
                        'revenueAccount': bi('Revenue', 'الإيراد'),
                        'deferredAccount': bi(
                          'Deferred revenue',
                          'الإيراد المؤجل',
                        ),
                        'assetAccount': bi('Contract asset', 'أصل العقد'),
                      }.entries)
                        if (rule[k.key] != null)
                          RecordValue(
                            label: k.value,
                            value: rule[k.key].join('-'),
                            identifier: true,
                          ),
                    ],
                  ],
                );
                if (ok && mounted) {
                  await write(
                    'pf_rule_approve',
                    {
                      ...versionRef(item),
                      if (replacing) ...{
                        'override_id': latest['id'],
                        'override_reason': reason,
                        'pending': {
                          for (final p in pending) p['id']: p['version'],
                        },
                      },
                    },
                    replacing
                        ? bi(
                            'Version replaced. Review Financial proposals.',
                            'استُبدلت النسخة. راجع المقترحات المالية.',
                          )
                        : bi('Version approved.', 'اعتُمدت النسخة.'),
                  );
                  if (mounted && item['line_id'] == selection) {
                    change(() => draft = {});
                  }
                }
              }),
              child: Text(label),
            ),
        ]),
        const Divider(),
      ],
    );
  }
}
