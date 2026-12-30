part of 'finance.dart';

const _jobKeys = [
  'repairId',
  'ref',
  'costType',
  'rentalStart',
  'rentalEnd',
  'approvedBy',
];
Map<String, String> get _repairStatus => {
  'open': bi('Open', 'مفتوح'),
  'progress': bi('In progress', 'قيد الإصلاح'),
  'ready': bi('Ready for use', 'جاهزة للاستخدام'),
  'closed': bi('Closed', 'مغلق'),
};
Map<String, String> get _repTypes => {
  'scheduled': bi('Scheduled', 'دورية'),
  'unscheduled': bi('Unscheduled', 'غير دورية'),
};
Map<String, String> get _faults => {
  'engine': bi('Engine', 'المحرك'),
  'brakes': bi('Brakes', 'الفرامل'),
  'electrical': bi('Electrical', 'كهرباء'),
  'tyres': bi('Tyres', 'الإطارات'),
  'suspension': bi('Suspension', 'العفشة'),
  'cooling': bi('Cooling', 'التبريد'),
  'transmission': bi('Transmission', 'ناقل الحركة'),
  'service': bi('Routine service', 'خدمة دورية'),
  'body': bi('Bodywork', 'الهيكل'),
  'other': bi('Other', 'أخرى'),
};
Map<String, String> get _costTypes => {
  'parts': bi('Installed parts', 'قطع مركبة مباشرة'),
  'labor': bi('Labor', 'مصنعية'),
  'rental': bi('Replacement rental', 'إيجار بديل'),
  'other': bi('Other', 'أخرى'),
};
String get _reportTitle => bi(
  'Vehicle Repair & Rental Analysis',
  'تحليل إصلاح السيارات وإيجار البديل',
);
String get _noStock => bi(
  'For stocked parts, use My Warehouse → Issue to repair. Only enter direct purchases here.',
  'لقطع الغيار المخزنة استخدم أصناف المخزن ← صرف لإصلاح. أدخل المشتريات المباشرة فقط هنا.',
);
String get _na => bi('Unavailable', 'غير متاح');
String? repairMessage(PostgrestException e) => switch (e.message) {
  'repair_access' => bi(
    'Ask an administrator to assign AP access for this business unit.',
    'اطلب من المسؤول تحديد صلاحية الموردين لوحدة الأعمال.',
  ),
  'repair_supplier' => bi(
    'Choose an active AP supplier with a unique name.',
    'اختر مورداً نشطاً في حسابات الموردين له اسم فريد.',
  ),
  'repair_attachment' => bi(
    'Attach a PDF, JPG or PNG up to 3 MB.',
    'أرفق ملف PDF أو JPG أو PNG حتى ٣ ميجابايت.',
  ),
  'repair_duplicate' => bi(
    'This cost reference, reading or credit is already recorded.',
    'مرجع التكلفة أو القراءة أو المردود مسجّل بالفعل.',
  ),
  'repair_direct' => bi(
    'Check supplier, invoice number, date and net line amount against the AP request.',
    'طابق المورد ورقم الفاتورة والتاريخ وصافي السطر مع طلب التكلفة.',
  ),
  'repair_match' => bi(
    'Choose a posted receipt for this supplier. Keep its accrual account and check the accounting date.',
    'اختر استلاماً مرحّلاً لنفس المورد. احتفظ بحساب الاستحقاق وراجع تاريخ القيد.',
  ),
  'repair_reserved' => bi(
    'Another line has reserved this amount. Refresh the available lines.',
    'حجز سطر آخر هذا المبلغ. حدّث السطور المتاحة.',
  ),
  'repair_credit' => bi(
    'Check the posted credit line, date, expense account and remaining original cost.',
    'راجع سطر المردود المرحّل والتاريخ وحساب المصروف والتكلفة المتبقية.',
  ),
  'repair_distance' => bi(
    'The reading conflicts with verified distances.',
    'القراءة تتعارض مع القراءات الموثقة.',
  ),
  'repair_link' || 'repair_asset' || 'repair_service' => bi(
    'Review the asset, business unit and repair reference. Repairs require a service line.',
    'راجع الأصل ووحدة الأعمال ورقم الإصلاح. يتطلب الإصلاح سطر خدمة.',
  ),
  'repair_status' || 'repair_invalid' => bi(
    'Check required fields, date order and positive amounts.',
    'راجع الحقول المطلوبة وترتيب التواريخ والمبالغ الموجبة.',
  ),
  _ => null,
};
String get _repairInstall => bi(
  'Repair Log needs the database update. No repair was saved.',
  'سجل الإصلاحات يحتاج تحديث قاعدة البيانات. لم يتم حفظ إصلاح.',
);
Widget _repairBadge(Data t) => _wrap([
  const Icon(Icons.car_repair_outlined, color: financeOlive),
  Text(
    'R-${t['repairId']}  ·  ${t['vehicle']}  ·  ${bi("Asset ID", "رقم الأصل")} ${t['assetId']}',
    style: const TextStyle(
      fontWeight: FontWeight.w700,
      color: financeOliveDark,
    ),
  ),
  Text(_costTypes[t['costType']] ?? ''),
  if (t['receiptId'] != null)
    Text('${bi("Receipt ID", "معرّف الاستلام")} ${t['receiptId']}'),
  if (t['costType'] == 'rental')
    Text(
      '${t['rentalStart']} — ${t['rentalEnd']}  ·  ${bi("Approved by", "المعتمد")} ${t['approvedBy']}',
    ),
]);

extension _Repairs on _OperationsState {
  Future<void> loadRepairs() async {
    final data = await host.widget.request('repair_load', {});
    try {
      final stock = await host.widget.request('inv_repair_costs', {});
      if (stock is Map) {
        for (final k in ['requests', 'movements']) {
          data[k] = [...?data[k] as List?, ...?stock[k] as List?];
        }
      }
    } on PostgrestException catch (e) {
      // Older servers can continue to show their existing repair register.
      if (e.code != 'PGRST202') rethrow;
    }
    final vendors = await host.widget.request('ap_suppliers', {});
    if (!mounted) return;
    repairs = RepairBook(data);
    repairVendors = (vendors as List).cast<Data>();
  }

  String vendor(dynamic id) =>
      repairVendors
          .where((s) => s['id'] == id)
          .firstOrNull?['profile']['name'] ??
      '—';
  String get _today => dayKey(DateTime.now());
  Widget _dateButton(
    String key,
    String en,
    String ar, {
    bool optional = false,
  }) => _wrap([
    button('${bi(en, ar)}  ${fields[key] ?? '—'}', () async {
      final day = await _pickDate(context, fields[key] ?? '');
      if (day != null && mounted) updateForm(() => fields[key] = day);
    }),
    if (optional && fields[key] != null)
      IconButton.outlined(
        tooltip: bi('Clear date', 'مسح التاريخ'),
        icon: const Icon(Icons.clear),
        onPressed: () => updateForm(() => fields.remove(key)),
      ),
  ]);
  void _setJob(Data r) {
    clearPurchaseItem();
    fields.addAll({
      'repairId': r['id'],
      'type': 'service',
      'unit': r['unit'],
      'costType': 'labor',
    });
    resetAccounts();
  }

  List<Widget> _jobFields() => [
    field('ref', 'Cost reference *', 'مرجع التكلفة *', max: 80),
    choice('costType', 'Cost type *', 'نوع التكلفة *', _costTypes),
    if (fields['costType'] == 'rental') ...[
      _dateButton('rentalStart', 'Rental start *', 'بداية الإيجار *'),
      _dateButton('rentalEnd', 'Rental end *', 'نهاية الإيجار *'),
      field('approvedBy', 'Approved by *', 'اعتمده *'),
    ],
  ];
  Widget repairPicker() => _panel(
    bi('Vehicle repair (optional)', 'إصلاح سيارة (اختياري)'),
    [
      _wrap([
        button(
          fields['repairId'] == null
              ? bi('Choose Repair ID', 'اختيار رقم الإصلاح')
              : 'R-${fields["repairId"]}',
          () async {
            await run(loadRepairs);
            if (!mounted || error.isNotEmpty || repairs == null) return;
            await _choose(
              opLabel('repairs'),
              {
                for (final r in repairs!.incidents)
                  'R-${r["id"]}': [
                    '${r["vehicle"]} · ${r["description"]} · ${r["reported"]}',
                  ],
              },
              'R-${fields["repairId"]}',
              (id) => _setJob(repairs!.byId[int.parse(id.substring(2))]!),
            );
          },
        ),
        if (fields['repairId'] != null) ...[
          RecordValue(
            label: bi('Asset ID · Vehicle', 'رقم الأصل · السيارة'),
            value:
                '${repairs!.byId[fields['repairId']]!['asset_id']} · ${repairs!.byId[fields['repairId']]!['vehicle']}',
          ),
          if (!returnToRepairs)
            button(
              bi('Unlink', 'فك الربط'),
              () => updateForm(() {
                for (final k in _jobKeys) {
                  fields.remove(k);
                }
              }),
            ),
          ..._jobFields(),
        ],
      ]),
      if (fields['repairId'] != null) Text(_noStock),
    ],
    hint: fields['repairId'] == null
        ? null
        : bi(
            'Use one service reference across both routes.',
            'استخدم نفس مرجع الخدمة في المسارين لتفادي تكرارها.',
          ),
  );
  void _selectRepair(int id) {
    updateForm(() => incident = id);
    top();
  }

  void _startRepair(String action, [Data? r]) {
    if (action == 'pr') {
      returnToRepairs = true;
      go('pr');
      edit('pr');
      _setJob(r!);
      fields['description'] = r['description'].toString().substring(
        0,
        math.min(160, r['description'].length as int),
      );
      return;
    }
    updateForm(() {
      message = error = '';
      form = action;
      fields = {
        'maintenance': 'unscheduled',
        'status': 'open',
        'costType': 'labor',
        'reported': _today,
        'day': _today,
        if (r != null) ...{
          'repairId': r['id'],
          'status': r['status'],
          'stopped': r['stopped'],
          'ready': r['ready'],
          'version': r['version'],
        },
      };
    });
    top();
  }

  Future<void> _storeRepair() => run(() async {
    final payload = Data.from(fields);
    if (form == 'repair_send') {
      if (payload['file'] == null)
        throw FormatException(
          bi('Attach the supplier document.', 'أرفق مستند المورد.'),
        );
      if ((payload['amount'] ?? '') != '')
        payload['amount'] = minor(payload['amount'], scale).toString();
    }
    if (form == 'repair_peer' && (payload['threshold'] ?? '') != '')
      payload['threshold'] = minor(payload['threshold'], scale).toString();
    for (final key in ['odometer', 'km', 'journal', 'line', 'year']) {
      if (payload[key] != null) payload[key] = western(payload[key]);
    }
    final saved = await host.widget.request(form, payload);
    if (!mounted) return;
    if (form == 'repair_create') incident = saved['id'];
    final sent = form == 'repair_send';
    go('repairs');
    message = sent
        ? bi(
            'Sent to the AP repair inbox.',
            'تم الإرسال إلى وارد إصلاحات الموردين.',
          )
        : bi('Saved', 'تم الحفظ');
    await loadRepairs();
  });
  Widget _vehicleField() => choice(
    'asset',
    'Asset ID · Vehicle *',
    'رقم الأصل · السيارة *',
    {
      for (final a in rows('asset').where(
        (i) =>
            (i['state'] == 'posted' ||
                form != 'repair_create' && i['state'] == 'retired') &&
            i['journal_status'] == 'final',
      ))
        '${a["id"]}':
            '${a["body"]["number"]} · ${a["body"]["description"]} · #${a["id"]}',
    },
    change: (v) {
      final b = rows('asset').firstWhere((a) => '${a["id"]}' == v)['body'];
      final profile = repairs!.peers
          .where((p) => '${p["asset_id"]}' == v)
          .firstOrNull;
      fields.addAll({
        'employee': b['employee'] ?? '',
        'model': profile?['model'] ?? b['model'] ?? '',
        'year': '${profile?["model_year"] ?? ""}',
        'usage': profile?['usage'] ?? '',
        'threshold': profile?['threshold'] == null
            ? ''
            : fmt(profile!['threshold']),
      });
    },
  );
  Future<void> _attach() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
      withData: true,
    );
    if (picked == null || !mounted) return;
    final f = picked.files.single;
    if (f.size > 3145728 || f.bytes == null) {
      updateForm(
        () => error = bi(
          'Select a document up to 3 MB.',
          'اختر مستنداً حجمه حتى ٣ ميجابايت.',
        ),
      );
      return;
    }
    updateForm(() {
      fields['filename'] = f.name;
      fields['file'] = base64Encode(f.bytes!);
      error = '';
    });
  }

  List<Widget> _repairForm(Data? r) {
    final book = repairs!;
    final send = form == 'repair_send';
    final create = form == 'repair_create';
    final selectedUnit = fields['unit'];
    final selectedTeam = book.team
        .where((t) => t['id'] == fields['employee'])
        .firstOrNull;
    final assigned = (selectedTeam?['units'] as List? ?? []).contains(
      selectedUnit,
    );
    return [
      if (r != null)
        Text(
          'R-${r['id']} · ${r['vehicle']} · ${r['description']}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      if (create) ...[
        _panel(
          bi('Vehicle and driver', 'السيارة وصاحب العهدة'),
          [
            _wrap([
              _vehicleField(),
              _dateButton('reported', 'Reported date *', 'تاريخ البلاغ *'),
              field(
                'odometer',
                'Odometer (km) *',
                'قراءة العداد (كم) *',
                number: true,
                max: 12,
              ),
              KeyedSubtree(
                key: ValueKey(fields['asset']),
                child: field(
                  'employee',
                  'Assigned employee *',
                  'صاحب العهدة *',
                ),
              ),
            ]),
          ],
          hint: bi(
            'Confirm the custodian on the report date. The initial name comes from the asset assignment.',
            'راجع صاحب العهدة وقت البلاغ. الاسم المقترح من بيانات تخصيص الأصل.',
          ),
        ),
        _panel(bi('Fault details', 'بيانات العطل'), [
          _wrap([
            choice('maintenance', 'Maintenance type', 'نوع الصيانة', _repTypes),
            choice('fault', 'Fault code *', 'نوع العطل *', _faults),
            field(
              'description',
              'Fault description *',
              'وصف العطل *',
              width: 410,
              max: 400,
            ),
          ]),
        ]),
      ],
      if (create || form == 'repair_status')
        _panel(
          bi('Availability', 'حالة التشغيل'),
          [
            _wrap([
              choice(
                'status',
                'Status',
                'الحالة',
                {
                  for (final k in _repairStatus.keys.skip(
                    _repairStatus.keys.toList().indexOf(r?['status'] ?? 'open'),
                  ))
                    k: _repairStatus[k]!,
                },
                change: (v) {
                  if (['open', 'progress'].contains(v)) fields.remove('ready');
                },
              ),
              _dateButton(
                'stopped',
                'Out of service',
                'تاريخ التوقف',
                optional: true,
              ),
              if (['ready', 'closed'].contains(fields['status']))
                _dateButton('ready', 'Ready for use *', 'تاريخ الجاهزية *'),
            ]),
          ],
          hint: bi(
            'Tracking only. No journal or AP request is created.',
            'للمتابعة فقط. لا ينشأ قيد أو إشعار للموردين.',
          ),
        ),
      if (send) ...[
        _panel(
          bi('Supplier document', 'مستند المورد'),
          [
            _wrap([
              choice('supplier', 'Supplier *', 'المورد *', {
                for (final s in repairVendors.where(
                  (s) => s['profile']['active'] == true,
                ))
                  s['id']: '${s['profile']['code']} · ${s['profile']['name']}',
              }),
              field('number', 'Invoice number', 'رقم الفاتورة', max: 60),
              _dateButton(
                'date',
                'Invoice date',
                'تاريخ الفاتورة',
                optional: true,
              ),
              field('amount', 'Net amount', 'صافي المبلغ', number: true),
              button(
                fields['filename'] ??
                    bi('Attach PDF or image *', 'إرفاق PDF أو صورة *'),
                _attach,
              ),
            ]),
          ],
          hint: bi(
            'PDF, JPG or PNG up to 3 MB. Add the invoice details you have.',
            'ملف PDF أو JPG أو PNG حتى ٣ ميجابايت. أدخل بيانات الفاتورة المتاحة.',
          ),
        ),
        _panel(
          bi('Direct cost', 'تكلفة مباشرة'),
          [
            _wrap([
              ..._jobFields(),
              field(
                'description',
                'Service description *',
                'وصف الخدمة *',
                width: 385,
                max: 250,
              ),
            ]),
            Text(_noStock),
          ],
          hint: bi(
            'Use a unique job reference within this repair. Do not resend a purchase order cost.',
            'أدخل مرجع عمل فريداً داخل الإصلاح. لا تعِد إرسال تكلفة أمر شراء.',
          ),
        ),
      ],
      if (form == 'repair_team')
        _panel(
          opLabel(form),
          [
            _wrap([
              choice('unit', 'Business unit', 'وحدة الأعمال', {
                for (final e in enabledUnits(cfg).entries)
                  e.key: '${e.key} · ${e.value[0]}',
              }),
              choice('employee', 'Manager', 'المدير', {
                for (final t in book.team.where((e) => e['role'] == 'manager'))
                  t['id']: t['name'],
              }),
            ]),
            if (selectedTeam != null && selectedUnit != null)
              Text(
                assigned
                    ? bi('Currently assigned', 'مكلّف حالياً')
                    : bi('Not assigned', 'غير مكلّف'),
              ),
            for (final t in book.team)
              Text(
                '${t['name']} · ${t['role'] == 'admin' ? bi("All business units", "كل الوحدات") : (t['units'] as List).join(", ")}',
              ),
          ],
          hint: bi(
            'Company administrators receive all requests. Assign managers by business unit.',
            'يستلم مسؤولو الشركة كل الطلبات. اختر المديرين حسب وحدة الأعمال.',
          ),
        ),
      if (form == 'repair_reading' || form == 'repair_peer')
        _panel(
          opLabel(form),
          [
            _vehicleField(),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: ValueKey(fields['asset']),
              child: _wrap([
                if (form == 'repair_reading') ...[
                  _dateButton('day', 'Reading date', 'تاريخ القراءة'),
                  field(
                    'km',
                    'Verified km *',
                    'القراءة الموثقة بالكيلومتر *',
                    number: true,
                    max: 12,
                  ),
                  field(
                    'evidence',
                    'Evidence reference *',
                    'مرجع الإثبات *',
                    max: 200,
                  ),
                ] else ...[
                  field('model', 'Model *', 'الموديل *', max: 100),
                  field(
                    'year',
                    'Model year *',
                    'سنة الصنع *',
                    max: 4,
                    number: true,
                  ),
                  field(
                    'usage',
                    'Usage group *',
                    'طبيعة الاستخدام *',
                    max: 100,
                  ),
                  field(
                    'threshold',
                    'Limit per 1,000 km',
                    'الحد لكل ١٬٠٠٠ كم',
                    number: true,
                  ),
                ],
              ]),
            ),
          ],
          hint: bi(
            'Use verified start and end readings. A fault report alone is insufficient.',
            'وثّق قراءتي أول وآخر الفترة. قراءة بلاغ العطل وحدها لا تكفي.',
          ),
        ),
      if (form == 'repair_credit')
        _panel(
          opLabel(form),
          [
            _wrap([
              choice('origin', 'Original charge', 'المصروف الأصلي', {
                for (final m in book.entries.where(
                  (m) =>
                      m['source'] != 'settlement' &&
                      m['source'] != 'inventory' &&
                      m['status'] == 'final' &&
                      m['source'] != 'credit' &&
                      book.jobById[m['request_id']]?['repair_id'] == incident,
                ))
                  m['origin']:
                      '${m["ref"]} · ${fmt(m["net"])} · ${m["origin"]}',
              }),
              field(
                'journal',
                'Posted journal ID',
                'رقم القيد المرحّل',
                number: true,
              ),
              field(
                'line',
                'Credit line number',
                'رقم السطر الدائن',
                number: true,
              ),
            ]),
          ],
          hint: bi(
            'Link a final AP credit memo or GL return on the same expense account. No new journal is created.',
            'اربط إشعار مورد دائن أو مردود أستاذ نهائي على نفس حساب المصروف. لا ينشأ قيد جديد.',
          ),
        ),
      ActionFooter(
        actions: [
          button(bi('Cancel', 'إلغاء'), _back),
          if (form == 'repair_team')
            button(
              assigned
                  ? bi('Remove assignment', 'إلغاء التكليف')
                  : bi('Assign', 'تكليف'),
              selectedTeam == null || selectedUnit == null
                  ? null
                  : () {
                      fields['enabled'] = !assigned;
                      _storeRepair();
                    },
              primary: true,
            )
          else
            button(
              send
                  ? bi('Send to AP', 'إرسال لحسابات الموردين')
                  : bi('Save and close', 'حفظ وإغلاق'),
              _storeRepair,
              primary: true,
            ),
        ],
      ),
    ];
  }

  List<Widget> repairWorkspace() {
    final book = repairs;
    if (book == null) return [];
    final current = book.byId[incident];
    if (form.isNotEmpty) return _repairForm(current);
    if (current != null) return _incidentView(current);
    final rows = book.incidents
        .where(
          (r) =>
              ('R-${r['id']} ${r['description']} ${r['vehicle']} ${r['employee']}')
                  .toLowerCase()
                  .contains(query.trim().toLowerCase()) &&
              (queue.isEmpty || queue == r['status']),
        )
        .toList();
    return [
      _wrap([
        button(
          opLabel('repair_create'),
          () => _startRepair('repair_create'),
          primary: true,
        ),
        button(
          analysis ? opLabel('repairs') : _reportTitle,
          () => updateForm(() => analysis = !analysis),
        ),
        if (admin)
          for (final name
              in analysis ? ['repair_reading', 'repair_peer'] : ['repair_team'])
            button(opLabel(name), () => _startRepair(name)),
      ]),
      const SizedBox(height: 16),
      if (analysis)
        ..._analysis(book)
      else ...[
        if (!all.any(
          (r) =>
              r['kind'] == 'asset' &&
              r['state'] == 'posted' &&
              r['journal_status'] == 'final',
        ))
          Text(
            bi(
              'A posted vehicle with a final acquisition journal is required to open a new repair.',
              'يلزم وجود سيارة مسجلة وقيد اقتناء مرحّل لإنشاء بلاغ جديد.',
            ),
          ),
        _panel(
          bi('Company repair history', 'سجل إصلاحات الشركة'),
          [
            _wrap([
              _repairSearch(),
              _filter(bi('Status', 'الحالة'), queue, {
                '': bi('All', 'الكل'),
                ..._repairStatus,
              }, (v) => updateForm(() => queue = v)),
            ]),
            const SizedBox(height: 16),
            _table(
              [
                bi('Repair ID', 'رقم الإصلاح'),
                bi('Vehicle', 'السيارة'),
                bi('Reported', 'البلاغ'),
                bi('Fault', 'العطل'),
                bi('Employee', 'الموظف'),
                bi('Status', 'الحالة'),
                bi('Cost requests', 'طلبات التكلفة'),
              ],
              [
                for (final r in rows.take(limit))
                  [
                    _link('R-${r['id']}', () => _selectRepair(r['id'])),
                    Text(r['vehicle']),
                    Text(r['reported']),
                    SizedBox(
                      width: 245,
                      child: Text(
                        '${_faults[r['fault']]} · ${r['description']}',
                      ),
                    ),
                    Text(r['employee']),
                    Text(_repairStatus[r['status']]!),
                    Text(
                      '${book.jobs.where((q) => q['repair_id'] == r['id']).length}',
                    ),
                  ],
              ],
            ),
            if (rows.length > limit) moreRows(),
          ],
          hint: bi(
            'Open one report per incident. Add as many supplier documents as needed, even after the vehicle returns.',
            'افتح بلاغاً واحداً لكل واقعة. أضف مستندات الموردين حتى بعد عودة السيارة.',
          ),
        ),
      ],
    ];
  }

  Widget _repairSearch() => SizedBox(
    width: 340,
    child: TextFormField(
      initialValue: query,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        labelText: bi(
          'Vehicle, repair, fault or employee',
          'السيارة أو الإصلاح أو العطل أو الموظف',
        ),
      ),
      onChanged: (s) => updateForm(() => query = s),
    ),
  );
  List<Widget> _incidentView(Data r) {
    final book = repairs!;
    final jobs = book.jobs.where((j) => j['repair_id'] == r['id']);
    return [
      _panel('R-${r['id']} · ${r['vehicle']} · ${_repairStatus[r['status']]}', [
        _wrap([
          RecordValue(
            label: bi('Asset ID', 'رقم الأصل'),
            value: '${r['asset_id']}',
          ),
          RecordValue(label: fieldName('unit'), value: r['unit']),
          RecordValue(
            label: bi('Assigned employee', 'صاحب العهدة'),
            value: r['employee'],
          ),
          RecordValue(label: bi('Reported', 'البلاغ'), value: r['reported']),
          RecordValue(
            label: bi('Odometer', 'العداد'),
            value: '${r["odometer"]} km',
          ),
          RecordValue(
            label: _repTypes[r['maintenance']]!,
            value: _faults[r['fault']]!,
          ),
          RecordValue(
            label: bi('Out of service', 'التوقف'),
            value: r['stopped'] ?? '—',
          ),
          RecordValue(
            label: bi('Ready for use', 'الجاهزية'),
            value: r['ready'] ?? '—',
          ),
        ]),
        const SizedBox(height: 14),
        Text(r['description']),
        const SizedBox(height: 12),
        _wrap([
          if (r['status'] != 'closed')
            button(
              opLabel('repair_status'),
              () => _startRepair('repair_status', r),
            ),
          button(
            bi('Create purchase requisition', 'إنشاء طلب شراء'),
            () => _startRepair('pr', r),
          ),
          button(opLabel('repair_send'), () => _startRepair('repair_send', r)),
          if (admin && jobs.isNotEmpty)
            button(
              opLabel('repair_credit'),
              () => _startRepair('repair_credit', r),
            ),
        ]),
      ]),
      if (jobs.isEmpty)
        Text(
          bi(
            'No costs requested. Choose a route above when you have a service request or a supplier document.',
            'لا توجد تكاليف مطلوبة. اختر المسار عند وجود طلب خدمة أو مستند مورد.',
          ),
        ),
      for (final q in jobs)
        _panel(
          '${q["ref"]} · ${q["route"] == "inventory"
              ? bi("Inventory", "المخزون")
              : q["route"] == "direct"
              ? opLabel('repair_send')
              : bi("Via Procurement", "عبر المشتريات")} · ${_costTypes[q["cost_type"]]}',
          [
            _wrap([
              Text(q['description']),
              Text(vendor(q['supplier_id'])),
              if (q['pr'] != null) Text('PR ${q["pr"]} · PO ${q["po"] ?? "—"}'),
              if (q['route'] == 'direct') ...[
                Text(
                  '${q["invoice_number"] ?? "—"} · ${q["invoice_date"] ?? "—"} · ${q["amount"] == null ? "—" : fmt(q["amount"])}',
                ),
                button(
                  q['filename'],
                  () => run(() => _downloadRepair(host.widget.request, q)),
                ),
                Text(
                  q['linked'] == null
                      ? bi('Awaiting AP', 'بانتظار الموردين')
                      : 'AP #${q['linked']}',
                ),
              ],
              if (q['cost_type'] == 'rental')
                Text(
                  '${q['rental_start']} — ${q['rental_end']} · ${q['approved_by']}',
                ),
            ]),
            const SizedBox(height: 10),
            _table(
              [
                bi('Document', 'المستند'),
                bi('Type', 'النوع'),
                bi('Date', 'التاريخ'),
                bi('Net', 'الصافي'),
                bi('Journal', 'القيد'),
              ],
              [
                for (final m in book.entries.where(
                  (e) => e['request_id'] == q['id'],
                ))
                  [
                    Text(m['ref']),
                    Text(switch (m['source']) {
                      'inventory' => bi('Warehouse movement', 'حركة مخزنية'),
                      'invoice' => opLabel('repair_send'),
                      'credit' => bi('Return / credit', 'مردود أو دائن'),
                      'settlement' => bi(
                        'Accrual cleared · excluded',
                        'تسوية استحقاق · مستبعدة',
                      ),
                      _ => bi('Service receipt', 'استلام خدمة'),
                    }),
                    Text(m['day']),
                    Text(fmt(m['net'])),
                    m['journal_id'] == null
                        ? Text(ui(_invoiceStates[m['status']] ?? 'مسودة'))
                        : journal({...m, 'journal_status': m['status']}),
                  ],
              ],
            ),
          ],
        ),
      Text(_noStock),
    ];
  }

  List<Widget> _analysis(RepairBook book) {
    final f = repairFilters;
    Widget filterBy(String key, String label, Map<String, String> values) =>
        _filter(
          label,
          values.containsKey(f[key]) ? f[key]! : '',
          {'': bi('All', 'الكل'), ...values},
          (v) => updateForm(() => f[key] = v),
          width: 218,
        );
    Widget period(bool from) => button(
      '${from ? bi("Date from", "من تاريخ") : bi("Date to", "إلى تاريخ")}  ${from ? rangeFrom : rangeTo}',
      () async {
        final value = await _pickDate(context, from ? rangeFrom : rangeTo);
        if (value != null && mounted)
          updateForm(() {
            if (from) {
              rangeFrom = value;
            } else {
              rangeTo = value;
            }
          });
      },
    );
    final valid = rangeFrom.compareTo(rangeTo) <= 0;
    final totals = valid
        ? book.analyze(rangeFrom, rangeTo, filters: f)
        : <VehicleTotals>[];
    String rate(double? n) =>
        n == null ? _na : (n / math.pow(10, scale)).toStringAsFixed(scale);
    Widget amount(BigInt n) => Text(
      GroupedAmount.display(money(n, scale)),
      textDirection: TextDirection.ltr,
    );
    return [
      _panel(_reportTitle, [
        _wrap([
          period(true),
          period(false),
          filterBy('asset', bi('Asset ID', 'الأصل'), {
            for (final p in book.peers)
              if (p['vehicle'] != null)
                '${p['asset_id']}': '${p["vehicle"]} · #${p["asset_id"]}',
            for (final r in book.incidents)
              '${r['asset_id']}': '${r["vehicle"]} · #${r["asset_id"]}',
          }),
          filterBy('employee', bi('Assigned employee', 'صاحب العهدة'), {
            for (final r in book.incidents) r['employee']: r['employee'],
          }),
          filterBy('supplier', bi('Supplier', 'المورد'), {
            for (final s in repairVendors) s['id']: s['profile']['name'],
          }),
          filterBy(
            'maintenance',
            bi('Maintenance type', 'نوع الصيانة'),
            _repTypes,
          ),
          filterBy('fault', bi('Fault code', 'نوع العطل'), _faults),
          button(
            bi('Reset filters', 'مسح الفلاتر'),
            () => updateForm(() => f.clear()),
          ),
        ]),
        const SizedBox(height: 16),
        if (!valid)
          Text(
            bi('End date precedes start date.', 'تاريخ النهاية يسبق البداية.'),
          )
        else ...[
          _table(
            [
              bi('Vehicle · Asset', 'السيارة · الأصل'),
              bi('Employee', 'الموظف'),
              bi('Repairs', 'البلاغات'),
              bi('Repeat faults', 'تكرار العطل'),
              bi('Distance (km)', 'المسافة (كم)'),
              bi('Scheduled', 'دورية'),
              bi('Unscheduled', 'أعطال'),
              bi('Downtime days', 'أيام التوقف'),
              bi('Rental days', 'أيام الإيجار'),
              bi('Rental', 'الإيجار'),
              bi('Total cost', 'إجمالي التكلفة'),
              bi('Pending', 'معلّق'),
              bi('Repairs / 1,000 km', 'أعطال لكل ١٬٠٠٠ كم'),
              bi('Peer average', 'متوسط المجموعة'),
              bi('Variance %', 'الانحراف %'),
              bi('Review', 'مراجعة'),
            ],
            [
              for (final v in totals)
                [
                  _link(
                    '${v.name} · #${v.id}',
                    () => updateForm(() => f['asset'] = '${v.id}'),
                  ),
                  Text(v.employees.join(' · ')),
                  Text('${v.count}'),
                  Text('${v.repeats}'),
                  Text(v.km?.toString() ?? _na),
                  amount(v.scheduled),
                  amount(v.unscheduled),
                  Text('${v.days(v.down)}'),
                  Text('${v.days(v.rented)}'),
                  amount(v.rental),
                  amount(v.total),
                  amount(v.pending),
                  Text(rate(v.rate)),
                  Text(rate(v.average)),
                  Text(
                    v.variance == null
                        ? _na
                        : '${v.variance!.toStringAsFixed(1)}%',
                  ),
                  Text(
                    [
                      if (v.repeats > 0) bi('Repeated fault', 'عطل متكرر'),
                      if (v.overLimit) bi('Above limit', 'تجاوز الحد'),
                      if (v.lateRental)
                        bi('Rental after readiness', 'إيجار بعد الجاهزية'),
                    ].join(' · '),
                    style: const TextStyle(color: _financeWarning),
                  ),
                ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            bi(
              'Incident count uses report dates. Net expense uses final accounting dates after linked credits. Pending excludes settlements. Select a vehicle for its repair history.',
              'العدد حسب تاريخ البلاغ. المصروف الصافي حسب تاريخ القيد النهائي بعد خصم المردودات المرتبطة. المعلّق يستبعد التسويات. اختر السيارة لعرض سجلها.',
            ),
          ),
          Text(
            bi(
              'Rates require verified readings on both dates. Peers share model, year and usage. Flags prompt review only.',
              'المعدلات تحتاج قراءتين موثقتين في تاريخي الفترة. المقارنة لنفس الموديل والسنة والاستخدام. التنبيهات للمراجعة فقط.',
            ),
          ),
          Text(_noStock),
        ],
      ]),
      if ((f['asset'] ?? '').isNotEmpty)
        for (final v in totals)
          _panel(v.name, [
            for (final r in v.incidents)
              _wrap([
                _link('R-${r["id"]}', () => _selectRepair(r['id'])),
                Text(r['reported']),
                Text(r['description']),
                Text(r['employee']),
              ]),
            for (final d in book.readings.where((d) => d['asset_id'] == v.id))
              Text('${d["day"]} · ${d["km"]} km · ${d["evidence"]}'),
          ]),
    ];
  }
}

Future<void> _downloadRepair(
  Future<dynamic> Function(String, Data) request,
  Data q,
) async {
  final result = await request('repair_attachment', {'id': q['id']});
  await FilePicker.platform.saveFile(
    fileName: q['filename'],
    bytes: base64Decode(result['file']),
  );
}
