part of 'catalog_entry.dart';

Iterable<String> catalogPresets(String key) =>
    key == 'category' ? _itemFamilies.keys : _starter[key] ?? const [];

/// Inventory movements and the entry landing page share _EntryForm and
/// _CatalogRegister. The server resolves the current user's permissions.
class WarehouseCatalog {
  const WarehouseCatalog({
    required this.request,
    required this.userId,
    required this.storeId,
  });
  final CatalogRequest request;
  final String userId;
  final int storeId;
  Future<bool> edit(
    BuildContext context,
    bool asset, {
    Data? row,
    Data? variant,
  }) async {
    final result = await showWorkspaceDialog<Data>(
      context: context,
      builder: (_) => _EntryForm(
        asset: asset,
        manager: true,
        registers: true,
        details: true,
        request: request,
        row: row,
        variant: variant,
        draftKey: FormDraftKey(
          userId: userId,
          companyId: 'warehouse-$storeId',
          entity: asset ? 'catalog-asset' : 'catalog-item',
          recordId: row != null
              ? "edit-${row['id']}-${row['version']}"
              : variant != null
              ? "variant-${variant['id']}"
              : null,
        ),
      ),
    );
    if (result != null && context.mounted) {
      showFeedback(
        context,
        row != null
            ? bi('Changes saved', 'تم حفظ التعديلات')
            : asset
            ? bi('Asset saved', 'تم حفظ الأصل')
            : bi('Item saved', 'تم حفظ الصنف'),
      );
    }
    return result != null;
  }

  Widget register(
    BuildContext context,
    bool asset,
    VoidCallback back, {
    Future<bool> Function(Data row)? accounting,
    VoidCallback? accountingTools,
    CatalogRequest Function(int store)? forStore,
    bool manage = true,
    bool canCreate = true,
  }) => _CatalogRegister(
    key: ValueKey((storeId, asset, accounting != null)),
    asset: asset,
    manager: manage,
    accounting: accounting,
    accountingTools: accountingTools,
    canCreate: canCreate,
    forStore: forStore,
    details: true,
    request: request,
    open: (asset, {row, variant}) {
      final id = row?['store'];
      final catalog = id is int && id != storeId && forStore != null
          ? WarehouseCatalog(request: forStore(id), userId: userId, storeId: id)
          : this;
      return catalog.edit(context, asset, row: row, variant: variant);
    },
    back: back,
  );

  Future<void> showRegister(BuildContext context, bool asset) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (page) =>
            register(page, asset, () => Navigator.of(page).pop()),
      ),
    );
  }
}

/// An anchored list keeps the form stationary while searching. The text field
/// stays focused for arrow/enter navigation, including when the list opens up.
class _ChoicePopup extends StatefulWidget {
  const _ChoicePopup({
    required super.key,
    required this.editor,
    required this.id,
    required this.input,
  });
  final _EntryFormState editor;
  final String id;
  final Widget input;
  @override
  State<_ChoicePopup> createState() => _ChoicePopupState();
}

class _ChoicePopupState extends State<_ChoicePopup> {
  final portal = OverlayPortalController();
  final scroll = ScrollController();
  int highlighted = -1;
  Timer? _timer;
  int _revision = 0;
  String? _requested;
  void _search() {
    final query = editor.fields[id]!.text.trim();
    final scope = editor.choiceScope(id);
    final key = jsonEncode([query, scope]);
    if (key == _requested) return;
    _requested = key;
    final revision = ++_revision;
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: query.isEmpty ? 80 : 250), () async {
      final field = id.startsWith('buy.') ? id.split('.').last : id;
      try {
        final result = await editor.widget.request('choices', {
          'kind': editor.scopeKind,
          'field': field,
          'scope': scope,
          'search': query,
          'limit': registerPageSize,
        });
        if (!mounted || revision != _revision || !portal.isShowing) return;
        final rows = (result?['rows'] as List? ?? const []).cast<Data>();
        setState(() {
          highlighted = -1;
          editor.suggestions = [
            for (final entry in editor.suggestions)
              if (entry['field'] != field) entry,
            for (final entry in rows)
              if (entry['field'] == field) entry,
          ];
        });
      } catch (_) {
        // Always allow manual entry and the built-in choices when offline.
        if (mounted && revision == _revision) _requested = null;
      }
    });
  }

  _EntryFormState get editor => widget.editor;
  String get id => widget.id;
  FocusNode get focus => editor.focusNodes[id]!;
  String get typed => editor.value(id);
  List<String> get matches {
    final list = editor.choices(id), term = _norm(typed);
    if (term.isEmpty) return list.take(registerPageSize).toList();
    return list
        .where((s) => _norm(s).contains(term))
        .take(registerPageSize)
        .toList();
  }

  bool get canAdd =>
      editor.widget.manager &&
      typed.isNotEmpty &&
      !editor.choices(id).any((s) => _norm(s) == _norm(typed));
  @override
  void initState() {
    super.initState();
    focus.addListener(focusChange);
    editor.fields[id]!.addListener(textChange);
  }

  void focusChange() {
    if (!focus.hasFocus) {
      hide();
    } else {
      open();
    }
  }

  void textChange() {
    if (focus.hasFocus) {
      open();
    }
  }

  void open() {
    _search();
    highlighted = -1;
    if (scroll.hasClients) scroll.jumpTo(0);
    portal.show();
  }

  void hide() {
    _timer?.cancel();
    _requested = null;
    ++_revision;
    if (portal.isShowing) portal.hide();
    highlighted = -1;
  }

  @override
  void dispose() {
    _timer?.cancel();
    focus.removeListener(focusChange);
    editor.fields[id]?.removeListener(textChange);
    scroll.dispose();
    super.dispose();
  }

  void select(String choice) {
    editor.put(id, choice);
    hide();
  }

  void add() {
    if (!canAdd || editor.savingChoices.contains(id)) return;
    editor.remember(id, typed);
    hide();
  }

  double get extent =>
      math.max(46, MediaQuery.textScalerOf(context).scale(17) * 1.55 + 16);
  KeyEventResult keyboard(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.escape && portal.isShowing) {
      hide();
      return KeyEventResult.handled;
    }
    final list = matches;
    final n = list.length + (canAdd ? 1 : 0);
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      if (!portal.isShowing) open();
      if (n > 0) {
        setState(
          () => highlighted = k == LogicalKeyboardKey.arrowDown
              ? (highlighted + 1) % n
              : highlighted <= 0
              ? n - 1
              : highlighted - 1,
        );
        if (scroll.hasClients) {
          final top = highlighted * extent, bottom = top + extent;
          final end = scroll.offset + scroll.position.viewportDimension;
          if (top < scroll.offset || bottom > end) {
            scroll.jumpTo(
              (top < scroll.offset
                      ? top
                      : bottom - scroll.position.viewportDimension)
                  .clamp(0.0, scroll.position.maxScrollExtent),
            );
          }
        }
      }
      return KeyEventResult.handled;
    }
    if (portal.isShowing &&
        (k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter)) {
      if (highlighted >= 0 && highlighted < list.length) {
        select(list[highlighted]);
      } else if (highlighted == list.length && canAdd) {
        add();
      } else if (list.length == 1) {
        select(list.first);
      } else {
        hide();
        focus.nextFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return TapRegion(
      groupId: this,
      onTapOutside: (_) => hide(),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: keyboard,
        child: OverlayPortal.overlayChildLayoutBuilder(
          controller: portal,
          overlayChildBuilder: menu,
          child: Listener(
            onPointerDown: (_) {
              if (!focus.hasFocus) focus.requestFocus();
              open();
            },
            child: widget.input,
          ),
        ),
      ),
    );
  }

  Widget menu(BuildContext context, OverlayChildLayoutInfo info) {
    final rect = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final screen = info.overlaySize;
    final below =
        screen.height -
        MediaQuery.viewInsetsOf(context).bottom -
        rect.bottom -
        12;
    final above = rect.top - MediaQuery.paddingOf(context).top - 12;
    final up = below < 210 && above > below;
    final room = math.min(282.0, up ? above : below);
    final list = matches;
    final n = list.length + (canAdd ? 1 : 0);
    if (room < 36 || n == 0) return const SizedBox.shrink();
    final width = math.min(screen.width - 16, math.max(rect.width, 270.0));
    final left =
        (Directionality.of(context) == TextDirection.rtl
                ? rect.right - width
                : rect.left)
            .clamp(8.0, math.max(8.0, screen.width - width - 8));
    return Positioned(
      left: left.toDouble(),
      width: width,
      top: up ? null : rect.bottom + 5,
      bottom: up ? screen.height - rect.top + 5 : null,
      child: TextFieldTapRegion(
        child: TapRegion(
          groupId: this,
          child: Material(
            elevation: 7,
            color: Colors.white,
            shadowColor: const Color(0x40000000),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: Color(0xffa1b295)),
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: math.min(room, extent * n + 2),
              child: Scrollbar(
                controller: scroll,
                thumbVisibility: extent * n > room,
                child: ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  itemExtent: extent,
                  itemCount: n,
                  itemBuilder: (context, i) {
                    final isAdd = i == list.length;
                    final current = !isAdd && _norm(typed) == _norm(list[i]);
                    return InkWell(
                      key: isAdd
                          ? ValueKey('remember-$id')
                          : ValueKey('pick-$id-${list[i]}'),
                      onTap: isAdd ? add : () => select(list[i]),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: i == highlighted
                              ? financeSelection
                              : current || isAdd
                              ? financeSoft
                              : Colors.white,
                          border: const Border(
                            bottom: BorderSide(color: Color(0xffe7ebe5)),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        child: Row(
                          children: [
                            if (isAdd) ...[
                              const Icon(Icons.add, size: 19),
                              const SizedBox(width: 7),
                            ],
                            Expanded(
                              child: Text(
                                isAdd
                                    ? bi(
                                        'Save “$typed”',
                                        'إضافة «$typed» للقائمة',
                                      )
                                    : list[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isAdd
                                      ? financeOliveDark
                                      : const Color(0xff1d2d24),
                                  fontWeight: current || isAdd
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            if (current)
                              const Icon(
                                Icons.check,
                                size: 19,
                                color: financeOlive,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _Layout on _EntryFormState {
  void choosePane(String key) {
    FocusManager.instance.primaryFocus?.unfocus();
    refresh(() => pane = key);
  }

  Widget paneBar() {
    final available =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final missing = issues.map((key) => paneFields[key]).toSet();
    final fontSize = MediaQuery.textScalerOf(context).scale(16);
    if (available < 540 || fontSize > 23) {
      return DropdownButton<String>(
        key: const ValueKey('compact-editor-section'),
        value: pane,
        isExpanded: true,
        itemHeight: null,
        onChanged: (key) {
          if (key != null) choosePane(key);
        },
        items: [
          for (final entry in panes.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(
                entry.value.$1 + (missing.contains(entry.key) ? ' *' : ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      );
    }
    final buttons = Wrap(
      spacing: 7,
      runSpacing: 6,
      children: [
        for (final entry in panes.entries)
          Semantics(
            selected: entry.key == pane,
            child: OutlinedButton(
              key: ValueKey('section-${entry.key}'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                foregroundColor: entry.key == pane
                    ? Colors.white
                    : financeOliveDark,
                backgroundColor: entry.key == pane
                    ? financeOliveDark
                    : Colors.white,
                side: BorderSide(
                  color: entry.key == pane
                      ? financeOliveDark
                      : const Color(0xffbcc7b6),
                ),
              ),
              onPressed: () => choosePane(entry.key),
              child: Text(
                entry.value.$1 +
                    (missing.contains(entry.key) && entry.key != pane
                        ? ' *'
                        : ''),
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: MediaQuery.sizeOf(context).width < 720
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: buttons,
            )
          : buttons,
    );
  }

  Widget grid(List<Widget> children, {int columns = 3}) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final count = (box.maxWidth / ((columns == 2 ? 360 : 265) * scale))
          .floor()
          .clamp(1, columns);
      final w = (box.maxWidth - 14 * (count - 1)) / count;
      return Wrap(
        spacing: 14,
        runSpacing: 16,
        children: [
          for (final child in children) SizedBox(width: w, child: child),
        ],
      );
    },
  );

  Widget entryRow(List<Widget> children, {int columns = 3}) => Padding(
    padding: const EdgeInsets.only(bottom: 15),
    child: grid(children, columns: columns),
  );

  Widget baseFields() {
    final asset = widget.asset;
    final id = lots.isEmpty ? 'quick' : lots.first;
    final prefix = 'buy.$id.';
    if (widget.manager) values.putIfAbsent('${prefix}currency', () => 'EGP');
    final code = asset ? 'number' : 'code';
    final serial = asset ? 'serial' : 'barcode';
    final qty = asset ? value('units') : value('${prefix}quantity');
    final price = value('${prefix}price');
    final amount = price.isEmpty || qty.isEmpty
        ? ''
        : _purchaseTotal(price, qty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        entryRow([
          field(
            asset ? 'description' : 'name',
            asset
                ? bi('Asset name', 'اسم الأصل')
                : bi('Item name', 'اسم الصنف'),
            required: true,
            focus: true,
          ),
          field(
            'category',
            bi('Category', 'التصنيف'),
            required: !asset,
            max: 70,
          ),
          field('type', bi('Type', 'النوع')),
        ]),
        if (canTrack) trackingSelector(),
        entryRow([
          field(
            code,
            asset
                ? bi('Asset code', 'كود الأصل')
                : bi('Item code (SKU)', 'كود الصنف (SKU)'),
            generate: !lockedCode,
            required: true,
            max: asset ? 50 : 48,
          ),
          if (!canTrack || individual)
            field(
              serial,
              individual
                  ? bi('Serial for unit 1', 'مسلسل القطعة 1')
                  : asset
                  ? bi('Serial number', 'الرقم المسلسل')
                  : bi('Barcode', 'الباركود'),
              generate: !lockedCode,
              required: individual,
              max: individual && !lockedCode
                  ? 24
                  : asset
                  ? 140
                  : 80,
            )
          else if (primaryBarcode.isNotEmpty)
            BarcodePreview(primaryBarcode),
        ], columns: 2),
        if (asset)
          entryRow([
            field(
              'location',
              bi('Location', 'مكان الأصل'),
              required: true,
              max: 120,
            ),
            field(
              'units',
              lockedCode
                  ? bi('New total for this row', 'الكمية بعد التعديل')
                  : bi('Quantity', 'الكمية'),
              required: true,
              max: 6,
            ),
            field('condition', bi('Condition', 'حالة الأصل')),
          ])
        else
          entryRow([
            field('uom', bi('Unit', 'وحدة الصرف'), required: true, max: 16),
            field(
              'pack',
              bi('Units per pack', 'عدد الوحدات في العبوة'),
              required: true,
              max: 6,
            ),
            choice('kind', bi('Use', 'استخدام الصنف'), {
              'stock': bi('Stock item', 'صنف بالمخزن'),
              'consumable': bi('Consumable', 'مستهلكات'),
              'tool': bi('Tool on loan', 'عهدة'),
              'customer': bi('Customer property', 'ملك العميل'),
            }),
          ]),
        if (widget.manager) ...[
          entryRow([
            field(
              '${prefix}price',
              lots.length > 1
                  ? bi(
                      'Unit price • first purchase',
                      'سعر الوحدة في أول فاتورة',
                    )
                  : bi('Purchase price per unit', 'سعر شراء الوحدة'),
              max: 120,
            ),
            if (!asset)
              field(
                '${prefix}quantity',
                lots.length > 1
                    ? bi('First purchase quantity', 'كمية أول فاتورة')
                    : bi('Quantity purchased', 'الكمية المشتراة'),
                max: 120,
              ),
            currency(prefix),
            if (asset)
              field(
                estimatedLifeKey,
                bi('Estimated life (years)', 'العمر المتوقع بالسنوات'),
                max: 10,
              ),
          ]),
          if (amount.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${bi("Total", "إجمالي الشراء")}   $amount  ${value('${prefix}currency')}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: financeOliveDark,
                ),
              ),
            ),
        ],
        entryRow([descriptionField()], columns: 1),
        if (batch) ...unitSerialFields(),
        if (individual || (!canTrack && value(serial).isNotEmpty))
          BarcodePreview(
            individual
                ? primaryBarcode
                : asset
                ? normalize('serial', value('serial'))
                : labelValue(values, false),
          ),
      ],
    );
  }

  Widget currency(String prefix) =>
      choice('${prefix}currency', bi('Currency', 'العملة'), {
        'EGP': bi('EGP', 'جنيه مصري'),
        'USD': bi('USD', 'دولار أمريكي'),
        'EUR': bi('EUR', 'يورو'),
        'SAR': bi('SAR', 'ريال سعودي'),
        'AED': bi('AED', 'درهم إماراتي'),
      });

  List<Widget> purchases() {
    final asset = widget.asset;
    return [
      if (lots.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            bi('No purchase recorded yet.', 'لم يتم تسجيل شراء حتى الآن.'),
          ),
        ),
      for (final id in lots) ...lineFields(id),
      if (asset ? lots.isEmpty : lots.length < 100)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey('add-purchase'),
            onPressed: () {
              final id = lots.isEmpty ? 'quick' : const Uuid().v4();
              lots.add(id);
              values['buy.$id.currency'] ??= 'EGP';
              values['buy.$id.legacy'] = 'false';
              stage();
            },
            icon: const Icon(Icons.add),
            label: Text(bi('Add purchase', 'إضافة فاتورة شراء')),
          ),
        ),
      if (!asset) const SizedBox(height: 9),
      if (!asset)
        Text(
          bi(
            'Stock changes when you record a receipt.',
            'الكمية تضاف للرصيد عند تسجيل استلام البضاعة.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ];
  }

  List<Widget> editorInputs() {
    paneFields.clear();
    panes.clear();
    building = 'base';
    panes['base'] = (bi('Basic details', 'البيانات الأساسية'), [baseFields()]);
    if (widget.manager) {
      building = 'purchases';
      panes['purchases'] = (
        bi('Price & purchase', 'السعر والفاتورة'),
        purchases(),
      );
    }
    if (!widget.asset) {
      building = 'tracking';
      panes['tracking'] = (
        bi('Packing & tracking', 'اللون والتتبع'),
        [
          field('color', bi('Color', 'اللون'), max: 60),
          field('specification', bi('Version or size', 'المقاس أو المواصفات')),
          field('arabic', bi('Arabic name', 'الاسم بالعربي')),
          choice('tracking', bi('Tracking method', 'طريقة التتبع'), {
            'none': bi('None', 'بدون تتبع'),
            'lot': bi('Batch', 'رقم الدفعة'),
            'serial': bi('Serial number', 'الرقم المسلسل'),
          }),
          if (value('tracking') != 'none')
            CheckboxListTile(
              title: Text(bi('Require expiry date', 'تاريخ الصلاحية مطلوب')),
              value: value('expires') == 'true',
              onChanged: (v) => put('expires', v.toString()),
              contentPadding: EdgeInsets.zero,
            ),
        ],
      );
    }
    detailGroups();
    final contents = panes[pane]!.$2;
    return ['base', 'purchases'].contains(pane) ? contents : [grid(contents)];
  }
}
