part of 'finance.dart';

extension _AssetMigration on _OperationsState {
  bool get migrating => form == 'migration' || form == 'migration_upload';

  bool isWarehouseDraft(Data row) =>
      row['body']['origin'] == 'Warehouse' &&
      ['new', 'hold'].contains(row['state']);

  Widget migrationDate(String key, String label) => _wrap([
    KeyedSubtree(
      key: ValueKey((key, fields[key])),
      child: field(
        key,
        migrating ? '$label *' : label,
        migrating ? '$label *' : label,
        width: 298,
        max: 10,
      ),
    ),
    IconButton(
      tooltip: label,
      icon: const Icon(Icons.calendar_today_outlined),
      onPressed: () async {
        final v = await _pickDate(context, fields[key] ?? '');
        if (v != null && mounted)
          updateForm(
            () =>
                fields[key] = key == 'cutover' ? '${v.substring(0, 7)}-01' : v,
          );
      },
    ),
  ]);

  Widget migrationOptions() {
    final excel = form == 'migration_upload';
    return _panel(bi('Migration settings', 'إعدادات الترحيل'), [
      _wrap([
        RecordValue(label: opLabel('book'), value: scope, identifier: true),
        button(opLabel(excel ? 'migration' : 'migration_upload'), () async {
          final current = form;
          if ((upload.isNotEmpty ||
                  !excel &&
                      [
                        'number',
                        'cost',
                        'description',
                        'depreciationStart',
                        'day',
                        'location',
                        'category',
                        'comments',
                      ].any((k) => (fields[k] ?? '') != '')) &&
              !await _confirmOperation(
                opLabel('migration'),
                bi(
                  'Switch entry method and discard these unsaved inputs?',
                  'تغيير طريقة الإدخال وتجاهل البيانات غير المحفوظة؟',
                ),
                bi('Switch', 'تغيير'),
              )) {
            return;
          }
          if (!mounted || current != form) return;
          final date = fields['cutover'];
          edit(excel ? 'migration' : 'migration_upload');
          fields['cutover'] = date;
        }),
      ]),
      migrationDate(
        'cutover',
        bi('First live month · YYYY-MM-01', 'أول شهر للتشغيل · YYYY-MM-01'),
      ),
      Text(
        bi(
          'Use the original dates. Full-month straight-line depreciation runs through the month before cutover, up to the residual value. Review any changes in cost, life or method separately.',
          'أدخل التواريخ الأصلية. يُحسب القسط الثابت لشهر كامل حتى الشهر السابق للتحويل أو بلوغ القيمة التخريدية. راجع أي تغيير سابق في التكلفة أو العمر أو الطريقة بشكل مستقل.',
        ),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: fields['drafts'] == true,
        onChanged: (v) => updateForm(() => fields['drafts'] = v == true),
        title: Text(
          bi(
            'Prepare monthly GL drafts for missing balances',
            'إعداد مسودات قيود شهرية للأرصدة غير المحمّلة',
          ),
        ),
        subtitle: Text(
          bi(
            'I checked the ledger for these assets. Prepare drafts only for open FA and GL months with no matching balances. Leave unchecked to save FA history only.',
            'راجعت أرصدة هذه الأصول في الأستاذ. تُعد المسودات فقط للأشهر المفتوحة في الأصول والأستاذ دون أرصدة مطابقة. اترك الخيار فارغاً لحفظ سجل الأصول فقط.',
          ),
        ),
      ),
    ]);
  }

  Data migrationPayload() {
    final entries = form == 'migration_upload' ? upload : [payload()];
    final pending = {
      for (final r in assets.where(isWarehouseDraft)) r['body']['number']: r,
    };
    final serials = {
      for (final r in assets)
        if ((r['body']['serial'] ?? '') != '')
          r['body']['serial'].toString().toLowerCase(): r['body']['number'],
    };
    Data prepareRow(Data entry) {
      final source = pending[entry['number']];
      final existing = serials['${entry["number"]}'.toLowerCase()];
      if (existing != null && existing != entry['number']) {
        throw FormatException(
          bi(
            'Use $existing as the asset number and ${entry["number"]} as the serial number.',
            'استخدم $existing كرقم للأصل و${entry["number"]} كرقم مسلسل.',
          ),
        );
      }
      if (source != null &&
          ((source['body']['serial'] ?? '') != (entry['serial'] ?? '') ||
              source['body']['units'] != entry['units'])) {
        throw FormatException(
          bi(
            'Check the serial number and units against asset ${entry["number"]}.',
            'طابق الرقم المسلسل والكمية مع الأصل ${entry["number"]}.',
          ),
        );
      }
      if (source?['state'] == 'hold') {
        throw FormatException(
          bi(
            'Asset ${entry["number"]} is on hold. Review its category and release the hold before migration.',
            'الأصل ${entry["number"]} معلق. راجع الفئة وارفع التعليق قبل الترحيل.',
          ),
        );
      }
      final row = <String, dynamic>{
        if (source != null) ...{
          'draftId': source['id'],
          'draftVersion': source['version'],
        },
        for (final key in [..._migrationColumns.keys, 'expense'])
          if (entry[key] != null)
            key: key == 'depreciationStart'
                ? western(entry[key].toString().trim())
                : entry[key],
      };
      if (source != null && form == 'migration_upload') {
        for (final key in [
          'tag',
          'employee',
          'manufacturer',
          'model',
          'project',
          'supplier',
          'invoice',
          'comments',
        ]) {
          if ((row[key] ?? '') == '') row[key] = source['body'][key] ?? '';
        }
      }
      return row;
    }

    return {
      'body': {
        'book': scope,
        'cutover': western(fields['cutover'].toString().trim()),
        'drafts': fields['drafts'] == true,
      },
      'rows': entries.map(prepareRow).toList(),
    };
  }

  // A client may be upgraded before its database. A local forecast can never
  // certify an open period, assert a missing balance, or provide a commit token.
  Data localMigrationForecast(Data data) {
    DateTime checkedDate(String? value) {
      final d = DateTime.tryParse(value ?? '');
      if (d == null || d.year < 1900 || d.year > 2999 || dayKey(d) != value) {
        throw FormatException(
          bi(
            'Enter all dates as YYYY-MM-DD.',
            'أدخل كل التواريخ بصيغة YYYY-MM-DD.',
          ),
        );
      }
      return DateTime.utc(d.year, d.month, d.day);
    }

    final book = find('book', scope)!['body'] as Data;
    final cutoff = checkedDate(data['body']['cutover']);
    if (cutoff.day != 1 ||
        book['startDate'] != null &&
            cutoff.isBefore(checkedDate(book['startDate']))) {
      throw FormatException(
        bi(
          'Choose a first day on or after the book start.',
          'اختر أول يوم من شهر لا يسبق بدء الدفتر.',
        ),
      );
    }
    final items = <Data>[];
    var count = 0;
    for (final row in (data['rows'] as List).cast<Data>()) {
      final start = checkedDate(row['depreciationStart']);
      if (start.isBefore(checkedDate(row['day'])) || !start.isBefore(cutoff)) {
        throw FormatException(
          bi(
            'Depreciation starts on or after the service date and before cutover.',
            'يبدأ الإهلاك مع بدء الخدمة أو بعده وقبل التحويل.',
          ),
        );
      }
      final resolved = resolveAssetRow(row);
      final defaults = assetCategory(resolved['category'])!['body'];
      final life = int.parse(resolved['life']);
      final cost = BigInt.tryParse('${row["cost"]}') ?? BigInt.zero;
      final residual = BigInt.tryParse('${row["residual"]}') ?? BigInt.zero;
      if (life < 1 ||
          life > 999 ||
          cost.toString().length > 15 ||
          residual.isNegative ||
          cost - residual < BigInt.from(life)) {
        throw FormatException(
          bi(
            'Check the cost, residual and useful life.',
            'راجع التكلفة والقيمة التخريدية والعمر.',
          ),
        );
      }
      var ytd = BigInt.zero;
      final schedule = <Data>[];
      for (final charge in assetForecast(
        cost: cost,
        residual: residual,
        lifeMonths: life,
        inService: start,
      )) {
        final m = charge.month;
        if (!m.isBefore(cutoff)) break;
        if (++count > 6000) {
          throw FormatException(
            bi(
              'Limit each file to 6,000 months.',
              'الحد الأقصى ٦٠٠٠ شهر لكل ملف.',
            ),
          );
        }
        if (m.month == int.tryParse('${cfg['ledger']['start']}')) {
          ytd = BigInt.zero;
        }
        ytd += charge.depreciation;
        schedule.add({
          'day': dayKey(DateTime.utc(m.year, m.month + 1, 0)),
          'amount': '${charge.depreciation}',
          'accumulated': '${charge.accumulated}',
          'nbv': '${charge.nbv}',
          'ytd': '$ytd',
          'status': 'unverified',
        });
      }
      items.add({
        'schedule': schedule,
        'asset': {
          ...row,
          'life': '$life',
          'cutover': dayKey(cutoff),
          'migrationCost': '$cost',
          'expense': row['expense'] ?? defaults['expense'],
          'reserve': defaults['reserve'],
        },
      });
    }
    return {'review': items, 'months': count, 'local': true};
  }

  Future<void> previewMigration() => run(() async {
    if (popup) {
      final rows = form == 'migration_upload' ? upload : [payload()];
      final matches =
          await host.widget.request('op_list', {
                'book': scope,
                'assetNumbers': [for (final row in rows) row['number']],
              })
              as List;
      if (!mounted) return;
      // Never replace the version the operator opened with a fresher one.
      if (selected != null &&
          !matches.any(
            (r) =>
                r['id'] == selected!['id'] &&
                r['version'] == selected!['version'],
          )) {
        throw FormatException(
          bi(
            'Refresh the warehouse draft before migrating.',
            'حدّث مسودة المخزن قبل الترحيل.',
          ),
        );
      }
      all = [
        ...all.where((r) => r['kind'] != 'asset'),
        ...matches.cast<Data>(),
      ];
    }
    final data = migrationPayload();
    Data response;
    try {
      response =
          await host.widget.request('op_migration_preview', data) as Data;
    } on PostgrestException catch (e) {
      if (e.message != 'unknown_action' && e.code != 'PGRST202') rethrow;
      if (!mounted) return;
      response = localMigrationForecast(data);
    }
    if (!mounted) return;
    migrationReview = response;
    migrationIndex = 0;
    historyOffset = 0;
    top();
  });

  void editMigrationInputs() {
    updateForm(() {
      migrationReview = null;
      error = '';
      historyOffset = 0;
    });
    top();
  }

  Future<void> commitMigration() async {
    final checked = migrationReview!;
    if (checked['token'] == null) return;
    final count = (checked['review'] as List).length;
    final drafts = checked['drafts'];
    final confirmed = await _confirmOperation(
      bi('Approve asset migration', 'اعتماد ترحيل الأصول'),
      bi(
        'Import $count assets into $scope and create $drafts depreciation drafts? No acquisition or opening entry will be created. Check the asset cost in GL separately. No journal will be posted automatically.',
        'ترحيل $count من الأصول إلى $scope وإنشاء $drafts من مسودات الإهلاك؟ لن يُنشأ قيد اقتناء أو قيد افتتاحي. راجع تكلفة الأصل في الأستاذ بشكل منفصل. لن يُرحّل أي قيد تلقائياً.',
      ),
      bi('Approve and import', 'اعتماد واستيراد'),
    );
    if (!mounted || !confirmed || checked != migrationReview) return;
    await run(() async {
      final result =
          await host.widget.request('op_migrate', {
                ...migrationPayload(),
                'token': checked['token'],
              })
              as Data;
      if (!mounted) return;
      if (!popup) go('inquiry');
      message = bi(
        'Imported ${result['count']} assets · ${result['months']} months · ${result['drafts']} GL drafts. Review Historical depreciation before posting.',
        'تم استيراد ${result['count']} من الأصول · ${result['months']} شهر إهلاك · ${result['drafts']} مسودة قيد. راجع الإهلاك التاريخي قبل الترحيل.',
      );
      if (popup) {
        Navigator.pop(context, (destination: 'inquiry', message: message));
        return;
      }
      await refresh();
    });
  }

  void loadMigrationHistory(Data r) => run(() async {
    final response =
        await host.widget.request('op_migration_history', {'id': r['id']})
            as List;
    if (!mounted || selected != r) return;
    migrationHistory = response.cast<Data>();
  });

  String historyStatus(String status) => switch (status) {
    'unverified' => bi('Preview only', 'معاينة فقط'),
    'eligible' => bi('Draft on import', 'مسودة عند الاستيراد'),
    'covered' => bi('Balance found · skipped', 'يوجد رصيد · دون قيد'),
    'closed' => bi('FA or GL closed', 'فترة الأصول أو الأستاذ مغلقة'),
    'history' => bi('FA history only', 'سجل الأصول فقط'),
    'final' => opLabel('posted'),
    _ => opLabel(status),
  };

  Widget migrationHistoryPanel(Data b) {
    final history = migrationHistory;
    return _panel(opLabel('historical_depreciation'), [
      if (history == null && !busy)
        button(
          bi('Load history', 'تحميل السجل'),
          () => loadMigrationHistory(selected!),
        )
      else if (history != null && history.isNotEmpty) ...[
        ...migrationTotals(b, history),
        if (history.any((m) => m['status'] == 'draft'))
          Text(
            bi(
              'Review and final-post the linked drafts before recording new asset events.',
              'راجع مسودات القيود المرتبطة ورحّلها نهائياً قبل تسجيل حركات جديدة على الأصل.',
            ),
          ),
        ...migrationMonths(history),
      ],
    ]);
  }

  Widget migrationPreview() {
    final result = migrationReview!;
    final local = result['local'] == true;
    final items = (result['review'] as List).cast<Data>();
    final b = items[migrationIndex]['asset'] as Data;
    final months = (items[migrationIndex]['schedule'] as List).cast<Data>();
    final linked = items.where((i) => i['asset']['draftId'] != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(
          bi(
            'Review migration · ${host.currency}',
            'مراجعة الترحيل · ${host.currency}',
          ),
          [
            _wrap([
              RecordValue(label: opLabel('book'), value: scope),
              RecordValue(label: opLabel('asset'), value: '${items.length}'),
              RecordValue(
                label: bi('Historical months', 'الأشهر السابقة'),
                value: '${result['months']}',
              ),
              if (!local)
                RecordValue(
                  label: bi('GL drafts', 'مسودات الأستاذ'),
                  value: '${result['drafts']}',
                ),
              if (!local)
                RecordValue(
                  label: bi('FA only', 'الأصول فقط'),
                  value: '${result['months'] - result['drafts']}',
                ),
            ]),
            if (linked > 0)
              Text(
                bi(
                  'Existing warehouse drafts to complete in place: $linked. Check the asset numbers and units before approval.',
                  'عدد مسودات المخزن التي ستُستكمل دون تكرار: $linked. راجع أرقام الأصول والوحدات قبل الاعتماد.',
                ),
              ),
            if (local)
              Text(
                bi(
                  'Calculation only. Install the asset migration database update to verify GL balances, check open months and import.',
                  'معاينة حسابية فقط. يلزم تحديث قاعدة البيانات للتحقق من الأرصدة والفترات المفتوحة واستيراد الأصول.',
                ),
                style: const TextStyle(
                  color: _financeWarning,
                  fontWeight: FontWeight.bold,
                ),
              )
            else
              Text(
                bi(
                  'No changes yet. Check the original asset cost against GL. The import only prepares depreciation entries.',
                  'لم تُحفظ أي تغييرات. طابق التكلفة الأصلية مع الأستاذ. الاستيراد يجهز قيود الإهلاك فقط.',
                ),
              ),
          ],
        ),
        _panel(opLabel('historical_depreciation'), [
          if (items.length > 1)
            _filter(
              fieldName('number'),
              '$migrationIndex',
              {
                for (final (i, item) in items.indexed)
                  '$i':
                      '${item["asset"]["number"]} · ${item["asset"]["description"]}',
              },
              (v) => updateForm(() {
                migrationIndex = int.parse(v);
                historyOffset = 0;
              }),
              width: 380,
            ),
          Text(
            '${b["number"]} · ${b["description"]}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          ...migrationTotals(b, months),
          _wrap([
            for (final k in ['expense', 'reserve'])
              if (b[k] is List)
                RecordValue(
                  label: fieldName(k),
                  value: (b[k] as List).join('-'),
                  identifier: true,
                ),
          ]),
          ...migrationMonths(months),
        ]),
        ActionFooter(
          actions: [
            button(bi('Edit inputs', 'تعديل البيانات'), editMigrationInputs),
            if (!local)
              button(
                bi('Review and import', 'مراجعة واستيراد'),
                commitMigration,
                primary: true,
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> migrationTotals(Data b, List<Data> months) => [
    _wrap([
      RecordValue(label: fieldName('category'), value: b['category']),
      RecordValue(
        label: fieldName('life'),
        value: assetLifeYears(b['life']),
        identifier: true,
      ),
      RecordValue(
        label: fieldName('depreciationStart'),
        value: b['depreciationStart'],
        identifier: true,
      ),
      RecordValue(
        label: bi('First live month', 'أول شهر للتشغيل'),
        value: b['cutover'],
        identifier: true,
      ),
      RecordValue(
        label: fieldName('cost'),
        value: fmt(b['migrationCost']),
        identifier: true,
      ),
      RecordValue(
        label: bi('Opening reserve', 'مجمع الإهلاك الافتتاحي'),
        value: fmt(months.last['accumulated']),
        identifier: true,
      ),
      RecordValue(
        label: bi('Opening book value', 'صافي القيمة الافتتاحية'),
        value: fmt(months.last['nbv']),
        identifier: true,
      ),
      RecordValue(
        label: bi('Months remaining', 'الأشهر المتبقية'),
        value: '${int.parse(b['life']) - months.length}',
      ),
    ]),
  ];

  List<Widget> migrationMonths(List<Data> months) {
    const size = 12;
    final end = math.min(historyOffset + size, months.length);
    return [
      if (months.length > size)
        _wrap([
          button(
            bi('Previous', 'السابق'),
            historyOffset == 0
                ? null
                : () => updateForm(() => historyOffset -= size),
          ),
          Text(
            '${historyOffset + 1}–$end / ${months.length}',
            textDirection: TextDirection.ltr,
          ),
          button(
            bi('Next', 'التالي'),
            end >= months.length
                ? null
                : () => updateForm(() => historyOffset += size),
          ),
        ]),
      _table(
        [
          bi('Month end', 'نهاية الشهر'),
          opLabel('depreciation'),
          bi('Fiscal YTD', 'منذ بداية السنة المالية'),
          bi('Accumulated', 'مجمع الإهلاك'),
          bi('Book value', 'القيمة الدفترية'),
          bi('GL journal', 'قيد الأستاذ'),
        ],
        [
          for (final row in months.sublist(historyOffset, end))
            [
              Text(row['day'], textDirection: TextDirection.ltr),
              for (final k in ['amount', 'ytd', 'accumulated', 'nbv'])
                Text(fmt(row[k]), textDirection: TextDirection.ltr),
              if (row['journal'] == null)
                Text(historyStatus(row['status']))
              else
                _link(
                  '#${row["journal"]} · ${historyStatus(row["status"])}',
                  () => assetJournal(row['journal']),
                ),
            ],
        ],
      ),
    ];
  }
}
