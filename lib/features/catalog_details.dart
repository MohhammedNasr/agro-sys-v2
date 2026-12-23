part of 'catalog_entry.dart';

const _assetFamilies = {
  'أراضي ومباني': ['أرض', 'مقر', 'مخزن'],
  'أثاث مكتبي': ['مكتب', 'كرسي', 'دولاب', 'طاولة', 'وحدة أدراج'],
  'أجهزة كهربائية': ['تكييف', 'ثلاجة', 'شاشة'],
  'أجهزة إلكترونية': ['كمبيوتر', 'لابتوب', 'طابعة', 'شاشة'],
  'معدات وآلات': ['ماكينة', 'معدة تشغيل', 'مولد'],
  'وسائل نقل': ['سيارة', 'سيارة نقل'],
  'أجهزة اتصالات': ['هاتف', 'جهاز شبكة'],
  'تجهيزات': ['كاميرا', 'نظام مراقبة'],
  'أصول تقنية': ['خادم', 'شبكة', 'ترخيص برنامج'],
};
const _itemFamilies = {
  'ميكانيكا': ['إطار', 'رولمان بلي', 'سير'],
  'كهرباء': ['كابل', 'قاطع', 'مفتاح'],
  'مياه': ['محبس', 'وصلة', 'خرطوم'],
  'هيدروليك': ['خرطوم ضغط', 'مضخة'],
  'مواسير وهيكل معدني': ['ماسورة', 'زاوية'],
  'فلاتر ومستلزمات تشغيل': ['فلتر زيت', 'فلتر هواء', 'زيت'],
  'ربط وتثبيت مهمات': ['مسمار', 'صامولة', 'وردة'],
  'عدد ومستلزمات صيانة': ['مفتاح ربط', 'مثقاب'],
  'مستلزمات عزل': ['شريط عزل', 'عازل'],
  'ضيافة ومستهلكات مكتبية': ['مياه شرب', 'ورق'],
};
const _starter = <String, List<String>>{
  'material': [
    'خشب',
    'معدن',
    'زجاج',
    'مختلط',
    'بلاستيك',
    'ستانلس ستيل',
    'مطاط',
    'نحاس',
    'ألومنيوم',
  ],
  'shape': ['مستطيل', 'مربع', 'دائري', 'بيضاوي', 'ركنة'],
  'condition': ['جديد', 'مستعمل', 'معطل', 'مستبعد', 'تحت الصيانة'],
  'color': ['أسود', 'أبيض', 'بني', 'رمادي', 'أزرق', 'أخضر', 'أحمر', 'فضي'],
  'upholstery': ['قماش', 'جلد', 'شبك', 'بدون تنجيد'],
  'uom': ['قطعة', 'متر', 'لتر', 'كيلوجرام', 'علبة', 'طقم', 'لفة', 'زوج'],
  'thread': ['ناعم', 'خشن'],
  'ram': ['8 GB', '16 GB', '32 GB', '64 GB'],
  'storage': ['256 GB SSD', '512 GB SSD', '1 TB SSD'],
  'department': [
    'المخازن',
    'الإدارة',
    'الحسابات',
    'الصيانة',
    'التشغيل',
    'المشتريات',
  ],
};
const _measures = {'cm': 'سم', 'm': 'م', 'mm': 'مم'};
const _dimensions = {
  'length': 'الطول',
  'width': 'العرض',
  'height': 'الارتفاع',
  'diameter': 'القطر',
};
String _norm(String s) => western(s)
    .toLowerCase()
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ـ', '')
    .replaceAll(RegExp(r'\s+'), ' ');
bool _numericField(String k) =>
    _dimensions.containsKey(k) ||
    ['warrantyMonths', 'quantity', 'price'].contains(k.split('.').last) ||
    k.contains('|number|');
bool _dateField(String k) =>
    const {
      'purchaseDate',
      'received',
      'made',
      'expiryDate',
      'serviceDate',
      'warrantyEnd',
      'expiresOn',
    }.contains(k.split('.').last) ||
    k.contains('|date|');
bool _remember(String k) =>
    const {
      'category',
      'type',
      'uom',
      'color',
      'material',
      'shape',
      'brand',
      'model',
      'manufacturer',
      'condition',
      'location',
      'building',
      'department',
      'room',
      'employee',
      'upholstery',
      'processor',
      'ram',
      'storage',
      'power',
      'thread',
      'supplier',
      'bin',
    }.contains(k.split('.').last) ||
    k.startsWith('extra:') && k.contains('|text|');
bool _validDate(String v) {
  final d = DateTime.tryParse(v);
  return d != null && d.year > 0 && v == d.toIso8601String().split('T').first;
}

String _propertyTitle(String key) {
  final parts = key.substring(6).split('|');
  return parts.first + (parts.last.isEmpty ? '' : ' (${parts.last})');
}

String _purchaseTotal(String price, String qty) {
  final p = western(price).split('.'), q = western(qty).split('.');
  if (p.length > 2 ||
      q.length > 2 ||
      p.first.length > 10 ||
      q.first.length > 8) {
    return '';
  }
  final n = BigInt.tryParse(p.join()), count = BigInt.tryParse(q.join());
  if (n == null || count == null) return '';
  final scale = BigInt.from(10).pow(
    (p.length > 1 ? p.last.length : 0) + (q.length > 1 ? q.last.length : 0),
  );
  final cents = (n * count * BigInt.from(100) + scale ~/ BigInt.two) ~/ scale;
  return '${cents ~/ BigInt.from(100)}.${(cents % BigInt.from(100)).toString().padLeft(2, '0')}';
}

extension _DetailForm on _EntryFormState {
  int get batchCount => int.tryParse(western(value('units'))) ?? 0;
  bool get batchEligible =>
      widget.details &&
      widget.manager &&
      widget.asset &&
      batchCount >= 2 &&
      batchCount <= 50 &&
      (widget.row == null ||
          (widget.row!['linked'] != true &&
              widget.row!['payload']['units'] == western(value('units'))));
  bool get batch => batchEligible && value('batch.active') == 'true';
  List<Data> batchLabels() => [
    for (int i = 0; i < batchCount; i++)
      {
        'number': i == 0 ? western(value('number')) : value('batch.no$i'),
        'serial': western(value('batch.sn$i')),
        'serialOrigin': value('batch.manual$i') == 'true'
            ? 'manual'
            : 'internal',
        'key': values.putIfAbsent('batch.token$i', () => const Uuid().v4()),
      },
  ];
  List<Widget> batchFields() => [
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: batch,
      title: Text(
        bi(
          'Individual labels for each unit',
          'فصل الوحدات بأكواد ومسلسلات مستقلة',
        ),
      ),
      onChanged: (on) {
        if (on == true) {
          for (int i = 0; i < batchCount; i++) {
            if (i > 0) {
              values.putIfAbsent(
                'batch.no$i',
                () => catalogCode('number', math.Random.secure()),
              );
            }
            values.putIfAbsent(
              'batch.sn$i',
              () => catalogCode('serial', math.Random.secure()),
            );
            values.putIfAbsent('batch.token$i', () => const Uuid().v4());
          }
        }
        put('batch.active', on.toString());
      },
    ),
    if (batch)
      for (int i = 0; i < batchCount; i++)
        field(
          'batch.sn$i',
          '${bi("Serial", "مسلسل")} ${i + 1} · ${i == 0 ? value("number") : value("batch.no$i")}',
          required: true,
        ),
  ];
  String get scopeKind => widget.asset ? 'asset' : 'item';
  String value(String k) => values[k]?.trim() ?? '';
  Future<void> loadSuggestions() async {
    try {
      final result = await widget.request('choices', {'kind': scopeKind});
      if (mounted) {
        refresh(
          () =>
              suggestions = (result?['rows'] as List? ?? const []).cast<Data>(),
        );
      }
    } catch (_) {
      if (mounted) {
        refresh(
          () => error = bi(
            'Saved options unavailable. You can still type.',
            'تعذّر تحميل القوائم. يمكنك الكتابة مباشرة.',
          ),
        );
      }
    }
  }

  String choiceScope(String k) => k == 'type'
      ? value('category')
      : k.startsWith('extra:') || k == 'property'
      ? value('type')
      : '';
  List<String> choices(String k) {
    final id = k.startsWith('buy.') ? k.split('.').last : k;
    final families = widget.asset ? _assetFamilies : _itemFamilies;
    final items = <String, String>{};
    final scope = _norm(choiceScope(k));
    for (final label in <String>[
      if (id == 'category') ...families.keys,
      if (id == 'type') ...?families[value('category')],
      ...?_starter[id],
      for (final s in suggestions)
        if (s['field'] == id && (s['scope'] == scope || s['scope'] == ''))
          s['label'] as String,
    ]) {
      items.putIfAbsent(_norm(label), () => label);
    }
    return items.values.toList();
  }

  Future<void> remember(String k, String label) async {
    final scope = choiceScope(k),
        id = k.startsWith('buy.') ? k.split('.').last : k;
    if (!widget.manager || !savingChoices.add(k) || label.trim().isEmpty) {
      return;
    }
    refresh();
    try {
      final input = {
        'kind': scopeKind,
        'field': id,
        'label': label.trim(),
        'scope': scope,
      };
      final r = await widget.request('option', input);
      if (r?['saved'] != true) throw StateError('option');
      if (!mounted) return;
      suggestions = [
        ...suggestions,
        {...input, 'scope': _norm(scope)},
      ];
      expandedChoice = null;
      error = '';
      showFeedback(context, bi('Saved for reuse', 'تمت الإضافة للقائمة'));
    } catch (_) {
      if (mounted) {
        error = bi(
          'Could not save this option',
          'تعذّر حفظ الاختيار. حاول مرة أخرى.',
        );
      }
    } finally {
      savingChoices.remove(k);
      if (mounted) refresh();
    }
  }

  void put(String key, String text) {
    if (key == 'type' && _norm(text) != _norm(value('type'))) clearOldExtras();
    values[key] = text;
    fields[key]?.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    expandedChoice = null;
    stage();
  }

  void clearOldExtras() {
    // An entered characteristic belongs to the record even if its type changes.
    values.removeWhere(
      (key, v) => key.startsWith('extra:') && v.trim().isEmpty,
    );
  }

  Widget searchable(String key, Widget input) {
    if (expandedChoice != key) {
      return KeyedSubtree(
        key: ValueKey('choice-$key'),
        child: Column(children: [input]),
      );
    }
    final list = choices(key), raw = value(key), term = _norm(raw);
    final exists = list.any((s) => _norm(s) == term);
    final matches = list
        .where((s) => exists || _norm(s).contains(term))
        .toList();
    return KeyedSubtree(
      key: ValueKey('choice-$key'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          input,
          if (matches.isNotEmpty ||
              (raw.isNotEmpty && !exists && widget.manager))
            Container(
              margin: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: financeSelection),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (matches.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 170),
                      child: ListView.builder(
                        shrinkWrap: true,
                        primary: false,
                        itemCount: matches.length,
                        itemBuilder: (context, i) => ListTile(
                          dense: true,
                          selected: _norm(matches[i]) == term,
                          selectedTileColor: financeSoft,
                          title: Text(matches[i]),
                          trailing: const Icon(
                            Icons.subdirectory_arrow_left,
                            size: 18,
                          ),
                          onTap: () => put(key, matches[i]),
                        ),
                      ),
                    ),
                  if (raw.isNotEmpty && !exists && widget.manager)
                    OutlinedButton.icon(
                      key: ValueKey('remember-$key'),
                      onPressed: savingChoices.contains(key)
                          ? null
                          : () => remember(key, raw),
                      icon: const Icon(Icons.add),
                      label: Text(
                        bi('Save “$raw” for reuse', 'إضافة «$raw» للقائمة'),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> pickDate(String key) async {
    final d = await showDatePicker(
      context: context,
      barrierDismissible: false,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
    );
    if (mounted && d != null) put(key, d.toIso8601String().substring(0, 10));
  }

  String? checkDetail(String key, String text) {
    if (_dateField(key)) {
      if (!_validDate(text)) {
        return bi('Use YYYY-MM-DD', 'أدخل تاريخًا صحيحًا بصيغة YYYY-MM-DD');
      }
      if (key.endsWith('expiryDate') || key == 'expiresOn') {
        final made = western(
          value(
            key == 'expiresOn'
                ? 'made'
                : key.replaceFirst('expiryDate', 'made'),
          ),
        );
        if (made.compareTo(text) > 0) {
          return bi('Before manufacture', 'الصلاحية تسبق تاريخ الصنع');
        }
      }
    }
    if (_numericField(key)) {
      final reg = key.endsWith('.price')
          ? r'^[0-9]{1,10}(\.[0-9]{1,2})?$'
          : key == 'warrantyMonths'
          ? r'^[1-9][0-9]{0,3}$'
          : key.contains('|number|')
          ? r'^-?[0-9]{1,12}(\.[0-9]{1,6})?$'
          : key.endsWith('.quantity')
          ? r'^[0-9]{1,8}(\.[0-9]{1,6})?$'
          : r'^[0-9]{1,8}(\.[0-9]{1,4})?$';
      if (!RegExp(reg).hasMatch(text) ||
          (!key.contains('|number|') && num.parse(text) <= 0)) {
        return bi('Check the number', 'راجع القيمة الرقمية');
      }
      if (key.endsWith('.quantity') &&
          value('tracking') == 'serial' &&
          num.tryParse(text) != 1) {
        return bi('One per serial', 'الكمية للمسلسل الواحد هي 1');
      }
    }
    return null;
  }

  List<Widget> classification() => [
    field(
      'category',
      bi('Category', 'الفئة'),
      required: !widget.asset,
      max: 70,
    ),
    field('type', bi('Type', 'النوع')),
    if (widget.asset) field('condition', bi('Condition', 'حالة الأصل')),
  ];
  Widget group(String id, String title, IconData icon, List<Widget> children) {
    final opened = sections.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: ValueKey('section-$id'),
          onPressed: () {
            refresh(() {
              expandedChoice = null;
              if (opened) {
                sections.remove(id);
              } else {
                sections.add(id);
              }
            });
          },
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(title)),
              Icon(opened ? Icons.expand_less : Icons.expand_more),
            ],
          ),
        ),
        if (opened)
          for (final child in children)
            Padding(padding: const EdgeInsets.only(top: 14), child: child),
      ],
    );
  }

  Future<void> property() async {
    String name = '', unit = '', kind = 'text';
    final prop = await showWorkspaceDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, change) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 18,
          ),
          title: PopupHeading(
            title: bi('New field', 'إضافة خاصية للنوع'),
            onClose: () => Navigator.pop(d),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  autofocus: true,
                  maxLength: 48,
                  decoration: InputDecoration(
                    labelText: bi('Field name', 'اسم الخاصية'),
                  ),
                  onChanged: (v) => change(() => name = v.trim()),
                ),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: bi('Value format', 'نوع القيمة'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'text',
                      child: Text(bi('Searchable text', 'نص وقائمة بحث')),
                    ),
                    DropdownMenuItem(
                      value: 'number',
                      child: Text(bi('Number', 'رقم')),
                    ),
                    DropdownMenuItem(
                      value: 'date',
                      child: Text(bi('Date', 'تاريخ')),
                    ),
                  ],
                  onChanged: (v) => change(() => kind = v!),
                ),
                if (kind == 'number')
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextFormField(
                      maxLength: 14,
                      decoration: InputDecoration(
                        labelText: bi('Unit', 'وحدة القياس'),
                      ),
                      onChanged: (v) => change(() => unit = v.trim()),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed:
                  name.isEmpty ||
                      name.contains('|') ||
                      unit.contains('|') ||
                      choices('property').any(
                        (v) =>
                            _norm(v.substring(6).split('|').first) ==
                            _norm(name),
                      )
                  ? null
                  : () => Navigator.pop(
                      d,
                      'extra:$name|$kind|${kind == 'number' ? unit : ''}',
                    ),
              child: Text(bi('Save field', 'حفظ الخاصية')),
            ),
          ],
        ),
      ),
    );
    if (prop != null && mounted) await remember('property', prop);
  }

  List<Widget> detailGroups() {
    final type = _norm(value('type')), asset = widget.asset;
    final props = <String>{
      ...choices('property'),
      ...values.keys.where((k) => k.startsWith('extra:')),
    };
    values.putIfAbsent('measure', () => 'cm');
    return [
      group(
        'spec',
        bi('Specifications & dimensions', 'الخامة والمقاسات والمواصفات'),
        Icons.straighten,
        [
          field('material', bi('Material', 'الخامة')),
          field('shape', bi('Shape', 'الشكل')),
          if (asset) field('color', bi('Color', 'اللون')),
          choice('measure', bi('Measurement unit', 'وحدة القياس'), _measures),
          for (final e in _dimensions.entries)
            if (e.key != 'diameter' ||
                value('shape') == 'دائري' ||
                type.contains('مسمار') ||
                type.contains('ماسور') ||
                value(e.key).isNotEmpty)
              field(e.key, bi(e.key, e.value)),
          if (type.contains('كرسي') || value('upholstery') != '')
            field('upholstery', bi('Upholstery', 'التنجيد')),
          if (RegExp(
                'كمبيوتر|حاسب|لابتوب|خادم|computer|laptop',
              ).hasMatch(type) ||
              value('ram') != '' ||
              value('storage') != '' ||
              value('processor') != '') ...[
            field('processor', bi('Processor', 'المعالج')),
            field('ram', bi('RAM', 'الذاكرة')),
            field('storage', bi('Storage', 'التخزين')),
          ],
          if (type.contains('تكييف') || value('power') != '')
            field('power', bi('Capacity', 'القدرة')),
          if (type.contains('مسمار') || value('thread') != '')
            field('thread', bi('Thread', 'نوع السن')),
          field('brand', bi('Brand', 'الماركة')),
          field('model', bi('Model', 'الموديل')),
          field('manufacturer', bi('Manufacturer', 'الشركة المصنعة')),
          field('alias', bi('Alternate name', 'اسم آخر للبحث')),
          for (final prop in props) field(prop, _propertyTitle(prop)),
          if (widget.manager)
            OutlinedButton.icon(
              onPressed: type.isEmpty || savingChoices.contains('property')
                  ? null
                  : property,
              icon: const Icon(Icons.add),
              label: Text(
                type.isEmpty
                    ? bi('Enter a type first', 'اكتب النوع لإضافة خاصية')
                    : bi('Add a field for $type', 'إضافة خاصية لنوع «$type»'),
              ),
            ),
        ],
      ),
      if (asset) ...[
        group(
          'custody',
          bi('Location & custody', 'الموقع والعهدة'),
          Icons.location_on_outlined,
          [
            field('building', bi('Building', 'المبنى')),
            field('department', bi('Department', 'الإدارة')),
            field('room', bi('Room', 'الغرفة')),
            field('employee', bi('Custodian', 'صاحب العهدة')),
            field('tag', bi('Asset tag', 'ملصق الأصل')),
            field('comments', bi('Notes', 'ملاحظات'), max: 160),
          ],
        ),
        group(
          'dates',
          bi('Dates & warranty', 'التشغيل والضمان والصلاحية'),
          Icons.event_outlined,
          [
            field('serviceDate', bi('In service', 'تاريخ التشغيل')),
            field('made', bi('Manufactured', 'تاريخ الصنع')),
            field('expiresOn', bi('Expires', 'تاريخ الصلاحية')),
            field(
              'warrantyMonths',
              bi('Warranty months', 'مدة الضمان بالشهور'),
            ),
            field('warrantyEnd', bi('Warranty ends', 'تاريخ انتهاء الضمان')),
          ],
        ),
      ],
      if (widget.manager)
        group(
          'purchases',
          bi('Purchases & unit prices', 'المشتريات وسعر الوحدة') +
              (lots.isEmpty ? '' : ' (${lots.length})'),
          Icons.receipt_long_outlined,
          [
            Text(
              bi(
                'Recording costs here does not receive stock or post a journal.',
                'تسجيل التكلفة هنا لا يغيّر رصيد المخزن أو القيود المحاسبية.',
              ),
            ),
            for (final id in lots) ...lineFields(id),
            if (asset ? lots.isEmpty : lots.length < 100)
              OutlinedButton.icon(
                key: const ValueKey('add-purchase'),
                icon: const Icon(Icons.add),
                onPressed: () {
                  final id = const Uuid().v4();
                  lots.add(id);
                  values['buy.$id.currency'] = 'EGP';
                  values['buy.$id.legacy'] = 'false';
                  expandedChoice = null;
                  stage();
                },
                label: Text(bi('Add purchase', 'إضافة شراء')),
              ),
          ],
        ),
    ];
  }

  List<Widget> lineFields(String id) {
    final prefix = 'buy.$id.';
    String v(String key) => value(prefix + key);
    final legacy = v('legacy') == 'true', asset = widget.asset;
    final total = _purchaseTotal(
      v('price'),
      asset ? value('units') : v('quantity'),
    );
    Widget row(String key, String en, String ar, [bool mandatory = false]) =>
        field(prefix + key, bi(en, ar), required: mandatory, max: 120);
    return [
      const Divider(),
      Row(
        children: [
          Expanded(
            child: Text(
              '${bi('Purchase', 'شراء')} ${lots.indexOf(id) + 1}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          if (widget.row == null || int.tryParse(id) == null)
            TextButton.icon(
              onPressed: () {
                lots.remove(id);
                values.removeWhere((k, _) => k.startsWith(prefix));
                stage();
              },
              icon: const Icon(Icons.remove_circle_outline),
              label: Text(bi('Remove', 'حذف')),
            ),
        ],
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: legacy,
        title: Text(
          bi('Older purchase with missing details', 'شراء قديم ببيانات ناقصة'),
        ),
        onChanged: (b) => put('${prefix}legacy', b.toString()),
      ),
      row('supplier', 'Supplier', 'المورد', !legacy),
      row('invoice', 'Invoice number', 'رقم الفاتورة', !legacy),
      row('purchaseDate', 'Purchase date', 'تاريخ الشراء', !legacy),
      if (!asset)
        row('quantity', 'Quantity purchased', 'الكمية المشتراة', true)
      else
        Text('${bi('Units', 'عدد الوحدات')}  ${value('units')}'),
      row('price', 'Unit purchase price', 'سعر شراء الوحدة', !legacy),
      choice('${prefix}currency', bi('Currency', 'العملة'), const {
        'EGP': 'EGP',
        'USD': 'USD',
        'EUR': 'EUR',
        'SAR': 'SAR',
        'AED': 'AED',
      }),
      if (total.isNotEmpty)
        Text(
          '${bi("Total", "الإجمالي")}    $total  ${v('currency')}',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: financeOliveDark,
          ),
        ),
      row('orderRef', 'Purchase order reference', 'مرجع أمر الشراء'),
      if (!asset) ...[
        row('received', 'Received on', 'تاريخ الاستلام'),
        row('bin', 'Storage location', 'مكان التخزين'),
        row(
          'lot',
          'Lot / serial',
          'رقم التشغيلة أو المسلسل',
          !legacy && value('tracking') != 'none',
        ),
        row('made', 'Manufacture date', 'تاريخ الإنتاج'),
        row(
          'expiryDate',
          'Expiry date',
          'تاريخ انتهاء الصلاحية',
          !legacy && value('expires') == 'true',
        ),
      ],
    ];
  }

  List<Data> purchaseData() => [
    for (final id in lots)
      {
        for (final e in values.entries)
          if (e.key.startsWith('buy.$id.') && e.value.trim().isNotEmpty)
            e.key.substring('buy.$id.'.length): normalize(e.key, e.value),
        if (widget.asset) 'quantity': western(value('units')),
      },
  ];
}
