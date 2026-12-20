part of 'finance.dart';

extension _RepairPayables on _PayablesState {
  Future<void> _loadInbox({bool explicit = false}) async {
    try {
      final reply = await widget.request('repair_load', {'inbox': true});
      if (mounted) repairInbox = RepairBook(reply);
    } catch (e) {
      // Keep standard AP available during a rolling database upgrade.
      repairInbox = null;
      if (explicit) {
        if (e is PostgrestException && e.code == 'PGRST202')
          throw FormatException(_repairInstall);
        rethrow;
      }
    }
  }

  Widget _inboxButton() {
    final n = repairInbox?.jobs
        .where((q) => q['route'] == 'direct' && q['linked'] == null)
        .length;
    return OutlinedButton.icon(
      onPressed: () => _run(() async {
        if (!showInbox) await _loadInbox(explicit: true);
        if (mounted) showInbox = !showInbox;
      }),
      icon: Icon(showInbox ? Icons.expand_less : Icons.inbox_outlined),
      label: Text(
        '${bi("Repair inbox", "وارد الإصلاحات")}${n == null ? "" : " · $n"}',
      ),
    );
  }

  List<Widget> _inboxRows() {
    final data = repairInbox;
    if (data == null) return [Text(_repairInstall)];
    final notices = data.jobs.where(
      (q) =>
          q['route'] == 'direct' &&
          (repairUnit == '' ||
              data.byId[q['repair_id']]?['unit'] == repairUnit),
    );
    return [
      const SizedBox(height: 12),
      _panel(
        bi('Direct repair invoices', 'فواتير الإصلاح المباشرة'),
        [
          _filter(
            bi('Business unit', 'وحدة الأعمال'),
            repairUnit,
            {
              '': bi('All assigned units', 'كل الوحدات المكلف بها'),
              for (final k in units.keys) k: k,
            },
            (v) => _updateInvoice(() => repairUnit = v),
            width: 270,
          ),
          if (notices.isEmpty)
            Text(
              bi(
                'No requests for your assigned units.',
                'لا توجد طلبات للوحدات المكلف بها.',
              ),
            ),
          for (final q in notices) _notification(data, q),
        ],
        hint: bi(
          'A saved draft reserves the request. You still need to submit it for approval.',
          'حفظ المسودة يحجز الطلب. يلزم الإرسال للاعتماد بشكل منفصل.',
        ),
      ),
    ];
  }

  Widget _notification(RepairBook data, Data q) {
    final r = data.byId[q['repair_id']]!;
    final vendor = suppliers
        .where((s) => s['id'] == q['supplier_id'])
        .firstOrNull;
    final linked = invoices.where((i) => i['id'] == q['linked']).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          _repairBadge(data.tag(q)),
          Text(
            '${r["unit"]} · ${q["ref"]} · ${vendor?["profile"]["name"] ?? "—"} · ${q["description"]}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            '${q["invoice_number"] ?? "—"} · ${q["invoice_date"] ?? "—"} · ${q["amount"] == null ? "—" : _apMoney(q["amount"])} $currency',
          ),
          _wrap([
            _link(
              q['filename'],
              () => _run(() => _downloadRepair(widget.request, q)),
            ),
            if (linked != null)
              _link(
                '${linked["body"]["number"]} · ${ui(_status(linked))}',
                () => _open(linked),
              )
            else if (q['linked'] != null)
              _link(
                bi('Refresh invoice list', 'تحديث قائمة الفواتير'),
                () => _run(_load),
              )
            else if (vendor?['profile']['active'] == true) ...[
              FilledButton(
                onPressed: () => _fromNotice(data, q, vendor!),
                child: Text(bi('Create draft invoice', 'إنشاء مسودة فاتورة')),
              ),
              _link(
                bi('Link to existing draft', 'ربط بمسودة قائمة'),
                () => _linkDraft(data, q),
              ),
            ] else
              Text(bi('Review the supplier status.', 'راجع حالة المورد.')),
          ]),
        ],
      ),
    );
  }

  void _fromNotice(RepairBook data, Data q, Data vendor) {
    final r = data.byId[q['repair_id']]!;
    final no = q['invoice_number'] ?? '';
    final existing = invoices
        .where(
          (i) =>
              i['supplier_id'] == vendor['id'] &&
              i['body']['number'].toString().trim().toLowerCase() ==
                  no.toString().toLowerCase(),
        )
        .firstOrNull;
    if (existing != null) {
      _updateInvoice(
        () => error = bi(
          'This invoice number exists. Link to the existing draft or review the saved invoice.',
          'رقم الفاتورة موجود. اربط بالمسودة القائمة أو راجع الفاتورة المحفوظة.',
        ),
      );
      return;
    }
    _invoice();
    body.addAll({
      'unit': r['unit'],
      'number': no,
      'description': q['description'],
      'invoiceDay': q['invoice_date'] ?? body['invoiceDay'],
      'total': q['amount'] == null ? '' : amount(q['amount']),
    });
    _selectSupplier(vendor);
    lines = [
      _Distribution(
        _defaults(),
        repair: data.tag(q),
        net: body['total'],
        note: q['description'],
      ),
    ];
  }

  Future<void> _linkDraft(RepairBook data, Data q) async {
    final r = data.byId[q['repair_id']]!;
    final choices = <(Data, int)>[];
    for (final i in invoices) {
      final b = i['body'];
      if (i['state'] != 'draft' ||
          i['supplier_id'] != q['supplier_id'] ||
          b['unit'] != r['unit'] ||
          (q['invoice_number'] != null &&
              q['invoice_number'].toLowerCase() !=
                  b['number'].trim().toLowerCase()) ||
          (q['invoice_date'] != null && q['invoice_date'] != b['invoiceDay']))
        continue;
      for (final (n, l) in (b['lines'] as List).indexed) {
        if (l['repair'] == null) choices.add((i, n));
      }
    }
    if (choices.isEmpty) {
      _updateInvoice(
        () => error = bi(
          'No matching draft line. Check the supplier, business unit, number and invoice date.',
          'لا يوجد سطر مسودة مطابق. راجع المورد ووحدة الأعمال ورقم الفاتورة وتاريخها.',
        ),
      );
      return;
    }
    await _choose(
      bi('Choose a draft line', 'اختر سطر المسودة'),
      {
        for (final (n, (i, k)) in choices.indexed)
          '${n + 1}': [
            '${i["body"]["number"]} · #${k + 1} · ${_apMoney(i["body"]["lines"][k]["net"])} $currency',
          ],
      },
      '',
      (s) {
        final (i, k) = choices[int.parse(s) - 1];
        _invoice(i);
        lines[k].repair = data.tag(q);
      },
    );
  }

  Widget _repairLine(_Distribution item, int index) {
    final t = item.repair;
    final q = repairInbox?.jobById[t?['requestId']];
    return _wrap([
      if (t != null) ...[
        _repairBadge(t),
        if (q != null) Text('${q['ref']} · ${q['description']}'),
        if (q?['filename'] != null)
          _link(
            q!['filename'],
            () => _run(() => _downloadRepair(widget.request, q)),
          ),
        if (!item.matched && _editing)
          Text(
            bi(
              'Choose the repair expense account.',
              'اختر حساب مصروف الإصلاح.',
            ),
          ),
        if (item.matched)
          Text(bi('Receipt accrual · locked', 'استحقاق الاستلام · مقفل')),
      ],
      if (_editing) ...[
        if (t == null)
          _link(
            bi('Link repair or receipt', 'ربط إصلاح أو استلام'),
            () => _pickRepair(item, index),
          )
        else
          _link(
            bi('Unlink repair', 'فك ربط الإصلاح'),
            () => _updateInvoice(() {
              if (item.matched) item.codes = _defaults();
              item.repair = null;
            }),
          ),
        if (lines.length < 60 && !item.matched)
          _link(
            bi('Split amount', 'تقسيم المبلغ'),
            () => _splitLine(item, index),
          ),
      ],
    ]);
  }

  Future<void> _pickRepair(_Distribution item, int index) async {
    if (supplier == null || body['unit'] == '') {
      _updateInvoice(
        () => error = bi(
          'Select a supplier and business unit first.',
          'اختر المورد ووحدة الأعمال أولاً.',
        ),
      );
      return;
    }
    await _run(() => _loadInbox(explicit: true));
    if (!mounted || repairInbox == null || error.isNotEmpty) return;
    final options = repairInbox!.candidates(
      supplier!['id'],
      body['unit'],
      invoice: current?['id'],
    );
    final labels = <String, List<String>>{};
    for (final (i, o) in options.indexed) {
      final tag = o['tag'], q = o['job'], rc = o['receipt'];
      final others = lines.where(
        (l) =>
            l != item &&
            l.repair?['requestId'] == tag['requestId'] &&
            l.repair?['receiptId'] == tag['receiptId'],
      );
      if (rc == null && others.isNotEmpty) continue;
      if (rc != null) {
        var left = BigInt.parse(o['remaining']);
        for (final l in others) {
          try {
            left -= minor(l.net, scale);
          } on FormatException {
            left = BigInt.zero;
          }
        }
        if (left <= BigInt.zero) continue;
        o['remaining'] = left.toString();
      }
      final route = rc == null
          ? '${opLabel("repair_send")} · ${q["invoice_number"] ?? q["ref"]}'
          : 'PO ${rc['po']} · ${rc['ref']}';
      labels['${i + 1}'] = [
        'R-${tag["repairId"]} · ${tag["vehicle"]} · $route · ${q["description"]} · ${o["remaining"] == null ? "—" : _apMoney(o["remaining"])} $currency',
      ];
    }
    if (labels.isEmpty) {
      _updateInvoice(
        () => error = bi(
          'No open direct requests or posted receipts for this supplier and unit. Check AP recipients and available amounts.',
          'لا توجد طلبات مباشرة أو استلامات مرحّلة متاحة للمورد والوحدة. راجع المستلمين والمبالغ المتبقية.',
        ),
      );
      return;
    }
    await _choose(
      bi('Repair · Source · Remaining net', 'الإصلاح · المصدر · الصافي المتاح'),
      labels,
      '',
      (k) {
        final o = options[int.parse(k) - 1];
        final receipt = o['receipt'];
        lines[index] = _Distribution(
          receipt == null ? item.codes : List<String>.from(receipt['accrual']),
          net: item.net.isEmpty && o['remaining'] != null
              ? amount(o['remaining'])
              : item.net,
          note: item.note.isEmpty ? o['job']['description'] : item.note,
          rate: item.rate,
          repair: o['tag'],
        );
        error = '';
      },
    );
  }

  Future<void> _splitLine(_Distribution item, int index) async {
    var value = '', issue = '';
    final result = await showWorkspaceDialog<BigInt>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          title: PopupHeading(
            title: bi('Split amount', 'تقسيم المبلغ'),
            onClose: () => Navigator.pop(ctx),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bi(
                    'The remainder stays on this line. Link each share to its own repair request and review tax rounding.',
                    'يبقى الفرق على السطر الحالي. اربط كل جزء بطلب الإصلاح وراجع تقريب الضريبة.',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: bi('New line net', 'صافي السطر الجديد'),
                    errorText: issue.isEmpty ? null : issue,
                  ),
                  onChanged: (s) => value = s,
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () {
                try {
                  final part = minor(value, scale);
                  if (part > BigInt.zero && part < minor(item.net, scale)) {
                    Navigator.pop(ctx, part);
                    return;
                  }
                } on FormatException {
                  /* Show the bounded amount message. */
                }
                change(
                  () => issue = bi(
                    'Enter less than the line net.',
                    'أدخل مبلغاً أقل من صافي السطر.',
                  ),
                );
              },
              child: Text(bi('Split', 'تقسيم')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    _updateInvoice(() {
      lines[index] = _Distribution(
        [...item.codes],
        rate: item.rate,
        note: item.note,
        repair: item.repair,
        net: amount(minor(item.net, scale) - result),
      );
      lines.insert(
        index + 1,
        _Distribution(
          [...item.codes],
          rate: item.rate,
          note: item.note,
          net: amount(result),
        ),
      );
    });
  }
}
