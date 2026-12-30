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
  if (price.isEmpty || qty.isEmpty) return '';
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
  bool get canTrack =>
      widget.asset &&
      widget.details &&
      widget.manager &&
      widget.row?['linked'] != true;
  bool get individual => canTrack && value('assetTracking') == 'individual';
  bool get batch => individual && batchCount >= 2 && batchCount <= 50;
  bool get lockedCode => canTrack && widget.row != null;
  int get previousCount =>
      int.tryParse(widget.row?['payload']['units'] ?? '') ?? 1;

  // Older drafts may carry both a single serial and an unfinished split.
  // Only a saved register row can fix the first label on an edit.
  void restoreTracking() {
    if (!canTrack) return;
    final original = widget.row?['payload'] as Map?;
    if (original == null &&
        value('assetTracking').isEmpty &&
        value('serial').isNotEmpty &&
        value('serialOrigin') == 'internal') {
      values['batch.restoredBarcode'] = value('serial');
    }
    if (original != null) {
      values['number'] = original['number'];
      values['serial'] = labelValue(original.cast<String, dynamic>(), true);
      values['serialOrigin'] =
          original['serialOrigin'] ??
          ((original['serial'] ?? '').isEmpty ? 'internal' : 'manual');
    } else if (value('batch.active') == 'true' &&
        value('batch.sn0').isNotEmpty) {
      values['serial'] = value('batch.sn0');
      values['serialOrigin'] = value('batch.manual0') == 'true'
          ? 'manual'
          : 'internal';
    }
    values.remove('sharedBarcode');
    if (original != null &&
        !original.containsKey('assetTracking') &&
        (original['serial'] ?? '').isEmpty &&
        value('batch.active') != 'true') {
      values['assetTracking'] ??= 'quantity';
    }
    values['assetTracking'] ??=
        value('batch.active') == 'true' ||
            (value('serial').isNotEmpty &&
                (value('serialOrigin') != 'internal' || batchCount == 1))
        ? 'individual'
        : 'quantity';
    values.remove('batch.active');
    prepareLabels();
  }

  void prepareLabels() {
    if (!individual) return;
    if (!lockedCode && !values.containsKey('serial')) {
      values['serial'] = catalogCode('serial', math.Random.secure());
      values['serialOrigin'] = 'internal';
    }
    if (!batch || values.containsKey('batch.token${batchCount - 1}')) return;
    final random = math.Random.secure();
    for (int i = 1; i < batchCount; i++) {
      values.putIfAbsent('batch.no$i', () => catalogCode('number', random));
      values.putIfAbsent('batch.sn$i', () => catalogCode('serial', random));
      values.putIfAbsent('batch.token$i', () => const Uuid().v4());
    }
  }

  String get primaryBarcode => lockedCode
      ? labelValue(widget.row!['payload'] as Data, true)
      : individual && value('serial').isNotEmpty
      ? western(value('serial'))
      : !individual && value('batch.restoredBarcode').isNotEmpty
      ? western(value('batch.restoredBarcode'))
      : western(value('number'));

  void applyTracking(Map<String, String> payload) {
    if (!canTrack) return;
    if (lockedCode) payload['number'] = widget.row!['payload']['number'];
    if (individual) {
      payload['serial'] = primaryBarcode;
      payload['serialOrigin'] = value('serialOrigin').isEmpty
          ? 'internal'
          : value('serialOrigin');
    } else {
      payload.remove('serial');
      payload.remove('serialOrigin');
      if (primaryBarcode != payload['number']) {
        payload['sharedBarcode'] = primaryBarcode;
      }
    }
  }

  List<Data> batchLabels() => [
    for (int i = 0; i < batchCount; i++)
      {
        'number': i == 0
            ? (lockedCode
                  ? widget.row!['payload']['number']
                  : western(value('number')))
            : value('batch.no$i'),
        'serial': i == 0 ? primaryBarcode : western(value('batch.sn$i')),
        'serialOrigin': i == 0
            ? (value('serialOrigin').isEmpty
                  ? 'internal'
                  : value('serialOrigin'))
            : value('batch.manual$i') == 'true'
            ? 'manual'
            : 'internal',
        'key': i == 0 ? token : values['batch.token$i'],
      },
  ];

  String get trackingHint {
    if (individual && batchCount > 50) {
      return bi(
        'Up to 50 individual units per save. Use smaller batches or one shared barcode.',
        'حد الأرقام المنفصلة ٥٠ قطعة في المرة. قسّم العدد أو اختار «بالكمية».',
      );
    }
    if (individual &&
        previousCount > 1 &&
        batchCount > 0 &&
        batchCount < previousCount) {
      return bi(
        'Enter at least $previousCount to split the whole group.',
        'لتقسيم المجموعة كلها، اكتب $previousCount على الأقل.',
      );
    }
    if (!individual) {
      return lockedCode
          ? bi(
              'One record. All units keep the current barcode.',
              'سجل واحد لكل القطع بنفس الباركود الحالي.',
            )
          : bi(
              'One record and one shared barcode, e.g. identical chairs.',
              'سجل واحد وباركود واحد لكل القطع المتطابقة، زي الكراسي.',
            );
    }
    if (batch && lockedCode) {
      return previousCount > 1
          ? bi(
              'The first unit keeps its barcode. Replace shared stickers on the other units.',
              'القطعة الأولى هتحتفظ بالباركود. غيّر الملصقات المشتركة على باقي القطع بعد الحفظ.',
            )
          : bi(
              'The first barcode stays. New individual records: ${batchCount - 1}.',
              'الباركود الحالي محفوظ. عدد القطع الجديدة بباركود منفصل ${batchCount - 1}.',
            );
    }
    return bi(
      'A separate record and barcode for each unit, e.g. laptops.',
      'لكل قطعة سجل وباركود مختلف. الرقم بيتعمل تلقائي، وممكن تكتب مسلسل الجهاز.',
    );
  }

  Widget trackingSelector() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              bi('Tracking', 'طريقة التسجيل'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final one in [false, true])
              Semantics(
                selected: individual == one,
                child: OutlinedButton.icon(
                  key: ValueKey(one ? 'track-individual' : 'track-quantity'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: individual == one
                        ? financeOliveDark
                        : Colors.white,
                    foregroundColor: individual == one
                        ? Colors.white
                        : financeOliveDark,
                    side: const BorderSide(color: financeOlive),
                  ),
                  onPressed: () {
                    if (individual == one) return;
                    values['assetTracking'] = one ? 'individual' : 'quantity';
                    prepareLabels();
                    stage();
                  },
                  icon: Icon(
                    individual == one
                        ? Icons.check
                        : (one ? Icons.qr_code_2 : Icons.layers_outlined),
                    size: 18,
                  ),
                  label: Text(
                    one
                        ? bi('By serial number', 'بالرقم المسلسل')
                        : bi('By quantity', 'بالكمية'),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          liveRegion: true,
          child: Text(
            trackingHint,
            style: const TextStyle(
              color: financeOliveDark,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> unitSerialFields() => [
    if (batch)
      entryRow([
        for (int i = 1; i < batchCount; i++)
          field(
            'batch.sn$i',
            '${bi("Serial for unit", "مسلسل القطعة")} ${i + 1}',
            required: true,
            max: 24,
          ),
      ]),
  ];

  String get scopeKind => widget.asset ? 'asset' : 'item';
  String value(String k) => values[k]?.trim() ?? '';
  void updateProperties() {
    final scope = _norm(value('type'));
    if (propertyScope == scope) return;
    propertyTimer?.cancel();
    propertyScope = scope;
    propertyOffset = 0;
    fetchingProperties = moreProperties = false;
    if (scope.isNotEmpty) {
      propertyTimer = Timer(const Duration(milliseconds: 250), loadProperties);
    }
  }

  Future<void> loadProperties() async {
    final scope = propertyScope;
    if (fetchingProperties || scope.isEmpty) return;
    refresh(() => fetchingProperties = true);
    try {
      final result = await widget.request('choices', {
        'kind': scopeKind,
        'field': 'property',
        'scope': scope,
        'limit': registerPageSize,
        'offset': propertyOffset,
      });
      if (!mounted || scope != propertyScope) return;
      final rows = (result?['rows'] as List? ?? const []).cast<Data>();
      refresh(() {
        suggestions = [
          ...suggestions,
          ...rows.where(
            (r) =>
                r['field'] == 'property' &&
                !suggestions.any(
                  (v) =>
                      v['field'] == 'property' &&
                      v['label'] == r['label'] &&
                      v['scope'] == r['scope'],
                ),
          ),
        ];
        propertyOffset += rows.length;
        moreProperties = result?['more'] == true && rows.isNotEmpty;
      });
    } catch (_) {
      if (mounted && scope == propertyScope) {
        refresh(
          () => error = bi(
            'Could not load custom fields',
            'تعذّر تحميل الخصائص الإضافية',
          ),
        );
      }
    } finally {
      if (mounted && scope == propertyScope) {
        refresh(() => fetchingProperties = false);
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

    stage();
  }

  void clearOldExtras() {
    // An entered characteristic belongs to the record even if its type changes.
    values.removeWhere(
      (key, v) => key.startsWith('extra:') && v.trim().isEmpty,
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
    if (key == estimatedLifeKey &&
        (!RegExp(r'^[0-9]{1,3}(\.[0-9]{1,6})?$').hasMatch(text) ||
            double.parse(text) <= 0)) {
      return bi(
        'Enter years, e.g. 5 or 2.5, or leave blank.',
        'اكتب عدد السنوات، مثل ٥ أو ٢٫٥، أو اترك الخانة فارغة.',
      );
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

  void detailGroups() {
    final type = _norm(value('type')), asset = widget.asset;
    final props = <String>{
      ...choices('property'),
      ...values.keys.where((k) => k.startsWith('extra:')),
    };
    if (asset && widget.manager) props.remove(estimatedLifeKey);
    values.putIfAbsent('measure', () => 'cm');
    building = 'spec';
    panes['spec'] = (
      bi('Specifications', 'المواصفات'),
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
        if (RegExp('كمبيوتر|حاسب|لابتوب|خادم|computer|laptop').hasMatch(type) ||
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
        if (moreProperties)
          OutlinedButton(
            onPressed: fetchingProperties ? null : loadProperties,
            child: Text(bi('More fields', 'عرض خصائص أخرى')),
          ),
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
    );
    if (asset) {
      building = 'custody';
      panes['custody'] = (
        bi('Custody', 'العهدة'),
        [
          field('building', bi('Building', 'المبنى')),
          field('department', bi('Department', 'الإدارة')),
          field('room', bi('Room', 'الغرفة')),
          field('employee', bi('Custodian', 'صاحب العهدة')),
          field('tag', bi('Asset tag', 'ملصق الأصل')),
          field('comments', bi('Notes', 'ملاحظات'), max: 160),
        ],
      );
      building = 'dates';
      panes['dates'] = (
        bi('Warranty', 'التواريخ والضمان'),
        [
          field('serviceDate', bi('In service', 'تاريخ التشغيل')),
          field('made', bi('Manufactured', 'تاريخ الصنع')),
          field('expiresOn', bi('Expires', 'تاريخ الصلاحية')),
          field('warrantyMonths', bi('Warranty months', 'مدة الضمان بالشهور')),
          field('warrantyEnd', bi('Warranty ends', 'تاريخ انتهاء الضمان')),
        ],
      );
    }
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
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text(
            '${bi('Purchase', 'فاتورة شراء')} ${lots.indexOf(id) + 1}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (total.isNotEmpty)
            Text(
              '${bi("Total", "الإجمالي")}  $total ${v('currency')}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: financeOliveDark,
              ),
            ),
          if (widget.row == null || int.tryParse(id) == null)
            TextButton.icon(
              onPressed: () {
                lots.remove(id);
                for (final entry in fields.entries) {
                  if (entry.key.startsWith(prefix)) entry.value.clear();
                }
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
      entryRow([
        row('supplier', 'Supplier', 'المورد', !legacy),
        row('invoice', 'Invoice number', 'رقم الفاتورة', !legacy),
        row('purchaseDate', 'Purchase date', 'تاريخ الشراء', !legacy),
        if (!asset)
          row('quantity', 'Quantity purchased', 'الكمية المشتراة', true)
        else
          Text('${bi('Units', 'عدد الوحدات')}  ${value('units')}'),
        row('price', 'Unit purchase price', 'سعر شراء الوحدة', !legacy),
        currency(prefix),
        row('orderRef', 'Purchase order reference', 'رقم أمر الشراء'),
        if (!asset) ...[
          row('received', 'Received on', 'تاريخ الاستلام'),
          row('bin', 'Storage location', 'مكان التخزين'),
          row(
            'lot',
            'Lot / serial',
            'رقم الدفعة أو الرقم المسلسل',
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
      ]),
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
