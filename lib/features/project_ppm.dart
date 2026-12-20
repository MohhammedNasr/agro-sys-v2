part of 'projects.dart';

String _pp(String k) => switch (k) {
  'wip' => bi('Work in progress', 'أعمال تحت التنفيذ'),
  'wip_change' => bi('Change in WIP', 'التغير في أعمال تحت التنفيذ'),
  'expensed' => bi('Recognized cost', 'التكلفة المعترف بها'),
  'variations' => bi('Change orders', 'أوامر التغيير'),
  'closing' => bi('Reconcile and close', 'المطابقة والإقفال'),
  'overview' => bi('Overview', 'نظرة عامة'),
  'portfolio' => bi('By task', 'حسب المهمة'),
  'contracts_cost' => bi('By contract', 'حسب العقد'),
  'devices_cost' => bi('By device', 'حسب الجهاز'),
  'device' => bi('Device', 'الجهاز'),
  'contract' => bi('Contract', 'العقد'),
  'shared' => bi('Without device', 'بدون جهاز'),
  'gl' => bi('Link posted expense', 'ربط مصروف مرحّل'),
  'journal_line' => bi('Posted expense line', 'بند المصروف المرحّل'),
  'costs' => bi('Cost register', 'سجل التكاليف'),
  'funds' => bi('Budgets and forecasts', 'الموازنات والتوقعات'),
  'funding' => bi('Contract funding', 'تمويل العقود'),
  'purchases' => bi('Purchasing', 'المشتريات'),
  'capacity' => bi('Resources', 'الموارد'),
  'events' => bi('Approvals and history', 'الاعتمادات والسجل'),
  'invoices' => bi('Available AP lines', 'بنود فواتير الموردين المتاحة'),
  'budget' => bi('Cost budget', 'موازنة التكلفة'),
  'forecast' => bi('Forecast', 'التوقعات'),
  'budget_transfer' => bi('Transfer budget', 'مناقلة الموازنة'),
  'reserve' => bi('Requisition', 'طلب شراء'),
  'order' => bi('Order', 'أمر شراء'),
  'receive' => bi('Receive', 'استلام'),
  'return' => bi('Return receipt', 'رد المستلم'),
  'cancel' => bi('Cancel balance', 'إلغاء الرصيد'),
  'ap' => bi('Allocate AP invoice', 'توزيع فاتورة مورد'),
  'match' => bi('Match invoice to receipt', 'مطابقة الفاتورة بالاستلام'),
  'transfer' => bi('Transfer cost', 'نقل التكلفة'),
  'reverse' => bi('Reverse cost', 'عكس التكلفة'),
  'material' => bi('Material issue', 'صرف مواد'),
  'material_return' => bi('Material return', 'مرتجع مواد'),
  'labor' => bi('Timesheet', 'سجل الوقت'),
  'rate' => bi('Labor rate', 'معدل تكلفة العمل'),
  'unit_rate' => bi('Unit cost', 'تكلفة الوحدة'),
  'type' => bi('Expenditure rule', 'قاعدة الإنفاق'),
  'burden' => bi('Overhead schedule', 'جدول التكاليف غير المباشرة'),
  'equipment' => bi('Equipment', 'معدات'),
  'subcontract' => bi('Subcontract', 'مقاول باطن'),
  'transport' => bi('Transport', 'نقل'),
  'site' => bi('Site', 'الموقع'),
  'payroll' => bi('Reconcile payroll', 'تسوية الرواتب'),
  'assign' => bi('Assign / reassign', 'تخصيص أو إعادة تخصيص'),
  'fund' => bi('Allocate line', 'توزيع البند'),
  'policy' => bi('Finance policy', 'سياسة مالية'),
  'invoice' => bi('Issue invoice', 'إصدار فاتورة'),
  'collect' => bi('Apply receipt', 'تطبيق تحصيل'),
  'release' => bi('Release retention', 'صرف المحتجز'),
  'credit' => bi('Full credit', 'إشعار دائن كامل'),
  'capitalize' => bi('Capitalize', 'رسملة'),
  'category' => bi('Category', 'الفئة'),
  'quantity' => bi('Quantity', 'الكمية'),
  'resource' => bi('Resource', 'المورد البشري أو المعدة'),
  'overtime' => bi('Overtime hours', 'ساعات إضافية'),
  'multiplier' => bi('Overtime multiplier', 'معامل الوقت الإضافي'),
  'inventory' => bi('Inventory reference', 'مرجع المخزون'),
  'valuation' => bi('Valuation source', 'مصدر التقييم'),
  'ref' => bi('Reference', 'المرجع'),
  'task' => bi('Task', 'المهمة'),
  'target' => bi('Receiving task', 'المهمة المستلمة'),
  'end' => bi('End date', 'تاريخ الانتهاء'),
  'original' => bi('Original transaction', 'المعاملة الأصلية'),
  'reason' => bi('Reason', 'السبب'),
  'description' => bi('Description', 'الوصف'),
  'expense' => bi('Debit account', 'حساب المدين'),
  'offset' => bi('Offset account', 'الحساب المقابل'),
  'offset_type' => bi('Offset class', 'فئة الحساب المقابل'),
  'component' => bi('Component', 'عنصر'),
  'percent' => bi('Percentage', 'النسبة المئوية'),
  'chargeable' => bi('Chargeable', 'يسمح بالتحميل'),
  'capital' => bi('Capitalize to CIP', 'تحميل على مشروعات تحت التنفيذ'),
  'billable' => bi('Billable', 'قابل للفوترة'),
  'uom' => bi('Unit', 'الوحدة'),
  'unit' => bi('Business unit', 'وحدة الأعمال'),
  'supplier' => bi('Supplier', 'المورد'),
  'units' => bi('Units', 'الوحدات'),
  'price' => bi('Unit price', 'سعر الوحدة'),
  'line' => bi('Contract line', 'بند العقد'),
  'control' => bi('Funds control', 'الرقابة على الموازنة'),
  'revision' => bi('Current revision', 'الإصدار الحالي'),
  'target_revision' => bi('Receiver revision', 'إصدار المستلم'),
  'basis' => bi('Plan type', 'نوع الخطة'),
  'override' => bi('Exception reason', 'سبب الاستثناء'),
  'hours' => bi('Hours', 'الساعات'),
  'skill' => bi('Skill', 'المهارة'),
  'calendar' => bi('Calendar', 'التقويم'),
  'predecessor' => bi('Predecessor', 'المهمة السابقة'),
  'remaining' => bi('Current CIP balance', 'رصيد تحت التنفيذ الحالي'),
  'book' => bi('Asset book', 'دفتر الأصول'),
  'number' => bi('Number', 'الرقم'),
  'location' => bi('Location', 'المكان'),
  'feature' => bi('Policy scope', 'نطاق السياسة'),
  'currency' => bi('Currency', 'العملة'),
  'fx_version' => bi('Exchange rate version', 'إصدار سعر الصرف'),
  'pricing' => bi('Pricing', 'التسعير'),
  'retain' => bi('Retention %', 'نسبة الاحتجاز'),
  'release_days' => bi('Days to release', 'أيام حتى الصرف'),
  'cash' => bi('Cash account', 'حساب النقدية'),
  'gain' => bi('Gain account', 'حساب الربح'),
  'loss' => bi('Loss account', 'حساب الخسارة'),
  'tax_account' => bi('Tax account', 'حساب الضريبة'),
  'reviewer' => bi('Independent approver', 'المعتمد المستقل'),
  'billing' => bi('Billing', 'الفوترة'),
  'revenue' => bi('Revenue', 'الإيراد'),
  'billing_rate' => bi('Billing rate', 'معدل الفوترة'),
  'markup' => bi('Markup %', 'نسبة الإضافة'),
  'methods' => bi('Calculation methods', 'طرق الحساب'),
  'trade' => bi('Tax, retention and FX', 'الضريبة والاحتجاز والصرف'),
  'asset' => bi('Contract asset', 'أصل العقد'),
  'existing' => bi('Existing rule', 'القاعدة الحالية'),
  'spent' => bi('Percent spent', 'نسبة الإنفاق'),
  'complete' => bi('Percent complete', 'نسبة الإنجاز'),
  'plus' => bi('Cost plus', 'التكلفة مع هامش'),
  'reimbursable' => bi('Reimbursable', 'استرداد التكلفة'),
  'period' => bi('Period', 'الفترة'),
  'baseline' => bi('Original budget', 'الموازنة الأصلية'),
  'direct' => bi('Direct cost', 'التكلفة المباشرة'),
  'overhead' => bi('Overhead', 'تكاليف غير مباشرة'),
  'actual' => bi('Actual cost', 'التكلفة الفعلية'),
  'committed' => bi('Committed', 'مرتبط'),
  'reserved' => bi('Reserved', 'محجوز'),
  'available' => bi('Available', 'المتاح'),
  'etc' => bi('Estimate to complete', 'المتبقي المتوقع'),
  'eac' => bi('Cost at completion', 'تكلفة الإتمام'),
  'sales' => bi('Revenue forecast', 'الإيراد المتوقع'),
  'forecast_profit' => bi('Forecast profit', 'الربح المتوقع'),
  'forecast_variance' => bi('Baseline less EAC', 'الوفر المتوقع'),
  'recognized' => bi('Recognized revenue', 'الإيراد المثبت'),
  'profit' => bi('Realized profit', 'الربح المحقق'),
  'margin' => bi('Margin %', 'نسبة الهامش'),
  'billed' => bi('Invoiced', 'المفوتر'),
  'cip' => bi('CIP balance', 'رصيد تحت التنفيذ'),
  'allocation' => bi('Funding limit', 'حد التمويل'),
  'ceiling' => bi('Line total', 'إجمالي البند'),
  'deferred' => bi('Deferred revenue', 'الإيراد المؤجل'),
  'unbilled' => bi('Contract asset', 'أصل العقد'),
  'retention' => bi('Retention', 'المحتجز'),
  'collections' => bi('Collected', 'المحصل'),
  'tax' => bi('Tax', 'الضريبة'),
  'unposted' => bi('Unposted', 'غير مرحّل'),
  'pv' => bi('Planned value', 'القيمة المخططة'),
  'ev' => bi('Earned value', 'القيمة المكتسبة'),
  'cv' => bi('Cost variance', 'انحراف التكلفة'),
  'sv' => bi('Schedule variance', 'انحراف الجدول'),
  'cpi' => bi('Cost index', 'مؤشر التكلفة'),
  'spi' => bi('Schedule index', 'مؤشر الجدول'),
  'amount' => bi('Amount', 'المبلغ'),
  'kind' => bi('Transaction', 'المعاملة'),
  'stage' => bi('Approval', 'الاعتماد'),
  'day' => bi('Date', 'التاريخ'),
  'status' => bi('Status', 'الحالة'),
  'journal_id' => bi('Journal', 'القيد'),
  'journal_status' => bi('Journal status', 'حالة القيد'),
  'source' => bi('Source', 'المصدر'),
  'bucket' => bi('Balance type', 'نوع الرصيد'),
  'project' => bi('Project', 'المشروع'),
  'task_id' => bi('Task', 'المهمة'),
  'project_id' => bi('Project', 'المشروع'),
  'code' => bi('Line', 'البند'),
  'distribution' => bi('Distribution', 'التوزيع'),
  'booked' => bi('Assigned hours', 'الساعات المخصصة'),
  'excess' => bi('Excess hours', 'الساعات الزائدة'),
  'utilization' => bi('Utilization %', 'نسبة الاستخدام'),
  'actual_hours' => bi('Actual hours', 'الساعات الفعلية'),
  'state' => bi('State', 'الحالة'),
  'version' => bi('Version', 'الإصدار'),
  'review' => bi('Under review', 'قيد المراجعة'),
  'approved' => bi('Approved', 'معتمد'),
  'rejected' => bi('Rejected', 'مرفوض'),
  'draft' => bi('Draft', 'مسودة'),
  'final' => bi('Posted', 'مرحّل'),
  'capitalized' => bi('Capitalized', 'تمت الرسملة'),
  'control_mode' => bi('Control', 'الرقابة'),
  'revenue_budget' => bi('Revenue budget', 'موازنة الإيرادات'),
  'cost' => bi('Cost', 'تكلفة'),
  'advisory' => bi('Advisory', 'تنبيه'),
  'block' => bi('Blocking', 'منع'),
  'true' => bi('Yes', 'نعم'),
  'false' => bi('No', 'لا'),
  'weekdays' => bi('Weekdays', 'أيام العمل'),
  'daily' => bi('Daily', 'يومي'),
  'person' => bi('Person', 'فرد'),
  'crew' => bi('Crew', 'طاقم'),
  'Asset' => bi('Asset', 'أصل'),
  'Liability' => bi('Liability', 'التزام'),
  'inclusive' => bi('Tax inclusive', 'شامل الضريبة'),
  'exclusive' => bi('Tax exclusive', 'غير شامل الضريبة'),
  'capacity_id' => bi('Availability', 'الإتاحة'),
  'asset_number' => bi('Asset number', 'رقم الأصل'),
  'invoice_id' => bi('AP distribution', 'بند فاتورة المورد'),
  'receipt' => bi('Receipt', 'الاستلام'),
  'price_mode' => bi('Allocation basis', 'أساس التوزيع'),
  'preparer' => bi('Prepared by', 'أعده'),
  'executed_pct' => bi('Executed %', 'نسبة التنفيذ'),
  'accepted_pct' => bi('Accepted %', 'نسبة القبول'),
  'monthly' => bi('Monthly profit', 'الربح الشهري'),
  'exceptions' => bi('Unmatched and draft', 'غير المطابق والمسودات'),
  'profile' => bi('Project purpose and site', 'غرض المشروع والموقع'),
  'purpose' => bi('Purpose', 'الغرض'),
  'customer' => bi('Customer', 'عميل'),
  'internal' => bi('Internal', 'داخلي'),
  'capital_project' => bi('Capital', 'رأسمالي'),
  'reverse_receipt' => bi('Reverse receipt', 'عكس التحصيل'),
  'warning' => bi('Review funds', 'راجع التمويل'),
  'total' => bi('Total', 'الإجمالي'),
  'gross' => bi('Gross', 'الإجمالي'),
  'due' => bi('Due now', 'المستحق الآن'),
  'retained' => bi('Withheld', 'المحتجز'),
  'released' => bi('Released', 'المفرج عنه'),
  'difference' => bi('Exchange difference', 'فرق الصرف'),
  'release_on' => bi('Release date', 'تاريخ الصرف'),
  'quote' => bi('Exchange rate', 'سعر الصرف'),
  'ledger' => bi('Ledger', 'الأستاذ'),
  'transaction' => bi('Currency amount', 'مبلغ المعاملة'),
  'open' => bi('Open', 'مفتوح'),
  'received' => bi('Received', 'مستلم'),
  'ordered' => bi('Ordered', 'تم الطلب'),
  'cancelled' => bi('Cancelled', 'ملغى'),
  _ => k.replaceAll('_', ' '),
};
const _sections = {
  'overview': '',
  'costs':
      'ap gl labor material material_return equipment transport site subcontract payroll transfer reverse capitalize',
  'funds': 'budget budget_transfer forecast',
  'wip': '',
  'variations': '',
  'closing': '',
  'portfolio': '',
  'contracts_cost': '',
  'devices_cost': '',
  'purchases': 'reserve order receive match return cancel',
  'funding': 'fund invoice collect release credit reverse_receipt',
  'monthly': '',
  'exceptions': '',
  'capacity': 'capacity assign',
  'events': 'profile type rate burden policy',
};
const _columns = {
  'wip': '',
  'variations': '',
  'closing': '',
  'overview': '',
  'contracts_cost':
      'contract billed recognized actual shared wip expensed profit margin',
  'devices_cost':
      'device contract code actual recognized wip expensed profit margin',
  'monthly':
      'period site project_id task_id billed recognized actual wip_change expensed profit margin',
  'exceptions': 'kind ref day distribution status journal_id amount',
  'portfolio':
      'project task executed_pct accepted_pct recognized billed direct overhead actual wip expensed profit margin available committed reserved cip baseline budget etc eac sales forecast_profit forecast_variance pv ev cv sv cpi spi',
  'funds':
      'task_id period category budget baseline revenue_budget actual committed reserved available control_mode etc eac sales',
  'costs':
      'day source task_id device category bucket amount quantity journal_id journal_status',
  'purchases': 'ref kind state version amount',
  'funding':
      'code project_id task_id allocation executed_pct accepted_pct billed recognized deferred unbilled collections retention tax unposted',
  'capacity':
      'resource skill site day capacity booked excess utilization actual_hours',
  'events': 'day ref kind stage version',
};
const _amountKeys =
    'amount wip wip_change expensed shared net gross due held retained released tax overhead total difference cost available direct budget cip eac etc sales reserved committed unbilled deferred billed recognized allocation forecast_profit forecast_variance actual profit baseline revenue_budget collections retention unposted pv ev cv sv ceiling remaining rate price billing_rate';
const _managerActions =
    'labor equipment material transport subcontract site budget forecast reserve assign';

String _ppError(Object e) {
  final message = e is PostgrestException ? e.message : e.toString();
  if (e is PostgrestException && e.code == '23505') {
    return bi(
      'This reference or source was already used.',
      'سبق استخدام هذا المرجع أو المصدر.',
    );
  }
  if (message.startsWith('pc_')) return _pcError(message);
  return switch (message) {
    'ppm_device' => bi(
      'Choose a device on the task’s contract, or leave Device empty.',
      'اختر جهازاً من عقد المهمة أو اترك الجهاز فارغاً.',
    ),
    'ppm_source' || 'ppm_duplicate' => bi(
      'Check the source and refresh. It may already be allocated.',
      'راجع المصدر وحدّث البيانات. ربما سبق توزيعه.',
    ),
    'ppm_reason' => bi('Enter a reason for the change.', 'أدخل سبب التعديل.'),
    'project_segment' => _projectError(e),
    'ppm_funds' => bi(
      'Insufficient available budget.',
      'الموازنة المتاحة غير كافية.',
    ),
    'ppm_split' => bi(
      'Check for duplicate tasks and ensure the split equals the full amount.',
      'راجع تكرار المهام ومطابقة التوزيع للإجمالي.',
    ),
    'ppm_match' => bi(
      'Check supplier, accrual account and receipt status.',
      'راجع المورد وحساب الاستحقاق وحالة الاستلام.',
    ),
    'ppm_locked' || 'stale' => bi(
      'Refresh and check the original transaction and version.',
      'حدّث البيانات وراجع أصل المعاملة والإصدار.',
    ),
    'ppm_task' => bi(
      'Choose a date inside the task dates and on or after cutover.',
      'اختر تاريخاً داخل مدة المهمة وفي تاريخ بدء الاحتساب أو بعده.',
    ),
    'ppm_amount' => bi(
      'Check the amount, quantity and unit cost.',
      'راجع المبلغ والكمية وتكلفة الوحدة.',
    ),
    'ppm_type' => bi(
      'Check task dates and the effective expenditure rule.',
      'راجع تواريخ المهمة وقاعدة الإنفاق السارية.',
    ),
    'ppm_rate' => bi(
      'Check the effective rate and version.',
      'راجع المعدل الساري وإصداره.',
    ),
    'period_closed' => bi(
      'Check the open GL and subledger periods.',
      'راجع الفترات المفتوحة للأستاذ والدفتر الفرعي.',
    ),
    'ppm_disabled' => bi(
      'Finance has not enabled this policy.',
      'لم تفعّل المالية هذه السياسة.',
    ),
    'ppm_retention' => bi(
      'Check the release date and remaining balance.',
      'راجع تاريخ الصرف والرصيد المتبقي.',
    ),
    'access_denied' => _projectError(e),
    _ =>
      '${bi("Check the fields, amounts and accounts.", "راجع الحقول والمبالغ والحسابات.")} ${message.length < 85 ? message : ""}',
  };
}

class _PpmPanel extends StatefulWidget {
  const _PpmPanel({
    required this.host,
    required this.refreshVersion,
    super.key,
  });
  final int refreshVersion;
  final _ProjectsPageState host;
  @override
  State<_PpmPanel> createState() => _PpmPanelState();
}

class _PpmPanelState extends State<_PpmPanel> {
  _ProjectsPageState get host => widget.host;
  bool get admin => host.widget.admin;
  String section = 'overview', query = '', error = '', period = '', notice = '';
  bool all = false, busy = true, reviewOnly = false;
  int limit = 20;
  Data data = {};
  List<Data> rows(String k) => _rows(data[k]);
  void selectSection(String key) => setState(() {
    section = key;
    reviewOnly = key == 'events' && admin && waiting > 0;
    all = false;
    query = period = notice = '';
    limit = 20;
  });
  String task(dynamic id) {
    final t = _byId(rows('tasks'), id);
    return t == null ? '—' : '${t["project"]} · ${t["name"]}';
  }

  List<String> get columns => _columns[section]!.split(' ');
  String display(String k, dynamic v) {
    if (v == null) return k == 'contract' ? bi('Unassigned', 'غير مخصص') : '—';
    if (k == 'task_id') return task(v);
    if (k == 'warning') return _ppError(v);
    if (k == 'transaction') return GroupedAmount.display(money(v, host.scale));
    if (k == 'project_id') return _str(host.lookup('projects', v)?['code']);
    if (_amountKeys.split(' ').contains(k) &&
        RegExp(r'^-?\d+$').hasMatch('$v')) {
      return GroupedAmount.display(money(v, host.scale));
    }
    if ([
      'stage',
      'kind',
      'bucket',
      'journal_status',
      'control_mode',
      'state',
    ].contains(k)) {
      return _pp(_str(v));
    }
    if (v is num && v is! int) return _num(v.toStringAsFixed(3));
    return _str(v);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_PpmPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) load();
  }

  int _requestVersion = 0;
  Future<void> load() async {
    final version = ++_requestVersion;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await host.widget.request('ppm_load', {
        'day': host.reportingDay,
      });
      if (mounted && version == _requestVersion) {
        setState(() {
          data = result as Data;
          if (waiting == 0) reviewOnly = false;
        });
      }
    } catch (e) {
      if (mounted && version == _requestVersion) {
        setState(() {
          data = {};
          error = _ppError(e);
        });
      }
    } finally {
      if (mounted && version == _requestVersion) setState(() => busy = false);
    }
  }

  Future<void> edit(
    String kind, {
    Data? event,
    List<Data>? batch,
    Data? initialTask,
  }) async {
    final ok = await showWorkspaceDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _PpmEntry(
        panel: this,
        kind: kind,
        event: event,
        batch: batch,
        initialTask: initialTask,
      ),
    );
    if (ok != null && mounted) {
      notice = ok;
      await load();
    }
  }

  Future<void> upload() async {
    try {
      final file = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (!mounted || file == null) return;
      final bytes = file.files.single.bytes!;
      if (bytes.length > 400000) throw const FormatException();
      final items = (jsonDecode(utf8.decode(bytes)) as List).cast<Data>();
      if (items.isEmpty ||
          items.length > 500 ||
          items.any(
            (x) =>
                !('labor material material_return equipment transport site subcontract payroll'
                    .split(' ')
                    .contains(x['kind'])),
          )) {
        throw const FormatException();
      }
      await edit('batch', batch: items);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = bi(
            'Choose 1–500 JSON field transactions.',
            'اختر من ١ إلى ٥٠٠ معاملة ميدانية بصيغة JSON.',
          ),
        );
      }
    }
  }

  Future<void> template() async {
    final selected = await _choose(context, _pp('task'), {
      for (final r in projectRows('tasks')) _str(r['id']): task(r['id']),
    }, '');
    if (selected == null || !mounted) return;
    final example = [
      {
        'kind': 'transport',
        'ref': '',
        'task': selected,
        'day': host.reportingDay,
        'quantity': '1',
        'rate': '',
        'description': '',
      },
    ];
    try {
      await FilePicker.platform.saveFile(
        fileName: 'AgroNova-field-costs.json',
        bytes: Uint8List.fromList(
          utf8.encode(const JsonEncoder.withIndent('  ').convert(example)),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = bi('Could not save template.', 'تعذّر حفظ النموذج.'),
        );
      }
    }
  }

  Future<void> export(List<Data> items) async {
    String cell(String s) =>
        '"${(RegExp(r"^\s*[=+@\-\t\r]").hasMatch(s) && !RegExp(r"^-?[0-9,.]+$").hasMatch(s) ? "'" : "")}${s.replaceAll('"', '""')}"';
    final keys = [...columns, 'id', 'event_id', 'line_id', 'contract_id'];
    final lines = [
      keys.map((k) => cell(_pp(k))).join(','),
      for (final x in items) keys.map((k) => cell(display(k, x[k]))).join(','),
    ];
    try {
      await FilePicker.platform.saveFile(
        fileName: 'AgroNova-$section.csv',
        bytes: Uint8List.fromList(utf8.encode('\uFEFF${lines.join("\r\n")}')),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = bi(
            'Could not export the report.',
            'تعذّر تصدير التقرير.',
          ),
        );
      }
    }
  }

  Future<void> details(Data row) async {
    final source = _byId(rows('events'), row['event_id']);
    final taskEvents = host
        .rows('events')
        .where((x) => x['node_id'] != null && x['node_id'] == row['task_id']);
    await showWorkspaceDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupHeading(
                  title: _pp(section),
                  onClose: () => Navigator.pop(ctx),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _wrap([
                          for (final k in columns)
                            RecordValue(
                              label: _pp(k),
                              value: display(k, row[k]),
                            ),
                        ]),
                        if (taskEvents.isNotEmpty)
                          _heading(bi('Evidence', 'المستندات الداعمة')),
                        for (final ev in taskEvents)
                          ListTile(
                            title: Text(_str(ev['reference'])),
                            subtitle: Text(_str(ev['evidence'])),
                            onTap:
                                ev['document_id'] == null ||
                                    host.widget.onOpenDocument == null
                                ? null
                                : () => host.widget.onOpenDocument!(
                                    _str(ev['contract_id']),
                                    _str(ev['document_id']),
                                  ),
                          ),
                        ExpansionTile(
                          title: Text(
                            bi(
                              'Source, approvals and journal IDs',
                              'المصدر والاعتمادات وأرقام القيود',
                            ),
                          ),
                          children: [
                            SelectableText(
                              const JsonEncoder.withIndent(
                                '  ',
                              ).convert({...row, 'event': ?source}),
                              textDirection: TextDirection.ltr,
                            ),
                          ],
                        ),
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

  @override
  Widget build(BuildContext context) {
    final items = rows(section)
        .where((x) {
          if (reviewOnly && x['stage'] != 'review') return false;
          if (!all &&
              x['project_id'] != null &&
              x['project_id'] != host.projectId) {
            return false;
          }
          if (period.isNotEmpty &&
              !_str(x['period'] ?? x['day']).startsWith(period)) {
            return false;
          }
          return query.isEmpty ||
              contractSearchKey(
                '${jsonEncode(x)} ${task(x["task_id"])}',
              ).contains(contractSearchKey(query));
        })
        .map(
          (x) => <String, dynamic>{
            ...x,
            if (x['progress'] is Map) ...x['progress'] as Data,
          },
        )
        .toList();
    final actions = _sections[section]!
        .split(' ')
        .where(
          (a) => a != '' && (admin || _managerActions.split(' ').contains(a)),
        );
    final companyWide = [
      'events',
      'capacity',
      'purchases',
      'exceptions',
    ].contains(section);
    return _box([
      _wrap([
        _heading(section == 'overview' ? _label('ppm') : _pp(section)),
        _badge(host.currency),
        Text(
          '${_label("segment")}  ${_ltr(host.project?["segment"])}',
          style: const TextStyle(color: mutedInk),
        ),
        IconButton.outlined(
          key: const ValueKey('ppm-refresh'),
          onPressed: busy ? null : load,
          tooltip: bi('Refresh costs', 'تحديث التكاليف'),
          icon: const Icon(Icons.refresh),
        ),
      ]),
      costNavigation(),
      if (busy) const LinearProgressIndicator(),
      if (error.isNotEmpty)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (notice.isNotEmpty)
        Semantics(
          liveRegion: true,
          child: Text(
            notice,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: financeOliveDark,
            ),
          ),
        ),
      if (data.isNotEmpty && section == 'overview')
        AbsorbPointer(absorbing: busy, child: costOverview()),
      if (!busy && data['controls'] == true && _controlTabs.contains(section))
        _ProjectControls(key: ValueKey((host.projectId, section)), panel: this),
      if (!busy &&
          data.isNotEmpty &&
          section != 'overview' &&
          !_controlTabs.contains(section)) ...[
        if (section == 'devices_cost')
          Text(
            bi(
              'Only costs tagged to a device are included. Revenue and margin appear once posted recognition matches the accepted devices at the contract price.',
              'يشمل التقرير التكاليف المرتبطة بجهاز فقط. يظهر الإيراد والهامش عندما يطابق الإيراد المرحّل قيمة الأجهزة المقبولة بسعر العقد.',
            ),
          ),
        if (section == 'contracts_cost')
          Text(
            bi(
              'Shared costs are included in actual cost. Tasks without a contract line are shown separately.',
              'تشمل التكلفة الفعلية المصروفات المشتركة. تظهر المهام غير المرتبطة ببند عقد بشكل منفصل.',
            ),
          ),
        if (section == 'costs' && canCost)
          _wrap([
            newCostButton(),
            if (admin) ...[
              host.button(_pp('ap'), () => edit('ap'), key: 'ppm-ap'),
              host.button(_pp('gl'), () => edit('gl'), key: 'ppm-gl'),
              host.button(
                bi('Corrections and other actions', 'التصحيحات وإجراءات أخرى'),
                () async {
                  final id = await _projectMenu(
                    context,
                    bi('Cost actions', 'إجراءات التكاليف'),
                    [
                      for (final a in [
                        'transfer',
                        'reverse',
                        'material_return',
                        'payroll',
                        if (data['features']?.contains('cip') == true)
                          'capitalize',
                      ])
                        (
                          id: a,
                          title: _pp(a),
                          icon: Icons.edit_note,
                          detail: '',
                        ),
                    ],
                    prefix: 'ppm',
                  );
                  if (mounted && id != null) await edit(id);
                },
                key: 'ppm-corrections',
              ),
            ],
          ]),
        if (section == 'events')
          _wrap([
            FilterChip(
              key: const ValueKey('ppm-review-only'),
              label: Text(
                bi(
                  'Awaiting approval ($waiting)',
                  'بانتظار الاعتماد ($waiting)',
                ),
              ),
              selected: reviewOnly,
              onSelected: (v) => setState(() => reviewOnly = v),
            ),
            if (admin)
              host.button(bi('Cost setup', 'إعدادات التكاليف'), () async {
                final id = await _projectMenu(
                  context,
                  bi('Cost setup', 'إعدادات التكاليف'),
                  [
                    for (final a in actions)
                      if (a != 'policy' || data['features']?.isNotEmpty == true)
                        (id: a, title: _pp(a), icon: Icons.tune, detail: ''),
                  ],
                  prefix: 'ppm',
                );
                if (mounted && id != null) await edit(id);
              }, key: 'ppm-setup'),
          ]),
        if (section != 'costs' &&
            section != 'events' &&
            actions.isNotEmpty &&
            (canCost || companyWide))
          _wrap([
            if (section == 'funds') budgetButton(),
            for (final a in actions)
              if ((![
                    'invoice',
                    'release',
                    'collect',
                    'credit',
                    'reverse_receipt',
                  ].contains(a) ||
                  data['features']?.contains('trade') == true))
                host.button(
                  _pp(a),
                  () => edit(a),
                  primary: a == actions.first,
                  key: 'ppm-$a',
                ),
          ]),
        if (section == 'costs' && admin && canCost)
          Material(
            color: Colors.transparent,
            child: ExpansionTile(
              title: Text(bi('Import field costs', 'استيراد تكاليف الموقع')),
              children: [
                Text(
                  bi(
                    'JSON imports use minor units. For 125.00 with two decimals, enter 12500.',
                    'يتطلب استيراد JSON وحدات العملة الصغرى. لإدخال ١٢٥٫٠٠ بمنزلتين عشريتين استخدم ١٢٥٠٠.',
                  ),
                ),
                _wrap([
                  host.button(
                    bi('Download import template', 'تنزيل نموذج الاستيراد'),
                    template,
                  ),
                  host.button(bi('Choose file', 'اختر الملف'), upload),
                ]),
              ],
            ),
          ),
        _wrap([
          if (!companyWide)
            FilterChip(
              selected: all,
              label: Text(bi('All projects', 'كل المشاريع')),
              onSelected: (v) => setState(() => all = v),
            )
          else
            _badge(bi('Company-wide', 'على مستوى الشركة')),
          SizedBox(
            width: 260,
            child: TextField(
              key: ValueKey('search-$section'),
              onChanged: (v) => setState(() => query = v),
              decoration: InputDecoration(
                labelText: bi('Search / filter', 'البحث والتصفية'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          if ([
            'funds',
            'events',
            'capacity',
            'costs',
            'exceptions',
            'monthly',
          ].contains(section))
            SizedBox(
              width: 160,
              child: TextField(
                key: ValueKey('period-$section'),
                onChanged: (v) => setState(() => period = western(v)),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: _pp('period'),
                  hintText: 'YYYY-MM',
                ),
              ),
            ),
          host.button(
            bi('Export CSV', 'تصدير CSV'),
            items.isEmpty ? null : () => export(items),
          ),
        ]),
        if (section == 'portfolio')
          Text(
            bi(
              'Cumulative through the selected date. Earned value follows approved acceptance. A dash means the basis is missing.',
              'تراكمي حتى التاريخ المحدد. تعتمد القيمة المكتسبة على القبول المعتمد. تشير الشرطة إلى غياب أساس الحساب.',
            ),
          ),
        if (items.isEmpty)
          Text(
            section == 'costs' && query == '' && period == ''
                ? bi(
                    'No costs recorded through ${host.reportingDay}.',
                    'لا توجد تكاليف مسجلة حتى ${host.reportingDay}.',
                  )
                : bi('No matching records.', 'لا توجد سجلات مطابقة.'),
          )
        else ...[
          if (section == 'costs' || section == 'events')
            costRecords(items)
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 22,
                horizontalMargin: 10,
                showCheckboxColumn: false,
                dataRowMinHeight: 54,
                dataRowMaxHeight: 120,
                headingRowHeight: 76,
                columns: [
                  DataColumn(label: Text(bi('Review', 'مراجعة'))),
                  for (final k in columns) DataColumn(label: Text(_pp(k))),
                ],
                rows: [
                  for (final x in items.take(limit))
                    DataRow(
                      onSelectChanged: (_) => details(x),
                      cells: [
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: bi('Details', 'التفاصيل'),
                                onPressed: () => details(x),
                                icon: const Icon(Icons.article_outlined),
                              ),
                              if (admin && x['stage'] == 'review') ...[
                                IconButton(
                                  tooltip: bi(
                                    'Approve and process',
                                    'اعتماد وتنفيذ',
                                  ),
                                  onPressed: () => edit('approve', event: x),
                                  icon: const Icon(Icons.check_circle_outline),
                                ),
                                IconButton(
                                  tooltip: bi('Reject', 'رفض'),
                                  onPressed: () => edit('reject', event: x),
                                  icon: const Icon(Icons.cancel_outlined),
                                ),
                              ],
                            ],
                          ),
                        ),
                        for (final k in columns)
                          DataCell(
                            Text(
                              display(k, x[k]),
                              textDirection: _amountKeys.split(' ').contains(k)
                                  ? TextDirection.ltr
                                  : null,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          if (items.length > limit)
            host.button(
              bi('Show more', 'عرض المزيد'),
              () => setState(() => limit += 20),
            ),
        ],
      ],
    ]);
  }
}
