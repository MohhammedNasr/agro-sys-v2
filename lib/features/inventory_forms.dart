part of 'finance.dart';

String _lotLabel(Data row) => [
  _binLabel(row['bin']),
  if ((row['lot'] ?? '') != '') row['lot'],
  row['bucket'] == 'hold' ? row['qty'] : row['available'],
  if (row['expiry'] != null) row['expiry'],
].join(' · ');

class _StockDialog extends StatefulWidget {
  const _StockDialog({
    super.key,
    required this.owner,
    required this.action,
    required this.support,
    this.row,
    this.product,
    this.position,
    this.batch,
  });
  final _InventoryState owner;
  final String action;
  final Data support;
  final Data? row, product, position;
  final List<Data>? batch;
  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog>
    with FinanceFields<_StockDialog>, _FinanceTable {
  _InventoryState get page => widget.owner;
  String get a => widget.action;
  Data get row => widget.row ?? {};
  Data get store =>
      ['bin', 'access', 'state'].contains(a) ? row : page.warehouse ?? {};
  Data? get product =>
      _rows(
        widget.support,
        'items',
      ).where((r) => r['id'] == x['item']).firstOrNull ??
      (widget.product?['id'] == x['item'] ? widget.product : null) ??
      page.find('items', x['item']);
  List<Data> get formPositions =>
      page.paged ? _rows(widget.support, 'positions') : page.positions;
  final selectedRefs = <String, Data>{};
  bool get owned => ['stock', 'consumable'].contains(product?['kind']);
  final form = GlobalKey<FormState>();
  final Data x = {};
  Object? _failure;
  String get error => _failure == null ? '' : _stockError(_failure!);
  bool busy = false;
  final token = const Uuid().v4();
  final identifiers = <String, TextEditingController>{};
  final usedCodes = <String>{};

  @override
  void dispose() {
    for (final controller in identifiers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _generate(String key) {
    if (busy) return;
    final random = math.Random.secure();
    String code;
    do {
      code = catalogCode(key, random);
    } while (usedCodes.contains(code) ||
        identifiers.values.any((c) => c.text.trim().toUpperCase() == code));
    setState(() {
      x[key] = code;
      identifiers[key]!.value = TextEditingValue(
        text: code,
        selection: TextSelection.collapsed(offset: code.length),
      );
      if (_failure case PostgrestException(message: 'inv_duplicate')) {
        _failure = null;
      }
    });
  }

  Widget identifier(String key) {
    final sku = key == 'code';
    final input = field(
      key,
      sku ? bi('SKU', 'كود الصنف (SKU)') : bi('Barcode', 'الباركود'),
      focus: sku,
      required: sku,
      max: sku ? 48 : 80,
    );
    final label = sku
        ? bi('Generate SKU', 'إنشاء كود')
        : bi('Generate barcode', 'إنشاء باركود');
    final button = OutlinedButton.icon(
      key: ValueKey('generate-$key'),
      onPressed: busy ? null : () => _generate(key),
      icon: Icon(sku ? Icons.tag_rounded : Icons.barcode_reader, size: 18),
      label: Text(label),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth <
            392 * MediaQuery.textScalerOf(context).scale(16) / 16) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [input, const SizedBox(height: 6), button],
          );
        }
        return Row(
          children: [
            Expanded(child: input),
            const SizedBox(width: 10),
            button,
          ],
        );
      },
    );
  }

  final today = dayKey(DateTime.now());
  final catalog = <String, Map<String, String>>{'category': {}, 'uom': {}};
  final _fieldKeys = <Object, GlobalKey<FormFieldState<dynamic>>>{};
  final _labels = <GlobalKey<FormFieldState<dynamic>>, String>{};
  Key _fieldKey(Object id, String label) {
    final key = _fieldKeys.putIfAbsent(
      id,
      () => GlobalKey<FormFieldState<dynamic>>(),
    );
    _labels[key] = label;
    return key;
  }

  // FormFieldState.isValid runs the same local validators without changing
  // the form or displaying errors. Only static field names leave the dialog.
  GuideSnapshot get guidance {
    final topic = switch (a) {
      'item' || 'activate' || 'enable' => GuideTopic.inventoryItem,
      'store' || 'access' || 'bin' || 'state' => GuideTopic.warehouse,
      'pick' ||
      'ship' ||
      'transfer' ||
      'delivery' ||
      'loss' => GuideTopic.stockTransfer,
      'receive' => GuideTopic.stockReceipt,
      'opening' || 'import' => GuideTopic.opening,
      'capitalize' => GuideTopic.stockAsset,
      'count' || 'counted' || 'adjust' => GuideTopic.counts,
      'loan' => GuideTopic.custody,
      'pr' => GuideTopic.requisition,
      'order' => GuideTopic.order,
      'issue' || 'project' || 'repair' => GuideTopic.stockIssue,
      _ => null,
    };
    final missing = <String>{
      for (final entry in _labels.entries)
        if (entry.key.currentState?.isValid == false) entry.value,
      if (a == 'activate' && owned) ...[
        if (x['account'] == null) bi('Inventory account', 'حساب المخزون'),
        if (x['expense'] == null) bi('Expense account', 'حساب المصروف'),
        if (x['accrual'] == null)
          bi('Goods received, not invoiced', 'استلامات غير مفوترة'),
        if (x['variance'] == null) bi('Variance / loss', 'الفروق والفقد'),
      ],
      if (a == 'opening' &&
          owned &&
          x['existingGL'] != true &&
          x['offset'] == null)
        bi('Opening equity', 'حقوق الملكية الافتتاحية'),
      if (a == 'loan' && x['due'] == null) bi('Due back', 'تاريخ الرد'),
      if (['opening', 'receive'].contains(a) &&
          product?['expires'] == true &&
          x['expiry'] == null)
        bi('Expiry date', 'تاريخ الصلاحية'),
    };
    final step = busy
        ? bi('Wait for the request to finish.', 'انتظر اكتمال الطلب.')
        : missing.isNotEmpty
        ? [
            bi(
              'Complete or correct ${missing.join(", ")}.',
              'أكمل أو صحح ${missing.join("، ")}.',
            ),
            if (a == 'item')
              for (final key in ['code', 'barcode', 'pack'])
                if ((x[key] ?? '').toString().isNotEmpty)
                  ?itemError(key, x[key].toString()),
            if (a == 'item' && (x['category'] == null || x['uom'] == null))
              bi(
                'Choose a match or select Add beside the new name.',
                'اختر من القائمة أو اضغط «إضافة» بجوار الاسم الجديد.',
              ),
          ].join(' ')
        : _failure is PostgrestException &&
              (_failure as PostgrestException).message == 'inv_duplicate'
        ? bi(
            'Search for the existing code or barcode first. For a different item, generate a new identifier and save again.',
            'ابحث بالكود أو الباركود أولًا. لو الصنف مختلف، اضغط «إنشاء كود» وأعد الحفظ.',
          )
        : error.isNotEmpty
        ? bi(
            'Review the error on the form before trying again.',
            'راجع الخطأ الظاهر في النموذج قبل إعادة المحاولة.',
          )
        : a == 'item' && page.manager
        ? bi(
            'Save creates the SKU with zero stock.',
            'يبدأ رصيد الصنف بصفر عند الحفظ.',
          )
        : a == 'item'
        ? bi(
            'Review the SKU, ownership, pack size and tracking. Save submits the item for administrator approval. Stock starts at zero.',
            'راجع كود الصنف والملكية وحجم العبوة والتتبع. اضغط «حفظ» لإرسال الصنف لاعتماد المسؤول. يبدأ الرصيد بصفر.',
          )
        : bi(
            'Review the details before confirming. Availability and permissions are checked when you submit.',
            'راجع التفاصيل قبل التأكيد. يتحقق النظام من الإتاحة والصلاحيات عند الإرسال.',
          );
    return guide(title, topic: topic, step: step, scope: token);
  }

  Widget choice(String key, String label, int limit) {
    final employee = page.data['employee'], entity = store['entity'];
    return _StockChoice(
      key: ValueKey('inventory-$key'),
      fieldKey: _fieldKey('inventory-$key', label),
      catalog: catalog[key]!,
      storageKey: employee == null || entity == null
          ? null
          : 'inventory.choices.v1.$employee.$entity.$key',
      label: label,
      limit: limit,
      initial: x[key] ?? '',
      onChanged: (value) => x[key] = value,
    );
  }

  String? itemError(String key, String value) {
    if (value.isEmpty) return bi('Required', 'مطلوب');
    if (key == 'code' && !RegExp(r'^[a-zA-Z0-9._/-]{1,48}$').hasMatch(value)) {
      return bi(
        'Use English letters, digits or . _ / -',
        'استخدم حروفاً إنجليزية أو أرقاماً أو الرموز . _ / -',
      );
    }
    if (identifiers.containsKey(key)) {
      final other = key == 'code' ? 'barcode' : 'code';
      if (usedCodes.contains(value.toUpperCase()) ||
          value.toUpperCase() == x[other]?.toString().toUpperCase()) {
        return bi(
          'Already used. Enter or generate a different code.',
          'الكود مستخدم. اكتب كود آخر أو اضغط «إنشاء كود».',
        );
      }
    }
    if (key == 'pack' && !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(value)) {
      return bi(
        'Enter a whole number from 1 to 999,999.',
        'أدخل عدداً صحيحاً من ١ إلى ٩٩٩٬٩٩٩.',
      );
    }
    return null;
  }

  bool get document => [
    'approve',
    'cancel',
    'pick',
    'ship',
    'final',
    'counted',
    'match',
    'order',
  ].contains(a);
  bool get fromOriginal =>
      ['return', 'delivery', 'loss', 'supplier_return'].contains(a);
  bool get useBin =>
      !['receive', 'opening', 'pr', 'delivery', 'return', 'loss'].contains(a);
  bool get immediate =>
      ['hold', 'move', 'delivery', 'loan'].contains(a) ||
      a == 'return' && row['kind'] == 'loan';
  List<Data> get options => page.items
      .where(
        (i) =>
            i['state'] == 'active' &&
            switch (a) {
              'loan' => ['tool', 'customer'].contains(i['kind']),
              'pr' ||
              'project' ||
              'repair' ||
              'issue' ||
              'capitalize' => ['stock', 'consumable'].contains(i['kind']),
              _ => true,
            },
      )
      .toList();
  List<Data> get lots => formPositions
      .where(
        (l) =>
            l['item'] == x['item'] &&
            l['bucket'] ==
                (a == 'release' || a == 'supplier_return' && x['hold'] == true
                    ? 'hold'
                    : 'free') &&
            (a != 'supplier_return' || l['lot'] == row['lot']),
      )
      .toList();
  List<Data> get orders =>
      (page.paged ? _rows(widget.support, 'purchases') : page.purchases)
          .where((r) => r['kind'] == 'order' && r['item'] == x['item'])
          .toList();
  List<Data> get destinations =>
      (page.paged
              ? _rows(widget.support, 'destinations')
              : page.rows('destinations'))
          .where(
            (v) =>
                v['id'] != store['id'] &&
                v['entity'] == store['entity'] &&
                (v['items'] as List? ?? []).contains(x['item']),
          )
          .toList();

  @override
  void initState() {
    super.initState();
    x['key'] = token;
    if (a == 'activate' || a == 'reject_item') {
      x['catalog_version'] = widget.product?['catalog_version'] ?? 1;
    }
    if (a != 'store' && a != 'import') x['store'] = store['id'];
    if (document) {
      x['id'] = row['id'];
      x['version'] = row['version'];
    }
    if (a == 'final') x['journalVersion'] = row['journalVersion'];
    if (a == 'state') x['version'] = store['version'];
    if (a == 'item') {
      for (final key in ['code', 'barcode']) {
        identifiers[key] = TextEditingController();
        for (final item in page.rows('items')) {
          final code = item[key]?.toString().trim().toUpperCase();
          if (code != null && code.isNotEmpty) usedCodes.add(code);
        }
      }
      final items =
          page
              .rows('items')
              .where((i) => i['entity'] == store['entity'])
              .toList()
            ..sort((a, b) => (a['id'] as int).compareTo(b['id']));
      for (final item in items) {
        for (final key in catalog.keys) {
          final value = _cleanChoice(item[key] ?? '');
          if (value.isNotEmpty)
            catalog[key]!.putIfAbsent(_choiceKey(value), () => value);
        }
      }
      for (final key in ['category', 'uom']) {
        for (final label in catalogPresets(key)) {
          catalog[key]!.putIfAbsent(_choiceKey(label), () => label);
        }
      }
      final ea = catalog['uom']!.putIfAbsent('ea', () => 'EA');
      x.addAll({'kind': 'stock', 'tracking': 'none', 'pack': '1', 'uom': ea});
    }
    if (a == 'match' || a == 'order') {
      x['supplier'] = row['supplierId'];
      if (a == 'match') {
        x.addAll({'day': today, 'qty': '${row['remaining']}'});
        final unitPrice = BigInt.tryParse('${row["price"]}');
        if (unitPrice != null) {
          x['amount'] = money(
            unitPrice * BigInt.from(_qty(row['remaining'])),
            page.data['scale'],
          );
        }
        if (row['supplierId'] == null)
          x['supplier'] = page
              .rows('suppliers')
              .where((s) => s['name'] == row['supplier'])
              .firstOrNull?['id'];
      }
    }
    if (a == 'ship') x.addAll({'day': today, 'qty': '${row["qty"]}'});
    if (!document &&
        !['item', 'store', 'bin', 'access', 'state', 'import'].contains(a)) {
      x['item'] =
          widget.product?['id'] ?? widget.position?['item'] ?? row['item'];
      if (a == 'link') {
        final l = page.links.firstWhere((l) => l['item'] == x['item']);
        for (final key in ['minimum', 'maximum']) x[key] = l[key].toString();
      } else if (!['activate', 'reject_item', 'enable'].contains(a)) {
        if (!page.paged && x['item'] == null && options.length == 1)
          x['item'] = options.first['id'];
        x.addAll({
          'day': today,
          'kind': a,
          'ref': '${a.toUpperCase()}-${token.substring(0, 8).toUpperCase()}',
        });
        if (fromOriginal) {
          x['original'] = row['id'];
          x['qty'] = '${row['remaining']}';
        }
        if (a == 'pr' && row.containsKey('suggested'))
          x['qty'] = '${row["suggested"]}';
        if (a == 'receive' && row['kind'] == 'order') x['order'] = row['id'];
        resetPosition();
      }
    }
  }

  void selectLot(Data p) {
    x['bin'] = p['bin'];
    x['lot'] = p['lot'];
    x['expiry'] = p['expiry'];
  }

  void resetPosition() {
    selectedRefs.remove('position');
    x.remove('lot');
    x.remove('expiry');
    x.remove('position');
    x['bin'] = a == 'delivery' ? row['target'] : 'MAIN';
    if (useBin && lots.isNotEmpty) {
      final selected =
          lots
              .where(
                (l) =>
                    widget.position != null &&
                    [
                      'item',
                      'store',
                      'lot',
                      'bin',
                      'bucket',
                      'expiry',
                    ].every((k) => l[k] == widget.position![k]),
              )
              .firstOrNull ??
          lots.first;
      selectLot(selected);
      x['position'] = lots.indexOf(selected);
    }
    if (a == 'receive' && owned && orders.length == 1)
      x['order'] = orders.first['id'];
    if (product?['tracking'] == 'serial') x['qty'] = '1';
  }

  void change(String key, dynamic value) {
    setState(() {
      _failure = null;
      x[key] = value;
      if (key == 'item') {
        for (final k in [
          'order',
          'qty',
          'packs',
          'target',
          'dest',
          'task',
          'device',
          'repair',
          'book',
          'amount',
        ])
          x.remove(k);
        resetPosition();
      }
      if (key == 'position' && value != null) {
        selectLot(selectedRefs[key] ?? lots[value]);
      }
      if (key == 'direction') {
        resetPosition();
        if (value == 'in') {
          x.remove('lot');
          x.remove('expiry');
          x.remove('position');
        }
      }
      if (key == 'packs') x.remove('qty');
      if (key == 'hold' && a == 'supplier_return') resetPosition();
      if (key == 'dest') x['target'] = 'MAIN';
      if (key == 'supplier') x.remove('site');
      if (key == 'task') x.remove('device');
      if (key == 'tracking' && value == 'none') x.remove('expires');
    });
  }

  Widget field(
    String key,
    String title, {
    bool required = true,
    bool number = false,
    bool cash = false,
    bool focus = false,
    int max = 100,
  }) {
    return TextFormField(
      key: _fieldKey((
        key,
        x['item'],
        key == 'qty' && x['packs'] == true,
      ), title),
      controller: identifiers[key],
      initialValue: identifiers.containsKey(key) ? null : x[key]?.toString(),
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      autofocus: focus,
      textDirection: number || cash || identifiers.containsKey(key)
          ? TextDirection.ltr
          : null,
      keyboardType: number || cash
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      maxLength: max,
      decoration: InputDecoration(
        labelText: title + (required ? ' *' : ''),
        counterText: '',
      ),
      onChanged: (value) {
        x[key] =
            (number || cash || identifiers.containsKey(key)
                    ? western(value)
                    : value)
                .trim();
        if (key == 'qty') setState(() {});
      },
      validator: (raw) {
        final v = western((raw ?? '').trim());
        if (v.isEmpty) return required ? bi('Required', 'مطلوب') : null;
        if (a == 'item') return itemError(key, v);
        if (number &&
            (!RegExp(r'^[0-9]+(\.[0-9]{1,6})?$').hasMatch(v) ||
                _qty(v) >= 1e9 ||
                (_qty(v) == 0 &&
                    !['minimum', 'maximum'].contains(key) &&
                    a != 'counted')))
          return bi('Check the quantity', 'راجع الكمية');
        if (cash) {
          try {
            if (minor(v, page.data['scale']) <= BigInt.zero)
              throw const FormatException();
          } catch (_) {
            return bi('Check amount and decimals', 'راجع المبلغ والكسور');
          }
        }
        return null;
      },
    );
  }

  Widget pick(
    String key,
    String title,
    Map<dynamic, String> choices, {
    bool optional = false,
  }) {
    if (page.paged &&
        const {
          'employee',
          'supplier',
          'task',
          'repair',
          'device',
          'dest',
          'position',
          'order',
          'book',
        }.contains(key)) {
      return FormField<dynamic>(
        key: _fieldKey((key, x[key], x['task']), title),
        initialValue: x[key],
        validator: (v) =>
            !optional && v == null ? bi('Choose an option', 'اختر قيمة') : null,
        builder: (state) {
          final chosen =
              selectedRefs[key]?['label'] ??
              choices[x[key]] ??
              (key == 'supplier' ? row['supplier'] : null);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.search),
                onPressed: busy
                    ? null
                    : () async {
                        final picked = await page.pickRemote(
                          title,
                          key,
                          at: store['id'],
                          args: {
                            if (key == 'device') 'task': x['task'],
                            if (const [
                              'dest',
                              'order',
                              'position',
                            ].contains(key))
                              'item': x['item'],
                            if (key == 'position') ...{
                              'bucket':
                                  a == 'release' ||
                                      a == 'supplier_return' &&
                                          x['hold'] == true
                                  ? 'hold'
                                  : 'free',
                              if (a == 'supplier_return')
                                'originalLot': row['lot'] ?? '',
                            },
                            if (key == 'supplier' && a != 'pr')
                              'supplier': ?row['supplierId'],
                          },
                        );
                        if (!mounted || picked == null) return;
                        selectedRefs[key] = key == 'position'
                            ? {...picked, 'label': _lotLabel(picked)}
                            : picked;
                        if (key == 'task') selectedRefs.remove('device');
                        change(
                          key,
                          key == 'position'
                              ? 0
                              : const ['repair', 'order', 'dest'].contains(key)
                              ? int.parse(picked['id'])
                              : picked['id'],
                        );
                      },
                label: Text(
                  '$title${optional ? "" : " *"}  ${chosen ?? bi("Select", "اختر")}',
                ),
              ),
              if (optional && x[key] != null)
                TextButton(
                  onPressed: () {
                    selectedRefs.remove(key);
                    change(key, null);
                  },
                  child: Text(bi('Clear', 'مسح الاختيار')),
                ),
              if (state.hasError)
                Text(
                  state.errorText!,
                  style: const TextStyle(color: _financeError),
                ),
            ],
          );
        },
      );
    }
    final current = choices.containsKey(x[key]) ? x[key] : null;
    return DropdownButtonFormField<dynamic>(
      key: _fieldKey((key, current, x['item']), title),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(labelText: '$title${optional ? "" : " *"}'),
      hint: Text(
        choices.isEmpty
            ? bi('No eligible options', 'لا خيارات متاحة')
            : bi('Select', 'اختر'),
      ),
      items: [
        if (optional)
          DropdownMenuItem(value: null, child: Text(bi('None', 'بدون'))),
        for (final e in choices.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: choices.isEmpty ? null : (v) => change(key, v),
      validator: (v) =>
          !optional && v == null ? bi('Choose an option', 'اختر قيمة') : null,
    );
  }

  Widget choose(String key, String title, List<String> keys) =>
      pick(key, title, {for (final k in keys) k: _stockKind(k)});
  Widget check(String key, String label) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    title: Text(label),
    value: x[key] == true,
    onChanged: (v) => change(key, v == true),
  );
  Widget day(String key, String title, {bool optional = false}) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_month_outlined),
      label: Text('$title${optional ? "" : " *"}  ${x[key] ?? "—"}'),
      onPressed: () async {
        final dt = await showDatePicker(
          context: context,
          useRootNavigator: false,
          initialDate: DateTime.tryParse(x[key] ?? '') ?? DateTime.now(),
          firstDate: DateTime(1900),
          lastDate: DateTime(2999, 12, 31),
        );
        if (mounted && dt != null) change(key, dayKey(dt));
      },
    );
  }

  Widget account(String key, String label, String type) => OutlinedButton.icon(
    icon: const Icon(Icons.manage_search),
    label: Text('$label *  ${(x[key] as List?)?.join("-") ?? ""}'),
    onPressed: () async {
      final codes = await chooseProjectAccount(
        page.host.config,
        store,
        type,
        (x[key] as List?)?.join('-') ?? '',
        lockProject: false,
      );
      if (mounted && codes != null) change(key, codes);
    },
  );
  Widget get employee => pick('employee', bi('Employee', 'الموظف'), {
    for (final e in page.rows('staff')) e['id']: e['name'],
  });
  Widget get supplier => pick('supplier', bi('Supplier', 'المورد'), {
    for (final s in page.rows('suppliers'))
      if (a == 'pr' ||
          row['supplierId'] == null ||
          s['id'] == row['supplierId'])
        s['id']: s['name'],
  }, optional: a == 'pr');
  Widget get quantity => field(
    'qty',
    a == 'counted'
        ? bi('Counted units', 'الكمية الفعلية بالجرد')
        : x['packs'] == true
        ? bi('Number of packs', 'عدد العبوات')
        : bi('Quantity', 'الكمية'),
    number: true,
  );
  Widget get total => field(
    'amount',
    bi('Total value', 'القيمة الإجمالية') + ' (${page.data["currency"]})',
    cash: true,
  );
  bool financial(String? kind) => [
    'opening',
    'issue',
    'adjust',
    'count',
    'repair',
    'loss',
    'supplier_return',
    'receive',
    'return',
  ].contains(kind);
  Widget get finalCheck => check(
    'final',
    bi(
      'Post the journal now. Leave clear to create a GL draft.',
      'رحّل القيد الآن. اترك الخيار فارغاً لإنشاء مسودة بالأستاذ العام.',
    ),
  );
  String get currency => page.data['currency'];
  List<Widget> fields() {
    final code = field('code', bi('Code', 'الرمز'), focus: true, max: 24);
    final name = field('name', bi('Name', 'الاسم'));
    switch (a) {
      case 'store':
        return [
          code,
          name,
          field('site', bi('Site / address', 'الموقع أو العنوان'), max: 120),
          pick('unit', bi('Business unit', 'وحدة الأعمال'), {
            for (final e in enabledUnits(page.host.config).entries)
              e.key: '${e.key} · ${e.value[0]}',
          }),
          Text(
            bi(
              'Creates a draft with MAIN, RECEIVING and DISPATCH bins. You will be its first supervisor.',
              'يبدأ المخزن كمسودة بمواقع رئيسي واستلام وشحن، وتكون أول مشرف عليه.',
            ),
          ),
        ];
      case 'state':
        return [
          choose('state', bi('New status', 'الحالة الجديدة'), [
            if (store['state'] != 'active') 'active',
            if (store['state'] == 'active') 'suspended',
            'closed',
          ]),
          if (x['state'] == 'closed')
            Text(
              bi(
                'Closing is permanent and requires zero stock and no open transactions.',
                'الإغلاق نهائي ويتطلب رصيداً صفرياً وانتهاء المعاملات.',
              ),
            ),
        ];
      case 'bin':
        return [code, Text((store['bins'] as List).map(_binLabel).join(' · '))];
      case 'access':
        return [
          employee,
          pick('role', bi('Access', 'الصلاحية'), {
            for (final k in ['view', 'operator', 'supervisor'])
              k: _stockLabel(k),
            'remove': bi('Remove access', 'سحب الصلاحية'),
          }),
          if (x['role'] != 'remove') ...[
            day('from', bi('Access starts', 'بداية الصلاحية'), optional: true),
            day('until', bi('Access ends', 'نهاية الصلاحية'), optional: true),
            if (x['role'] == 'supervisor')
              field(
                'limit',
                bi('Approval limit in units', 'حد الاعتماد بالوحدات'),
                number: true,
                required: false,
              ),
            Text(
              bi(
                'Blank dates or limits mean unrestricted for this role. Saving replaces any previous assignment here.',
                'ترك التواريخ أو الحد فارغاً يعني أن الصلاحية بدون هذه القيود. الحفظ يستبدل التعيين السابق لهذا المخزن.',
              ),
            ),
          ],
          Text(
            bi(
              'Storekeepers record movements. Supervisors also release holds and approve transfers. Administrators control costs and accounting.',
              'أمين المخزن يسجل الحركات. المشرف يفرج عن الحجز ويعتمد التحويلات. المسؤول يتحكم بالتكاليف والقيود.',
            ),
          ),
        ];
      case 'item':
        return [
          identifier('code'),
          name,
          field('arabic', bi('Arabic name', 'الاسم بالعربي'), required: false),
          identifier('barcode'),
          choice('category', bi('Category', 'التصنيف'), 70),
          choose('kind', bi('Ownership / use', 'استخدام الصنف'), [
            'stock',
            'consumable',
            'tool',
            'customer',
          ]),
          choice('uom', bi('Base unit', 'وحدة الصرف'), 16),
          field(
            'pack',
            bi('Units per pack', 'عدد الوحدات في العبوة'),
            number: true,
          ),
          choose('tracking', bi('Tracking', 'التتبع'), [
            'none',
            'lot',
            'serial',
          ]),
          if (x['tracking'] != 'none')
            check(
              'expires',
              bi('Require expiry dates', 'تاريخ الصلاحية مطلوب'),
            ),
          if (!page.manager)
            Text(
              bi(
                'An administrator approves the SKU before use. Request services and own-use assets through Procurement.',
                'يعتمد المسؤول الصنف قبل الاستخدام. اطلب الخدمات والأصول للاستخدام الداخلي عبر المشتريات.',
              ),
            ),
        ];
      case 'activate':
        return [
          if (owned) ...[
            account('account', bi('Inventory', 'المخزون'), 'Asset'),
            account('expense', bi('Expense', 'المصروف'), 'Expense'),
            account(
              'accrual',
              bi('Goods received, not invoiced', 'استلامات غير مفوترة'),
              'Liability',
            ),
            account(
              'variance',
              bi('Variance / loss', 'الفروق والفقد'),
              'Expense',
            ),
          ] else
            Text(
              bi(
                'Track custody only. No inventory value or GL postings.',
                'تتبع العهدة فقط دون قيمة مخزنية أو ترحيل.',
              ),
            ),
        ];
      case 'reject_item':
        return [
          Text(
            bi('The proposed SKU will be rejected.', 'سيُرفض الصنف المقترح.'),
          ),
        ];
      case 'enable':
      case 'link':
        return [
          if (a == 'enable' && page.paged)
            Text(page.caption(product!))
          else if (a == 'enable')
            pick('item', bi('Company item', 'صنف الشركة'), {
              for (final i in page.rows('items'))
                if (i['entity'] == store['entity'] &&
                    i['state'] == 'active' &&
                    !page.items.contains(i))
                  i['id']: page.caption(i),
            }),
          for (final k in ['minimum', 'maximum'])
            field(
              k,
              k == 'minimum'
                  ? bi('Reorder at', 'نقطة إعادة الطلب')
                  : bi('Replenish to', 'حد التوريد'),
              number: true,
              required: false,
            ),
        ];
      case 'order':
        return [
          code,
          supplier,
          Text(
            bi(
              'Uses the approved item price and receipt accrual account.',
              'يستخدم السعر وحساب الاستحقاق المعتمدين.',
            ),
          ),
        ];
      case 'match':
        final sites =
            (selectedRefs['supplier']?['sites'] ??
                    row['supplierSites'] ??
                    page.find('suppliers', x['supplier'])?['sites'])
                as List? ??
            [];
        return [
          if (row['price'] != null)
            Text(
              '${bi("Unit price", "سعر الوحدة")} · ${page.fmt(row["price"])} $currency',
            ),
          supplier,
          pick('site', bi('Supplier site', 'موقع المورد'), {
            for (final site in sites) site['name']: site['name'],
          }),
          field(
            'number',
            bi('Supplier invoice number', 'رقم فاتورة المورد'),
            max: 60,
          ),
          day('day', bi('Invoice date', 'تاريخ الفاتورة')),
          quantity,
          total,
          Text(
            bi(
              'Match the exact net price to this posted receipt. Submit and approve the invoice in AP.',
              'طابق صافي القيمة مع الاستلام المرحّل، ثم أرسل واعتمد الفاتورة من الموردين.',
            ),
          ),
        ];
      case 'counted':
        return [
          quantity,
          field('note', bi('Evidence / explanation', 'الإثبات أو التفسير')),
          field(
            'amount',
            bi('Value if previously empty', 'القيمة إن كان الرصيد صفراً'),
            cash: true,
            required: false,
          ),
        ];
      case 'ship':
        return [
          day('day', bi('Ship date', 'تاريخ الشحن')),
          quantity,
          field(
            'handover',
            bi('Carrier / handover reference', 'الناقل أو مرجع التسليم'),
            max: 120,
            required: false,
          ),
          Text(
            bi(
              'Ship up to ${row["qty"]}. The rest stays reserved for a separate shipment. A different employee confirms delivery.',
              'يمكن شحن حتى ${row["qty"]}. يبقى المتبقي محجوزاً لشحنة مستقلة ويؤكد موظف آخر الاستلام.',
            ),
          ),
        ];
      case 'approve':
        return [
          Text(
            row['kind'] == 'transfer'
                ? bi(
                    'Reserve these units for picking.',
                    'ستُحجز الكمية للتجهيز.',
                  )
                : bi(
                    'Record this movement using current availability and valuation.',
                    'سجّل الحركة حسب الإتاحة والتكلفة الحالية.',
                  ),
          ),
          if (financial(row['kind']) &&
              row['existingGL'] != true &&
              [
                'stock',
                'consumable',
              ].contains(page.find('items', row['item'])?['kind']) &&
              (row['originalKind'] ??
                      page.find('docs', row['original'])?['kind']) !=
                  'project')
            finalCheck,
          if (['project', 'capitalize'].contains(row['kind']) ||
              (row['originalKind'] ??
                      page.find('docs', row['original'])?['kind']) ==
                  'project')
            Text(bi('This creates a final journal.', 'ينشئ قيداً نهائياً.')),
        ];
      case 'cancel':
        return [
          Text(
            bi(
              'Cancel this request and release any reservation or count freeze.',
              'إلغاء الطلب وفك الحجز أو إيقاف تجميد الجرد.',
            ),
          ),
        ];
      case 'pick':
        return [
          Text(
            bi(
              'Confirm the reserved quantity is ready to ship.',
              'تأكيد تجهيز الكمية المحجوزة للشحن.',
            ),
          ),
        ];
      case 'final':
        return [
          Text(
            bi(
              'Post the linked draft to the General Ledger.',
              'ترحيل المسودة المرتبطة إلى الأستاذ العام.',
            ),
          ),
        ];
      case 'import':
        return [
          Text(
            page.manager
                ? bi(
                    'Save and post ${widget.batch!.length} opening balances.',
                    'حفظ وترحيل ${widget.batch!.length} رصيد افتتاحي.',
                  )
                : bi(
                    'Review ${widget.batch!.length} opening lines. They will be sent for approval.',
                    'راجع ${widget.batch!.length} سطراً قبل إرسالها للاعتماد.',
                  ),
          ),
          _table(
            [
              bi('Ref', 'المرجع'),
              bi('SKU', 'كود الصنف (SKU)'),
              bi('Quantity', 'الكمية'),
              currency,
              bi('GL', 'الأستاذ العام'),
            ],
            [
              for (final r in widget.batch!)
                [
                  Text(r['ref']),
                  Text(
                    widget.support['codes']?[r['item']] ?? page.sku(r['item']),
                  ),
                  Text(r['qty']),
                  Text(page.fmt(r['amount'])),
                  Text(r['existingGL'] ? '✓' : r['offset']?.join('-') ?? '—'),
                ],
            ],
          ),
        ];
      default:
        return movement();
    }
  }

  Widget stockPreview(Data current) {
    final units =
        _qty(x['qty']) * (x['packs'] == true ? _qty(current['pack']) : 1);
    final uom = current['uom'] ?? '';
    if (a == 'pr')
      return Text(
        '${bi("Requested units", "الوحدات المطلوبة")} · ${_displayQty(units)} $uom',
      );
    final free = page.paged
        ? _qty(widget.support['available'])
        : formPositions
              .where((p) => p['item'] == current['id'])
              .fold<num>(0, (sum, p) => sum + _qty(p['available']));
    final delta = switch (a) {
      'move' || 'loss' => 0,
      'supplier_return' when x['hold'] == true => 0,
      'adjust' when x['direction'] == 'in' => units,
      'receive' || 'return' || 'delivery' || 'opening' || 'release' =>
        x['hold'] == true ||
                (x['expiry'] != null &&
                    (x['expiry'] as String).compareTo(today) < 0)
            ? 0
            : units,
      _ => -units,
    };
    final after = free + delta;
    return Wrap(
      spacing: 24,
      runSpacing: 8,
      children: [
        RecordValue(
          label: bi('Available now', 'المتاح الآن'),
          value: '${_displayQty(free)} $uom',
        ),
        RecordValue(
          label: a == 'transfer'
              ? bi('After reservation', 'بعد الحجز')
              : bi('Expected available', 'المتاح المتوقع'),
          value: after < 0
              ? bi(
                  'Short by ${_displayQty(-after)} $uom',
                  'عجز ${_displayQty(-after)} $uom',
                )
              : '${_displayQty(after)} $uom',
        ),
      ],
    );
  }

  List<Widget> movement() {
    final current = product;
    final task = x['task'];
    final selected = page.paged
        ? selectedRefs['dest']
        : destinations.where((v) => v['id'] == x['dest']).firstOrNull;
    final dev = page.rows('devices').where((v) => v['task'] == task);
    final tracked = current != null && current['tracking'] != 'none';
    final capture =
        ['opening', 'receive'].contains(a) ||
        a == 'adjust' && x['direction'] == 'in' ||
        a == 'count' && lots.isEmpty;
    final role = page.admin;
    return [
      if (page.paged && current != null)
        RecordValue(label: bi('Item', 'الصنف'), value: page.caption(current))
      else if (!fromOriginal &&
          widget.position == null &&
          row['kind'] != 'order')
        pick('item', bi('Item', 'الصنف'), {
          for (final i in options) i['id']: page.caption(i),
        }),
      if (current != null) ...[
        if (a == 'adjust')
          pick('direction', bi('Direction', 'الاتجاه'), {
            'in': bi('Increase', 'زيادة'),
            'out': bi('Decrease', 'نقص'),
          }),
        if (a == 'supplier_return')
          check('hold', bi('Return from quarantine', 'رد من رصيد الفحص')),
        if (useBin && !capture) ...[
          pick(
            'position',
            bi('Source bin · lot · units', 'موقع المصدر والدفعة والكمية'),
            {
              for (final (index, p) in lots.indexed)
                index:
                    '${_binLabel(p["bin"])} · ${p["lot"]} · ${a == "count"
                        ? ""
                        : p["bucket"] == "hold"
                        ? p["qty"]
                        : p["available"]} ${p["expiry"] ?? ""}',
            },
          ),
        ] else if (!['pr', 'loss'].contains(a))
          pick('bin', bi('Bin', 'موقع التخزين'), {
            for (final k in store['bins']) k: _binLabel(k),
          }),
        if (capture && tracked) ...[
          field('lot', _stockLabel(current['tracking']), max: 80),
          if (current['expires'] == true)
            day('expiry', bi('Expiry date', 'تاريخ الصلاحية')),
        ],
        if (a == 'move')
          pick('target', bi('Destination bin', 'الموقع المستلم'), {
            for (final k in store['bins'])
              if (k != x['bin']) k: _binLabel(k),
          }),
        if (a == 'transfer') ...[
          pick('dest', bi('Destination warehouse', 'المخزن المستلم'), {
            for (final w in destinations) w['id']: w['code'],
          }),
          if (selected != null)
            pick('target', bi('Destination bin', 'الموقع المستلم'), {
              for (final k
                  in (page.paged ? selected['sites'] : selected['bins']))
                k: _binLabel(k),
            }),
          if (page.paged
              ? widget.support['hasDestination'] != true
              : destinations.isEmpty)
            Text(_stockError(const PostgrestException(message: 'inv_dest'))),
        ],
        if (a == 'receive' && owned) ...[
          pick(
            'order',
            bi('Open PO · remaining units', 'أمر شراء مفتوح والكمية المتبقية'),
            {
              for (final p in orders)
                p['id']: '${p["code"]} · ${p["supplier"]} · ${p["balance"]}',
            },
          ),
          if (orders.isEmpty)
            Text(
              bi(
                'Start in Purchasing and AP to request stock and create the order.',
                'ابدأ من المشتريات والموردين بطلب شراء ثم إنشاء أمر.',
              ),
            ),
        ],
        if (a == 'pr') ...[
          field(
            'price',
            bi('Price per ${current["uom"]}', 'سعر الوحدة ${current["uom"]}') +
                ' ($currency)',
            cash: true,
          ),
          if (role) supplier,
        ],
        if (a == 'project') ...[
          pick('task', bi('Project and task', 'المشروع والمهمة'), {
            for (final t in page.rows('tasks'))
              if (t['unit'] == store['unit']) t['id']: t['label'],
          }),
          if (dev.isNotEmpty || page.paged && task != null)
            pick('device', bi('Device', 'الجهاز'), {
              for (final v in dev) v['id']: v['label'],
            }, optional: true),
        ],
        if (a == 'repair')
          pick('repair', bi('Vehicle and repair', 'السيارة والإصلاح'), {
            for (final r in page.rows('repairs'))
              if (r['unit'] == store['unit']) r['id']: r['label'],
          }),
        if (a == 'loan') ...[
          employee,
          day('due', bi('Due back', 'تاريخ الرد')),
        ],
        if (a == 'capitalize')
          pick('book', bi('Corporate book', 'دفتر الأصول'), {
            for (final r
                in page.paged
                    ? _rows(widget.support, 'books')
                    : page.rows('books'))
              if (r['unit'] == store['unit']) r['code']: r['code'],
          }),
        if (['pr', 'receive'].contains(a) &&
            _qty(current['pack']) > 1 &&
            current['tracking'] != 'serial')
          check(
            'packs',
            bi(
              'Enter packs of ${current["pack"]} ${current["uom"]}',
              'إدخال بالعبوة · ${current["pack"]} ${current["uom"]}',
            ),
          ),
        if (a != 'count') quantity,
        if (a == 'opening' && owned) ...[
          total,
          check(
            'existingGL',
            bi(
              'Already recorded in GL. Stock only.',
              'مثبت بالأستاذ مسبقاً. أدخل المخزون فقط.',
            ),
          ),
          if (x['existingGL'] != true)
            account(
              'offset',
              bi('Opening equity', 'حقوق الملكية الافتتاحية'),
              'Equity',
            ),
        ],
        if (a == 'adjust' &&
            owned &&
            x['direction'] == 'in' &&
            _qty(current['owned']) == 0)
          total,
        if (['receive', 'return', 'delivery'].contains(a))
          check('hold', bi('Hold for inspection', 'حجز للفحص')),
        if (a != 'count' &&
            _qty(x['qty']) > 0 &&
            (a != 'adjust' || x['direction'] != null))
          stockPreview(current),
        field('ref', bi('Reference', 'المرجع'), max: 50),
        day('day', bi('Date', 'التاريخ')),
        field(
          'note',
          bi('Reason or evidence', 'السبب أو الإثبات'),
          max: 250,
          required:
              [
                'adjust',
                'loss',
                'supplier_return',
                'loan',
                'project',
                'repair',
                'issue',
              ].contains(a) ||
              x['existingGL'] == true,
        ),
        if (a == 'count')
          Text(
            page.manager
                ? bi(
                    'This bin stays frozen until you save the count.',
                    'يظل الموقع مجمداً حتى تحفظ الكمية الفعلية.',
                  )
                : bi(
                    'Freeze this bin until a second employee approves the count.',
                    'سيتم تجميد الموقع لحين اعتماد الجرد من موظف آخر.',
                  ),
          )
        else if (!page.manager &&
            (['adjust', 'transfer', 'loss'].contains(a) || !role && !immediate))
          Text(
            bi(
              'This sends a request for review. Stock stays unchanged until approval.',
              'سيتم إرسال الطلب للمراجعة. يتغير الرصيد بعد الاعتماد.',
            ),
          )
        else if (['project', 'capitalize'].contains(a) ||
            a == 'return' && row['kind'] == 'project')
          Text(bi('This records a final journal.', 'سيتم تسجيل قيد نهائي.'))
        else if (owned && financial(a) && x['existingGL'] != true)
          page.manager
              ? Text(
                  bi(
                    'Saving posts the inventory journal.',
                    'يُرحّل قيد المخزون عند الحفظ.',
                  ),
                )
              : finalCheck,
      ],
    ];
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      _failure = null;
      busy = true;
    });
    try {
      final data = Data.of(x)..remove('position');
      for (final k in ['price', 'amount']) {
        if ((data[k] ?? '') != '')
          data[k] = minor(data[k], page.data['scale']).toString();
        else
          data.remove(k);
      }
      for (final k in ['minimum', 'maximum']) if (data[k] == '') data.remove(k);
      if (a == 'import') data['rows'] = widget.batch;
      if (a == 'activate' &&
              owned &&
              ![
                'account',
                'expense',
                'accrual',
                'variance',
              ].every(data.containsKey) ||
          a == 'opening' &&
              owned &&
              x['existingGL'] != true &&
              x['offset'] == null)
        throw FormatException(
          bi('Choose every required account.', 'اختر كل الحسابات المطلوبة.'),
        );
      if (a == 'loan' && data['due'] == null ||
          ['opening', 'receive'].contains(a) &&
              product?['expires'] == true &&
              data['expiry'] == null)
        throw FormatException(
          bi('Select the required dates.', 'اختر التواريخ المطلوبة.'),
        );
      if (a == 'adjust' &&
          data['direction'] == 'in' &&
          product?['tracking'] == 'none')
        data.remove('lot');
      if (!document &&
          ![
            'store',
            'bin',
            'state',
            'access',
            'activate',
            'item',
            'link',
            'reject_item',
            'enable',
            'import',
          ].contains(a) &&
          product == null)
        throw FormatException(bi('Select an item.', 'اختر صنفاً.'));
      final action =
          document ||
              [
                'store',
                'bin',
                'state',
                'access',
                'activate',
                'item',
                'link',
                'reject_item',
                'import',
              ].contains(a)
          ? a
          : a == 'enable'
          ? 'link'
          : 'new';
      final saved = await page.host.widget.request('inv_$action', data);
      if (mounted) Navigator.pop(context, Data.from(saved as Map));
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          _failure = e;
        });
    }
  }

  String get title => a == 'activate' && product?['state'] == 'active'
      ? bi('Link accounts', 'ربط الحسابات')
      : _stockLabel(a);

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final close = busy ? null : () => Navigator.pop(context);
    final text = MediaQuery.textScalerOf(context).scale(16);
    final full = MediaQuery.sizeOf(context).width < 510 || text > 24;
    final submitLabel =
        a == 'match' ||
            a == 'final' ||
            a == 'approve' ||
            a == 'ship' ||
            a == 'pick' ||
            a == 'cancel' ||
            a == 'count' ||
            a == 'activate' ||
            a == 'reject_item'
        ? title
        : page.manager
        ? bi('Save', 'حفظ')
        : a == 'import' ||
              ['adjust', 'loss', 'transfer'].contains(a) ||
              !page.admin &&
                  !immediate &&
                  !['item', 'enable', 'counted'].contains(a)
        ? bi('Submit for review', 'إرسال للمراجعة')
        : bi('Save', 'حفظ');
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: EdgeInsets.all(full ? 6 : 22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 690),
          child: Padding(
            padding: EdgeInsets.all(full ? 10 : 18),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(title: title, onClose: close),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        0,
                        14,
                        12,
                        14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          if (a == 'item')
                            RecordValue(
                              label: bi('Warehouse', 'المخزن'),
                              value: [
                                store['code'],
                                store['name'],
                              ].whereType<String>().join(' · '),
                            )
                          else if (a != 'store')
                            Text(
                              [
                                store['code'],
                                row['ref'] ?? row['code'],
                                if (product != null) page.caption(product!),
                                if (row['qty'] != null && a != 'counted')
                                  '${row["qty"]}',
                              ].whereType<String>().join('  ·  '),
                              style: const TextStyle(
                                color: financeOliveDark,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ...fields(),
                        ],
                      ),
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (error.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: const TextStyle(color: _financeError),
                      ),
                    ),
                  ActionFooter(
                    actions: [
                      OutlinedButton(
                        onPressed: close,
                        child: Text(bi('Cancel', 'إلغاء')),
                      ),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(submitLabel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
