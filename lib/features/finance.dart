import 'dart:async' show Timer;
import '../core/paging.dart';
import 'dart:convert' show jsonEncode, base64Encode, base64Decode;
import '../core/repairs.dart';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';
import '../core/design.dart';
import '../core/catalog_codes.dart';
import '../core/page_links.dart';
import 'asset_inbox.dart';
import 'catalog_labels.dart';
import 'catalog_entry.dart'
    show WarehouseCatalog, CatalogRequest, catalogPresets;
import '../core/assistant_panel.dart';
import '../core/cash_management.dart';
import '../core/finance.dart';
import '../core/ap_fx.dart';
import '../core/finance_implementation.dart';
import '../core/grouped_amount.dart';
import 'finance_asset_forecast.dart';
part 'finance_implementation.dart';
part 'finance_gl_editor.dart';
part 'finance_fields.dart';
part 'finance_ap.dart';
part 'finance_ap_fx.dart';
part 'finance_ap_invoice.dart';
part 'finance_ap_posting.dart';
part 'finance_ar.dart';
part 'finance_ar_forms.dart';
part 'finance_ar_invoice.dart';
part 'finance_home.dart';
part 'finance_paths.dart';
part 'inventory.dart';
part 'inventory_paging.dart';
part 'inventory_choices.dart';
part 'inventory_forms.dart';
part 'finance_app_finder.dart';
part 'finance_operations.dart';
part 'asset_accounting.dart';
part 'finance_asset_register.dart';
part 'finance_procurement.dart';
part 'finance_repairs.dart';
part 'finance_repair_ap.dart';
part 'finance_guidance.dart';
part 'finance_operation_forms.dart';
part 'finance_book_forms.dart';
part 'finance_asset_preview.dart';
part 'finance_asset_migration.dart';
part 'finance_cash.dart';
part 'finance_exchange_rates.dart';
part 'project_finance.dart';
part 'project_finance_rules.dart';
part 'project_finance_reports.dart';

const _financeError = Color(0xff982b20), _financeWarning = Color(0xff815000);

String _parentLabel(int depth) => bi('Parent $depth', 'أب $depth');
String get _reportOnly =>
    bi('Reporting only · No posting', 'للتقارير فقط · الترحيل ممنوع');

String _parentInfo(Map<String, Data> nodes, String code) {
  final visited = <String>{};
  while (code.isNotEmpty && nodes.containsKey(code) && visited.add(code)) {
    code = nodes[code]!['parent'] ?? '';
  }
  return '${_parentLabel(visited.length)} · $_reportOnly';
}

const modules = {
  'GL': ('دفتر الأستاذ العام', Icons.menu_book_outlined, ''),
  'AR': ('حسابات العملاء', Icons.request_quote_outlined, 'العميل'),
  'AP': ('حسابات الموردين', Icons.receipt_long_outlined, 'المورد'),
  'FA': (
    'الأصول الثابتة',
    Icons.precision_manufacturing_outlined,
    'اسم الأصل أو رقمه',
  ),
  'CM': (
    'إدارة النقدية',
    Icons.account_balance_outlined,
    'الصندوق أو الحساب البنكي',
  ),
};
const template = 'assets/finance/AgroNova-GL.xlsx';
const _states = {'draft': 'مسودة', 'final': 'مرحّل نهائياً'};
String _journalStatus(Data row) {
  final source = row['document']['source'];
  if ((source == 'AP' || source == 'AR') && row['status'] == 'draft') {
    return row['gl_batch'] == null
        ? 'مسودة في $source'
        : 'مسودة في الأستاذ العام';
  }
  return _states[row['status']]!;
}

const _messages = {
  'fa_history_conflict':
      'راجع الفترتين والأرصدة المحمّلة قبل ترحيل قيد الإهلاك التاريخي.',
  'fx_basis':
      'راجع المبلغ بالدولار وسعر إثبات الفاتورة. يجب أن يطابقا إجماليها بالجنيه.',
  'fx_amount': 'راجع قيمة الدفعة وسعر الصرف وعدد المنازل العشرية.',
  'fx_day': 'تاريخ السداد يسبق تاريخ القيد أو آخر دفعة.',
  'fx_account':
      'راجع تفعيل حساب 430001 للإيراد أو 540001 للمصروف كحساب تفصيلي.',
  'fx_bank': 'اختر حساب بنك تفصيليًا مفعّلًا من الأصول.',
  'fx_excess': 'الدفعة أكبر من رصيد الفاتورة. حدّث البيانات.',
  'fx_posted': 'رحّل قيد الفاتورة أولًا.',
  'op_book_ledger':
      'يرتبط دفتر أصول مفعّل بعملة دفتر الأستاذ وتقويمه ودقة مبالغه. احتفظ بهذه الإعدادات.',
  'ar_customer': 'راجع اسم العميل ورمزه وبيانات الائتمان ومواقع الفوترة.',
  'ar_duplicate': 'رمز العميل مستخدم بالفعل.',
  'ar_fixed':
      'لا يمكن تغيير رمز العميل أو تعديل الحساب ووحدة الأعمال بعد تسجيل حركة.',
  'ar_invalid': 'راجع رقم المعاملة والعميل والموقع والتاريخ والمبلغ والبيان.',
  'ar_changed':
      'تم تعديل العميل أو إيقافه. حدّث البيانات واحفظ المسودة مجدداً.',
  'ar_account': 'اختر حساباً تفصيلياً مفعّلاً من النوع المطلوب لوحدة الأعمال.',
  'ar_receipt': 'اختر طريقة التحصيل وحساب نقدية مختلفاً عن حساب العميل.',
  'ar_apply': 'راجع العميل والمبلغ المتاح والرصيد المتبقي على الفاتورة.',
  'ar_recognize': 'يجب ألا يتجاوز مبلغ الإثبات رصيد الإيراد المؤجل.',
  'ar_parent': 'رحّل قيد المعاملة الأصلية قبل القيد المرتبط بها.',
  'ar_locked': 'المعاملة مكتملة ولا يمكن تعديل القيد المرتبط بها.',
  'invalid_ap_request': 'راجع معايير طلب الترحيل والدفتر المختار.',
  'ap_preview_changed':
      'تغيّرت القيود بعد المعاينة. أعد معاينة القيود قبل التقديم.',
  'ap_no_entries': 'لا توجد قيود مطابقة للطلب.',
  'ap_blocked':
      'تعذر ترحيل الدفعة. راجع الفترات والرموز المعطلة ثم أعد المعاينة.',
  'first_required': 'اختر أول فترة لهذا الدفتر قبل فتح فترات أخرى.',
  'first_exists': 'تم تحديد أول فترة لهذا الدفتر بالفعل. راجع التقويم المحدّث.',
  'before_first': 'لا يمكن فتح شهر سابق لأول فترة في هذا الدفتر.',
  'opening_month':
      'يجب أن يطابق الدفتر وتاريخ القيد أول يوم في أول فترة مفتوحة.',
  'invalid_opening': 'راجع ملف الأرصدة الافتتاحية، بحد أقصى ١٠٠ قيد في الملف.',
  'deletion_locked':
      'تم إنشاء قيد في الشركة. لا يمكن حذف أي رمز مفعّل. استعد الرمز ثم عطّله.',
  'segment_in_use':
      'توجد قيمة مرتبطة بعميل أو مورد أو معاملة. راجع الارتباط أو عطّل القيمة بدلاً من إزالتها.',
  'disabled_segment':
      'يوجد رمز معطّل. اختر رمزاً مفعّلاً أو راجع إعدادات المقاطع.',
  'invalid_disabled': 'راجع قائمة القيم المعطّلة في المقاطع.',
  'invalid_supplier':
      'راجع رمز المورد واسمه وشروط السداد وحساب الالتزام التفصيلي.',
  'invalid_site': 'أضف موقعاً واحداً على الأقل، بأسماء غير مكررة.',
  'duplicate_supplier': 'رمز المورد مستخدم من قبل.',
  'duplicate_invoice': 'رقم الفاتورة مسجل لهذا المورد من قبل.',
  'invalid_invoice': 'راجع المورد والموقع والرقم وبيانات الفاتورة والتوزيعات.',
  'invalid_invoice_date': 'راجع تواريخ الفاتورة والقيد والاستحقاق.',
  'invalid_tax': 'راجع نسبة الضريبة وحسابها التفصيلي.',
  'invoice_total': 'إجمالي الفاتورة لا يطابق المبالغ والضرائب.',
  'invoice_locked': 'تغيرت حالة الفاتورة. حدّث القائمة قبل المتابعة.',
  'supplier_changed':
      'تغيّر المورد أو تم إيقافه. حدّث البيانات وراجع الفاتورة قبل إعادة إرسالها.',
  'linked_invoice': 'هذا القيد مرتبط بفاتورة معتمدة ولا يمكن تغيير بياناته.',
  'period_closed':
      'الفترة غير مفتوحة في دفتر القيد. راجع صفحة الفترات المحاسبية في المالية.',
  'invalid_module': 'اختر الدفتر من صفحة الفترات المحاسبية في المالية.',
  'already_open': 'هذه الفترة مفتوحة بالفعل. حدّث قائمة الفترات.',
  'invalid_period': 'أدخل سنة وشهراً صحيحين.',
  'invalid_schedule':
      'راجع عدد القيود والتكرار. لا يمكن تغيير تاريخ أو مرجع قيد متكرر سبق إنشاؤه.',
  'missing_setup': 'فعّل إعدادات دفتر الأستاذ قبل فتح الفترة.',
  'approval_required': 'يجب اعتماد نسخة المسودة أولاً قبل تفعيلها.',
  'invalid_draft': 'المسودة غير مكتملة أو حجمها كبير جداً.',
  'invalid_hierarchy': 'راجع الرموز الأب ونوع كل قيمة في ورقة Segment Values.',
  'access_denied': 'لا تملك صلاحية تنفيذ هذا الإجراء.',
  'duplicate_reference': 'هذا المرجع مستخدم في نفس الدفتر. اختر مرجعاً فريداً.',
  'stale': 'تغيّرت البيانات. حدّث السجل وافتحه مرة أخرى.',
  'setup_locked': 'احتفظ بإعدادات الدفتر وتعريفات الرموز وعلاقاتها المعتمدة.',
  'unknown_segment': 'اختر رموزاً تفصيلية فقط في المقاطع السبعة.',
  'invalid_line': 'راجع مبالغ السطور والشركة المرتبطة بوحدة الأعمال.',
  'invalid_header': 'راجع بيانات رأس القيد والتاريخ.',
  'unbalanced': 'إجمالي المدين لا يساوي إجمالي الدائن.',
  'invalid_ledger': 'راجع بيانات الدفتر وحجم الملف.',
};

enum _Page {
  home,
  inventory,
  operations,
  payables,
  receivables,
  setup,
  periods,
  exchangeRates,
  register,
  editor,
  detail,
  balance,
}

class FinancePage extends StatefulWidget {
  const FinancePage({
    super.key,
    required this.company,
    required this.admin,
    required this.request,
    this.employeeName = '',
    this.customerEntry,
    this.taskCounts,
    this.extraModules = const {},
    this.useWorkspaceHeader = false,
    this.settingsBuilder,
    this.exitWorkspace,
    this.inventoryOnly = false,
    this.warehouseCatalog,
    this.webPath,
    this.onNavigate,
  });
  final VoidCallback? exitWorkspace;
  final bool inventoryOnly;
  final CatalogRequest? warehouseCatalog;
  final String? webPath;
  final ValueChanged<Uri>? onNavigate;
  final bool useWorkspaceHeader;
  final Widget Function(BuildContext, List<HomeTask>)? settingsBuilder;
  final Map<String, List<HomeTask>> extraModules;
  // A project can open just the standard AR customer form and return to its draft.
  final ({Data setup, String unit, ValueChanged<bool> close})? customerEntry;
  final String company;
  final String employeeName;
  final Future<dynamic> Function()? taskCounts;
  final bool admin;
  final Future<dynamic> Function(String, Data) request;
  @override
  State<FinancePage> createState() => _FinancePageState();
}

/// Home hosts its launchpad and the active task on the same route.
abstract class FinanceHomeState extends State<FinancePage> {
  Future<bool> returnHome();
  Future<bool> refreshHome();
  GuideSnapshot get guidance;
  GuideSnapshot? get dialogGuidance;
  Iterable<(String, String)> get guideDirectory;
  VoidCallback? resolveGuidePath(String path);
}

class _FinancePageState extends FinanceHomeState {
  String? _published;
  int _routeGeneration = 0;
  @override
  void didUpdateWidget(FinancePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.webPath != null && widget.webPath != oldWidget.webPath) {
      _acceptPath(widget.webPath!);
    }
  }

  @override
  GuideSnapshot? get dialogGuidance {
    final area = _areaKey.currentState;
    if (page != _Page.inventory || area is! _InventoryState) return null;
    final dialog = area.dialogKey.currentState;
    if (dialog == null ||
        !dialog.mounted ||
        ModalRoute.isCurrentOf(dialog.context) != true) {
      return null;
    }
    return dialog.guidance;
  }

  @override
  GuideSnapshot get guidance => _readGuide();
  @override
  Iterable<(String, String)> get guideDirectory sync* {
    for (final (key, label, task) in _finderEntries(_tabs)) {
      if (loaded &&
          setup == null &&
          (modules.containsKey(key) || key == 'PO') &&
          !_beforeSetup(task))
        continue;
      yield (label, ui(task.label));
    }
  }

  @override
  VoidCallback? resolveGuidePath(String path) {
    if (page != _Page.home || busy || widget.settingsBuilder != null) {
      return null;
    }
    for (final (module, area, task) in _finderEntries(_tabs)) {
      final name = ui(task.label);
      if (bi('$area → $name', '$area ← $name') == path) {
        return () {
          if (mounted &&
              !busy &&
              page == _Page.home &&
              ModalRoute.isCurrentOf(context) == true) {
            _launchTask(module, task);
          }
        };
      }
    }
    return null;
  }

  final _editorKey = GlobalKey<_EditorState>();
  _Page page = _Page.home;
  _StockArea stockArea = _StockArea.mine;
  int? stockStore, stockItem;
  String stockTab = 'stock';
  bool stockFromPurchasing = false;
  void _inventory(_StockArea area, {Data? purchase, String tab = 'stock'}) {
    stockArea = area;
    stockTab = tab;
    stockFromPurchasing = page == _Page.operations;
    stockStore = purchase?['warehouse'] ?? stockStore;
    stockItem = purchase?['stockItem'];
    _go(_Page.inventory);
  }

  Map<String, (String, IconData, String)> get periodModules => {
    ...modules,
    'INV': (bi('Inventory', 'المخزون'), Icons.inventory_2_outlined, ''),
  };
  String operationView = 'asset', book = '', bank = '';
  bool more = false;
  void updateHome(VoidCallback change) => setState(change);
  Future<Data>? counts;
  Future<Data> _counts() async {
    try {
      return (await widget.taskCounts?.call() as Data?) ?? {};
    } catch (_) {
      return {};
    }
  }

  void operations(String view) {
    operationView = view;
    _go(_Page.operations);
  }

  void _showExchangeRates() => _go(_Page.exchangeRates);

  String module = 'GL',
      source = '',
      status = '',
      search = '',
      from = '',
      to = '';
  int version = 0, limit = 30;
  String groupBy = '', parentCode = '';
  bool busy = false, loaded = false;
  String error = '';
  Data? setup, current;
  List<Data> records = [];
  final _calendars = <String, List<Data>>{};
  _Page origin = _Page.home;
  bool _directJournal = false;
  var _areaKey = GlobalKey();
  bool _fromProcurement = false;
  final _implementationKey = GlobalKey<_ImplementationState>();
  final _homeScroll = ScrollController(keepScrollOffset: false);
  _ApView apView = _ApView.invoices;
  _ArView arView = _ArView.billing;
  bool openPosting = false;
  final _taskFocus = <String, FocusNode>{};
  FocusNode? lastTask;
  String periodModule = 'GL';
  String year = DateTime.now().year.toString(),
      month = dayKey(DateTime.now()).substring(5, 7);

  List<Data> _periodsFor(String code) => _calendars[code] ?? const <Data>[];
  bool _isOpen(String code, String key) =>
      _periodsFor(code).any((p) => p['month'] == key && p['closed'] != true);

  Future<void> _loadPeriods([String? code]) async {
    if (code != null) {
      final items =
          await widget.request('period_list', {'module': code}) as List;
      _calendars[code] = items
          .cast<Data>()
          .where((p) => p['module'] == code)
          .toList();
      return;
    }
    final all = (await widget.request('period_overview', {}) as List)
        .cast<Data>();
    for (final m in periodModules.keys) {
      _calendars[m] = all.where((p) => p['module'] == m).toList();
    }
  }

  void _showPeriods() => _run(() async {
    periodModule = page == _Page.inventory ? 'INV' : module;
    if (setup != null) await _loadPeriods();
    if (mounted) _go(_Page.periods);
  });

  Future<void> _openPeriod(String key) => _run(() async {
    if (page != _Page.periods || !widget.admin || setup == null) return;
    final code = periodModule;
    final initial = _periodsFor(code).isEmpty;
    if (!await _confirm(
          initial ? 'تحديد أول فترة مفتوحة' : 'فتح الفترة المحاسبية',
          initial
              ? 'تعيين \u2066$key\u2069 أول فترة في ${periodModules[code]!.$1} ($code) لشركة ${widget.company}؟ ستُفتح للترحيل، ولن يمكن فتح شهر أسبق. ستتمكن من رفع الأرصدة الافتتاحية بشكل منفصل.'
              : 'السماح بالترحيل النهائي لشهر \u2066$key\u2069 في ${periodModules[code]!.$1} ($code) فقط لشركة ${widget.company}؟',
          'تأكيد الفتح',
        ) ||
        !mounted) {
      return;
    }
    try {
      _calendars[code] =
          (await widget.request('period_open', {
                    'month': key,
                    'module': code,
                    'first': initial,
                  })
                  as List)
              .cast<Data>();
    } on PostgrestException catch (e) {
      if ([
        'first_exists',
        'already_open',
        'first_required',
        'before_first',
      ].contains(e.message)) {
        await _loadPeriods(code);
      }
      rethrow;
    }
    if (mounted) {
      showFeedback(context, 'تم فتح الفترة \u2066$key\u2069 في $code');
    }
  });

  Widget _periodModules(String key, bool valid) => LayoutBuilder(
    builder: (ctx, c) {
      final size = MediaQuery.textScalerOf(ctx).scale(16);
      final n = math.min(
        periodModules.length,
        math.max(1, ((c.maxWidth + 10) / (size > 20 ? 275 : 177)).floor()),
      );
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final e in periodModules.entries)
            SizedBox(
              width: (c.maxWidth - (n - 1) * 10) / n,
              child: WorkspaceOption(
                key: ValueKey('period-${e.key}'),
                label: e.key,
                selected: periodModule == e.key,
                onPressed: () => setState(() {
                  periodModule = e.key;
                  error = '';
                }),
                detail: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.value.$1, style: const TextStyle(color: ink)),
                    if (valid) ...[
                      const SizedBox(height: 6),
                      if (_isOpen(e.key, key))
                        Text(
                          ui('مفتوحة'),
                          style: TextStyle(
                            color: financeOlive,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      else
                        Text(
                          ui('غير مفتوحة'),
                          style: TextStyle(color: mutedInk),
                        ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Future<void> _downloadOpening(String code, String first) => _run(() async {
    await FilePicker.platform.saveFile(
      fileName: 'AgroNova-Opening-$code-$first.xlsx',
      bytes: openingTemplate(config, code, first),
    );
  });

  Future<void> _pickOpening(String code, String first) => _run(() async {
    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (file == null || !mounted) return;
    final List<Data> entries;
    try {
      entries = openingEntries(
        readSheets(file.files.single.bytes!, headers: openingHeaders),
        config,
        code,
        first,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'تعذّرت قراءة الملف. استخدم قالب الأرصدة الافتتاحية بصيغة xlsx.',
      );
    }
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: 'مراجعة أرصدة $code',
                  onClose: () => Navigator.pop(ctx, false),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      Text(
                        '${widget.company}  ·  $code  ·  \u2066$first-01\u2069  ·  $currency',
                      ),
                      Text(
                        ui(
                          'عدد القيود ${entries.length}  ·  ستُحفظ مسودات دون ترحيل.',
                        ),
                      ),
                      _amounts(
                        entries.fold(
                          BigInt.zero,
                          (s, d) => s + total(d['lines'], 'dr'),
                        ),
                        entries.fold(
                          BigInt.zero,
                          (s, d) => s + total(d['lines'], 'cr'),
                        ),
                        scale,
                      ),
                      for (final d in entries)
                        ExpansionTile(
                          title: Text(
                            '${d['ref']}   ·   ${d['unit']}   ${d['party']}',
                          ),
                          subtitle: Text(
                            ui(
                              '${d['lines'].length} سطر   ·   ${money(total(d['lines'], 'dr'), scale)} $currency',
                            ),
                          ),
                          children: [
                            for (final l in d['lines'])
                              ListTile(
                                title: Text(
                                  l['codes'].join('-'),
                                  textDirection: TextDirection.ltr,
                                ),
                                subtitle: Text(
                                  ui(
                                    '${config['values']['2'][l['codes'][2]][0]}   ${l['note']}\nمدين ${money(l['dr'], scale)}   ·   دائن ${money(l['cr'], scale)}',
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                ActionFooter(
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(ui('إلغاء')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(ui('حفظ المسودات')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != true || !mounted) return;
    final response = await widget.request('period_import', {
      'module': code,
      'month': first,
      'entries': entries,
    });
    if (mounted) {
      showFeedback(
        context,
        'حُفظت ${response['count']} مسودة افتتاحية في $code. راجعها من سجل القيود.',
      );
    }
  });

  Widget _openingPanel(String code, String first) => _box([
    _heading('الأرصدة الافتتاحية  ·  $code'),
    Text(ui('تاريخ القيود  \u2066$first-01\u2069   ·   $currency')),
    Text(
      ui(
        'استخدم مرجعاً واحداً لكل قيد متوازن. كرّر المرجع ووحدة الأعمال والطرف في سطوره، وأدخل المقاطع السبعة.',
      ),
    ),
    Text(
      ui(
        'يستورد الملف قيوداً محاسبية فقط. لا تكرر أرصدة الدفاتر المساعدة في GL.',
      ),
    ),
    const SizedBox(height: 12),
    _wrap([
      OutlinedButton.icon(
        onPressed: () => _downloadOpening(code, first),
        icon: const Icon(Icons.download_outlined),
        label: Text(ui('تنزيل قالب الأرصدة')),
      ),
      FilledButton.icon(
        onPressed: () => _pickOpening(code, first),
        icon: const Icon(Icons.upload_file),
        label: Text(ui('رفع الأرصدة للمعاينة')),
      ),
    ]),
  ]);

  List<Widget> _periodPage() {
    if (setup == null) {
      return [
        _box([
          Text(ui(_messages['missing_setup']!)),
          const SizedBox(height: 12),
          _option(
            'الهيكل المالي واستيراد Excel',
            Icons.account_tree_outlined,
            () {
              module = 'GL';
              _go(_Page.setup);
            },
          ),
        ]),
      ];
    }
    final key = '$year-$month';
    final exists = _periodsFor(periodModule).any((p) => p['month'] == key);
    final valid = RegExp(r'^(19[0-9]{2}|2[0-9]{3})$').hasMatch(year);
    final start = config['ledger']['start'] as int;
    final selected = periodModules[periodModule]!.$1;
    final opened = _periodsFor(periodModule);
    final String? first = opened
        .where((p) => p['first'] == true)
        .firstOrNull?['month'];
    final earlier = first != null && valid && key.compareTo(first) < 0;
    return [
      _box([
        _heading(config['ledger']['name']),
        Text(ui('اختر الشهر والدفتر. فتح الفترة يخص الدفتر المحدد فقط.')),
        const SizedBox(height: 16),
        _wrap([
          SizedBox(
            width: 136,
            child: TextFormField(
              initialValue: year,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              maxLength: 4,
              decoration: InputDecoration(
                labelText: uiOpt('السنة'),
                counterText: '',
              ),
              onChanged: (v) => setState(() {
                year = western(v.trim());
                error = '';
              }),
            ),
          ),
          _filter(
            'الشهر',
            month,
            {
              for (int n = 1; n <= 12; n++)
                n.toString().padLeft(2, '0'): n.toString().padLeft(2, '0'),
            },
            (v) => setState(() {
              month = v;
              error = '';
            }),
            width: 140,
          ),
          Text(
            ui(valid ? _periodLabel(key, start) : 'أدخل سنة من 1900 إلى 2999.'),
          ),
        ]),
        const SizedBox(height: 16),
        _periodModules(key, valid),
        const SizedBox(height: 16),
        _wrap([
          RecordValue(
            label: 'الدفتر المحدد',
            value: '$periodModule   $selected',
          ),
          RecordValue(
            label: 'أول فترة مفتوحة',
            value: first ?? ui('لم تُحدّد بعد'),
            identifier: first != null,
          ),
          if (valid)
            RecordValue(
              label: 'حالة الفترة',
              value: exists && !_isOpen(periodModule, key)
                  ? bi('Closed', 'مغلقة')
                  : ui(exists ? 'مفتوحة' : 'غير مفتوحة'),
            ),
        ]),
        if (widget.admin) ...[
          if (periodModule == 'INV')
            Text(
              bi(
                'Enter opening quantities and values in My Warehouse after opening the first period.',
                'أدخل كميات وقيم أول المدة في أصناف المخزن بعد فتح أول فترة.',
              ),
            )
          else if (opened.isEmpty)
            Text(
              ui(
                'اختر السنة والشهر لأول فترة في هذا الدفتر. بعد تأكيد الفتح سيظهر قالب الأرصدة الافتتاحية.',
              ),
            ),
          if (earlier)
            Text(
              ui(_messages['before_first']!),
              style: const TextStyle(color: _financeError),
            ),
          const SizedBox(height: 12),
          ActionFooter(
            actions: [
              FilledButton.icon(
                onPressed: !valid || exists || busy || earlier
                    ? null
                    : () => _openPeriod(key),
                icon: const Icon(Icons.lock_open),
                label: Text(ui(opened.isEmpty ? 'فتح أول فترة' : 'فتح فترة')),
              ),
            ],
          ),
        ],
      ]),
      if (first != null && widget.admin && periodModule != 'INV')
        _openingPanel(periodModule, first),
      _box([
        _heading(
          periodModule == 'INV'
              ? bi('Inventory periods', 'فترات المخزون')
              : 'الفترات المفتوحة في $periodModule (${opened.length})',
        ),
        if (opened.isEmpty) Text(ui('لم تُفتح أي فترة لهذا الدفتر بعد.')),
        for (final p in opened)
          ListTile(
            leading: Icon(
              p['closed'] == true ? Icons.lock_outline : Icons.lock_open,
            ),
            trailing: p['closed'] == true ? Text(bi('Closed', 'مغلقة')) : null,
            title: Text(
              ui(
                '${_periodLabel(p['month'], start)}${p['first'] == true ? "   ·   أول فترة" : ""}',
              ),
            ),
            subtitle: Text(
              ui(
                'تاريخ الفتح   ${dayKey(DateTime.parse(p['opened_at']).toLocal())}',
              ),
            ),
          ),
      ]),
    ];
  }

  String kind = 'manual';
  Data get config => setup!;
  int get scale => config['ledger']['scale'];
  String get currency => config['ledger']['currency'];
  List<Data> get filtered => filterJournals(
    records,
    source: source,
    status: status,
    search: search,
    from: from,
    to: to,
  );
  @override
  void initState() {
    super.initState();
    if (PageLinks.task(widget.webPath)) {
      _acceptPath(widget.webPath!);
      return;
    }
    if (widget.inventoryOnly) {
      page = _Page.inventory;
      return;
    }
    final entry = widget.customerEntry;
    if (entry != null) {
      module = 'AR';
      setup = entry.setup;
      page = _Page.receivables;
      arView = _ArView.customers;
      return;
    }
    // Company Home also serves projects and operations. It does not need a
    // finance connection until the first financial task is opened.
    if (widget.extraModules.isEmpty && widget.settingsBuilder == null) {
      _run(_load);
    }
  }

  @override
  Future<bool> refreshHome() async {
    if (page != _Page.home) return true;
    if (busy) return false;
    await _run(_load);
    return mounted && error.isEmpty;
  }

  Future<void> _load() async {
    final result = await widget.request('load', {});
    if (!mounted) return;
    setup = result['setup'];
    version = result['version'];
    loaded = true;
  }

  Future<void> _history() async {
    final all = <Data>[];
    while (mounted) {
      final batch =
          (await widget.request('list', {
                    if (all.isNotEmpty) 'before': all.last['id'],
                  })
                  as List)
              .cast<Data>();
      all.addAll(batch);
      if (batch.length < 100) break;
    }
    if (mounted) records = all;
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await fn();
    } on FormatException catch (e) {
      error = e.message;
    } on PostgrestException catch (e) {
      error =
          _messages[e.message] ??
          'تعذّر تنفيذ الطلب. راجع اتصال المالية وصلاحياتك. (${e.code})';
    } catch (_) {
      error =
          'تعذّر إتمام العملية. تحقق من الاتصال وحدّث السجل قبل إعادة المحاولة.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _selectModule(String key) {
    if (busy || key == module) return;
    setState(() {
      module = key;
      more = false;
      lastTask = null;
      error = '';
    });
  }

  void _go(_Page target) {
    setState(() {
      if (page == _Page.home ||
          page == _Page.inventory ||
          page == _Page.payables ||
          page == _Page.receivables ||
          page == _Page.operations) {
        origin = page;
        _directJournal = target == _Page.detail;
      }
      if (target == _Page.home) {
        counts = null;
        if (_fromProcurement) {
          module = 'PO';
          _fromProcurement = false;
        }
      }
      error = '';
      page = target;
    });
    _publishPage();
    if (target == _Page.home) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && page == _Page.home && lastTask?.context != null) {
          lastTask!.requestFocus();
        }
      });
    }
  }

  void _start(String type, {Data? edit}) {
    _run(() async {
      final String code = edit?['document']['source'] ?? module;
      await Future.wait([_loadPeriods(code), if (code == 'GL') _history()]);
      if (!mounted) return;
      current = edit;
      kind = type;
      _go(_Page.editor);
    });
  }

  void _review({bool balance = false, int? journalId}) {
    _run(() async {
      await Future.wait([
        _history(),
        if (!balance)
          _loadPeriods(
            module == 'GL' ||
                    page == _Page.operations ||
                    page == _Page.inventory
                ? null
                : module,
          ),
      ]);
      if (!mounted) return;
      _search.clear();
      source = module == 'GL' ? '' : module;
      status = '';
      from = '';
      to = '';
      search = '';
      limit = 30;
      groupBy = parentCode = '';
      if (journalId != null) {
        current = records
            .where(
              (r) =>
                  r['id'] == journalId &&
                  (page == _Page.operations ||
                      page == _Page.inventory ||
                      r['document']['source'] == module),
            )
            .firstOrNull;
        if (current != null) {
          _go(_Page.detail);
          return;
        }
      }
      _go(balance ? _Page.balance : _Page.register);
    });
  }

  @override
  Future<bool> returnHome() async {
    final area = _areaKey.currentState;
    final implementation = _implementationKey.currentState;
    final working = switch (area) {
      _ReceivablesState s => s.busy || s.confirming,
      _PayablesState s => s.busy,
      _OperationsState s => s.busy,
      _InventoryState s => s.busy,
      _ => false,
    };
    if (busy || working || implementation?.busy == true) {
      showFeedback(
        context,
        bi(
          'Please wait for the current request to finish.',
          'انتظر حتى يكتمل الطلب الحالي.',
        ),
      );
      return false;
    }
    final editing = switch (area) {
      _ReceivablesState s => s.dirty,
      _PayablesState s => s.editingDraft,
      _OperationsState s => s.form == 'book' ? s.bookEdited : s.form.isNotEmpty,
      _ => false,
    };
    final nav = Navigator.of(context);
    if (editing ||
        implementation?.dirty == true ||
        page == _Page.editor ||
        nav.canPop()) {
      if (!await _confirm(
            widget.settingsBuilder != null
                ? bi('Return to Settings?', 'العودة إلى الإعدادات؟')
                : bi('Return to Home?', 'العودة إلى الرئيسية؟'),
            bi(
              'Open forms will close. Unsaved changes will be lost.',
              'ستُغلق النماذج المفتوحة وستفقد التغييرات غير المحفوظة.',
            ),
            widget.settingsBuilder != null
                ? bi('Return to Settings', 'العودة إلى الإعدادات')
                : bi('Return to Home', 'العودة إلى الرئيسية'),
            root: true,
          ) ||
          !mounted) {
        return false;
      }
      nav.popUntil((route) => route.isFirst);
    }
    lastTask = null;
    more = false;
    if (_homeScroll.hasClients) _homeScroll.jumpTo(0);
    _go(_Page.home);
    return true;
  }

  void _back() {
    if (widget.inventoryOnly) {
      widget.exitWorkspace?.call();
      return;
    }
    // Asset tools have the same parent even when opened from a bookmark.
    // Procurement shares the FA engine, but keeps its own navigation.
    if (page == _Page.operations &&
        module == 'FA' &&
        !_procurement.contains(operationView) &&
        _hasAssetRegister) {
      _openAssetRegister();
      return;
    }
    _go(switch (page) {
      _Page.inventory => stockFromPurchasing ? _Page.operations : _Page.home,
      _Page.payables || _Page.receivables || _Page.operations => _Page.home,
      _Page.detail => _directJournal ? origin : _Page.register,
      _Page.editor when current != null => _Page.detail,
      _ => origin,
    });
  }

  Future<bool> _confirm(
    String title,
    String message,
    String button, {
    bool root = false,
  }) async {
    return await showDialog<bool>(
          context: context,
          useRootNavigator: root,
          builder: (ctx) => AlertDialog(
            title: PopupHeading(
              title: title,
              onClose: () => Navigator.pop(ctx, false),
            ),
            content: SingleChildScrollView(child: Text(ui(message))),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(ui('إلغاء')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ui(button)),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _commit(Data input, {bool post = false}) async {
    await _run(() async {
      if ((post || input['final'] == true) &&
          !await _confirm(
            'تأكيد الترحيل النهائي',
            'سيؤثر القيد في الأرصدة ولن يمكن تعديله بعد الترحيل.',
            'ترحيل نهائي',
          )) {
        return;
      }
      if (!mounted) return;
      final result = await widget.request(post ? 'post' : 'save', input);
      if (!mounted) return;
      _areaKey = GlobalKey();
      _go(origin);
      showFeedback(
        context,
        post || input['final'] == true
            ? 'تم الترحيل النهائي'
            : (result['count'] ?? 1) > 1
            ? 'تم إنشاء ${result['count']} مسودات'
            : input['document']?['completed'] == true
            ? 'حُفظ القيد كمسودة مكتملة'
            : 'تم حفظ المسودة',
      );
    });
  }

  Widget _option(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: WorkspaceOption(
      label: label,
      icon: icon,
      onPressed: onTap,
      detail: hint == null ? null : Text(ui(hint)),
    ),
  );
  Widget _box(List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: workspaceCard,
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      ui(title),
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
    ),
  );
  List<Widget> _structure(Data x, {bool preview = false}) {
    final ledger = x['ledger'];
    final Map units = x['units'];
    final Map companies = x['values']['0'];
    return [
      _box([
        _heading(preview ? 'معاينة الإعداد قبل التفعيل' : 'الإعداد المفعّل'),
        _wrap([
          RecordValue(label: 'دفتر الأستاذ', value: ledger['name']),
          RecordValue(label: 'العملة', value: ledger['currency']),
          RecordValue(
            label: 'المنازل العشرية',
            value: ledger['scale'].toString(),
          ),
          RecordValue(
            label: 'شهر بداية السنة المالية',
            value: ledger['start'].toString(),
          ),
        ]),
      ]),
      _box([
        _heading(
          'الكيانات القانونية (${companies.length}) ووحدات الأعمال (${units.length})',
        ),
        for (final e in companies.entries)
          ExpansionTile(
            title: Text('${e.key}   ${e.value[0]}'),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SelectableText(
                  e.value.skip(1).where((a) => a != '').join('، '),
                ),
              ),
              for (final u in units.entries.where((u) => u.value[1] == e.key))
                ListTile(
                  leading: const Icon(Icons.business_outlined),
                  title: Text('${u.key}   ${u.value[0]}'),
                ),
            ],
          ),
      ]),
      _box([
        _heading('مقاطع الحساب'),
        for (int i = 0; i < 7; i++)
          _Values(
            key: ValueKey((i, preview, version)),
            title: '${i + 1}. ${segmentLabels[i]}',
            digits: x['widths'][i],
            items: {
              for (final e in segmentNodes(x, i).entries)
                e.key: {...e.value, 'disabled': disabledCode(x, i, e.key)},
            },
          ),
      ]),
    ];
  }

  List<Widget> _setup() => [
    _option(
      'تنزيل قالب Excel',
      Icons.download_outlined,
      () => _run(() async {
        final file = await rootBundle.load(template);
        await FilePicker.platform.saveFile(
          fileName: 'AgroNova-GL-Hierarchy.xlsx',
          bytes: Uint8List.sublistView(file),
        );
      }),
      hint:
          'في ورقة Segment Values اختر Parent للتجميع في التقارير أو Detail للقيود. راجع ورقة Examples للأمثلة.',
    ),
    if (setup != null) ..._structure(config),
  ];
  Widget _dateFilter(bool first) {
    final value = first ? from : to;
    return OutlinedButton.icon(
      icon: const Icon(Icons.event_outlined),
      label: Text(
        ui('${first ? "من" : "إلى"} ${value.isEmpty ? "تاريخ" : value}'),
      ),
      onPressed: () async {
        final date = await _pickDate(context, value);
        if (date != null && mounted) {
          setState(() {
            if (first) {
              from = date;
            } else {
              to = date;
            }
            parentCode = '';
            limit = 30;
          });
        }
      },
    );
  }

  List<Widget> _register({bool balance = false}) {
    final rows = filtered;
    final trial = balance ? postedBalances(rows) : <String, List<BigInt>>{};
    final segment = balance ? int.tryParse(groupBy) : null;
    final nodes = segment == null
        ? <String, Data>{}
        : segmentNodes(config, segment);
    final amounts = segment == null
        ? trial
        : segmentBalances(trial, segment, nodes);
    final keys =
        amounts.keys
            .where(
              (code) => segment == null || nodes[code]?['parent'] == parentCode,
            )
            .toList()
          ..sort();
    final count = balance ? keys.length : rows.length;
    void drill(String code) => setState(() {
      parentCode = code;
      limit = 30;
    });
    final debit = balance
        ? trial.values.fold<BigInt>(BigInt.zero, (a, v) => a + v.first)
        : BigInt.zero;
    final credit = balance
        ? trial.values.fold<BigInt>(BigInt.zero, (a, v) => a + v.last)
        : BigInt.zero;
    return [
      _box([
        if (!balance)
          TextField(
            decoration: InputDecoration(
              labelText: uiOpt('بحث بالمرجع أو الوصف أو الطرف أو مقطع الحساب'),
              prefixIcon: Icon(Icons.search),
            ),
            controller: _search,
            onChanged: (s) => setState(() {
              search = s;
              limit = 30;
            }),
          ),
        const SizedBox(height: 12),
        _wrap([
          if (balance)
            _filter(
              'التجميع حسب',
              groupBy,
              {
                '': 'الحساب الكامل',
                for (int i = 0; i < 7; i++) '$i': segmentLabels[i],
              },
              (value) => setState(() {
                groupBy = value;
                parentCode = '';
                limit = 30;
              }),
            ),
          if (!balance && module == 'GL')
            _filter(
              'المصدر',
              source,
              {'': 'كل الدفاتر', for (final k in modules.keys) k: k},
              (v) => setState(() {
                source = v;
                limit = 30;
              }),
            ),
          if (!balance)
            _filter(
              'الحالة',
              status,
              {'': 'كل الحالات', ..._states},
              (v) => setState(() {
                status = v;
                limit = 30;
              }),
            ),
          _dateFilter(true),
          _dateFilter(false),
          OutlinedButton(
            onPressed: () => setState(() {
              source = module == 'GL' ? '' : module;
              status = '';
              search = '';
              _search.clear();
              from = '';
              to = '';
              groupBy = parentCode = '';
              limit = 30;
            }),
            child: Text(ui('مسح المرشّحات')),
          ),
        ]),
      ]),
      if (from.isNotEmpty && to.isNotEmpty && from.compareTo(to) > 0)
        Text(
          ui('تاريخ البداية بعد تاريخ النهاية.'),
          style: TextStyle(color: _financeError),
        ),
      _wrap([
        Text(
          ui(
            balance
                ? 'عدد النتائج في هذا المستوى $count'
                : '${rows.length} قيود',
          ),
        ),
        if (!balance)
          FilledButton.icon(
            icon: const Icon(Icons.download),
            onPressed: rows.isEmpty
                ? null
                : () => _run(() async {
                    await FilePicker.platform.saveFile(
                      fileName:
                          'Journal-${source.isEmpty ? "All" : source}-${dayKey(DateTime.now())}.csv',
                      bytes: journalCsv(rows, config),
                    );
                  }),
            label: Text(ui('تصدير النتائج CSV')),
          ),
      ]),
      const SizedBox(height: 14),
      if (count == 0) Text(ui('لا توجد نتائج لهذه الفترة.')),
      if (balance) ...[
        _box([
          _heading('إجمالي الحركات المرحّلة نهائياً ($currency)'),
          _amounts(debit, credit, scale),
        ]),
        if (segment != null && parentCode.isNotEmpty)
          _box([
            _heading('إجمالي ${nodes[parentCode]!['name']}'),
            _code(parentCode),
            Text(_parentInfo(nodes, parentCode)),
            if (amounts.containsKey(parentCode))
              _amounts(
                amounts[parentCode]!.first,
                amounts[parentCode]!.last,
                scale,
                net: true,
              ),
            OutlinedButton.icon(
              onPressed: () => drill(nodes[parentCode]!['parent']),
              icon: const Icon(Icons.arrow_upward),
              label: Text(ui('العودة للمستوى الأعلى')),
            ),
          ]),
        for (final key in keys.take(limit))
          _box([
            _heading(
              segment == null
                  ? config['values']['2'][key.split('-')[2]][0]
                  : nodes[key]!['name'],
            ),
            _code(key),
            if (nodes[key]?['type'] == 'Parent') Text(_parentInfo(nodes, key)),
            _amounts(amounts[key]!.first, amounts[key]!.last, scale, net: true),
            if (nodes[key]?['type'] == 'Parent')
              OutlinedButton.icon(
                onPressed: () => drill(key),
                icon: const Icon(Icons.account_tree_outlined),
                label: Text(ui('عرض التفاصيل')),
              ),
          ]),
      ] else
        for (final row in rows.take(limit))
          _option(
            '${row['document']['source']}   ${row['document']['ref']}   ·   ${_journalStatus(row)}',
            Icons.description_outlined,
            () {
              current = row;
              _go(_Page.detail);
            },
            hint:
                '${row['document']['day']}   ${row['document']['description']}   —   ${money(total(row['document']['lines'], 'dr'), scale)} $currency'
                '${row['gl_batch'] == null ? '' : '   ·   دفعة الأستاذ العام ${row['gl_batch']}'}',
          ),
      if (limit < count)
        OutlinedButton(
          onPressed: () => setState(() => limit += 30),
          child: Text(ui('عرض المزيد')),
        ),
    ];
  }

  final _search = TextEditingController();
  @override
  void dispose() {
    for (final node in _taskFocus.values) {
      node.dispose();
    }
    _search.dispose();
    _homeScroll.dispose();
    super.dispose();
  }

  List<Widget> _detail() {
    final r = current!;
    final Data d = r['document'];
    final open = _isOpen(d['source'], (d['day'] as String).substring(0, 7));
    final blocked = usesDisabled(config, d['lines']);
    return [
      _box([
        _heading('${journalKind(d)}   ${_journalStatus(r)}'),
        _wrap([
          RecordValue(
            label: 'المرجع',
            value: d['ref'],
            selectable: true,
            identifier: true,
          ),
          RecordValue(label: 'تاريخ القيد', value: d['day'], identifier: true),
          if (r['status'] == 'draft')
            RecordValue(
              label: "حالة الفترة في ${d['source']}",
              value: ui(open ? 'مفتوحة' : 'غير مفتوحة'),
            ),
          RecordValue(label: 'الوحدة', value: d['unit']),
          RecordValue(label: 'الوصف', value: d['description']),
          if (d['ap_fx'] is Map) ..._fxJournalInfo(d, scale),
          if (d['ap_invoice_id'] != null) ...[
            RecordValue(
              label: 'فاتورة المورد',
              value: d['ap_number'],
              identifier: true,
            ),
            RecordValue(label: 'موقع المورد', value: d['ap_site']),
          ],
          if (r['gl_batch'] != null) ...[
            RecordValue(
              label: 'دفعة الأستاذ العام',
              value: r['gl_batch'],
              selectable: true,
            ),
            RecordValue(
              label: 'رقم طلب الترحيل',
              value: r['gl_request_id'].toString(),
              identifier: true,
            ),
          ],
          if (d['batch'] != null) ...[
            RecordValue(label: 'دفعة القيود', value: d['batch']),
            if ((d['batchDescription'] ?? '') != '')
              RecordValue(label: 'وصف الدفعة', value: d['batchDescription']),
            RecordValue(label: 'الفئة', value: ui(d['category'] ?? 'عام')),
            RecordValue(
              label: 'الإكمال',
              value: (d['completed'] == true || r['status'] == 'final')
                  ? 'مكتمل'
                  : 'غير مكتمل',
            ),
          ],
          if (d['source'] != 'GL')
            RecordValue(label: modules[d['source']]!.$3, value: d['party']),
          if (d['occurrence'] != null)
            RecordValue(
              label: 'التكرار',
              value: '${d['occurrence']} من ${d['count']}',
            ),
        ]),
        const Divider(),
        _amounts(total(d['lines'], 'dr'), total(d['lines'], 'cr'), scale),
      ]),
      for (final line in d['lines'])
        _box([
          _heading(config['values']['2'][line['codes'][2]][0]),
          _code(line['codes'].join('-')),
          if (line['note'] != '') Text(line['note']),
          _amounts(BigInt.parse(line['dr']), BigInt.parse(line['cr']), scale),
        ]),
      if (r['status'] == 'draft' && blocked)
        Text(ui(_messages['disabled_segment']!)),
      if (r['status'] == 'draft')
        ActionFooter(
          actions: [
            if (d['operation_id'] != null || d['inventory_id'] != null)
              Text(bi('Linked journal · read only', 'قيد مرتبط للقراءة فقط'))
            else if (d['ar_document_id'] != null)
              Text(ui('قيد مرتبط بمعاملة عميل مكتملة'))
            else if (d['ap_fx'] is Map)
              Text(
                bi(
                  'Edit payment on the supplier invoice',
                  'عدّل السداد من فاتورة المورّد',
                ),
              )
            else if (d['ap_invoice_id'] != null)
              Text(ui('قيد مرتبط بفاتورة معتمدة'))
            else if (d['kind'] != 'opening' || widget.admin)
              OutlinedButton(
                onPressed: () => _start(d['kind'], edit: r),
                child: Text(ui('تعديل المسودة')),
              ),
            if (widget.admin)
              FilledButton(
                onPressed: !open || blocked
                    ? null
                    : () => _commit({
                        'id': r['id'],
                        'version': r['version'],
                      }, post: true),
                child: Text(ui('ترحيل نهائي')),
              ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inventoryOnly) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _Inventory(key: _areaKey, host: this, visible: true),
          ),
        ),
      );
    }
    if (widget.settingsBuilder != null && !widget.admin) {
      return const SizedBox.shrink();
    }
    // Keep the invoice, selection and filters alive underneath a journal,
    // calendar or editor. A successful write reloads the originating register.
    const workAreas = {
      _Page.receivables,
      _Page.payables,
      _Page.operations,
      _Page.inventory,
    };
    final area = workAreas.contains(page) ? page : origin;
    final inArea =
        page != _Page.home &&
        (setup != null || area == _Page.inventory) &&
        workAreas.contains(area);
    if (!inArea) return _screen(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: page == area,
          maintainState: true,
          child: _workArea(area),
        ),
        if (page != area) _screen(context),
      ],
    );
  }

  Widget _workArea(_Page area) {
    if (area == _Page.inventory)
      return _Inventory(key: _areaKey, host: this, visible: page == area);
    if (area == _Page.operations) return _Operations(key: _areaKey, host: this);
    if (area == _Page.receivables) {
      return _Receivables(
        key: _areaKey,
        initial: arView,
        customerEntry: widget.customerEntry,
        setup: config,
        admin: widget.admin,
        request: widget.request,
        confirm: _confirm,
        back: _back,
        periods: _showPeriods,
        review: () => _review(),
        reviewJournal: (id) => _review(journalId: id),
        journal: (kind) => _start(kind),
        busy: busy,
        parentError: error,
        remember: (view) {
          arView = view;
          _publishPage(PageLinks.receivables[view.name]);
        },
      );
    }
    return _Payables(
      key: _areaKey,
      initialView: apView,
      initialPosting: openPosting,
      onSection: (view) {
        openPosting = false;
        apView = view;
        _publishPage(PageLinks.payables[view.name]);
      },
      setup: config,
      admin: widget.admin,
      request: widget.request,
      confirm: _confirm,
      back: _back,
      periods: _showPeriods,
      review: () => _review(),
      reviewJournal: (id) => _review(journalId: id),
      journal: (kind) => _start(kind),
      busy: busy,
      parentError: error,
    );
  }

  Widget _screen(BuildContext context) {
    if (page == _Page.home) {
      final exit = widget.exitWorkspace;
      return exit == null
          ? _content(context)
          : WorkspaceBackScope(onBack: exit, child: _content(context));
    }
    if (page == _Page.setup && widget.admin) return _content(context);
    return WorkspaceBackScope(
      onBack: () {
        if (!busy) _back();
      },
      child: _content(context),
    );
  }

  Widget _content(BuildContext context) {
    if (page == _Page.exchangeRates && setup != null) {
      return _ExchangeRates(host: this);
    }
    if (page == _Page.setup && widget.admin) {
      return _Implementation(
        key: _implementationKey,
        company: widget.company,
        active: setup,
        version: version,
        request: widget.request,
        back: _back,
        confirm: _confirm,
        summary: (data) => _structure(data, preview: true),
        activated: (data, revision) {
          setup = data;
          version = revision;
          _go(_Page.home);
          showFeedback(context, 'تم تفعيل الإعداد المالي');
        },
      );
    }
    final glEditor =
        page == _Page.editor &&
        (current?['document']['source'] ?? module) == 'GL';
    final title = switch (page) {
      _Page.home => widget.extraModules.isEmpty ? 'المالية' : 'الرئيسية',
      _Page.inventory => stockArea.label,
      _Page.payables => 'حسابات الموردين',
      _Page.operations => modules[module]!.$1,
      _Page.receivables => 'حسابات العملاء',
      _Page.setup => 'الهيكل المالي',
      _Page.periods => 'الفترات المحاسبية',
      _Page.exchangeRates => _fxTitle,
      _Page.register => 'مراجعة القيود',
      _Page.detail => 'تفاصيل القيد   $currency',
      _Page.balance => 'ميزان المراجعة',
      _Page.editor =>
        current != null ? 'تعديل المسودة' : categories[module]![kind]!,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!glEditor && !(page == _Page.home && widget.useWorkspaceHeader))
          Padding(
            padding: const EdgeInsets.all(14),
            child: _wrap([
              if (page != _Page.home)
                OutlinedButton.icon(
                  icon: const Icon(Icons.arrow_back),
                  label: Text(ui('رجوع')),
                  onPressed: busy ? null : _back,
                ),
              if (page != _Page.home ||
                  widget.extraModules.isEmpty ||
                  MediaQuery.sizeOf(context).width >= 600)
                Text(
                  ui(title),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              if (page == _Page.home &&
                  (widget.extraModules.isEmpty ||
                      MediaQuery.sizeOf(context).width >= 600))
                Text(
                  widget.company,
                  style: Theme.of(
                    context,
                  ).textTheme.titleMedium?.copyWith(color: mutedInk),
                ),
              if (page == _Page.home) const LanguageButton(),
              if (page != _Page.editor &&
                  page != _Page.detail &&
                  (page != _Page.home || widget.extraModules.isEmpty))
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _run(() async {
                          await _load();
                          if (page == _Page.periods && setup != null) {
                            await _loadPeriods();
                          }
                          if (mounted &&
                              (page == _Page.register ||
                                  page == _Page.balance)) {
                            await _history();
                            if (page == _Page.register) {
                              await _loadPeriods(
                                module == 'GL' ? null : module,
                              );
                            }
                          }
                        }),
                  icon: const Icon(Icons.refresh),
                  label: Text(ui('تحديث')),
                ),
            ]),
          ),
        if (busy && (ModalRoute.isCurrentOf(context) ?? true))
          const LinearProgressIndicator(),
        if (error.isNotEmpty)
          Flexible(
            flex: 0,
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .22,
              ),
              color: const Color(0xffffeeee),
              padding: const EdgeInsets.all(10),
              child: SingleChildScrollView(
                child: Text(
                  ui(error),
                  style: const TextStyle(color: _financeError),
                ),
              ),
            ),
          ),
        Expanded(
          child: AbsorbPointer(
            absorbing: busy,
            child: page == _Page.editor
                ? (glEditor ? _GlEditor.new : _Editor.new)(
                    key: _editorKey,
                    setup: config,
                    kind: kind,
                    admin: widget.admin,
                    source: current?['document']['source'] ?? module,
                    row: current,
                    save: _commit,
                    periods: _periodsFor(
                      current?['document']['source'] ?? module,
                    ),
                    records: records,
                    cancel: _back,
                  )
                : page == _Page.home && widget.settingsBuilder != null
                ? widget.settingsBuilder!(context, _financialSettingsTasks())
                : ListView(
                    key: ValueKey(page),
                    controller: page == _Page.home ? _homeScroll : null,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      page == _Page.home && widget.useWorkspaceHeader ? 16 : 4,
                      16,
                      30,
                    ),
                    children: switch (page) {
                      _Page.home => [_home()],
                      _Page.setup => _setup(),
                      _Page.periods => _periodPage(),
                      _Page.register => _register(),
                      _Page.balance => _register(balance: true),
                      _Page.detail => _detail(),
                      _ => [],
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

Widget _wrap(List<Widget> items) => Wrap(
  runSpacing: 10,
  spacing: 12,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: items,
);
Widget _code(String s) => SelectableText(
  ui(s),
  textDirection: TextDirection.ltr,
  textAlign: TextAlign.start,
  style: const TextStyle(
    fontFamily: bundledLatinFont,
    color: financeOlive,
    fontSize: 16,
  ),
);
Widget _amounts(BigInt dr, BigInt cr, int scale, {bool net = false}) => _wrap([
  RecordValue(label: 'مدين', value: money(dr, scale), identifier: true),
  RecordValue(label: 'دائن', value: money(cr, scale), identifier: true),
  RecordValue(
    label: net ? (dr >= cr ? 'صافي مدين' : 'صافي دائن') : 'الفرق',
    value: money((dr - cr).abs(), scale),
    identifier: true,
  ),
]);
Widget _filter(
  String label,
  String value,
  Map<String, String> entries,
  ValueChanged<String> changed, {
  double width = 198,
}) => SizedBox(
  width: width,
  child: DropdownButtonFormField<String>(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: uiOpt(label),
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
    items: [
      for (final e in entries.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(ui(e.value), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => changed(v!),
  ),
);
Future<String?> _pickDate(BuildContext context, String value) async {
  final day = await showDatePicker(
    context: context,
    initialDate: DateTime.tryParse(value) ?? DateTime.now(),
    firstDate: DateTime(1900),
    lastDate: DateTime(2999, 12, 31),
    useRootNavigator: false,
  );
  return day == null ? null : dayKey(day);
}

class _Values extends StatefulWidget {
  const _Values({
    super.key,
    required this.title,
    required this.digits,
    required this.items,
  });
  final String title;
  final int digits;
  final Map<String, Data> items;
  @override
  State<_Values> createState() => _ValuesState();
}

class _ValuesState extends State<_Values> {
  String query = '';
  int limit = 20;
  @override
  Widget build(BuildContext context) {
    final rows = widget.items.entries
        .where(
          (e) => '${e.key} ${e.value['name']} ${e.value['parent']}'
              .toLowerCase()
              .contains(query.toLowerCase()),
        )
        .toList();
    return ExpansionTile(
      title: Text(ui(widget.title)),
      subtitle: Text(
        ui(
          'عدد الأرقام ${widget.digits}   ·   عدد القيم ${widget.items.length}',
        ),
      ),
      children: [
        TextField(
          decoration: InputDecoration(labelText: uiOpt('بحث في الرموز')),
          onChanged: (s) => setState(() {
            query = s;
            limit = 20;
          }),
        ),
        for (final e in rows.take(limit))
          ListTile(
            title: Text('${e.key}   ${e.value['name']}'),
            subtitle: Text(
              [
                if (e.value['account'] != '') e.value['account'],
                if (e.value['disabled'] == true) ui('معطّل'),
                if (e.value['type'] == 'Parent')
                  _parentInfo(widget.items, e.key)
                else if (e.value['disabled'] != true)
                  ui('تفصيلي للقيود'),
                if (e.value['parent'] != '')
                  ui('الرمز الأب ${e.value['parent']}'),
              ].join('   ·   '),
            ),
          ),
        if (rows.length > limit)
          OutlinedButton(
            onPressed: () => setState(() => limit += 20),
            child: Text(ui('عرض المزيد')),
          ),
      ],
    );
  }
}

class _Line {
  _Line(this.codes, {this.dr = '', this.cr = '', this.note = ''});
  final List<String> codes;
  String dr, cr, note;
}

class _Editor extends StatefulWidget {
  const _Editor({
    super.key,
    required this.source,
    required this.kind,
    required this.setup,
    required this.admin,
    required this.row,
    required this.save,
    required this.periods,
    required this.records,
    required this.cancel,
  });
  final List<Data> periods, records;
  final VoidCallback cancel;
  final String source, kind;
  final Data setup;
  final bool admin;
  final Data? row;
  final Future<void> Function(Data) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> with _FinanceFields<_Editor> {
  int get scale => widget.setup['ledger']['scale'];
  Map get units => enabledUnits(widget.setup);
  bool get opening => widget.kind == 'opening';
  Map codes(int i) {
    final Map values = enabledValues(widget.setup, i);
    if (i != 0) return values;
    final companies = segmentNodes(widget.setup, 0);
    return {
      for (final key in values.keys) key: [companies[key]!['name']],
    };
  }

  bool get recurring => widget.kind == 'recurring';
  String get period => day.substring(0, 7);
  bool get opened => widget.periods.any((p) => p['month'] == period);
  bool get series => recurring && widget.row == null;
  bool get occurrence => recurring && widget.row != null;
  List<String> get schedule => recurringDates(
    day,
    months: int.parse(frequency),
    count: int.tryParse(western(count), radix: 10) ?? 0,
  );
  final lines = <_Line>[];
  String day = dayKey(DateTime.now()),
      ref = '',
      description = '',
      unit = '',
      party = '',
      frequency = '1',
      count = '12',
      problem = '';
  String get company => unit.isEmpty ? '' : widget.setup['units'][unit][1];
  _Line _blank() => _Line([
    company,
    for (int i = 1; i < 7; i++) codes(i).length == 1 ? codes(i).keys.first : '',
  ]);
  @override
  void initState() {
    super.initState();
    final d = widget.row?['document'];
    if (d == null) {
      if (units.length == 1) unit = units.keys.first;
      lines.addAll([_blank(), _blank()]);
      return;
    }
    ref = d['ref'];
    description = d['description'];
    unit = d['unit'];
    party = d['party'];
    day = d['day'];
    if (occurrence) frequency = d['months'].toString();
    for (final l in d['lines']) {
      lines.add(
        _Line(
          List<String>.from(l['codes']),
          note: l['note'],
          dr: l['dr'] == '0' ? '' : money(l['dr'], scale),
          cr: l['cr'] == '0' ? '' : money(l['cr'], scale),
        ),
      );
    }
  }

  Widget _line(_Line l, int index) {
    return Container(
      key: ObjectKey(l),
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wrap([
            Text(
              ui('سطر $index'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (lines.length > 2)
              OutlinedButton.icon(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(() => lines.remove(l)),
                label: Text(ui('حذف السطر')),
              ),
          ]),
          const SizedBox(height: 10),
          _wrap([
            for (int i = 0; i < 7; i++)
              _picker(
                segmentLabels[i],
                codes(i),
                l.codes[i],
                i == 0 ? null : (v) => l.codes[i] = v,
              ),
          ]),
          const SizedBox(height: 14),
          _wrap([
            _text(
              'مدين',
              l.dr,
              (v) => l.dr = v,
              numeric: true,
              width: 170,
              max: 20,
            ),
            _text(
              'دائن',
              l.cr,
              (v) => l.cr = v,
              numeric: true,
              width: 170,
              max: 20,
            ),
            _text('بيان السطر', l.note, (v) => l.note = v, max: 250),
          ]),
        ],
      ),
    );
  }

  Data _metadata(bool completed) => {};
  void _save(bool finalise, {bool complete = false}) {
    try {
      final payload = _journalPayload(finalise, complete);
      setState(() => problem = '');
      widget.save(payload);
    } on FormatException catch (e) {
      setState(() => problem = e.message);
    }
  }

  Data _journalPayload(bool finalise, bool complete) {
    if (unit.isEmpty ||
        ref.trim().isEmpty ||
        description.trim().isEmpty ||
        (widget.source != 'GL' && party.trim().isEmpty)) {
      throw const FormatException(
        'أكمل المرجع والوصف ووحدة الأعمال وبيانات الطرف أو الأصل.',
      );
    }
    final n = series ? schedule.length : 1;
    final entries = <Data>[];
    for (final l in lines) {
      final dr = minor(l.dr, scale), cr = minor(l.cr, scale);
      for (var i = 0; i < l.codes.length; i++) {
        if (isParentCode(widget.setup, i, l.codes[i])) {
          throw FormatException(
            bi(
              '${l.codes[i]} is a parent. Select a detail code for this line.',
              'الرمز ${l.codes[i]} أب للتقارير فقط. اختر رمزًا تفصيليًا للسطر.',
            ),
          );
        }
      }
      if (usesDisabled(widget.setup, [
        {'codes': l.codes},
      ])) {
        throw FormatException(_messages['disabled_segment']!);
      }
      if (l.codes.contains('') || (dr == BigInt.zero) == (cr == BigInt.zero)) {
        throw FormatException(
          'السطر ${entries.length + 1} — اختر المقاطع السبعة وأدخل مبلغاً في جانب واحد فقط.',
        );
      }
      entries.add({
        'codes': l.codes,
        'dr': '$dr',
        'cr': '$cr',
        'note': l.note.trim(),
      });
    }
    if (total(entries, 'dr') != total(entries, 'cr')) {
      throw const FormatException('راجع الفرق بين المدين والدائن قبل الحفظ.');
    }
    return {
      'document': {
        ..._metadata(complete || finalise),
        'source': widget.source,
        'kind': widget.kind,
        'ref': ref.trim(),
        'day': day,
        'party': party.trim(),
        'unit': unit,
        'description': description.trim(),
        'lines': entries,
      },
      if (widget.row != null) ...{
        'id': widget.row!['id'],
        'version': widget.row!['version'],
      },
      'count': n,
      'months': int.parse(frequency),
      'final': finalise,
    };
  }

  Widget _totals() {
    try {
      return _amounts(
        lines.fold(BigInt.zero, (s, l) => s + minor(l.dr, scale)),
        lines.fold(BigInt.zero, (s, l) => s + minor(l.cr, scale)),
        scale,
      );
    } on FormatException catch (e) {
      return Text(ui(e.message), style: const TextStyle(color: _financeError));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.source}   ${widget.setup['ledger']['name']}   (${widget.setup['ledger']['currency']})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          _wrap([
            _text('المرجع', ref, (s) => ref = s, max: 100),
            OutlinedButton.icon(
              onPressed: opening
                  ? null
                  : () async {
                      final v = await _pickDate(context, day);
                      if (mounted && v != null) setState(() => day = v);
                    },
              icon: const Icon(Icons.today),
              label: Text(ui('تاريخ القيد   \u2066$day\u2069')),
            ),
            RecordValue(
              label: 'حالة الفترة في ${widget.source}',
              value: ui(opened ? 'مفتوحة' : 'غير مفتوحة'),
            ),
            _picker('وحدة الأعمال', units, unit, (value) {
              unit = value;
              for (final l in lines) {
                l.codes[0] = company;
              }
            }, width: 250),
            if (widget.source != 'GL')
              _text(modules[widget.source]!.$3, party, (s) => party = s),
            _text(
              'وصف القيد',
              description,
              (s) => description = s,
              width: 444,
              max: 400,
            ),
          ]),
          const SizedBox(height: 12),
          for (int i = 0; i < lines.length; i++) _line(lines[i], i + 1),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: lines.length >= 200
                  ? null
                  : () => setState(() => lines.add(_blank())),
              icon: const Icon(Icons.add),
              label: Text(ui('إضافة سطر')),
            ),
          ),
          const SizedBox(height: 12),
          _totals(),
          if (problem.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                problem,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          ActionFooter(
            actions: [
              if (widget.admin && !opening)
                OutlinedButton(
                  onPressed: opened ? () => _save(true) : null,
                  child: Text(ui('ترحيل نهائي')),
                ),
              FilledButton(
                onPressed: () => _save(false),
                child: Text(ui('حفظ كمسودة')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
