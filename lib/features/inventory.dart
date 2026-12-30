part of 'finance.dart';

enum _StockArea {
  stores,
  transfers,
  mine;

  String get label => switch (this) {
    stores => bi('Warehouses', 'إدارة المخازن'),
    transfers => bi('Warehouse transfers', 'التحويلات بين المخازن'),
    mine => bi('My warehouse', 'أصناف المخزن'),
  };
  IconData get icon => switch (this) {
    stores => Icons.warehouse_outlined,
    transfers => Icons.local_shipping_outlined,
    mine => Icons.inventory_2_outlined,
  };
}

String _stockLabel(String key) => switch (key) {
  'stores' => _StockArea.stores.label,
  'transfers' => _StockArea.transfers.label,
  'mine' => _StockArea.mine.label,
  'store' => bi('Create warehouse', 'إنشاء مخزن'),
  'bin' => bi('Add bin', 'إضافة موقع تخزين'),
  'access' => bi('Assign access', 'تحديد الصلاحيات'),
  'state' => bi('Change status', 'تغيير الحالة'),
  'stock' => bi('Stock', 'الأرصدة'),
  'positions' => bi('Bins and lots', 'المواقع والدفعات'),
  'docs' => bi('Transactions', 'المستندات'),
  'control' => bi(
    'Reconcile inventory to GL',
    'مطابقة المخزون مع الأستاذ العام',
  ),
  'movements' => bi('Stock ledger', 'سجل الحركات'),
  'purchases' => bi('Purchasing and AP', 'المشتريات'),
  'review' => bi('Awaiting approval', 'بانتظار الاعتماد'),
  'item' => bi('Add item', 'إضافة صنف'),
  'enable' => bi('Enable existing item', 'تفعيل صنف موجود'),
  'activate' => bi('Approve item', 'اعتماد الصنف'),
  'reject_item' => bi('Reject item', 'رفض الصنف'),
  'link' => bi('Stock limits', 'حدود المخزون'),
  'opening' => bi('Opening balance', 'رصيد أول المدة'),
  'receive' => bi('Receive', 'استلام'),
  'issue' => bi('Issue to expense', 'صرف لمصروف'),
  'project' => bi('Issue to project', 'صرف لمشروع'),
  'repair' => bi('Issue to repair', 'صرف لإصلاح'),
  'capitalize' => bi('Historical asset transfer', 'تحويل أصل سابق'),
  'return' => bi('Return to stock', 'رد للمخزن'),
  'supplier_return' => bi('Return to supplier', 'رد للمورد'),
  'move' => bi('Move between bins', 'نقل بين مواقع التخزين'),
  'hold' => bi('Quarantine', 'حجز للفحص'),
  'release' => bi('Release hold', 'إفراج بعد الفحص'),
  'loan' => bi('Hand over custody', 'تسليم عهدة'),
  'count' => bi('Start count', 'بدء الجرد'),
  'counted' => bi('Enter count', 'إدخال نتيجة الجرد'),
  'adjust' => bi('Adjust quantity', 'تسوية الكمية'),
  'pr' => bi('Request purchase', 'طلب شراء'),
  'order' => bi('Create purchase order', 'إنشاء أمر شراء'),
  'match' => bi('Create AP draft', 'إنشاء مسودة فاتورة مورد'),
  'transfer' => bi('Request transfer', 'طلب تحويل'),
  'delivery' => bi('Receive shipment', 'استلام الشحنة'),
  'loss' => bi('Report transit loss', 'إبلاغ عن فاقد بالطريق'),
  'approve' => bi('Approve', 'اعتماد'),
  'pick' => bi('Confirm pick', 'تأكيد التجهيز'),
  'ship' => bi('Ship', 'شحن'),
  'cancel' => bi('Cancel request', 'إلغاء الطلب'),
  'final' => bi('Post to GL', 'ترحيل للأستاذ العام'),
  'draft' => bi('Draft', 'مسودة'),
  'active' => bi('Active', 'نشط'),
  'disabled' => bi('Disabled', 'معطّل'),
  'submitted' => bi('Awaiting approval', 'بانتظار الاعتماد'),
  'approved' => bi('Approved', 'معتمد'),
  'closed' => bi('Closed', 'مغلق'),
  'suspended' => bi('Suspended', 'موقوف'),
  'pending' => bi('Pending approval', 'بانتظار الاعتماد'),
  'rejected' => bi('Rejected', 'مرفوض'),
  'cancelled' => bi('Cancelled', 'ملغي'),
  'posted' => bi('Recorded', 'مسجل'),
  'reserved' => bi('Reserved', 'محجوز'),
  'picked' => bi('Picked', 'مجهز'),
  'transit' => bi('In transit', 'بالطريق'),
  'counting' => bi('Count in progress', 'جارٍ الجرد'),
  'free' => bi('Available', 'متاح'),
  'admin' => bi('Administrator', 'مسؤول'),
  'operator' => bi('Storekeeper', 'أمين مخزن'),
  'supervisor' => bi('Supervisor', 'مشرف'),
  'view' => bi('View only', 'عرض فقط'),
  'consumable' => bi('Consumable', 'مستهلكات'),
  'customer' => bi('Customer property', 'ملكية العميل'),
  'tool' => bi('Returnable tool', 'أداة عهدة'),
  'serial' => bi('Serial number', 'رقم مسلسل'),
  'lot' => bi('Lot', 'دفعة'),
  'none' => bi('No tracking', 'دون تتبع'),
  'reorder' => bi('Replenishment', 'إعادة الطلب'),
  'import' => bi('Import openings', 'رفع الأرصدة الافتتاحية'),
  'journal' => bi('View journal', 'عرض القيد'),
  'loans' => bi('Outstanding custody', 'العهد المفتوحة'),
  'export' => bi('Export Excel', 'تصدير Excel'),
  _ => key,
};
String _stockKind(String k) =>
    k == 'stock' ? bi('Stocked item', 'صنف بالمخزن') : _stockLabel(k);

String _binLabel(Object? code) => switch (code) {
  'MAIN' => bi('MAIN', 'الرئيسي (MAIN)'),
  'RECEIVING' => bi('RECEIVING', 'الاستلام (RECEIVING)'),
  'DISPATCH' => bi('DISPATCH', 'الشحن (DISPATCH)'),
  _ => code?.toString() ?? '—',
};

String _stockError(Object e) {
  if (e is FormatException) return ui(e.message);
  final k = e is PostgrestException ? e.message : '';
  return switch (k) {
    'inv_closed' => bi(
      'This inventory period is closed.',
      'فترة المخزون مغلقة.',
    ),
    'inv_accounts_required' => bi(
      'Link the item accounts in Stock before recording a valued movement.',
      'اربط حسابات الصنف من جدول المخزون قبل تسجيل حركة بقيمة.',
    ),
    'inv_period' => bi(
      'Open this Inventory month first. Openings belong in its first period.',
      'افتح الشهر في المخزون أولاً. الأرصدة الافتتاحية تخص الفترة الأولى.',
    ),
    'inv_qty' || 'inv_fields' => bi(
      'Check the quantity, dates, codes and required fields.',
      'راجع الكمية والتواريخ والرموز والحقول المطلوبة.',
    ),
    'inv_duplicate' => bi(
      'This code, barcode or reference is already in use.',
      'الكود أو الباركود أو رقم المستند مستخدم من قبل.',
    ),
    'inv_kind' => bi(
      'Check the item type and its status for this transaction.',
      'راجع نوع الصنف وحالته ومدى صلاحيته لهذه الحركة.',
    ),
    'inv_immutable' => bi(
      'This inventory record is protected against changes.',
      'سجل المخزون هذا محمي من التعديل.',
    ),
    'inv_receiving' => bi(
      'Record this stock receipt in My warehouse.',
      'افتح «أصناف المخزن» واضغط «استلام».',
    ),
    'missing_setup' => bi(
      'Complete the financial setup first.',
      'أكمل إعداد الهيكل المالي أولاً.',
    ),
    'op_book' => bi(
      'Check the asset book and business unit.',
      'راجع دفتر الأصول ووحدة الأعمال.',
    ),
    'inv_asset_purchase' => bi(
      'Request new assets through Procurement using an active item.',
      'اطلب الأصول الجديدة من المشتريات باستخدام صنف مفعّل.',
    ),
    'segment_in_use' => bi(
      'This segment is used in inventory.',
      'قيمة المقطع مستخدمة في المخزون.',
    ),
    'inv_busy' => bi(
      'Resolve open work, custody and remaining balances first.',
      'راجع مستندات المخزن المفتوحة والعهد والأرصدة المتبقية أولاً.',
    ),
    'inv_short' => bi(
      'Insufficient available quantity in this bin or shipment. Refresh and check reservations.',
      'الكمية المتاحة في الموقع أو الشحنة غير كافية. حدّث وراجع الحجوزات.',
    ),
    'inv_independent' => bi(
      'A different employee must complete this step.',
      'يلزم موظف آخر لإتمام هذه الخطوة.',
    ),
    'inv_dest' => bi(
      'Choose another active warehouse in the same legal entity and enable the item there.',
      'اختر مخزناً نشطاً آخر بنفس الكيان وفعّل الصنف فيه.',
    ),
    'inv_frozen' => bi(
      'This bin is frozen for counting. Complete or cancel the count first.',
      'الموقع قيد الجرد. أكمل الجرد أو ألغِه أولاً.',
    ),
    'inv_lot' || 'inv_serial' => bi(
      'Check the lot or serial, expiry and quantity. Use one unit per unique serial.',
      'راجع الدفعة أو الرقم المسلسل والصلاحية والكمية. وحدة واحدة لكل مسلسل فريد.',
    ),
    'inv_fefo' => bi(
      'Issue the earliest unexpired lot first.',
      'اصرف من أقرب دفعة صالحة للانتهاء أولاً.',
    ),
    'inv_expired' => bi(
      'This lot has expired. Quarantine it.',
      'انتهت صلاحية الدفعة. انقلها للفحص.',
    ),
    'inv_value' || 'ppm_amount' => bi(
      'Check the remaining cost and total value at ledger precision.',
      'راجع التكلفة المتبقية والقيمة الإجمالية بدقة الدفتر.',
    ),
    'inv_return' => bi(
      'Check the original reference, date and remaining quantity.',
      'راجع الأصل والتاريخ والكمية المتبقية.',
    ),
    'inv_date' => bi(
      'Use a date on or after the last movement for this item.',
      'اختر تاريخاً لا يسبق آخر حركة للصنف.',
    ),
    'inv_opening' => bi(
      'This location already has stock history. Use an adjustment.',
      'للموقع حركات سابقة. استخدم التسوية.',
    ),
    'inv_store' || 'inv_bin' => bi(
      'Select an active warehouse and a valid bin.',
      'اختر مخزناً نشطاً وموقعاً صحيحاً.',
    ),
    'inv_reason' => bi(
      'Enter a reason or evidence reference of at least three characters.',
      'أدخل سبباً أو مرجع مستند من ثلاثة أحرف فأكثر.',
    ),
    'inv_match' || 'supplier_changed' => bi(
      'Check supplier, posted receipt, unmatched quantity and exact net amount.',
      'راجع المورد والاستلام المرحّل والكمية غير المطابقة وصافي المبلغ.',
    ),
    'inv_order' => bi(
      'Check the open order, receipt quantity and accrual account.',
      'راجع الأمر المفتوح والكمية وحساب الاستحقاق.',
    ),
    'inv_ppm' || 'ppm_type' => bi(
      'Set up a chargeable material type on this task. Its unit and offset must match the item and inventory account.',
      'اضبط نوع مواد قابل للتحميل على المهمة بنفس الوحدة وحساب المخزون المقابل.',
    ),
    'ppm_task' || 'ppm_locked' => bi(
      'Check task dates, project status and downstream cost activity.',
      'راجع تواريخ المهمة وحالة المشروع ومعاملات التكلفة اللاحقة.',
    ),
    'ppm_funds' => bi(
      'The task budget cannot cover this issue. Review project funds.',
      'موازنة المهمة لا تكفي لهذا الصرف. راجع موازنة المشروع.',
    ),
    'inv_repair' => bi(
      'Choose an open repair in this business unit.',
      'اختر إصلاحاً مفتوحاً في وحدة الأعمال.',
    ),
    'access_denied' => bi(
      'Ask an administrator for access to this warehouse or action.',
      'اطلب من المسؤول صلاحية المخزن أو الإجراء.',
    ),
    'stale' => bi('Refresh to see the latest status.', 'حدّث لعرض آخر حالة.'),
    'period_closed' => bi(
      'Check the GL period for this date.',
      'راجع فترة الأستاذ العام لهذا التاريخ.',
    ),
    _ when e is PostgrestException && e.code == 'PGRST202' => bi(
      'Inventory has not been enabled on this database yet.',
      'لم يتم تفعيل المخزون على قاعدة البيانات بعد.',
    ),
    _ =>
      bi(
            'Refresh and check the register before retrying.',
            'حدّث وراجع السجل قبل إعادة المحاولة.',
          ) +
          (k.isEmpty ? '' : ' ($k)'),
  };
}

num _qty(Object? value) => num.tryParse('$value') ?? 0;
String _displayQty(num n) =>
    n.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
List<Data> _rows(Data value, String key) =>
    (value[key] as List? ?? const []).cast<Data>();

class _Inventory extends StatefulWidget {
  _Inventory({super.key, required this.host, required this.visible})
    : registerOpen = PageLinks.catalog(host.widget.webPath);
  final bool registerOpen;
  final _FinancePageState host;
  final bool visible;
  @override
  State<_Inventory> createState() => _InventoryState();
}

class _InventoryState extends State<_Inventory>
    with _FinanceTable, FinanceFields<_Inventory> {
  final dialogKey = GlobalKey<_StockDialogState>();
  _FinancePageState get host => widget.host;
  _StockArea get area => host.stockArea;
  int? get store => host.stockStore;
  int? get item => host.stockItem;
  String get tab => host.stockTab;
  bool busy = false;
  String filter = '';
  Object? _failure;
  String get error => _failure == null ? '' : _stockError(_failure!);
  String Function()? _notice;
  String get status => _notice?.call() ?? '';
  final query = TextEditingController();
  Data data = {};
  final scroll = ScrollController();
  List<Object?> cursors = [null];
  int revision = 0;
  Timer? debounce;
  String? requestedView;
  bool get paged => data['paged'] == true;
  String get view => widget.registerOpen
      ? 'catalog'
      : area == _StockArea.mine
      ? tab
      : area.name;
  Future<Data> fetch(Data params) async =>
      await host.widget.request('inv_load', {
            'limit': registerPageSize,
            ...params,
          })
          as Data;

  Future<Data?> pickRemote(
    String title,
    String action, {
    Data args = const {},
    int? at,
  }) {
    final stores = action == 'stores';
    final ref = const {
      'employee',
      'task',
      'repair',
      'device',
      'supplier',
      'dest',
      'book',
      'order',
    }.contains(action);
    final position = action == 'position';
    return showWorkspaceDialog<Data>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _InventoryPicker(
        fetch: fetch,
        title: title,
        request: stores
            ? {'view': 'stores', 'picker': true}
            : {
                'view': position ? 'positions' : 'lookup',
                if (position) 'picker': true,
                'store': at ?? store,
                'action': action,
                ...args,
              },
        field: position
            ? 'positions'
            : stores
            ? 'stores'
            : ref
            ? 'options'
            : 'items',
        label: (r) => position
            ? _lotLabel(r)
            : stores
            ? '${r["code"]} · ${r["name"]}'
            : ref
            ? r['label']
            : caption(r),
      ),
    );
  }

  void searchChanged(String value) {
    debounce?.cancel();
    if (!paged) {
      setState(() {});
      return;
    }
    ++revision;
    setState(() => busy = true);
    debounce = Timer(
      const Duration(milliseconds: 300),
      () => refresh(reset: true),
    );
  }

  void filterBy(String value) {
    setState(() => filter = value);
    if (paged) refresh(reset: true);
  }

  Future<void> switchStore() async {
    final choice = await pickRemote(bi('Warehouse', 'المخزن'), 'stores');
    if (mounted && choice != null && choice['id'] != store)
      navigate(area, view: tab, at: choice['id']);
  }

  bool get manager => host.widget.inventoryOnly;
  bool get admin => data['admin'] == true;
  List<Data> rows(String key) => _rows(data, key);
  Data? find(String key, Object? id) =>
      rows(key).where((r) => r['id'] == id).firstOrNull;
  Data? get warehouse => find('stores', store);
  bool get writable =>
      warehouse?['state'] == 'active' && warehouse?['role'] != 'view';
  bool get supervisor => admin || warehouse?['role'] == 'supervisor';
  List<Data> get links =>
      rows('links').where((l) => l['store'] == store).toList();
  List<Data> get items => rows('items')
      .where(
        (i) =>
            i['entity'] == warehouse?['entity'] &&
            links.any((l) => l['item'] == i['id']),
      )
      .toList();
  String sku(dynamic id) => find('items', id)?['code'] ?? '—';
  String wh(dynamic id) =>
      find('stores', id)?['code'] ??
      rows('destinations').where((w) => w['id'] == id).firstOrNull?['code'] ??
      '—';
  String fmt(dynamic value) => value == null
      ? '—'
      : GroupedAmount.display(money(value, data['scale'] ?? 2));
  String displayName(Data i) {
    final arabic = (i['arabic'] as String?)?.trim();
    return catalogName({
      ...i,
      'name': arabic == null || arabic.isEmpty
          ? i['name']
          : bi(i['name'], arabic),
    }, false);
  }

  String caption(Data i) => '${i['code']} · ${displayName(i)}';
  bool hits(Iterable values) =>
      paged ||
      query.text.trim().isEmpty ||
      values.join(' ').toLowerCase().contains(query.text.trim().toLowerCase());
  List<Data> get positions =>
      rows('positions').where((p) => p['store'] == store).toList();
  List<Data> get docs => rows(
    'docs',
  ).where((d) => d['store'] == store || d['dest'] == store).toList();
  List<Data> get purchases =>
      rows('purchases').where((p) => p['store'] == store).toList();
  bool linked(Data d) => item == null || item == d['item'];
  List<Data> get results => paged
      ? items
      : items
            .where(
              (i) => hits([
                i['code'],
                i['name'],
                i['arabic'],
                i['color'],
                i['specification'],
                i['notes'],
                i['category'],
                i['uom'],
                i['barcode'],
                for (final p in positions.where(
                  (p) => p['item'] == i['id'],
                )) ...[p['lot'], _binLabel(p['bin'])],
              ]),
            )
            .toList();

  @override
  void initState() {
    super.initState();
    if (widget.visible) refresh();
  }

  @override
  void didUpdateWidget(_Inventory old) {
    super.didUpdateWidget(old);
    if (widget.visible && (!old.visible || requestedView != view)) {
      if (requestedView != view) {
        query.clear();
        filter = '';
        data = {};
        refresh(reset: true);
      } else {
        refresh();
      }
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  void navigate(
    _StockArea next, {
    String view = 'stock',
    int? at,
    int? selected,
  }) {
    setState(() {
      host.stockArea = next;
      host.stockTab = view;
      host.stockItem = selected;
      host.stockStore = at ?? store;
      query.clear();
      filter = '';
      _failure = null;
      _notice = null;
    });
    if (paged || busy) {
      data = {};
      refresh(reset: true);
    }
    host._publishPage();
  }

  void show(String view, {int? selected}) =>
      navigate(_StockArea.mine, view: view, selected: selected);
  Future<void> refresh({
    bool reset = false,
    List<Object?>? pages,
    bool scan = false,
  }) async {
    debounce?.cancel();
    final current = ++revision;
    final target = reset ? <Object?>[null] : pages ?? cursors;
    final name = view;
    requestedView = name;
    if (host._hasAssetRegister &&
        name == 'catalog' &&
        host.widget.webPath == PageLinks.assets &&
        !host.widget.admin) {
      busy = false;
      data = {};
      return;
    }
    setState(() {
      busy = true;
      _failure = null;
    });
    try {
      final loaded = await fetch({
        'view': name,
        if (name != 'stores') 'store': ?store,
        if (name != 'catalog') ...{
          'search': query.text.trim(),
          'state': filter,
          'item': ?item,
          'cursor': ?target.last,
        },
      });
      if (!mounted || current != revision) return;
      final key = switch (name) {
        'reorder' || 'stock' => 'items',
        'transfers' || 'loans' || 'purchases' => 'docs',
        _ => name,
      };
      if (target.length > 1 &&
          _rows(loaded, key).isEmpty &&
          _rows(loaded, 'purchases').isEmpty) {
        await refresh(reset: true);
        return;
      }
      data = loaded;
      cursors = target;
      if (manager && data['stockSetup'] != null)
        host.setup = data['stockSetup'] as Data?;
      if (warehouse == null && (name != 'stores' || !paged)) {
        host.stockStore =
            (rows('stores').where((s) => s['state'] == 'active').firstOrNull ??
            rows('stores').firstOrNull)?['id'];
      }
      if (!items.any((i) => i['id'] == item)) host.stockItem = null;
      if (scroll.hasClients && (reset || pages != null)) scroll.jumpTo(0);
      if (scan &&
          name == 'stock' &&
          results.length == 1 &&
          loaded['next'] == null) {
        show('positions', selected: results.single['id']);
      }
    } catch (e) {
      if (mounted && current == revision) _failure = e;
    } finally {
      if (mounted && current == revision) setState(() => busy = false);
    }
  }

  bool get catalogEnabled =>
      (host.widget.inventoryOnly || host.widget.admin) &&
      (manager || admin) &&
      host.widget.warehouseCatalog != null &&
      warehouse != null;

  WarehouseCatalog get catalog {
    final selected = store!;
    final request = host.widget.warehouseCatalog!;
    return WarehouseCatalog(
      userId: data['employee'].toString(),
      storeId: selected,
      request: (action, values) =>
          request(action, {...values, '_store': selected}),
    );
  }

  Future<void> openItems() async {
    if (busy || !catalogEnabled) return;
    if (host.widget.onNavigate != null) {
      host._publishPage(PageLinks.items);
      return;
    }
    await catalog.showRegister(context, false);
    if (mounted) await refresh();
  }

  Future<void> form(
    String action, {
    Data? row,
    Data? product,
    Data? position,
    List<Data>? batch,
    Map<int, String>? importCodes,
  }) async {
    if (busy) return;
    if (catalogEnabled && action == 'item') {
      final saved = await catalog.edit(context, false);
      if (saved && mounted) {
        query.clear();
        await refresh(reset: true);
      }
      return;
    }
    final movement = const {
      'receive',
      'opening',
      'issue',
      'project',
      'repair',
      'pr',
      'loan',
      'transfer',
      'move',
      'hold',
      'release',
      'count',
      'adjust',
      'return',
      'delivery',
      'loss',
      'supplier_return',
    };
    Data support = {if (importCodes != null) 'codes': importCodes};
    if (paged &&
        (movement.contains(action) ||
            action == 'enable' ||
            action == 'activate' ||
            action == 'store')) {
      final productId = product?['id'] ?? position?['item'] ?? row?['item'];
      if (productId == null &&
          (movement.contains(action) || action == 'enable')) {
        product = await pickRemote(
          action == 'enable'
              ? bi('Company item', 'صنف الشركة')
              : bi('Item', 'الصنف'),
          action == 'repair' ? 'repair_item' : action,
        );
        if (!mounted || product == null) return;
      }
      if (action != 'enable') {
        setState(() => busy = true);
        try {
          support = await fetch({
            'view': 'form',
            'action': action,
            'store': ?store,
            'item': ?(productId ?? product?['id']),
            if (position != null)
              for (final k in ['bin', 'lot', 'expiry']) k: position[k],
            if (action == 'supplier_return') 'originalLot': row?['lot'] ?? '',
            if (row?['kind'] == 'order') 'order': row?['id'],
          });
          if (!mounted) return;
          if (manager && support['stockSetup'] != null)
            host.setup = support['stockSetup'];
        } catch (e) {
          if (mounted) setState(() => _failure = e);
          return;
        } finally {
          if (mounted) setState(() => busy = false);
        }
      }
    }
    if (!mounted) return;
    final result = await showWorkspaceDialog<Data>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _StockDialog(
        key: dialogKey,
        owner: this,
        support: support,
        action: action,
        row: row,
        product: product,
        position: position,
        batch: batch,
      ),
    );
    if (!mounted || result == null) return;
    final oldRevision = revision;
    if (result['store'] != null)
      navigate(_StockArea.stores, at: result['store']);
    if (action == 'transfer') navigate(_StockArea.transfers);
    if (action == 'item' || action == 'enable') show('stock');
    if (action == 'count' ||
        action == 'import' ||
        (result['state'] == 'review' && action != 'transfer'))
      show('docs');
    if (action == 'pr' ||
        action == 'order' ||
        action == 'receive' ||
        action == 'match')
      show('purchases');
    query.clear();
    _notice = () => [
      _stockLabel(action),
      result['ref'],
      if (result['state'] != null) _stockLabel(result['state']),
      if (result['journal'] != null)
        '${bi("GL", "قيد الأستاذ")} #${result['journal']}',
      if (action == 'match') '${bi("AP", "فاتورة مورد")} #${result['id']}',
      if (!manager && action == 'item')
        bi('Awaiting administrator approval', 'بانتظار اعتماد المسؤول'),
      if (result['state'] == null) bi('Saved', 'تم الحفظ'),
    ].whereType<String>().join('  ·  ');
    if (oldRevision == revision) await refresh(reset: true);
  }

  Widget button(
    String text,
    VoidCallback press, {
    IconData? icon,
    bool primary = false,
  }) {
    if (primary)
      return FilledButton.icon(
        onPressed: busy ? null : press,
        icon: Icon(icon ?? Icons.add, size: 19),
        label: Text(text),
      );
    return OutlinedButton.icon(
      onPressed: busy ? null : press,
      icon: icon == null ? null : Icon(icon, size: 18),
      label: Text(text),
    );
  }

  Widget act(
    String a, {
    Data? r,
    Data? i,
    Data? p,
    bool primary = false,
    IconData? icon,
  }) => button(
    _stockLabel(a),
    () => form(a, row: r, product: i, position: p),
    primary: primary,
    icon: icon,
  );
  Widget mark(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: financeSoft,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: hairline),
    ),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, color: financeOlive),
    ),
  );
  Widget panel(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: workspaceCard,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    ),
  );
  Widget heading(String text) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
  );
  Widget empty(String text) =>
      panel([Text(text, style: const TextStyle(color: mutedInk))]);
  Widget pair(String label, Object? value) =>
      RecordValue(label: label, value: value?.toString() ?? '—');
  Widget tasks() => _taskButton(
    context,
    (choose) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final a in _StockArea.values)
          WorkspaceOption(
            label: a.label,
            icon: a.icon,
            onPressed: choose(() => navigate(a)),
          ),
        if (warehouse != null) ...[
          const Divider(),
          for (final k in [
            'positions',
            'docs',
            'movements',
            'purchases',
            'reorder',
            'loans',
          ])
            WorkspaceOption(
              label: _stockLabel(k),
              onPressed: choose(() => show(k)),
            ),
          if (writable) ...[
            const Divider(),
            for (final k in [
              'item',
              if (admin) 'opening',
              'move',
              'hold',
              if (supervisor) 'release',
              'count',
              'adjust',
              'loan',
              'project',
              'repair',
            ])
              WorkspaceOption(
                label: _stockLabel(k),
                onPressed: choose(() => form(k, product: find('items', item))),
              ),
            if (admin)
              WorkspaceOption(
                label: _stockLabel('import'),
                onPressed: choose(importOpening),
              ),
          ],
          WorkspaceOption(
            label: _stockLabel('export'),
            onPressed: choose(export),
          ),
        ],
        if (admin)
          WorkspaceOption(
            label: _stockLabel('control'),
            onPressed: choose(reconcile),
          ),
        if (admin && !manager)
          WorkspaceOption(
            label: bi('Accounting periods', 'الفترات المحاسبية'),
            onPressed: choose(host._showPeriods),
          ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    if (widget.registerOpen) {
      final assets =
          host.widget.webPath == PageLinks.assets && host._hasAssetRegister;
      void close() =>
          assets ? host._back() : host._publishPage(PageLinks.inventory);
      if (busy && data.isEmpty) {
        return const Center(child: CircularProgressIndicator());
      }
      if (assets) {
        final request = host.widget.warehouseCatalog!;
        CatalogRequest forStore(int id) =>
            (action, values) => request(action, {
              ...values,
              if (id > 0) '_store': id,
              if (action == 'register') 'unified': true,
            });
        final id = warehouse == null ? 0 : store!;
        return WarehouseCatalog(
          userId: data['employee'].toString(),
          storeId: id,
          request: forStore(id),
        ).register(
          context,
          true,
          close,
          accounting: host._assetAccounting,
          accountingTools: host._assetTools,
          forStore: forStore,
          manage: host.widget.admin,
          canCreate: catalogEnabled,
        );
      }
      if (catalogEnabled) {
        return catalog.register(
          context,
          host.widget.webPath == PageLinks.assets,
          close,
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error.isNotEmpty
                  ? error
                  : bi(
                      'Register unavailable for this account or warehouse.',
                      'السجل غير متاح لهذا الحساب أو المخزن.',
                    ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: close,
              icon: const Icon(Icons.arrow_back),
              label: Text(bi('Back', 'رجوع')),
            ),
          ],
        ),
      );
    }
    final title = Text(
      area.label,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    return WorkspaceBackScope(
      onBack: back,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: _taskHeader(
              _wrap([
                button(bi('Back', 'رجوع'), back, icon: Icons.arrow_back),
                title,
                IconButton.outlined(
                  tooltip: bi('Refresh', 'تحديث'),
                  onPressed: busy ? null : refresh,
                  icon: const Icon(Icons.refresh, size: 20),
                ),
                if (host.widget.inventoryOnly) const GuideButton(),
                if (!host.widget.useWorkspaceHeader)
                  const LanguageButton(compact: true),
              ]),
              tasks(),
            ),
          ),
          if (busy)
            const LinearProgressIndicator()
          else
            const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scroll,
              key: ValueKey((area, tab, store, item)),
              padding: const EdgeInsets.all(16),
              children: [
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: _financeError)),
                if (status.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    color: financeSoft,
                    child: Text(status),
                  ),
                if (data.isNotEmpty) ...[
                  if (admin &&
                      !manager &&
                      (data['months'] as List? ?? []).isEmpty)
                    panel([
                      Text(
                        bi(
                          'Before activating a warehouse, open the first Inventory period.',
                          'قبل تفعيل المخزن افتح أول فترة للمخزون.',
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: button(
                          bi('Accounting periods', 'الفترات المحاسبية'),
                          host._showPeriods,
                        ),
                      ),
                    ]),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: _wrap([
                      if (area != _StockArea.stores && warehouse != null)
                        if (paged)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.warehouse_outlined),
                            onPressed: busy ? null : switchStore,
                            label: Text(
                              '${warehouse!["code"]} · ${warehouse!["name"]}  ▾',
                            ),
                          )
                        else
                          SizedBox(
                            width: 300,
                            child: DropdownButtonFormField<int>(
                              key: ValueKey(store),
                              initialValue: store,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: bi('Warehouse', 'المخزن'),
                              ),
                              items: [
                                for (final w in rows('stores'))
                                  DropdownMenuItem<int>(
                                    value: w['id'],
                                    child: Text(
                                      '${w['code']} · ${w['name']}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => navigate(area, view: tab, at: v),
                            ),
                          ),
                      SizedBox(
                        width: 355,
                        child: TextField(
                          controller: query,
                          maxLength: 160,
                          decoration: InputDecoration(
                            counterText: "",
                            labelText: area == _StockArea.stores
                                ? bi('Warehouse or site', 'المخزن أو الموقع')
                                : bi(
                                    'Scan or search items, bins and references',
                                    'ابحث بالاسم أو الكود أو الباركود',
                                  ),
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: query.text.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () {
                                      query.clear();
                                      if (paged) {
                                        refresh(reset: true);
                                      } else {
                                        setState(() {});
                                      }
                                    },
                                  ),
                          ),
                          onChanged: searchChanged,
                          onSubmitted: (_) {
                            if (paged) {
                              refresh(
                                reset: true,
                                scan: query.text.trim().isNotEmpty,
                              );
                              return;
                            }
                            if (area == _StockArea.mine &&
                                tab == 'stock' &&
                                results.length == 1)
                              show('positions', selected: results.single['id']);
                          },
                        ),
                      ),
                      if (area == _StockArea.stores && admin)
                        act('store', primary: true),
                      if (writable && area == _StockArea.transfers)
                        act('transfer', primary: true),
                    ]),
                  ),
                  if (area == _StockArea.stores)
                    ...stores()
                  else if (warehouse == null)
                    empty(
                      bi(
                        'Create a warehouse or ask your administrator for access.',
                        'أنشئ مخزناً أو اطلب صلاحية من المسؤول.',
                      ),
                    )
                  else if (area == _StockArea.transfers)
                    ...transferPage()
                  else
                    ...mine(),
                  Center(
                    child: WorkspacePager(
                      page: cursors.length - 1,
                      hasNext: data['next'] != null,
                      enabled: !busy,
                      onChanged: (p) => refresh(
                        pages: p < cursors.length
                            ? cursors.sublist(0, p + 1)
                            : [...cursors, data['next']],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void back() {
    if (busy) return;
    if (area == _StockArea.mine &&
        (item != null || tab != 'stock') &&
        !host.stockFromPurchasing) {
      show('stock');
      return;
    }
    host._back();
  }

  List<Widget> stores() => [
    if (rows('stores').isEmpty && query.text.trim().isNotEmpty)
      empty(bi('No matching warehouses', 'لا توجد مخازن مطابقة'))
    else if (rows('stores').isEmpty)
      empty(
        bi(
          'Start with a warehouse code, business unit and site. New warehouses start empty.',
          'ابدأ برمز المخزن ووحدة الأعمال والموقع. يبدأ المخزن دون رصيد.',
        ),
      ),
    for (final s in rows(
      'stores',
    ).where((s) => hits([s['code'], s['name'], s['site']])))
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: panel([
          _wrap([
            const Icon(Icons.warehouse_outlined, color: financeOlive),
            heading(caption(s)),
            mark(_stockLabel(s['state'])),
            mark(_stockLabel(s['role'])),
          ]),
          _wrap([
            pair(bi('Site', 'الموقع'), s['site']),
            pair(bi('Business unit', 'وحدة الأعمال'), s['unit']),
            pair(bi('Legal entity', 'الكيان'), s['entity']),
            pair(
              bi('Bins', 'مواقع التخزين'),
              (s['bins'] as List).map(_binLabel).join(' · '),
            ),
          ]),
          if (admin)
            Text(
              rows('access')
                  .where((a) => a['store'] == s['id'])
                  .map(
                    (a) => [
                      a['name'] ?? find("staff", a["employee"])?["name"] ?? "—",
                      _stockLabel(a["role"]),
                      if (a["valid_from"] != null || a["valid_to"] != null)
                        '${a["valid_from"] ?? "…"} – ${a["valid_to"] ?? "…"}',
                      if (a["approval_units"] != null)
                        '${bi("Limit", "حد الاعتماد")} ${a["approval_units"]}',
                    ].join(' · '),
                  )
                  .join('   /   '),
            ),
          _wrap([
            button(
              bi('Open warehouse', 'فتح المخزن'),
              () => navigate(_StockArea.mine, at: s['id']),
              primary: true,
              icon: Icons.arrow_forward,
            ),
            if (admin && s['state'] != 'closed')
              for (final k in ['state', 'bin', 'access']) act(k, r: s),
          ]),
        ]),
      ),
  ];
  List<Widget> transferPage() {
    int stateCount(String k) {
      if (!paged)
        return docs
            .where(
              (d) => d['kind'] == 'transfer' && (k.isEmpty || d['state'] == k),
            )
            .length;
      final states = data['states'] as Map? ?? {};
      return k.isEmpty
          ? states.values.cast<int>().fold(0, (a, b) => a + b)
          : states[k] ?? 0;
    }

    final all = docs
        .where(
          (d) =>
              d['kind'] == 'transfer' &&
              hits([
                d['ref'],
                sku(d['item']),
                d['lot'],
                wh(d['store']),
                wh(d['dest']),
                d['handover'],
                d['splitRef'] ?? find('docs', d['split_from'])?['ref'],
              ]),
        )
        .toList();
    return [
      _wrap([
        for (final k in [
          '',
          'review',
          'reserved',
          'picked',
          'transit',
          'closed',
          'cancelled',
        ])
          ChoiceChip(
            label: Text(
              '${k.isEmpty ? bi("All", "الكل") : _stockLabel(k)} · ${stateCount(k)}',
            ),
            selected: filter == k,
            onSelected: (_) => filterBy(k),
          ),
      ]),
      const SizedBox(height: 12),
      if (!all.any((d) => filter.isEmpty || d['state'] == filter))
        empty(
          bi(
            'No transfers here. A shipment stays in transit until another employee receives it.',
            'لا تحويلات هنا. تبقى الشحنة بالطريق حتى يستلمها موظف آخر.',
          ),
        ),
      for (final d in all.where((d) => filter.isEmpty || d['state'] == filter))
        document(d),
    ];
  }

  Widget document(Data d) {
    final state = d['state'],
        k = d['kind'],
        remaining = _qty(d['remaining']),
        own = d['store'] == store;
    final canAct = writable && own,
        independent = d['actor'] != data['employee'];
    final receiving =
        k == 'transfer' && state == 'transit' && d['dest'] == store;
    final i = find('items', d['item']);
    final limit = warehouse?['approval_units'];
    final aboveLimit =
        !admin && supervisor && limit != null && _qty(d['qty']) > _qty(limit);
    final reviews =
        k != 'capitalize' &&
        state == 'review' &&
        (admin || supervisor && ['transfer', 'release'].contains(k));
    final separate =
        !manager && ['count', 'adjust', 'loss'].contains(k) && !independent;
    final shipper = !manager && receiving && data['employee'] == d['shipper'];
    final origin = find('docs', d['original']);
    final task = find('tasks', d['task']),
        repair = find('repairs', d['repair_id']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: panel([
        _wrap([
          heading('${d['ref']} · ${sku(d['item'])}'),
          if (k != 'transfer') mark(_stockLabel(k)),
          mark(_stockLabel(state)),
          if (d['status'] != null)
            mark(
              d['status'] == 'draft'
                  ? bi('GL draft', 'مسودة قيد')
                  : bi('GL posted', 'قيد مرحّل'),
            ),
        ]),
        _wrap([
          if (k == 'transfer') ...[
            pair(
              bi('From', 'من'),
              '${d['sourceCode'] ?? wh(d['store'])} / ${_binLabel(d['bin'])}',
            ),
            pair(
              bi('To', 'إلى'),
              '${d['destCode'] ?? wh(d['dest'])} / ${_binLabel(d['target'])}',
            ),
            if (d['split_from'] != null)
              pair(
                bi('Balance from', 'متبقي من'),
                d['splitRef'] ?? find('docs', d['split_from'])?['ref'],
              ),
            if (d['handover'] != null)
              pair(bi('Handover', 'التسليم'), d['handover']),
            if (['transit', 'closed'].contains(state))
              pair(bi('In transit', 'بالطريق'), _displayQty(remaining)),
          ] else
            pair(bi('Bin', 'موقع التخزين'), _binLabel(d['bin'])),
          pair(bi('Date', 'التاريخ'), d['day']),
          pair(bi('Quantity', 'الكمية'), '${d['qty']} ${i?['uom'] ?? ""}'),
          if (d['lot'] != '')
            pair(bi('Lot / serial', 'دفعة أو مسلسل'), d['lot']),
          if (d['direction'] != null)
            pair(
              bi('Direction', 'الاتجاه'),
              d['direction'] == 'in' ? bi('In', 'وارد') : bi('Out', 'صادر'),
            ),
          if (d['hold'] == 'true') mark(_stockLabel('hold')),
          if (d['amount'] != null && _qty(d['amount']) > 0)
            pair(data['currency'], fmt(d['amount'])),
          if (d['price'] != null)
            pair(bi('Unit cost', 'تكلفة الوحدة'), fmt(d['price'])),
          if (d['existingGL'] == 'true')
            mark(bi('Already in GL', 'مُثبت بالأستاذ مسبقاً')),
          if (d['offset'] != null)
            pair(
              bi('Opening offset', 'مقابل الافتتاحي'),
              d['offset'].join('-'),
            ),
          if (origin != null || d['originalRef'] != null)
            pair(bi('Original', 'الأصل'), d['originalRef'] ?? origin?['ref']),
          if (d['po'] != null) pair(bi('PO', 'أمر الشراء'), d['po']),
          if (task != null || d['taskLabel'] != null)
            pair(
              bi('Project / task', 'المشروع والمهمة'),
              d['taskLabel'] ?? task?['label'],
            ),
          if (repair != null || d['repairLabel'] != null)
            pair(bi('Repair', 'الإصلاح'), d['repairLabel'] ?? repair?['label']),
          if (d['book'] != null)
            pair(
              bi('Asset book', 'دفتر الأصول'),
              '${d['book']} · ${opLabel(d['assetState'] ?? "")}',
            ),
          if (d['employee'] != null)
            pair(
              bi('Custodian', 'صاحب العهدة'),
              d['custodian'] ?? find('staff', d['employee'])?['name'],
            ),
          if (d['due'] != null) pair(bi('Due back', 'تاريخ الرد'), d['due']),
          if (['receive', 'issue', 'repair', 'project', 'loan'].contains(k) &&
              state == 'posted')
            pair(bi('Remaining', 'المتبقي'), _displayQty(remaining)),
          pair(bi('Requested by', 'الطالب'), d['actorName']),
        ]),
        if ((d['note'] ?? '') != '') Text(d['note']),
        if (k == 'transfer')
          for (final child
              in paged
                  ? _rows(d, 'children')
                  : rows('docs').where((r) => r['original'] == d['id']))
            Text(
              '${child["ref"]} · ${_stockLabel(child["kind"])} · ${child["qty"]} · ${_stockLabel(child["state"])}',
            ),
        for (final m in _rows(d, 'matches'))
          Text(
            '${bi("AP", "فاتورة مورد")} · ${m['invoice']} · ${m['qty']} · ${_stockLabel(m['state'])}',
          ),
        if (k == 'capitalize' && state == 'review')
          Text(
            bi(
              'This transfer can only be cancelled. For new purchases, use an asset requisition.',
              'يمكن إلغاء هذا التحويل فقط. للمشتريات الجديدة استخدم طلب شراء أصل.',
            ),
          ),
        if (aboveLimit && reviews && canAct)
          Text(
            bi(
              'Above your approval limit of $limit units. Ask an administrator.',
              'الكمية تتجاوز حد اعتمادك البالغ $limit وحدة. اطلب اعتماد المسؤول.',
            ),
          ),
        if (shipper || separate && reviews)
          Text(
            bi(
              'A different employee must complete this step.',
              'يلزم موظف آخر لإتمام هذه الخطوة.',
            ),
          ),
        _wrap([
          if (canAct && reviews && !separate && !aboveLimit)
            act('approve', r: d, primary: true, icon: Icons.check),
          if (canAct && state == 'counting' && !independent)
            act('counted', r: d),
          if (canAct && state == 'reserved')
            act('pick', r: d, primary: true, icon: Icons.checklist),
          if (canAct && state == 'picked')
            act(
              'ship',
              r: d,
              primary: true,
              icon: Icons.local_shipping_outlined,
            ),
          if (writable && receiving && !shipper) ...[
            act('delivery', r: d, primary: true, icon: Icons.download),
            act('loss', r: d),
          ],
          if (canAct &&
              (supervisor || !independent) &&
              ['review', 'reserved', 'picked', 'counting'].contains(state))
            act('cancel', r: d),
          if (canAct && state == 'posted' && remaining > 0) ...[
            if (['project', 'repair', 'loan', 'issue'].contains(k))
              act('return', r: d),
            if (k == 'receive' && d['operation_id'] != null) ...[
              if (!manager && admin && d['status'] == 'final')
                act('match', r: d),
              act('supplier_return', r: d),
            ],
          ],
          if (admin && d['journal_id'] != null) ...[
            if (!manager)
              button(
                '${bi("GL", "قيد الأستاذ")} #${d['journal_id']}',
                () => host._review(journalId: d['journal_id']),
              ),
            if (d['status'] == 'draft') act('final', r: d),
          ],
        ]),
      ]),
    );
  }

  List<Widget> mine() {
    final i = find('items', item);
    final valid = i?['state'] == 'active',
        owned = ['stock', 'consumable'].contains(i?['kind']);
    final pending =
        data["pending"] ??
        docs
            .where(
              (d) =>
                  ['counting', 'review'].contains(d['state']) &&
                  d['store'] == store,
            )
            .length;
    final existing = rows('items')
        .where(
          (v) =>
              v['entity'] == warehouse?['entity'] &&
              v['state'] == 'active' &&
              !items.contains(v),
        )
        .toList();
    final hasExisting = data['existing'] ?? existing.isNotEmpty;
    final active =
        data['hasActive'] ??
        items.where((v) => v['state'] == 'active').isNotEmpty;
    final selection = docs
        .where(
          (r) =>
              linked(r) &&
              hits([
                r['ref'],
                sku(r['item']),
                r['note'],
                r['po'],
                r['lot'],
                r['actorName'],
              ]) &&
              (filter.isEmpty || filter == r['state']) &&
              switch (tab) {
                'purchases' => [
                  'pr',
                  'receive',
                  'supplier_return',
                ].contains(r['kind']),
                'loans' =>
                  r['kind'] == 'loan' &&
                      r['state'] == 'posted' &&
                      _qty(r['remaining']) > 0,
                _ => true,
              },
        )
        .toList();
    return [
      if (!writable)
        empty(
          warehouse?['role'] == 'view'
              ? bi('Read-only access', 'عرض فقط')
              : bi(
                  'Activate the warehouse before recording transactions.',
                  'فعّل المخزن قبل تسجيل الحركات.',
                ),
        ),
      if (i != null)
        panel([
          _wrap([
            button(
              bi('All items', 'كل الأصناف'),
              () => show('stock'),
              icon: Icons.arrow_back,
            ),
            heading(caption(i)),
            mark(_stockKind(i['kind'])),
            mark(_stockLabel(i['state'])),
          ]),
          if (i['notes'] != null)
            RecordValue(
              label: bi('Description', 'وصف'),
              value: i['notes'],
              selectable: true,
            ),
          _wrap([
            pair(bi('Category', 'التصنيف'), i['category']),
            pair(bi('Unit', 'الوحدة'), i['uom']),
            pair(bi('Pack', 'العبوة'), i['pack']),
            pair(bi('Tracking', 'التتبع'), _stockLabel(i['tracking'])),
            if (i['barcode'] != null)
              pair(bi('Barcode', 'باركود'), i['barcode']),
            if (admin && owned)
              pair(
                bi('All locations incl. transit', 'كل المخازن وبالطريق'),
                '${fmt(i['value'])} ${data["currency"]}',
              ),
            if (admin && i['account'] != null)
              pair(
                bi('Inventory account', 'حساب المخزون'),
                i['account'].join('-'),
              ),
          ]),
          if (writable && valid)
            _wrap([
              act('receive', i: i, primary: true, icon: Icons.south_west),
              if (owned) ...[
                act('issue', i: i),
                act('project', i: i),
                act('repair', i: i),
                act('pr', i: i),
              ] else
                act('loan', i: i),
              act('transfer', i: i),
              if (supervisor) act('link', i: i),
              if (admin) act('opening', i: i),
            ]),
        ]),
      const SizedBox(height: 10),
      _wrap([
        for (final k in [
          'stock',
          'positions',
          'docs',
          'purchases',
          'movements',
          if (['reorder', 'loans'].contains(tab)) tab,
        ])
          ChoiceChip(
            label: Text(
              _stockLabel(k) +
                  (k == 'docs' && pending > 0 ? ' ($pending)' : ''),
            ),
            selected: k == tab,
            onSelected: (_) => show(k, selected: k == 'stock' ? null : item),
          ),
      ]),
      const SizedBox(height: 14),
      if (tab == 'stock') ...[
        if (writable)
          _wrap([
            act('item', primary: true),
            if (catalogEnabled)
              OutlinedButton.icon(
                key: const ValueKey('warehouse-items'),
                onPressed: busy ? null : openItems,
                icon: const Icon(Icons.table_rows_outlined, size: 18),
                label: Text(
                  [
                    bi('Item register', 'سجل الأصناف'),
                    if (data['catalogCounts']?['item'] case final int count)
                      '($count)',
                  ].join(' '),
                ),
              ),
            if (hasExisting)
              button(
                bi('Enable existing item', 'تفعيل صنف موجود'),
                () => form('enable'),
              ),
            if (active) ...[
              act('receive', icon: Icons.south_west),
              act('issue', icon: Icons.north_east),
              act('project'),
            ],
          ]),
        const SizedBox(height: 12),
        if (items.isEmpty && query.text.trim().isNotEmpty)
          empty(bi('No matching items', 'لا توجد أصناف مطابقة'))
        else if (items.isEmpty)
          empty(
            bi(
              'Add an item or enable a company item here. The opening quantity is zero.',
              !hasExisting
                  ? 'لا توجد أصناف مسجلة في هذا المخزن. اضغط «إضافة صنف» للبدء.'
                  : 'المخزن فارغ. اختر «تفعيل صنف موجود» لإضافة صنف من أصناف الشركة.',
            ),
          )
        else ...[
          heading(bi('Stock by item', 'الأرصدة حسب الصنف')),
          const SizedBox(height: 8),
          stockTable(false),
        ],
      ] else if (tab == 'positions') ...[
        if (writable && active)
          _wrap([
            for (final k in [
              'move',
              'hold',
              if (supervisor) 'release',
              'count',
              'adjust',
            ])
              act(k, i: i),
          ]),
        const SizedBox(height: 12),
        _table(
          [
            bi('Item', 'الصنف'),
            bi('Bin', 'الموقع'),
            bi('Lot / serial', 'الدفعة أو الرقم المسلسل'),
            bi('Expiry', 'الصلاحية'),
            bi('Status', 'الحالة'),
            bi('Quantity', 'الكمية'),
            _stockLabel('reserved'),
            _stockLabel('free'),
            bi('Actions', 'إجراءات'),
          ],
          [
            for (final p in positions.where(
              (p) =>
                  linked(p) &&
                  hits([sku(p['item']), p['lot'], _binLabel(p['bin'])]),
            ))
              [
                Text(sku(p['item'])),
                Text(_binLabel(p['bin'])),
                Text(p['lot']),
                Text(p['expiry'] ?? '—'),
                mark(_stockLabel(p['bucket'])),
                Text('${p['qty']}'),
                Text('${p['reserved']}'),
                Text('${p['available']}'),
                if (writable && p['bucket'] == 'free')
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      act('move', p: p),
                      act('transfer', p: p),
                      act('count', p: p),
                    ],
                  )
                else if (writable && p['bucket'] == 'hold' && supervisor)
                  act('release', p: p)
                else
                  const Text('—'),
              ],
          ],
        ),
      ] else if (tab == 'movements') ...[
        _table(
          [
            bi('Date', 'التاريخ'),
            bi('Reference', 'المرجع'),
            bi('Item', 'الصنف'),
            bi('Bin', 'الموقع'),
            bi('Lot', 'الدفعة'),
            bi('Type', 'النوع'),
            bi('Change', 'التغير'),
            if (admin) data['currency'],
            bi('GL', 'الأستاذ العام'),
          ],
          [
            for (final l in rows('movements').where(
              (l) =>
                  l['store'] == store &&
                  linked(l) &&
                  hits([
                    sku(l['item']),
                    l['lot'],
                    _binLabel(l['bin']),
                    find('docs', l['doc'])?['ref'],
                  ]),
            ))
              movementRow(l),
          ],
        ),
      ] else if (tab == 'reorder') ...[
        Text(
          bi(
            'Available plus open orders, requests and shipments. Order up to the maximum in full packs.',
            'المتاح مع الأوامر والطلبات المفتوحة والشحنات. أعد الطلب حتى الحد الأقصى بعبوات كاملة.',
          ),
        ),
        stockTable(true),
      ] else ...[
        if (tab == 'purchases') ...[
          if (writable && active)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: act('pr', i: i, primary: true),
            ),
          const SizedBox(height: 10),
          for (final f in purchases.where(
            (p) =>
                linked(p) && hits([p['code'], sku(p['item']), p['supplier']]),
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: panel([
                _wrap([
                  heading('${f["code"]} · ${sku(f["item"])}'),
                  pair(bi('Remaining', 'المتبقي'), f['balance']),
                  if (f['supplier'] != null)
                    pair(bi('Supplier', 'المورد'), f['supplier']),
                  if (admin) pair(bi('Price', 'السعر'), fmt(f['price'])),
                  if (writable && f['kind'] == 'order')
                    act('receive', r: f, primary: true)
                  else if (!manager && admin && f['kind'] == 'pr')
                    act('order', r: f),
                ]),
              ]),
            ),
        ],
        _wrap([
          heading(_stockLabel(tab)),
          if (!manager && tab != 'loans')
            FilterChip(
              selected: filter == 'review',
              label: Text(_stockLabel('review')),
              onSelected: (yes) => filterBy(yes ? 'review' : ''),
            ),
        ]),
        const SizedBox(height: 10),
        if (selection.isEmpty)
          empty(bi('No matching transactions.', 'لا توجد حركات مطابقة.')),
        for (final d in selection) document(d),
      ],
    ];
  }

  List<Widget> movementRow(Data l) {
    final d = find('docs', l['doc'])!;
    return [
      Text(d['day']),
      Text(d['ref']),
      Text(sku(l['item'])),
      Text(_binLabel(l['bin'])),
      Text(l['lot']),
      Text(_stockLabel(d['kind'])),
      Text('${l['qty']}', textDirection: TextDirection.ltr),
      if (admin) Text(fmt(l['value'])),
      if (!manager && admin && d['journal_id'] != null)
        _link(
          '#${d['journal_id']}',
          () => host._review(journalId: d['journal_id']),
        )
      else
        const Text('—'),
    ];
  }

  Widget stockTable(bool reorder) {
    final cells = <List<Widget>>[];
    for (final i in results) {
      final ps = positions.where((p) => p['item'] == i['id']);
      final balance = data['balances']?['${i["id"]}'];
      num sum(String key, [String? bucket]) => paged
          ? _qty(balance?[bucket ?? key])
          : ps
                .where((p) => bucket == null || p['bucket'] == bucket)
                .fold<num>(0, (t, p) => t + _qty(p[key]));
      final transit = sum('qty', 'transit'), free = sum('available');
      final expected = paged
          ? _qty(data['expected']?['${i["id"]}']) + transit
          : purchases
                    .where((p) => p['item'] == i['id'])
                    .fold<num>(0, (n, p) => n + _qty(p['balance'])) +
                transit;
      final policy = links.firstWhere((p) => p['item'] == i['id']);
      final min = _qty(policy['minimum']),
          max = _qty(policy['maximum']),
          pack = _qty(i['pack']);
      final need = free + expected <= min
          ? math.max(0, ((max - free - expected) / pack).ceil() * pack)
          : 0;
      if (reorder && need == 0) continue;
      cells.add([
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _link(i['code'], () => show('positions', selected: i['id'])),
            const SizedBox(width: 8),
            IconButton(
              tooltip: bi('Print barcode', 'طباعة الباركود'),
              icon: const Icon(Icons.barcode_reader),
              onPressed: () => showCatalogLabel(context, i, false),
            ),
          ],
        ),
        SizedBox(width: 182, child: Text(displayName(i))),
        Text(i['uom']),
        if (!reorder) ...[
          Text(_displayQty(sum('qty') - transit)),
          Text(_displayQty(sum('reserved'))),
          Text(_displayQty(sum('qty', 'hold'))),
        ],
        Text(
          _displayQty(free),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: financeOlive,
          ),
        ),
        Text(_displayQty(transit)),
        if (reorder) ...[
          Text('$min / $max'),
          Text('$need'),
        ] else
          mark(_stockLabel(i['state'])),
        if (writable && i['state'] == 'pending' && admin)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              act('activate', i: i),
              act('reject_item', i: i),
            ],
          )
        else if (writable &&
            admin &&
            i['state'] == 'active' &&
            i['account'] == null &&
            ['stock', 'consumable'].contains(i['kind']) &&
            !reorder)
          button(
            bi('Link accounts', 'ربط الحسابات'),
            () => form('activate', product: i),
          )
        else if (writable && i['state'] == 'active' && reorder)
          button(
            bi('Request purchase', 'طلب شراء'),
            () => form('pr', product: i, row: {'suggested': need}),
          )
        else if (writable && i['state'] == 'active' && supervisor)
          act('link', i: i)
        else
          const Text('—'),
      ]);
    }
    return _table([
      bi('SKU', 'كود الصنف (SKU)'),
      bi('Item', 'الصنف'),
      bi('Unit', 'الوحدة'),
      if (!reorder) ...[
        bi('On hand', 'الفعلي'),
        _stockLabel('reserved'),
        _stockLabel('hold'),
      ],
      _stockLabel('free'),
      _stockLabel('transit'),
      if (reorder) ...[
        bi('Min / Max', 'أدنى وأقصى'),
        bi('Suggested', 'المقترح'),
      ] else
        bi('Status', 'الحالة'),
      bi('Actions', 'إجراءات'),
    ], cells);
  }

  Future<void> reconcile() async {
    Data periods = data;
    if (paged) {
      try {
        periods = await fetch({'view': 'periods'});
      } catch (e) {
        if (mounted) setState(() => _failure = e);
        return;
      }
      if (!mounted) return;
    }
    final months = (periods['months'] as List? ?? []).cast<String>();
    final closed = _rows(periods, 'closed');
    final selected = await showWorkspaceDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: PopupHeading(
          title: _stockLabel('control'),
          onClose: () => Navigator.pop(ctx),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                bi(
                  'Choose a month for all warehouses. Only the earliest open month can be closed.',
                  'اختر شهراً لكل المخازن. يمكن إغلاق أقدم فترة مفتوحة فقط.',
                ),
              ),
              for (final m in months)
                WorkspaceOption(
                  label: m,
                  onPressed: () => Navigator.pop(ctx, m),
                ),
              for (final m in closed)
                WorkspaceOption(
                  label: '${m["month"]} · ${_stockLabel("closed")}',
                  onPressed: () => Navigator.pop(ctx, m['month']),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final past = closed.where((v) => v['month'] == selected).firstOrNull;
    try {
      final Data snapshot =
          past ?? await host.widget.request('inv_control', {'month': selected});
      if (!mounted) return;
      final canClose =
          past == null &&
          months.firstOrNull == selected &&
          snapshot['differences'] == 0 &&
          snapshot['pending'] == 0;
      final ok = await showWorkspaceDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: PopupHeading(
            title: '${_stockLabel("control")} · $selected',
            onClose: () => Navigator.pop(ctx),
          ),
          content: SizedBox(
            width: 780,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                _wrap([
                  pair(
                    bi('Pending / draft', 'معلق أو مسودة'),
                    snapshot['pending'],
                  ),
                  pair(
                    bi('Unbilled receipts', 'استلامات غير مفوترة'),
                    fmt(snapshot['unbilled']),
                  ),
                  pair(
                    bi('Units in transit', 'وحدات بالطريق'),
                    snapshot['transit'],
                  ),
                ]),
                _table(
                  [
                    bi('Account', 'الحساب'),
                    bi('Inventory', 'المخزون'),
                    bi('GL', 'الأستاذ العام'),
                    bi('Difference', 'الفرق'),
                  ],
                  [
                    for (final r in _rows(snapshot, 'lines'))
                      [
                        Text(
                          r['codes'].join('-'),
                          textDirection: TextDirection.ltr,
                        ),
                        Text(fmt(r['physical'])),
                        Text(fmt(r['gl'])),
                        Text(fmt(r['difference'])),
                      ],
                  ],
                ),
                if (past != null)
                  Text(_stockLabel('closed'))
                else if (canClose)
                  Text(
                    bi(
                      'Closing permanently blocks further movements and inventory-account postings through this month.',
                      'الإغلاق يمنع نهائياً الحركات والترحيل لحسابات المخزون حتى نهاية هذا الشهر.',
                    ),
                  )
                else
                  Text(
                    bi(
                      'Resolve pending documents, draft journals, differences and earlier periods before closing.',
                      'راجع المعلقات ومسودات القيود والفروق والفترات السابقة قبل الإغلاق.',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(bi('Back', 'رجوع')),
            ),
            if (canClose)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(bi('Close inventory month', 'إغلاق شهر المخزون')),
              ),
          ],
        ),
      );
      if (ok == true && mounted) {
        await host.widget.request('inv_close', {
          'key': const Uuid().v4(),
          'month': selected,
          'review': snapshot,
        });
        if (mounted) await refresh();
      }
    } catch (e) {
      if (mounted) setState(() => _failure = e);
    }
  }

  bool exporting = false;
  Future<void> export() async {
    if (exporting || store == null) return;
    exporting = true;
    final selectedStore = store!, code = wh(store), showCost = admin;
    final scale = data['scale'], currency = data['currency'];
    final stock = <List<String>>[
      [
        bi('Warehouse', 'المخزن'),
        bi('SKU', 'كود الصنف'),
        bi('Bin', 'موقع التخزين'),
        bi('Lot', 'الدفعة'),
        bi('Expiry', 'الصلاحية'),
        bi('Bucket', 'الحالة'),
        bi('Quantity', 'الكمية'),
        _stockLabel('reserved'),
        _stockLabel('free'),
      ],
    ];
    final moves = <List<String>>[
      [
        bi('Date', 'التاريخ'),
        bi('Reference', 'المرجع'),
        bi('Kind', 'نوع الحركة'),
        bi('SKU', 'كود الصنف'),
        bi('Bin', 'موقع التخزين'),
        bi('Lot', 'الدفعة'),
        bi('Quantity', 'الكمية'),
        if (showCost) currency,
        bi('Journal', 'القيد'),
      ],
    ];
    try {
      for (final name in ['positions', 'movements']) {
        final stream = paged
            ? _exportPages(fetch, selectedStore, name)
            : Stream.value(data);
        await for (final page in stream) {
          if (!mounted) return;
          final codes = {
            for (final i in _rows(page, 'items')) i['id']: i['code'],
          };
          final documents = {for (final d in _rows(page, 'docs')) d['id']: d};
          for (final line in _rows(
            page,
            name,
          ).where((l) => l['store'] == selectedStore)) {
            final sku = codes[line['item']] as String;
            if (name == 'positions') {
              stock.add([
                code,
                sku,
                line['bin'],
                line['lot'],
                line['expiry'] ?? '',
                bi(line['bucket'], _stockLabel(line['bucket'])),
                '${line["qty"]}',
                '${line["reserved"]}',
                '${line["available"]}',
              ]);
            } else {
              final d = documents[line['doc']]!;
              moves.add([
                d['day'],
                d['ref'],
                bi(d['kind'], _stockLabel(d['kind'])),
                sku,
                line['bin'],
                line['lot'],
                '${line["qty"]}',
                if (showCost) money(line['value'], scale),
                '${d["journal_id"] ?? ""}',
              ]);
            }
          }
        }
      }
      if (!mounted) return;
      await FilePicker.platform.saveFile(
        fileName: 'Inventory-$code.xlsx',
        bytes: operationWorkbook({
          bi('Stock', 'الأرصدة'): stock,
          bi('Movements', 'الحركات'): moves,
        }),
      );
    } catch (e) {
      if (mounted) setState(() => _failure = e);
    } finally {
      exporting = false;
    }
  }

  static const cols = [
    'Reference',
    'SKU',
    'Bin',
    'Lot or serial',
    'Expiry YYYY-MM-DD',
    'Quantity',
    'Total value',
    'Opening equity account',
    'Already in GL Y/N',
    'Evidence',
    'Date YYYY-MM-DD',
  ];
  static const openingHeaders = {
    'Openings': cols,
    'أرصدة أول المدة': [
      'المرجع',
      'رمز الصنف',
      'موقع التخزين',
      'التشغيلة أو المسلسل',
      'الصلاحية YYYY-MM-DD',
      'الكمية',
      'القيمة الإجمالية',
      'حساب حقوق الملكية الافتتاحية',
      'مثبت بالأستاذ العام Y/N',
      'الإثبات',
      'التاريخ YYYY-MM-DD',
    ],
  };
  Future<void> importOpening() async {
    try {
      final upload = await showWorkspaceDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (ctx) => AlertDialog(
          title: PopupHeading(
            title: _stockLabel('import'),
            onClose: () => Navigator.pop(ctx),
          ),
          scrollable: true,
          content: Text(
            manager
                ? bi(
                    'Use active SKUs and enter total values in ledger currency. Saving posts the opening balances.',
                    'استخدم الأصناف النشطة وأدخل إجمالي القيمة بعملة الدفتر. تُرحّل الأرصدة الافتتاحية عند الحفظ.',
                  )
                : bi(
                    'Use active SKUs for this warehouse. Enter total values in ledger currency. Each row will require review.',
                    'استخدم الأصناف النشطة لهذا المخزن وأدخل القيمة الإجمالية بعملة الدفتر. ستحتاج كل حركة للمراجعة.',
                  ),
          ),
          actions: [
            button(
              bi('Download template', 'تنزيل القالب'),
              () => Navigator.pop(ctx, false),
            ),
            button(
              bi('Upload and preview', 'رفع ومعاينة'),
              () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (upload == null || !mounted) return;
      if (!upload) {
        final sheet = bi('Openings', 'أرصدة أول المدة');
        await FilePicker.platform.saveFile(
          fileName: 'Inventory-Openings.xlsx',
          bytes: operationWorkbook({
            sheet: [openingHeaders[sheet]!],
            bi('Instructions', 'التعليمات'): [
              [
                bi(
                  'One row per bin and lot. Enter dates as YYYY-MM-DD.',
                  'أدخل سطراً لكل موقع ودفعة. اكتب رمز الموقع مثل MAIN وأدخل التاريخ بصيغة YYYY-MM-DD.',
                ),
              ],
              [
                bi(
                  'Use Y only for balances already posted in GL and cite evidence. Otherwise enter N and a 7-segment equity account.',
                  'استخدم Y فقط لما رُحّل مسبقاً مع مرجع الإثبات وإلا أدخل N وحساب حقوق الملكية بالمقاطع السبعة.',
                ),
              ],
            ],
          }),
        );
        return;
      }
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        withData: true,
      );
      if (!mounted || picked == null) return;
      final sheets = readSheets(
        picked.files.single.bytes!,
        headers: openingHeaders,
      );
      // Accept either language even after switching the workspace locale.
      final rows_ = sheets.length == 1 ? sheets.values.single : null;
      if (rows_ == null ||
          rows_[1]?.join('|') !=
              openingHeaders[sheets.keys.single]!.join('|') ||
          rows_.length < 2 ||
          rows_.length > 201)
        throw FormatException(
          bi(
            'Use the template and 1–200 rows.',
            'استخدم القالب مع ١ إلى ٢٠٠ سطر.',
          ),
        );
      final batch = <Data>[];
      final importItems = paged ? <Data>[] : items;
      if (paged) {
        final codes = rows_.entries
            .where((e) => e.key > 1)
            .map((e) => e.value[1].toUpperCase())
            .toSet()
            .toList();
        for (int start = 0; start < codes.length; start += registerPageSize) {
          final result = await fetch({
            'view': 'import',
            'store': store,
            'codes': codes.skip(start).take(registerPageSize).toList(),
          });
          if (!mounted) return;
          importItems.addAll(_rows(result, 'items'));
        }
      }
      final refs = <String>{};
      final keys = <(Object?, String, String)>{};
      for (final entry in rows_.entries.where((e) => e.key > 1)) {
        final v = entry.value,
            i = importItems
                .where(
                  (m) =>
                      m['code'] == v[1].toUpperCase() && m['state'] == 'active',
                )
                .firstOrNull;
        final valued = ['stock', 'consumable'].contains(i?['kind']);
        bool validDate(String text) {
          final day = DateTime.tryParse(text);
          return day != null && dayKey(day) == text;
        }

        if (i == null ||
            _qty(v[5]) <= 0 ||
            !RegExp(r'^\d+(\.\d{1,6})?$').hasMatch(v[5]) ||
            (i['tracking'] == 'none') != v[3].isEmpty ||
            i['tracking'] == 'serial' && _qty(v[5]) != 1 ||
            (i['expires'] == true ? !validDate(v[4]) : v[4].isNotEmpty) ||
            (valued ? _qty(v[6]) <= 0 : _qty(v[6]) != 0) ||
            !refs.add(v[0].trim().toLowerCase()) ||
            !keys.add((
              i['id'],
              i['tracking'] == 'serial' ? '' : v[2],
              v[3].toUpperCase(),
            )) ||
            !['Y', 'N'].contains(v[8]) ||
            !warehouse!['bins'].contains(v[2]) ||
            v[0].isEmpty ||
            !validDate(v[10]) ||
            valued &&
                (v[8] == 'Y' ? v[9].length < 3 : v[7].split('-').length != 7))
          throw FormatException(
            bi('Check row ${entry.key}.', 'راجع السطر ${entry.key}.'),
          );
        batch.add({
          'ref': v[0],
          'store': store,
          'item': i['id'],
          'bin': v[2],
          'lot': v[3],
          'expiry': v[4],
          'qty': v[5],
          'amount': valued ? minor(v[6], data['scale']).toString() : '0',
          if (valued && v[8] == 'N') 'offset': v[7].split('-'),
          'existingGL': v[8] == 'Y',
          'note': v[9],
          'day': v[10],
        });
      }
      await form(
        'import',
        batch: batch,
        importCodes: {for (final i in importItems) i['id']: i['code']},
      );
    } catch (e) {
      if (mounted) setState(() => _failure = e);
    }
  }
}
