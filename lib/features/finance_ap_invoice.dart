part of 'finance.dart';

enum _AfterSave { edit, close, review }

extension _ApInvoice on _PayablesState {
  bool get _editing => view == _ApView.invoice;
  Data get _bill => _editing ? body : current!['body'];
  Data? get _vendor => _editing
      ? supplier
      : suppliers.where((s) => s['id'] == current!['supplier_id']).firstOrNull;
  bool get _supplierChanged =>
      current != null && current!['supplier_version'] != _vendor?['version'];

  String _apMoney(Object n) => GroupedAmount.display(amount(n));
  String _segment(int index, String code) =>
      widget.setup['values']['$index'][code]?[0] ?? '—';

  void _saveAs(_AfterSave after) => _run(
    () => _change('ap_invoice_save', fields: _invoicePayload(), after: after),
  );

  Future<void> _transition(String name, String action, String message) async {
    if (await widget.confirm(name, message, 'تأكيد') && mounted) {
      await _run(() => _change(action));
    }
  }

  void _submit() => _transition(
    'إرسال للاعتماد',
    'ap_submit',
    'ستتوقف إمكانية التعديل لحين إعادة الفاتورة إلى المسودات.',
  );
  void _approve() => _transition(
    'اعتماد الفاتورة',
    'ap_approve',
    'سيتم تثبيت الفاتورة وإنشاء مسودة قيد مرتبطة بها دون ترحيل نهائي.',
  );
  void _returnDraft() =>
      _transition('إعادة للتعديل', 'ap_return', 'إعادة الفاتورة إلى المسودات؟');

  Widget _invoiceToolbar() => LayoutBuilder(
    builder: (ctx, c) {
      final compact = c.maxWidth < MediaQuery.textScalerOf(ctx).scale(1000);
      final row = current;
      final number = row?['body']['number'] ?? '';
      final draft = row?['state'] == 'draft';
      final matched = row?['body']?['stockReceipt'] != null;
      final submitted = row?['state'] == 'submitted';
      final canSave = _editing && active.isNotEmpty;
      final title = _editing
          ? (row == null ? 'إنشاء فاتورة' : 'تعديل الفاتورة')
          : 'تفاصيل الفاتورة';
      final review = bi('Save and review', 'حفظ ومراجعة');
      final close = bi('Save and Close', 'حفظ وإغلاق');
      final accounting = row?['journal_id'] == null
          ? ui('معاينة القيد')
          : bi('View Accounting', 'عرض القيود المحاسبية');
      Widget option(String name, IconData icon, VoidCallback? action) =>
          MenuItemButton(
            leadingIcon: Icon(icon, size: 19),
            onPressed: action,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(110, c.maxWidth - 100),
              ),
              child: Text(ui(name)),
            ),
          );
      final actions = MenuAnchor(
        menuChildren: [
          if (_editing) ...[
            option(
              bi('Check invoice', 'فحص الفاتورة'),
              Icons.fact_check_outlined,
              canSave
                  ? () => _run(() async {
                      _invoicePayload();
                      showFeedback(
                        context,
                        bi(
                          'Invoice entries and totals checked. Nothing was saved.',
                          'تم فحص بيانات الفاتورة والإجماليات دون حفظ.',
                        ),
                      );
                    })
                  : null,
            ),
            option(
              review,
              Icons.preview_outlined,
              canSave ? () => _saveAs(_AfterSave.review) : null,
            ),
            if (compact) ...[
              option(
                close,
                Icons.save_alt,
                canSave ? () => _saveAs(_AfterSave.close) : null,
              ),
              option('إلغاء', Icons.close, _back),
            ],
          ] else ...[
            if (compact && draft && !matched)
              option(
                'تعديل الفاتورة',
                Icons.edit_outlined,
                () => _invoice(row),
              ),
            if (compact && draft && !_supplierChanged)
              option('إرسال للاعتماد', Icons.send_outlined, _submit),
            if (submitted && widget.admin) ...[
              if (compact && !_supplierChanged)
                option('اعتماد الفاتورة', Icons.check, _approve),
              option('إعادة للتعديل', Icons.undo, _returnDraft),
            ],
            option(
              accounting,
              Icons.menu_book_outlined,
              () => _invoiceDialog(journal: true),
            ),
            if (row?['journal_id'] != null)
              option(
                'فتح القيد المرتبط',
                Icons.open_in_new,
                () => widget.reviewJournal(row!['journal_id']),
              ),
          ],
          option(
            bi('Distributions', 'التوزيعات'),
            Icons.account_tree_outlined,
            _invoiceDialog,
          ),
        ],
        builder: (_, menu, _) => OutlinedButton(
          key: const ValueKey('ap-invoice-actions'),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          child: compact
              ? Tooltip(
                  message: bi('Invoice Actions', 'إجراءات الفاتورة'),
                  child: const Icon(Icons.more_vert),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(bi('Invoice Actions', 'إجراءات الفاتورة')),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
        ),
      );
      final status = ui(row == null ? 'مسودة' : _status(row));
      return Row(
        textDirection: TextDirection.ltr,
        children: [
          IconButton.outlined(
            tooltip: ui('رجوع'),
            onPressed: _back,
            icon: const Icon(Icons.arrow_back, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                ui(title),
                if (number != '') '\u2066$number\u2069',
              ].join('  ·  '),
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: financeOliveDark,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!compact) ...[
            Container(
              decoration: BoxDecoration(
                color: financeSelection,
                borderRadius: BorderRadius.circular(6),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                status,
                style: const TextStyle(
                  color: financeOliveDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 14),
          ],
          actions,
          if (_editing) ...[
            const SizedBox(width: 6),
            if (compact)
              IconButton.filled(
                key: const ValueKey('ap-save'),
                tooltip: ui('حفظ مسودة الفاتورة'),
                onPressed: canSave ? () => _saveAs(_AfterSave.edit) : null,
                icon: const Icon(Icons.save_outlined),
              )
            else ...[
              FilledButton(
                key: const ValueKey('ap-save'),
                onPressed: canSave ? () => _saveAs(_AfterSave.edit) : null,
                child: Text(bi('Save', 'حفظ')),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: canSave ? () => _saveAs(_AfterSave.close) : null,
                child: Text(close),
              ),
              const SizedBox(width: 6),
              _link('إلغاء', _back),
            ],
          ] else if (!compact) ...[
            if (draft) ...[
              const SizedBox(width: 6),
              if (!matched) _link('تعديل الفاتورة', () => _invoice(row)),
              if (!_supplierChanged) ...[
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: _submit,
                  child: Text(ui('إرسال للاعتماد')),
                ),
              ],
            ] else if (submitted && widget.admin && !_supplierChanged) ...[
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _approve,
                child: Text(ui('اعتماد الفاتورة')),
              ),
            ] else if (row?['journal_id'] != null) ...[
              const SizedBox(width: 6),
              _link(
                'فتح القيد المرتبط',
                () => widget.reviewJournal(row!['journal_id']),
              ),
            ],
          ],
        ],
      );
    },
  );

  Widget _grid(List<Widget> fields, {int columns = 3, double minimum = 280}) =>
      LayoutBuilder(
        builder: (ctx, c) {
          final count =
              ((c.maxWidth + 16) /
                      (MediaQuery.textScalerOf(ctx).scale(minimum) + 16))
                  .floor()
                  .clamp(1, columns);
          return Wrap(
            spacing: 16,
            runSpacing: 13,
            children: [
              for (final f in fields)
                SizedBox(
                  width: (c.maxWidth - 16 * (count - 1)) / count,
                  child: f,
                ),
            ],
          );
        },
      );

  Widget _numberField(
    String label,
    String value,
    ValueChanged<String> change, {
    bool cell = false,
    bool rate = false,
  }) => Semantics(
    label: cell ? ui(label) : null,
    child: TextFormField(
      key: ValueKey(label),
      initialValue: rate ? value : GroupedAmount.display(value),
      textDirection: TextDirection.ltr,
      textAlign: cell ? TextAlign.right : TextAlign.start,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: rate ? null : const [GroupedAmount()],
      decoration: InputDecoration(
        counterText: '',
        labelText: cell
            ? null
            : label == 'الإجمالي شامل الضريبة ($currency)'
            ? bi('Total including tax ($currency)', label)
            : ui(label),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        isDense: cell,
        contentPadding: cell
            ? const EdgeInsets.symmetric(horizontal: 9, vertical: 13)
            : null,
      ),
      onChanged: (v) =>
          _updateInvoice(() => change(rate ? v : GroupedAmount.raw(v))),
    ),
  );

  Widget _headerFields() {
    final b = _bill;
    final p = _vendor?['profile'];
    final unit = b['unit'];
    final company = widget.setup['units'][unit]?[1];
    final details = _editing || !_supplierChanged;
    final info = [
      if (_editing) ...[
        _picker(
          'المورد',
          {
            for (final s in active)
              s['profile']['code']: [s['profile']['name']],
          },
          p?['code'] ?? '',
          (v) => _selectSupplier(
            active.firstWhere((s) => s['profile']['code'] == v),
          ),
        ),
        _text('رقم الفاتورة', b['number'], (s) => b['number'] = s, max: 60),
        _date('تاريخ الفاتورة', 'invoiceDay'),
        if (p != null)
          _filter('موقع المورد', b['site'], {
            for (final s in p['sites']) s['name']: s['name'],
          }, (v) => _updateInvoice(() => b['site'] = v))
        else
          RecordValue(label: 'موقع المورد', value: ui('اختر المورد')),
        if (b['usd'] == null)
          _numberField(
            'الإجمالي شامل الضريبة ($currency)',
            b['total'],
            (s) => b['total'] = s,
          )
        else
          RecordValue(
            label: bi(
              'Total including tax (EGP)',
              'الإجمالي شامل الضريبة (EGP)',
            ),
            value: b['total'] == '' ? '—' : GroupedAmount.display(b['total']),
            identifier: true,
          ),
        _date('تاريخ القيد', 'day'),
        _picker('وحدة الأعمال', units, unit, (v) {
          b['unit'] = v;
          for (final l in lines) {
            l.codes[0] = units[v][1];
          }
        }),
        _text(
          'وصف الفاتورة',
          b['description'],
          (s) => b['description'] = s,
          max: 400,
        ),
        _date('الاستحقاق', 'due'),
        _text(
          'مرجع أمر الشراء (اختياري)',
          b['po'] ?? '',
          (s) => b['po'] = s,
          max: 60,
        ),
      ] else ...[
        RecordValue(label: 'المورد', value: current!['accounting']['party']),
        RecordValue(
          label: 'رقم الفاتورة',
          value: b['number'],
          identifier: true,
          selectable: true,
        ),
        RecordValue(
          label: 'تاريخ الفاتورة',
          value: b['invoiceDay'],
          identifier: true,
        ),
        RecordValue(label: 'موقع المورد', value: b['site']),
        RecordValue(
          label: 'الإجمالي ($currency)',
          value: _apMoney(b['total']),
          identifier: true,
        ),
        RecordValue(label: 'تاريخ القيد', value: b['day'], identifier: true),
        RecordValue(
          label: 'وحدة الأعمال',
          value: '$unit · ${widget.setup['units'][unit]?[0] ?? '—'}',
        ),
        RecordValue(label: 'وصف الفاتورة', value: b['description']),
        if (b['stockReceipt'] != null)
          RecordValue(
            label: bi('Inventory receipt', 'استلام مخزني'),
            value:
                '#${b["stockReceipt"]} · ${bi("Matched · amounts locked", "مطابق · المبالغ محمية")}',
          ),
        RecordValue(label: 'الاستحقاق', value: b['due'], identifier: true),
        RecordValue(
          label: 'مرجع أمر الشراء',
          value: (b['po'] ?? '') == '' ? '—' : b['po'],
          identifier: true,
        ),
      ],
      if (details && p != null)
        RecordValue(
          label: bi('Payment terms', 'شروط السداد'),
          value: bi('Net ${p['terms']} days', 'خلال ${p['terms']} يوم'),
        ),
      if (!_editing)
        RecordValue(label: 'حالة القيد', value: ui(_ledgerStatus(current!))),
      if (showExtra) ...[
        if (p != null)
          RecordValue(
            label: bi('Supplier number', 'رقم المورد'),
            value: p['code'],
            identifier: true,
          ),
        RecordValue(
          label: bi('Legal entity', 'الكيان القانوني'),
          value: company == null ? '—' : _segment(0, company),
        ),
        RecordValue(
          label: bi('Ledger', 'دفتر الأستاذ'),
          value: widget.setup['ledger']['name'],
        ),
        if (details && p != null) ...[
          RecordValue(
            label: 'حساب الالتزام',
            value: p['liability'],
            identifier: true,
          ),
          RecordValue(
            label: bi('Payment method', 'طريقة السداد'),
            value: ui(_methods[p['method']] ?? '—'),
          ),
        ],
        RecordValue(
          label: bi('Status', 'الحالة'),
          value: ui(current == null ? 'مسودة' : _status(current!)),
        ),
      ],
    ];
    return _grid(info);
  }

  // Use exactly the saved line distributions when reviewing a document.
  List<_Distribution> get _items => _editing
      ? lines
      : [
          for (final item in _bill['lines'])
            _Distribution(
              List<String>.from(item['codes']),
              net: amount(item['net']),
              rate: money(item['rate'], 2),
              note: item['note'],
              repair: item['repair'],
            ),
        ];

  Future<void> _pickDistribution(int i, _Distribution line) async {
    final codes = await _selectAccount(
      i,
      line.codes,
      values,
      _defaults,
      allowFullCode: true,
    );
    if (mounted && codes != null) _updateInvoice(() => line.codes = codes);
  }

  Widget _lineTools(int i, _Distribution item) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.outlined(
        tooltip: ui('نسخ السطر'),
        icon: const Icon(Icons.copy_outlined, size: 18),
        onPressed: lines.length == 60
            ? null
            : () => _updateInvoice(
                () => lines.insert(
                  i + 1,
                  _Distribution(
                    [...item.codes],
                    net: item.net,
                    rate: item.rate,
                    note: item.note,
                  ),
                ),
              ),
      ),
      IconButton.outlined(
        tooltip: ui('حذف السطر'),
        icon: const Icon(Icons.delete_outline, size: 19),
        onPressed: lines.length == 1
            ? null
            : () => _updateInvoice(() => lines.removeAt(i)),
      ),
    ],
  );

  Widget _accountCell(int i, _Distribution item) {
    final code = item.codes[2];
    final label = code.isEmpty
        ? Text(ui('اختيار الحساب'))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _segment(2, code),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                item.codes.join('-'),
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: mutedInk, fontSize: 13),
              ),
            ],
          );
    if (!_editing || item.matched) return label;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      ),
      onPressed: body['unit'] == '' ? null : () => _pickDistribution(i, item),
      icon: const Icon(Icons.manage_search, size: 19),
      label: label,
    );
  }

  Widget _projectCell(_Distribution item) {
    final project = item.codes[4];
    final label = project == ''
        ? ui('اختر')
        : '$project · ${_segment(4, project)}';
    if (!_editing || item.matched) return Text(label);
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      ),
      onPressed: () => _choose(
        segmentLabels[4],
        values(4),
        project,
        (code) => item.codes[4] = code,
      ),
      child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _lineGrid(List<_Distribution> items) => LayoutBuilder(
    builder: (ctx, c) {
      final wide = c.maxWidth >= MediaQuery.textScalerOf(ctx).scale(1000);
      final labels = [
        'المبلغ قبل الضريبة',
        'بيان السطر',
        'الحساب',
        bi('Project', 'المشروع'),
        'ضريبة %',
      ];
      Widget row(Widget index, List<Widget> cells, Widget tools) => Row(
        children: [
          SizedBox(width: 38, child: index),
          for (final (i, flex) in const [15, 21, 30, 17, 10].indexed)
            Expanded(
              flex: flex,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: cells[i],
              ),
            ),
          if (_editing) SizedBox(width: 100, child: tools),
        ],
      );
      Widget heading(String s) => Text(
        ui(s),
        style: const TextStyle(
          color: financeOliveDark,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      );
      Widget lineRow(int i, _Distribution item) {
        final index = heading('${i + 1}');
        final actions = _editing
            ? _lineTools(i, item)
            : const SizedBox.shrink();
        final fields = [
          if (_editing)
            _numberField(labels[0], item.net, (v) => item.net = v, cell: wide)
          else
            Text(
              GroupedAmount.display(item.net),
              textDirection: TextDirection.ltr,
            ),
          if (_editing)
            TextFormField(
              key: ValueKey(labels[1]),
              initialValue: item.note,
              maxLength: 250,
              decoration: InputDecoration(
                counterText: '',
                labelText: wide ? null : ui(labels[1]),
                isDense: wide,
                hintText: wide ? ui(labels[1]) : null,
                floatingLabelBehavior: FloatingLabelBehavior.always,
              ),
              onChanged: (v) => item.note = v,
            )
          else
            Text(item.note.isEmpty ? '—' : item.note),
          _accountCell(i, item),
          _projectCell(item),
          if (_editing)
            _numberField(
              labels[4],
              item.rate,
              (v) => item.rate = v,
              cell: wide,
              rate: true,
            )
          else
            Text('${item.rate}%', textDirection: TextDirection.ltr),
        ];
        return DecoratedBox(
          key: ObjectKey(item),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: hairline)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                wide
                    ? row(index, fields, actions)
                    : Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [index, actions],
                          ),
                          const SizedBox(height: 8),
                          _grid(
                            [
                              for (final (i, cell) in fields.indexed)
                                if (!_editing || i == 2 || i == 3)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      heading(labels[i]),
                                      const SizedBox(height: 5),
                                      cell,
                                    ],
                                  )
                                else
                                  cell,
                            ],
                            columns: 2,
                            minimum: 220,
                          ),
                        ],
                      ),
                if (_editing || item.repair != null) _repairLine(item, i),
              ],
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              color: financeSoft,
              child: row(
                heading('#'),
                labels.map(heading).toList(),
                const SizedBox.shrink(),
              ),
            ),
          for (final (i, item) in items.indexed) lineRow(i, item),
        ],
      );
    },
  );

  Widget _taxesAndTotals(List<_Distribution> items) {
    final b = _bill;
    final taxable = items.any((l) => western(l.rate).contains(RegExp('[1-9]')));
    final byRate = <BigInt, ({BigInt net, BigInt tax})>{};
    var net = BigInt.zero, tax = BigInt.zero, gross = BigInt.zero;
    String? warning;
    try {
      for (final item in items) {
        final rate = item.basis;
        if (rate > BigInt.from(10000)) {
          throw FormatException(_messages['invalid_tax']!);
        }
        final base = minor(item.net, scale);
        final part = item.tax(scale);
        final prev = byRate[rate];
        byRate[rate] = (
          net: (prev?.net ?? BigInt.zero) + base,
          tax: (prev?.tax ?? BigInt.zero) + part,
        );
        net += base;
        tax += part;
      }
      gross = _editing ? minor(b['total'], scale) : BigInt.parse(b['total']);
    } on FormatException catch (e) {
      warning = e.message;
    }
    final diff = gross - net - tax;
    final balanced = diff == BigInt.zero && gross > BigInt.zero;
    Widget number(BigInt n) =>
        Text(_apMoney(n), textDirection: TextDirection.ltr);
    Widget value(String label, BigInt n) =>
        RecordValue(label: label, value: _apMoney(n), identifier: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(bi('Taxes', 'الضرائب'), [
          if (taxable) ...[
            if (_editing)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _picker(
                  'حساب الضريبة',
                  {
                    for (final e in values(2).entries)
                      if (e.key != supplier?['profile']['liability'])
                        e.key: e.value,
                  },
                  b['taxAccount'],
                  (v) => b['taxAccount'] = v,
                  width: 385,
                ),
              )
            else
              RecordValue(
                label: 'حساب الضريبة',
                value: "${b['taxAccount']} · ${_segment(2, b['taxAccount'])}",
              ),
            const SizedBox(height: 10),
          ],
          if (warning == null)
            _table(
              [
                'ضريبة %',
                'قبل الضريبة',
                'الضريبة',
                bi('Total including tax', 'الإجمالي شامل الضريبة'),
              ],
              [
                for (final e in byRate.entries)
                  [
                    Text(
                      '${money(e.key, 2)}%',
                      textDirection: TextDirection.ltr,
                    ),
                    number(e.value.net),
                    number(e.value.tax),
                    number(e.value.net + e.value.tax),
                  ],
              ],
            )
          else
            Text(ui(warning), style: const TextStyle(color: _financeError)),
        ]),
        _panel(
          bi('Totals', 'الإجماليات'),
          [
            if (warning == null)
              _grid(
                [
                  value('قبل الضريبة', net),
                  value('الضريبة', tax),
                  value('الإجمالي المحسوب', net + tax),
                  value(bi('Invoice amount', 'مبلغ الفاتورة'), gross),
                  value('الفرق المطلق', diff.abs()),
                ],
                columns: 5,
                minimum: 155,
              )
            else
              const Text('—'),
          ],
          tools: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                currency,
                style: const TextStyle(color: mutedInk, fontSize: 14),
              ),
              if (warning == null &&
                  (gross != BigInt.zero || net != BigInt.zero)) ...[
                Icon(
                  balanced
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_rounded,
                  size: 19,
                  color: balanced ? financeOlive : _financeWarning,
                ),
                Text(
                  balanced
                      ? bi('Balanced', 'متطابقة')
                      : bi('Check amounts', 'راجع المبالغ'),
                  style: TextStyle(
                    color: balanced ? financeOliveDark : _financeWarning,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _invoiceSections() {
    final items = _items;
    final needsSupplier = _editing && active.isEmpty;
    return [
      if (needsSupplier) ...[
        _wrap([
          Text(
            ui('أضف مورداً نشطاً أو فعّل مورداً مسجلاً لبدء إدخال الفاتورة.'),
          ),
          _link('إنشاء مورد', () => _supplier()),
          _link('إدارة الموردين', () => _go(_ApView.suppliers)),
        ]),
        const SizedBox(height: 14),
      ],
      if (_supplierChanged && current!['state'] != 'approved')
        Text(
          ui(
            _editing
                ? 'راجع الموقع والاستحقاق وحساب الالتزام بعد تغيير بيانات المورد.'
                : _messages['supplier_changed']!,
          ),
          style: const TextStyle(color: _financeWarning),
        ),
      if (!_editing && current!['state'] == 'submitted' && !widget.admin)
        Text(ui('بانتظار اعتماد المسؤول')),
      if (!_editing && current!['journal_id'] != null)
        Text(
          '${ui('قيد')} ${current!['journal_id']}  ·  ${ui(_ledgerStatus(current!))}',
          style: const TextStyle(color: mutedInk),
        ),
      _panel(
        bi('Invoice Header', 'بيانات الفاتورة'),
        [_headerFields()],
        tools: _link(
          showExtra
              ? bi('Show less', 'عرض أقل')
              : bi('Show more', 'عرض المزيد'),
          () => _updateInvoice(() => showExtra = !showExtra),
        ),
      ),
      if (currency == 'EGP' && !needsSupplier) ...[
        if (_editing)
          _fxInvoiceInput()
        else if (current!['journal_status'] == 'final')
          ApFxSettlement(
            key: ValueKey(current!['id']),
            invoice: current!,
            setup: widget.setup,
            request: widget.request,
            review: widget.reviewJournal,
            confirm: widget.confirm,
          )
        else if (_bill['usd'] != null)
          _panel(bi('USD invoice', 'فاتورة بالدولار'), _fxBasisInfo(_bill)),
      ],
      if (!needsSupplier) ...[
        _panel(
          _linesTitle,
          [_lineGrid(items)],
          tools: _wrap([
            if (_editing && items.length < 60)
              OutlinedButton.icon(
                onPressed: () =>
                    _updateInvoice(() => lines.add(_Distribution(_defaults()))),
                icon: const Icon(Icons.add, size: 18),
                label: Text(ui('إضافة سطر')),
              ),
            _link(bi('Distributions', 'التوزيعات'), _invoiceDialog),
          ]),
        ),
        _taxesAndTotals(items),
      ],
    ];
  }

  Future<void> _invoiceDialog({bool journal = false}) async {
    final j = current?['accounting'];
    final title = journal
        ? (current?['journal_id'] == null
              ? ui('معاينة القيد')
              : '${ui('قيد')} ${current!['journal_id']} · ${ui(_ledgerStatus(current!))}')
        : bi('Distributions', 'التوزيعات');
    await showWorkspaceDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 640),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(title: title, onClose: () => Navigator.pop(ctx)),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (journal) ...[
                          _code(j['ref']),
                          const SizedBox(height: 10),
                          _table(
                            ['الحساب', 'المقاطع', 'مدين', 'دائن', 'البيان'],
                            [
                              for (final l in j['lines'])
                                [
                                  Text(_segment(2, l['codes'][2])),
                                  Text(
                                    l['codes'].join('-'),
                                    textDirection: TextDirection.ltr,
                                  ),
                                  Text(_apMoney(l['dr'])),
                                  Text(_apMoney(l['cr'])),
                                  Text(l['note']),
                                ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          _amounts(
                            total(j['lines'], 'dr'),
                            total(j['lines'], 'cr'),
                            scale,
                          ),
                          if (current!['journal_id'] == null)
                            Text(
                              ui(
                                'ينشئ الاعتماد مسودة قيد. الترحيل النهائي عملية منفصلة.',
                              ),
                            ),
                        ] else ...[
                          _table(
                            [
                              '#',
                              'المقاطع',
                              'الحساب',
                              bi('Cost center', 'مركز التكلفة'),
                              bi('Project', 'المشروع'),
                              'قبل الضريبة',
                            ],
                            [
                              for (final (i, l) in _items.indexed)
                                [
                                  Text('${i + 1}'),
                                  Text(
                                    l.codes
                                        .map(
                                          (code) => code.isEmpty ? '…' : code,
                                        )
                                        .join('-'),
                                    textDirection: TextDirection.ltr,
                                  ),
                                  for (final n in [2, 3, 4])
                                    Text(_segment(n, l.codes[n])),
                                  Text(
                                    GroupedAmount.display(l.net),
                                    textDirection: TextDirection.ltr,
                                  ),
                                ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            bi(
                              'To allocate a cost to a project task, select the project segment on the line. After approval, allocate the line in Projects → Costs and planning.',
                              'لتوزيع التكلفة على مهمة، اختر مقطع المشروع في السطر. بعد الاعتماد، وزّع السطر من المشاريع ثم التكاليف والتخطيط.',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
