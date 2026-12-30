part of 'catalog_entry.dart';

/// All roles use the same register. The accounting projection and purchases
/// remain private to the roles that received them from the server.
extension _AssetRows on _CatalogRegisterState {
  bool get _showPrice => widget.details && (widget.manager || unified);

  Widget _assetColumns({
    required Widget name,
    required Widget identifiers,
    required Widget quantity,
    required Widget location,
    required Widget price,
    required Widget status,
    required Widget actions,
  }) => Row(
    spacing: 12,
    children: [
      Expanded(flex: 4, child: name),
      Expanded(flex: 4, child: identifiers),
      SizedBox(width: 64, child: quantity),
      Expanded(flex: 3, child: location),
      if (_showPrice) Expanded(flex: 4, child: price),
      SizedBox(width: unified ? 145 : 108, child: status),
      SizedBox(
        width: trash
            ? 128
            : widget.manager
            ? 326
            : 198,
        child: actions,
      ),
    ],
  );

  Widget assetHeader() => Container(
    color: financeSelection,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: DefaultTextStyle.merge(
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        color: financeOliveDark,
        fontSize: 14,
      ),
      child: _assetColumns(
        name: Text(bi('Asset', 'الأصل')),
        identifiers: Text(bi('Code / Barcode', 'الكود والباركود')),
        quantity: Text(bi('Qty', 'الكمية')),
        location: Text(bi('Location', 'الموقع')),
        price: Text(bi('Unit price', 'سعر الوحدة')),
        status: Text(bi('Status', 'الحالة')),
        actions: Text(bi('Actions', 'الإجراءات')),
      ),
    ),
  );

  Widget assetRecord(Data row, bool wide) {
    final p = row['payload'] as Data;
    final state = trash ? 'deleted' : row['status'] as String;
    final physical = row['financeOnly'] != true && row['readOnly'] != true;
    final canEdit =
        physical &&
        (!unified || widget.manager) &&
        (row['editable'] as bool? ??
            (state == 'pending' || state == 'rejected'));
    final canAccount =
        unified &&
        !trash &&
        (row['financeId'] != null ||
            row['direct'] == true && state == 'active');
    final code = (p['number'] ?? '').toString();
    final barcode = labelValue(p, true);
    final name = catalogName(p, true);
    final units = (row['quantity'] ?? p['units'] ?? '—').toString();
    final location = (p['location'] ?? '').toString();
    final lines = _showPrice
        ? (row['purchases'] as List? ?? const [])
              .cast<Data>()
              .where((l) => matchesPurchase(l, filters))
              .toList()
        : const <Data>[];
    final prices = {
      for (final line in lines)
        if ((line['price'] ?? '') != '')
          "${line['price']} ${line['currency'] ?? ''}".trim(),
    };
    final price = prices.isEmpty
        ? '—'
        : prices.length > 1
        ? bi('Various', 'أكثر من سعر')
        : prices.single;

    final title = OutlinedButton(
      key: ValueKey('asset-details-${row['id']}'),
      style: workspaceDataLinkStyle(context).copyWith(
        alignment: AlignmentDirectional.centerStart,
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      onPressed: () => _details(row, physical, lines),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name.isEmpty ? bi('Asset details', 'تفاصيل الأصل') : name,
            style: const TextStyle(fontWeight: FontWeight.w700),
            maxLines: wide ? 1 : 2,
            overflow: TextOverflow.ellipsis,
          ),
          if ((p['notes'] ?? '') != '')
            Text(
              p['notes'],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: mutedInk,
                fontSize: 13,
                decoration: TextDecoration.none,
              ),
            ),
        ],
      ),
    );
    final identifiers = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (code.isNotEmpty)
          Text(
            code,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        if (barcode != code)
          Text(
            barcode,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 13, color: mutedInk),
          ),
      ],
    );
    final stateView = Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: canAccount
          ? _accountingBadge(row['financeState'])
          : physical
          ? badge(state)
          : Text(
              bi('Read only', 'للعرض فقط'),
              style: const TextStyle(
                color: mutedInk,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
    final actions = Wrap(
      spacing: 4,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!trash) ...[
          if (canAccount)
            OutlinedButton.icon(
              key: ValueKey('accounting-${row['id']}'),
              onPressed: loading ? null : () => accounting(row),
              icon: const Icon(Icons.calculate_outlined, size: 17),
              label: Text(bi('Accounting', 'المحاسبة')),
            ),
          if (canEdit)
            if (canAccount)
              CompactIconAction(
                key: ValueKey('edit-${row['id']}'),
                icon: Icons.edit_outlined,
                tooltip: bi('Edit', 'تعديل'),
                onPressed: () => open(row: row),
              )
            else
              OutlinedButton.icon(
                key: ValueKey('edit-${row['id']}'),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: Text(bi('Edit', 'تعديل')),
                onPressed: () => open(row: row),
              ),
          if (physical || printableCode(barcode))
            if (canAccount || !wide)
              CompactIconAction(
                key: ValueKey('print-${row['id']}'),
                icon: Icons.print_outlined,
                tooltip: bi('Barcode', 'الباركود'),
                onPressed: () => showCatalogLabel(context, p, true),
              )
            else
              OutlinedButton.icon(
                key: ValueKey('print-${row['id']}'),
                onPressed: () => showCatalogLabel(context, p, true),
                icon: const Icon(Icons.print_outlined, size: 17),
                label: Text(bi('Barcode', 'الباركود')),
              ),
          if (physical && widget.manager && widget.details)
            CompactIconAction(
              tooltip: bi('Documents and history', 'المرفقات وسجل التعديلات'),
              icon: Icons.folder_open_outlined,
              onPressed: () => recordTools(row),
            ),
        ],
        if (widget.manager &&
            physical &&
            row['linked'] != true &&
            row['financeId'] == null)
          if (trash)
            OutlinedButton.icon(
              key: ValueKey('restore-${row['id']}'),
              onPressed: loading ? null : () => changeVisibility(row),
              icon: const Icon(Icons.restore_from_trash_outlined, size: 18),
              label: Text(bi('Restore', 'استرجاع')),
            )
          else
            CompactIconAction(
              key: ValueKey('delete-${row['id']}'),
              tooltip: bi('Delete', 'حذف'),
              icon: Icons.delete_outline,
              onPressed: loading ? null : () => changeVisibility(row),
            ),
      ],
    );
    return Container(
      key: ValueKey('asset-row-${row['id']}'),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: wide ? 6 : 12),
      child: wide
          ? _assetColumns(
              name: title,
              identifiers: identifiers,
              quantity: Text(units),
              location: Text(
                location.isEmpty ? '—' : location,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              price: Text(
                price,
                textDirection: prices.length == 1 ? TextDirection.ltr : null,
                textAlign: Directionality.of(context) == TextDirection.rtl
                    ? TextAlign.right
                    : TextAlign.left,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              status: stateView,
              actions: actions,
            )
          : LayoutBuilder(
              builder: (context, c) {
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [title, stateView],
                    ),
                    identifiers,
                  ],
                );
                final values = Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    RecordValue(label: bi('Qty', 'الكمية'), value: units),
                    if (location.isNotEmpty)
                      RecordValue(
                        label: bi('Location', 'الموقع'),
                        value: location,
                      ),
                    if (_showPrice)
                      RecordValue(
                        label: bi('Unit price', 'سعر الوحدة'),
                        value: price,
                        identifier: prices.length == 1,
                      ),
                  ],
                );
                if (c.maxWidth >= 740 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 19) {
                  return Row(
                    spacing: 12,
                    children: [
                      Expanded(child: summary),
                      Expanded(child: values),
                      SizedBox(
                        width: widget.manager ? 326 : 200,
                        child: actions,
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [summary, values, actions],
                );
              },
            ),
    );
  }

  Widget _accountingBadge(String? state) {
    final (label, bg, fg) = switch (state) {
      'hold' => (
        bi('On hold', 'معلّق'),
        const Color(0xfffff1cd),
        const Color(0xff764300),
      ),
      'ready' => (
        bi('Ready to post', 'جاهز للترحيل'),
        financeSelection,
        financeOliveDark,
      ),
      'accounting' => (
        bi('Journal pending', 'قيد بانتظار الترحيل'),
        financeSelection,
        financeOliveDark,
      ),
      'posted' => (
        bi('Posted', 'تم الترحيل'),
        financeSelection,
        financeOliveDark,
      ),
      'retired' => (bi('Retired', 'مستبعد'), paper, mutedInk),
      'new' => (bi('Draft', 'مسودة'), paper, mutedInk),
      _ => (bi('Needs accounting', 'بانتظار المحاسبة'), paper, mutedInk),
    };
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(
        label,
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }

  Future<void> _details(Data row, bool physical, List<Data> lines) async {
    final p = row['payload'] as Data;
    final name = catalogName(p, true);
    final fields = <String, String>{
      'category': bi('Category', 'التصنيف'),
      'type': bi('Type', 'النوع'),
      'condition': bi('Condition', 'حالة الأصل'),
      'location': bi('Location', 'الموقع'),
      'building': bi('Building', 'المبنى'),
      'tag': bi('Asset tag', 'ملصق الأصل'),
      'room': bi('Room', 'الغرفة'),
      'department': bi('Department', 'الإدارة'),
      'employee': bi('Custodian', 'صاحب العهدة'),
      'manufacturer': bi('Manufacturer', 'المصنّع'),
      'model': bi('Model', 'الموديل'),
      'brand': bi('Brand', 'الماركة'),
      'material': bi('Material', 'الخامة'),
      'color': bi('Color', 'اللون'),
      'shape': bi('Shape', 'الشكل'),
      'length': bi('Length', 'الطول'),
      'width': bi('Width', 'العرض'),
      'height': bi('Height', 'الارتفاع'),
      'diameter': bi('Diameter', 'القطر'),
      'upholstery': bi('Upholstery', 'التنجيد'),
      'processor': bi('Processor', 'المعالج'),
      'ram': bi('Memory', 'الذاكرة'),
      'storage': bi('Storage', 'التخزين'),
      'power': bi('Power', 'القدرة'),
      'made': bi('Manufactured', 'تاريخ الصنع'),
      'serviceDate': bi('In service', 'بدء التشغيل'),
      'expiresOn': bi('Expiry', 'انتهاء الصلاحية'),
      'warrantyEnd': bi('Warranty ends', 'انتهاء الضمان'),
      'warrantyMonths': bi('Warranty (months)', 'مدة الضمان بالشهور'),
      for (final k in p.keys.where((k) => k.startsWith('extra:')))
        k: k == estimatedLifeKey
            ? bi('Estimated years', 'العمر المتوقع بالسنوات')
            : _propertyTitle(k),
    };
    final missing = [
      if (widget.details && physical && row['missing'] == true) ...[
        for (final key in ['category', 'type', 'condition'])
          if ((p[key] ?? '') == '') fields[key]!,
        if (widget.manager)
          for (final e in {
            'supplier': bi('Supplier', 'المورد'),
            'invoice': bi('Invoice', 'الفاتورة'),
            'purchaseDate': bi('Purchase date', 'تاريخ الشراء'),
            'price': bi('Unit price', 'سعر الوحدة'),
          }.entries)
            if (lines.isEmpty || lines.any((line) => (line[e.key] ?? '') == ''))
              e.value,
      ],
    ];
    await showWorkspaceDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        title: PopupHeading(
          title: bi('Asset details', 'تفاصيل الأصل'),
          onClose: () => Navigator.pop(d),
        ),
        content: SizedBox(
          width: 650,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(d).textTheme.titleMedium),
              if (!physical)
                Text(
                  bi('Read only · already recorded', 'مسجل بالفعل · للعرض فقط'),
                ),
              if ((p['notes'] ?? '') != '')
                RecordValue(label: bi('Description', 'وصف'), value: p['notes']),
              const SizedBox(height: 16),
              Wrap(
                spacing: 24,
                runSpacing: 14,
                children: [
                  RecordValue(
                    label: bi('Asset code', 'كود الأصل'),
                    value: p['number'] ?? '—',
                    identifier: true,
                    selectable: true,
                  ),
                  RecordValue(
                    label: bi('Barcode', 'الباركود'),
                    value: labelValue(p, true),
                    identifier: true,
                    selectable: true,
                  ),
                  if (unified && (row['financeNumber'] ?? '') != '')
                    RecordValue(
                      label: bi('Book no.', 'رقم الأصل بالدفتر'),
                      value: row['financeNumber'].toString(),
                      identifier: true,
                    ),
                  RecordValue(
                    label: bi('Units', 'الكمية'),
                    value: (row['quantity'] ?? p['units'] ?? '—').toString(),
                  ),
                  if (widget.manager && physical)
                    RecordValue(
                      label: bi('Tracking', 'طريقة التسجيل'),
                      value: sharedAssetLabel(p)
                          ? bi('By quantity', 'بالكمية')
                          : bi('By serial number', 'بالرقم المسلسل'),
                    ),
                  for (final e in fields.entries)
                    if ((p[e.key] ?? '') != '')
                      RecordValue(
                        label: e.value,
                        value: _dimensions.containsKey(e.key)
                            ? "${p[e.key]} ${_measures[p['measure']] ?? p['measure'] ?? ''}"
                            : p[e.key].toString(),
                      ),
                  if ((p['comments'] ?? '') != '')
                    RecordValue(
                      label: bi('Notes', 'ملاحظات'),
                      value: p['comments'],
                    ),
                ],
              ),
              if (missing.isNotEmpty) ...[
                const Divider(height: 30),
                RecordValue(
                  label: bi('Missing details', 'بيانات ناقصة'),
                  value: missing.join(bi(', ', '، ')),
                ),
              ] else if (_showPrice && physical && lines.isEmpty) ...[
                const Divider(height: 30),
                Text(bi('Purchase price not recorded', 'سعر الشراء غير مسجل')),
              ],
              for (final line in lines) ...[
                const Divider(height: 30),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    RecordValue(
                      label: bi('Unit price', 'سعر الوحدة'),
                      value:
                          "${line['price'] ?? '—'} ${line['currency'] ?? ''}",
                      identifier: true,
                    ),
                    for (final e in {
                      'quantity': bi('Quantity purchased', 'الكمية المشتراة'),
                      'supplier': bi('Supplier', 'المورد'),
                      'invoice': bi('Invoice', 'الفاتورة'),
                      'purchaseDate': bi('Purchase date', 'تاريخ الشراء'),
                    }.entries)
                      if ((line[e.key] ?? '') != '')
                        RecordValue(
                          label: e.value,
                          value: line[e.key].toString(),
                          identifier:
                              e.key == 'invoice' || e.key == 'purchaseDate',
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
