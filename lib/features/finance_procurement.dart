part of 'finance.dart';

extension _Procurement on _OperationsState {
  bool get purchasing => _procurement.contains(view);

  String? get purchaseIssue {
    String value(String k) => fields[k]?.toString().trim() ?? '';
    if (value('code').isEmpty) return bi('Enter a reference.', 'أدخل المرجع.');
    if (form == 'order') {
      if (value('supplier').isEmpty)
        return bi(
          'Confirm the supplier on the order.',
          'حدد المورد في أمر الشراء.',
        );
      if (fields['offset'] == null)
        return bi(
          'Choose the receipt accrual account.',
          'اختر حساب استحقاق الاستلام.',
        );
      return null;
    }
    if (form == 'pr' &&
        value('type') == 'asset' &&
        fields['assetItem'] == null) {
      return bi(
        'Select an active item for the asset purchase.',
        'اختر صنفًا مفعّلًا لشراء الأصل.',
      );
    }
    if (form == 'pr' && value('description').isEmpty)
      return bi(
        'Describe the requested item or service.',
        'أدخل وصف الصنف أو الخدمة المطلوبة.',
      );
    final n = int.tryParse(western(value('units')));
    if (n == null || n < 1 || n > 999999)
      return bi(
        'Enter a whole quantity from 1 to 999,999.',
        'أدخل عدداً صحيحاً من 1 إلى 999,999.',
      );
    if (form == 'receive') {
      if (n > remainingUnits)
        return bi(
          'Only $remainingUnits units remain on this order.',
          'المتبقي من الأمر $remainingUnits وحدة فقط.',
        );
    } else if (form == 'pr') {
      if (fields['repairId'] != null && value('ref').isEmpty)
        return bi(
          'Enter the repair cost reference.',
          'أدخل مرجع تكلفة الإصلاح.',
        );
      if (purchaseAmount(fields) == null)
        return bi(
          'Enter a positive unit price in ${host.currency} with up to $scale decimal places.',
          'أدخل سعر الوحدة بعملة ${host.currency} بحد أقصى $scale منازل عشرية وبقيمة أكبر من صفر.',
        );
      if (value('type') == 'asset' && value('book').isEmpty)
        return bi('Select a corporate book.', 'اختر الدفتر المؤسسي.');
      if (value('unit').isEmpty)
        return bi('Select a business unit.', 'اختر وحدة الأعمال.');
      if (value('type') == 'service' && fields['expense'] == null)
        return bi(
          'Choose the service expense account.',
          'اختر حساب مصروف الخدمة.',
        );
    }
    return null;
  }

  int get remainingUnits {
    final b = selected!['body'];
    return int.parse(b['units']) - int.parse(b['receivedUnits']);
  }

  // Server prices are in minor units. Typed prices use the ledger precision.
  BigInt? purchaseAmount(Data b, {bool typed = true}) {
    try {
      final price = typed
          ? minor('${b['price'] ?? ''}', scale)
          : BigInt.parse('${b['price']}');
      final count = BigInt.parse(western('${b['units']}'));
      if (price <= BigInt.zero || count <= BigInt.zero) return null;
      return price * count;
    } on FormatException {
      return null;
    }
  }

  Future<void> chooseSupplier() async {
    final names = <String, List<String>>{};
    await run(() async {
      final list = await host.widget.request('ap_suppliers', {});
      if (!mounted) return;
      names.addAll(<String, List<String>>{
        for (final row in list)
          if (row['profile']['active'] == true)
            row['profile']['code']: [row['profile']['name']],
      });
      if (names.isEmpty)
        throw FormatException(
          bi(
            'No active suppliers. Enter the name directly.',
            'لا يوجد موردون نشطون. أدخل الاسم مباشرة.',
          ),
        );
    });
    if (!mounted || names.isEmpty || error.isNotEmpty) return;
    await _choose(bi('Active suppliers', 'الموردون النشطون'), names, '', (
      code,
    ) {
      fields['supplier'] = names[code]!.first;
      supplierRevision++;
    });
  }

  Widget supplierField() => _wrap([
    KeyedSubtree(
      key: ValueKey(supplierRevision),
      child: form == 'pr'
          ? field(
              'supplier',
              'Supplier (optional)',
              'المورد (اختياري)',
              width: 320,
            )
          : field('supplier', 'Supplier *', 'المورد *', width: 320),
    ),
    OutlinedButton.icon(
      onPressed: busy ? null : chooseSupplier,
      icon: const Icon(Icons.person_search_outlined),
      label: Text(bi('Find supplier', 'بحث عن مورد')),
    ),
  ]);

  void clearPurchaseItem() {
    if (fields['itemName'] != null &&
        fields['description'] == fields['itemName']) {
      fields.remove('description');
    }
    for (final key in ['assetItem', 'sku', 'itemName', 'itemUnit']) {
      fields.remove(key);
    }
  }

  Future<void> selectPurchaseItem() async {
    final book = fields['book'];
    final item = await showWorkspaceDialog<Data>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _InventoryPicker(
        title: bi('Select purchase item', 'اختيار صنف الشراء'),
        request: {'book': book},
        fetch: (query) async =>
            await host.widget.request('op_asset_items', query) as Data,
        field: 'items',
        label: (i) => '${i["code"]} · ${i["name"]} · ${i["uom"]}',
        emptyLabel: bi(
          'No matching active item. Check the book or add and activate the item in Inventory.',
          'لا يوجد صنف مفعّل مطابق. راجع الدفتر أو أضف الصنف وفعّله في المخزون.',
        ),
      ),
    );
    if (!mounted ||
        item == null ||
        form != 'pr' ||
        fields['book'] != book ||
        fields['type'] != 'asset')
      return;
    updateForm(() {
      clearPurchaseItem();
      fields.addAll({
        'assetItem': item['id'],
        'sku': item['code'],
        'itemName': item['name'],
        'itemUnit': item['uom'],
      });
      if ('${fields["description"] ?? ""}'.trim().isEmpty) {
        fields['description'] = item['name'];
      }
    });
  }

  Widget purchaseItem(Data b) => RecordValue(
    label: bi('Purchase item', 'صنف الشراء'),
    value: [
      b['sku'],
      b['itemName'],
      b['itemUnit'],
    ].whereType<String>().join(' · '),
  );

  List<Widget> purchaseFields(
    Widget code,
    Widget description,
    Widget qty,
    Widget unit,
    Widget when,
  ) {
    final asset = fields['type'] == 'asset';
    if (form == 'pr') {
      final total = purchaseAmount(fields);
      return [
        repairPicker(),
        _panel(
          bi('Purchase purpose', 'غرض الشراء'),
          [
            _wrap([
              choice(
                'type',
                'Line type',
                'نوع السطر',
                {
                  if (availableScopes.isNotEmpty && fields['repairId'] == null)
                    'asset': bi('Asset', 'أصل'),
                  'service': opLabel('service'),
                },
                change: (v) {
                  clearPurchaseItem();
                  resetAccounts();
                  if (v == 'asset') {
                    fields['unit'] = find(
                      'book',
                      fields['book'],
                    )?['body']['unit'];
                  }
                },
              ),
              if (asset) ...[
                choice(
                  'book',
                  'Corporate book',
                  'الدفتر المؤسسي',
                  {for (final r in availableScopes) r['code']: r['code']},
                  change: (v) {
                    clearPurchaseItem();
                    fields['unit'] = find('book', v)?['body']['unit'];
                  },
                ),
                RecordValue(
                  label: bi('Business unit', 'وحدة الأعمال'),
                  value: fields['unit'] ?? '—',
                ),
                OutlinedButton.icon(
                  key: const ValueKey('asset-pr-item'),
                  onPressed: busy || (fields['book'] ?? '') == ''
                      ? null
                      : selectPurchaseItem,
                  icon: const Icon(Icons.search),
                  label: Text(
                    fields['assetItem'] == null
                        ? bi('Select item *', 'اختر الصنف *')
                        : bi('Change item', 'تغيير الصنف'),
                  ),
                ),
                if (fields['assetItem'] != null) purchaseItem(fields),
              ],
            ]),
          ],
          hint: asset
              ? bi(
                  'Use an active inventory item. The receipt goes to Mass Additions after final accounting and transfer. Warehouse quantities stay unchanged.',
                  'اختر صنفًا مفعّلًا من المخزون. بعد الترحيل النهائي لقيد الاستلام، انقل الاستلام إلى الإضافات المجمعة. لا تتغير كميات المخزن.',
                )
              : availableScopes.isEmpty && fields['repairId'] == null
              ? bi(
                  'Activate a corporate book in Fixed Assets to request an asset.',
                  'فعّل دفترًا مؤسسيًا في الأصول الثابتة لطلب شراء أصل.',
                )
              : null,
        ),
        _panel(
          bi('Request details', 'تفاصيل الطلب'),
          [
            _wrap([
              code,
              KeyedSubtree(
                key: ValueKey(fields['assetItem']),
                child: description,
              ),
              field('project', 'Project', 'المشروع'),
            ]),
            const SizedBox(height: 14),
            supplierField(),
          ],
          hint: bi(
            'The buyer can confirm or change the supplier on the order.',
            'يمكن للمشتري تأكيد المورد أو تغييره عند إنشاء أمر الشراء.',
          ),
        ),
        _panel(bi('Quantity and price', 'الكمية والسعر'), [
          _wrap([
            qty,
            field('price', 'Unit price *', 'سعر الوحدة *', number: true),
            RecordValue(
              label: bi('Estimated total', 'الإجمالي التقديري'),
              value: total == null
                  ? '—'
                  : '${GroupedAmount.display(fmt(total))} ${host.currency}',
              identifier: true,
            ),
          ]),
        ]),
        if (!asset)
          _panel(bi('Accounting', 'المحاسبة'), [
            _wrap([
              if (fields['repairId'] == null)
                unit
              else
                RecordValue(label: fieldName('unit'), value: fields['unit']),
              account(
                'expense',
                'Service expense *',
                'مصروف الخدمة *',
                'Expense',
              ),
            ]),
          ]),
      ];
    }
    final b = selected!['body'];
    return [
      purchaseSource(selected!),
      if (form == 'order')
        _panel(bi('Order details', 'تفاصيل أمر الشراء'), [
          _wrap([
            code,
            account(
              'offset',
              'Receipt accrual *',
              'استحقاق الاستلام *',
              'Liability',
            ),
          ]),
          const SizedBox(height: 14),
          supplierField(),
        ])
      else
        _panel(
          bi('Receipt details', 'تفاصيل الاستلام'),
          [
            _wrap([
              code,
              when,
              field('invoice', 'Invoice number', 'رقم الفاتورة'),
              qty,
              RecordValue(
                label: bi('Remaining units', 'الوحدات المتبقية'),
                value: '$remainingUnits',
              ),
              RecordValue(
                label: bi('Receipt amount', 'مبلغ الاستلام'),
                value: GroupedAmount.display(
                  fmt(
                    purchaseAmount({
                      ...b,
                      'units': fields['units'],
                    }, typed: false),
                  ),
                ),
                identifier: true,
              ),
            ]),
          ],
          hint: bi(
            'Enter the units received now. Saving creates a draft receipt journal.',
            'أدخل الوحدات المستلمة الآن. ينشئ الحفظ مسودة قيد استلام.',
          ),
        ),
    ];
  }

  Widget purchaseSource(Data r) {
    final Data b = r['body'];
    return _panel(bi('Source details', 'تفاصيل المصدر'), [
      if (b['repair'] != null) _repairBadge(b['repair']),
      if (b['assetItem'] != null) purchaseItem(b),
      _wrap([
        for (final k in [
          'pr',
          'po',
          'receipt',
          'description',
          'supplier',
          'project',
          'invoice',
          'unit',
          'book',
          'units',
          'day',
        ])
          if (b[k] != null && b[k] != '')
            RecordValue(label: fieldName(k), value: '${b[k]}'),
        RecordValue(
          label: bi('Unit price', 'سعر الوحدة'),
          value: GroupedAmount.display(fmt(b['price'])),
          identifier: true,
        ),
        RecordValue(
          label: bi('Total', 'الإجمالي'),
          value:
              '${GroupedAmount.display(fmt(purchaseAmount(b, typed: false)))} ${host.currency}',
          identifier: true,
        ),
      ]),
    ]);
  }

  Widget purchaseAction(Data r) {
    final Data b = r['body'];
    if (b['type'] == 'stock' &&
        (r['state'] == 'open' ||
            (view == 'receipt' && r['journal_status'] == 'draft'))) {
      return button(
        bi('Open in inventory', 'فتح في المخزون'),
        () => host._inventory(_StockArea.mine, purchase: b, tab: 'purchases'),
      );
    }
    if (admin && r['state'] == 'open' && view != 'receipt') {
      return button(
        view == 'pr'
            ? bi('Create order', 'إنشاء أمر شراء')
            : opLabel('receive'),
        () => edit(view == 'pr' ? 'order' : 'receive', r),
      );
    }
    if (view != 'receipt') return Text(opLabel(r['state']));
    return _wrap([
      journal(r),
      if (admin && r['journal_status'] == 'draft') finalButton(r),
      if (admin &&
          r['state'] == 'received' &&
          b['type'] == 'asset' &&
          r['journal_status'] == 'final')
        button(
          opLabel('transferMass'),
          () => submit(
            'transfer',
            row: r,
            body: {},
            after: 'source',
            warning:
                '${r['code']} · ${b["book"]} · ${fmt(b["cost"])} ${host.currency}',
          ),
          primary: true,
        ),
    ]);
  }

  List<Widget> purchaseRegister(List<Data> results) {
    final details = results.where((r) => r['id'] == purchaseDetail).firstOrNull;
    final labels = [
      bi('Reference', 'المرجع'),
      bi('Description', 'الوصف'),
      view == 'pr'
          ? bi('Suggested supplier', 'المورد المقترح')
          : bi('Supplier', 'المورد'),
      view == 'order'
          ? bi('Received / ordered', 'المستلم / المطلوب')
          : bi('Units', 'الوحدات'),
      bi('Total', 'الإجمالي') + ' (${host.currency})',
      bi('Status', 'الحالة'),
      bi('Actions', 'الإجراءات'),
    ];
    List<Widget> cells(Data r) {
      final Data b = r['body'];
      return [
        _link(
          r['code'],
          () => updateForm(
            () => purchaseDetail = purchaseDetail == r['id'] ? null : r['id'],
          ),
        ),
        SizedBox(
          width: 195,
          child: Text(
            [
              if (b['assetItem'] != null) b['sku'],
              b['description'] ?? '—',
            ].join(' · '),
          ),
        ),
        SizedBox(width: 158, child: Text(b['supplier'] ?? '—')),
        Text(
          view == 'order'
              ? '${b['receivedUnits']} / ${b['units']}'
              : '${b['units']}',
          textDirection: TextDirection.ltr,
        ),
        Text(
          GroupedAmount.display(fmt(purchaseAmount(b, typed: false))),
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(opLabel(r['state'])),
        if (view != 'receipt' && (!admin || r['state'] != 'open'))
          const Text('—')
        else
          purchaseAction(r),
      ];
    }

    return [
      _wrap([
        for (final k in _procurement)
          ChoiceChip(
            label: Text(opLabel(k)),
            selected: k == view,
            onSelected: (_) {
              if (k != view) go(k);
            },
          ),
      ]),
      const SizedBox(height: 12),
      KeyedSubtree(
        key: ValueKey((view, scope)),
        child: _wrap([
          if (view == 'pr')
            button(
              bi('Create', 'إنشاء') + ' · ' + opLabel(view),
              () => edit('pr'),
              primary: true,
            ),
          if (view == 'pr')
            button(
              bi('Stock requisitions', 'طلبات شراء المخزون'),
              () => host._inventory(_StockArea.mine, tab: 'purchases'),
            ),
          _text(
            bi('Search all fields', 'بحث في كل الحقول'),
            query,
            (v) => updateForm(() => query = v),
            width: 260,
          ),
          _filter(
            bi('Status', 'الحالة'),
            queue,
            {
              '': bi('All', 'الكل'),
              for (final key
                  in (view == 'pr'
                      ? ['open', 'ordered']
                      : view == 'order'
                      ? ['open', 'received']
                      : ['received', 'transferred']))
                key: opLabel(key),
            },
            (v) => updateForm(() => queue = v),
            width: 180,
          ),
          button(
            showPurchaseFilters
                ? bi('Clear filters', 'مسح عوامل التصفية')
                : bi('More filters', 'عوامل تصفية إضافية'),
            () => updateForm(() {
              showPurchaseFilters = !showPurchaseFilters;
              filters.clear();
            }),
          ),
          if (view == 'receipt') link('source'),
        ]),
      ),
      if (showPurchaseFilters)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _wrap([
            for (final k in [
              'supplier',
              'project',
              if (view != 'pr') 'po',
              if (view == 'receipt') 'invoice',
            ])
              _text(
                fieldName(k),
                filters[k] ?? '',
                (v) => updateForm(() => filters[k] = v.trim()),
                width: 202,
              ),
          ]),
        ),
      if (view == 'receipt') ...[
        const SizedBox(height: 12),
        Text(
          bi(
            'Post receipt accounting in final mode, then transfer asset receipts to Mass Additions.',
            'رحّل قيود الاستلام نهائياً ثم انقل استلامات الأصول إلى الإضافات المجمعة.',
          ),
        ),
        _wrap(batchActions(results)),
      ],
      const SizedBox(height: 16),
      if (details != null) purchaseSource(details),
      if (results.isEmpty && query.isEmpty && queue.isEmpty && filters.isEmpty)
        Padding(
          padding: const EdgeInsets.all(22),
          child: Text(switch (view) {
            'pr' => bi(
              'No requisitions yet. Start by describing what you need.',
              'لا توجد طلبات شراء. ابدأ بوصف ما تحتاجه.',
            ),
            'order' => bi(
              'Orders start from an open purchase requisition.',
              'تبدأ أوامر الشراء من طلب شراء مفتوح.',
            ),
            _ => bi(
              'Receipts appear here when an order is received.',
              'تظهر هنا الاستلامات بعد استلام أمر الشراء.',
            ),
          }),
        )
      else
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 760 || results.isEmpty)
              return _table(labels, [
                for (final r in results.take(limit)) cells(r),
              ]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in results.take(limit))
                  _panel('${r['code']} · ${opLabel(r['state'])}', [
                    purchaseSource(r),
                    purchaseAction(r),
                  ]),
              ],
            );
          },
        ),
      if (results.length > limit)
        button(
          bi('Show more', 'عرض المزيد'),
          () => updateForm(() => limit += 40),
        ),
    ];
  }
}
