import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';
import '../core/design.dart';
import '../core/assistant_panel.dart';
import '../core/finance.dart';
import '../core/grouped_amount.dart';
import '../core/workspace.dart' show contractSearchKey;
import 'finance.dart'
    show ProjectFinancePanel, ProjectFinanceState, FinanceFields;

part 'project_controls.dart';
part 'project_cost_workspace.dart';
part 'project_budget_sheet.dart';
part 'project_work.dart';
part 'project_editor.dart';
part 'project_planning.dart';
part 'project_fields.dart';
part 'project_register.dart';
part 'project_ppm.dart';
part 'project_ppm_entry.dart';
part 'project_costs.dart';

String _str(dynamic value) => value?.toString().trim() ?? '';
List<Data> _rows(dynamic values) =>
    values is List ? values.cast<Data>() : const [];
Data? _byId(Iterable<Data> rows, dynamic id) =>
    rows.where((r) => _str(r['id']) == _str(id)).firstOrNull;
String _ltr(dynamic value) => '\u2066${_str(value)}\u2069';
String _num(dynamic value) {
  final text = _str(value);
  return text.isEmpty
      ? '—'
      : text.contains('.')
      ? text.replaceFirst(RegExp(r'\.?0+$'), '')
      : text;
}

String _label(String key) => switch (key) {
  'contracts' => bi('Contracts', 'العقود'),
  'work' => bi('Work breakdown', 'شجرة العمل'),
  'progress' => bi('Progress and acceptance', 'الإنجاز والقبول'),
  'rules' => bi('Line rules', 'قواعد البند'),
  'proposals' => bi('Financial proposals', 'المقترحات المالية'),
  'reports' => bi('Reports', 'التقارير'),
  'ppm' => bi('Costs and planning', 'التكاليف والتخطيط'),
  'phase' => bi('Phase', 'مرحلة'),
  'package' => bi('Work package', 'حزمة عمل'),
  'task' => bi('Task', 'مهمة'),
  'internal' => bi('Internal', 'داخلي'),
  'devices' => bi('Devices', 'أجهزة'),
  'quantity' => bi('Quantity', 'الكمية'),
  'manual' => bi('Cumulative percentage', 'نسبة تراكمية'),
  'milestone' => bi('Weighted milestones', 'مراحل موزونة'),
  'hours' => bi('Hours', 'ساعات'),
  'days' => bi('Days', 'أيام'),
  'timeline' => bi('Service periods', 'فترات الخدمة'),
  'execute' => bi('Record work', 'تسجيل التنفيذ'),
  'accept' => bi('Record acceptance', 'تسجيل القبول'),
  'signed' => bi('Record signature', 'تسجيل التوقيع'),
  'approved' => bi('Approved', 'معتمد'),
  'rejected' => bi('Rejected', 'مرفوض'),
  'active' => bi('Active', 'نشط'),
  'paused' => bi('Paused', 'متوقف مؤقتاً'),
  'submitted' || 'review' => bi('Under review', 'قيد المراجعة'),
  'draft' => bi('Draft', 'مسودة'),
  'project_create' => bi('Create project', 'إنشاء مشروع'),
  'link_contract' => bi('Link contract', 'ربط عقد'),
  'link_draft' => bi('Link as draft', 'ربط مبدئي'),
  'pending_billing' => bi('Billing details pending', 'بانتظار بيانات الفوترة'),
  'complete_billing' => bi(
    'Complete billing details',
    'استكمال بيانات الفوترة',
  ),
  'line_create' => bi('Add contract line', 'إضافة بند عقد'),
  'line_save' => bi('Edit line', 'تعديل البند'),
  'project_pause' => bi('Pause project', 'إيقاف المشروع مؤقتاً'),
  'project_resume' => bi('Resume project', 'استئناف المشروع'),
  'method' => bi('Measure', 'طريقة القياس'),
  'node_create' => bi('Add work item', 'إضافة عنصر عمل'),
  'node_save' => bi('Edit work item', 'تعديل عنصر العمل'),
  'plan_approve' => bi('Approve plan', 'اعتماد الخطة'),
  'event_submit' => bi('Submit for review', 'إرسال للمراجعة'),
  'event_approve' => bi('Approve event', 'اعتماد الواقعة'),
  'event_reject' => bi('Reject event', 'رفض الواقعة'),
  'correction' => bi('Request correction', 'طلب تصحيح'),
  'start_date' => bi('Start date', 'تاريخ البدء'),
  'end_date' => bi('End date', 'تاريخ الانتهاء'),
  'cutover' => bi('Cutover date', 'تاريخ بدء الاحتساب'),
  'manager_id' => bi('Project manager', 'مدير المشروع'),
  'accountant_id' => bi('Accountant', 'المحاسب'),
  'segment' => bi('GL project segment', 'مقطع المشروع في الأستاذ'),
  'unit' => bi('Business unit', 'وحدة الأعمال'),
  'line_id' => bi('Contract line', 'بند العقد'),
  'contract_id' => bi('Contract', 'العقد'),
  'day' => bi('Event date', 'تاريخ الواقعة'),
  'reference' => bi('Reference', 'المرجع'),
  'evidence' => bi('Evidence', 'الدليل'),
  'owner_id' => bi('Owner', 'المسؤول'),
  'weight' => bi('Weight (%)', 'الوزن (%)'),
  'planned' => bi('Planned', 'المخطط'),
  'executed' => bi('Executed', 'المنفذ'),
  'accepted' => bi('Accepted', 'المقبول'),
  'site' => bi('Billing site', 'موقع الفوترة'),
  'customer_id' => bi('AR customer', 'العميل المالي'),
  'obligation' => bi('Performance obligation', 'التزام الأداء'),
  'target' => bi('Target', 'المستهدف'),
  'period' => bi('Service period', 'فترة الخدمة'),
  'save' => bi('Save', 'حفظ'),
  'cancel' => bi('Cancel', 'إلغاء'),
  _ => key,
};

String _projectError(Object error) {
  if (error is FormatException) return ui(error.message);
  final message = error is PostgrestException ? error.message : '';
  return switch (message) {
    'access_denied' => bi(
      'You do not have permission for this action.',
      'لا تملك صلاحية تنفيذ هذا الإجراء.',
    ),
    'stale' || 'project_key' => bi(
      'This record changed. Refresh and review it again.',
      'تغيّر السجل. حدّث البيانات وراجعه مرة أخرى.',
    ),
    'missing_setup' || 'project_segment' => bi(
      'Check the ledger, business unit and active detail project segment.',
      'راجع الأستاذ ووحدة الأعمال ومقطع المشروع التفصيلي المفعّل.',
    ),
    'project_employee' => bi(
      'Choose active staff with the appropriate role.',
      'اختر موظفين نشطين بالأدوار المناسبة.',
    ),
    'project_contract' => bi(
      'Select an eligible contract in this company.',
      'اختر عقداً متاحاً للربط في هذه الشركة.',
    ),
    'project_billing_pending' => bi(
      'Complete billing details for each draft contract before approval.',
      'أكمل بيانات الفوترة لكل عقد مرتبط مبدئياً قبل اعتماد الخطة.',
    ),
    'project_customer' => bi(
      'Check the customer, billing site and business unit.',
      'راجع العميل وموقع الفوترة ووحدة الأعمال.',
    ),
    'project_total' => bi(
      'Line allocations must match each contract total.',
      'يجب أن يطابق مجموع البنود قيمة كل عقد.',
    ),
    'project_schedule' => bi(
      'Check the schedule dates, quantities and milestone weights.',
      'راجع تواريخ الخطة والكميات وأوزان المراحل.',
    ),
    'project_stage' => bi(
      'Add a device delivery on the same line. Stage targets cannot exceed the line quantity.',
      'أضف مهمة تسليم أجهزة على البند نفسه. لا يتجاوز مستهدف المرحلة كمية البند.',
    ),
    'project_plan_version' => bi(
      'Refresh the application before changing this schedule.',
      'حدّث التطبيق قبل تغيير هذه الخطة.',
    ),
    'project_weights' => bi(
      'Every group needs children with weights totalling 100%.',
      'أكمل عناصر كل مجموعة بأوزان مجموعها ١٠٠٪.',
    ),
    'project_cycle' => bi(
      'Select a different parent to avoid a cycle.',
      'اختر عنصراً أباً آخر لمنع تكرار الفرع داخل نفسه.',
    ),
    'project_locked' => bi(
      'The current status prevents this change. Refresh the project.',
      'حالة السجل تمنع التعديل. حدّث المشروع.',
    ),
    'project_event' => bi(
      'Check the task, event type, evidence and reference.',
      'راجع المهمة ونوع الواقعة والدليل والمرجع.',
    ),
    'project_device' => bi(
      'Check installation dates, document coverage and previously approved devices.',
      'راجع تواريخ التركيب والأجهزة المشمولة بالمستند والمعتمدة سابقاً.',
    ),
    'project_quantity' => bi(
      'Check the target, executed and accepted quantities.',
      'راجع الكمية المستهدفة والمنفذة والمقبولة.',
    ),
    'project_cutover' || 'project_date' => bi(
      'Check project dates, cutover and event date.',
      'راجع تواريخ المشروع وبدء الاحتساب والواقعة.',
    ),
    'project_correction' => bi(
      'Check the original event and quantity still eligible for correction.',
      'راجع الواقعة الأصلية والكمية المتاحة للتصحيح.',
    ),
    'project_duplicate' => bi(
      'This code, reference or unit is already recorded.',
      'الرمز أو المرجع أو الوحدة مسجّل بالفعل.',
    ),
    'project_invalid' => bi(
      'Review required fields, dates, quantities and amounts.',
      'راجع الحقول المطلوبة والتواريخ والكميات والمبالغ.',
    ),
    _ => bi(
      'Could not complete the request. Check the connection and try again.',
      'تعذّر إتمام الطلب. راجع الاتصال وأعد المحاولة.',
    ),
  };
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({
    super.key,
    required this.request,
    required this.admin,
    required this.company,
    required this.onClose,
    this.onCreateContract,
    this.onCreateCustomer,
    this.onOpenDocument,
  });
  final Future<dynamic> Function(String, Data) request;
  final bool admin;
  final String company;
  final VoidCallback onClose;
  final Future<void> Function()? onCreateContract;
  final Future<bool?> Function(Data, String)? onCreateCustomer;
  final Future<void> Function(String, String)? onOpenDocument;
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  final _financePanel = GlobalKey<ProjectFinanceState>();
  final _costPanel = GlobalKey<_PpmPanelState>();

  GuideSnapshot _guidance() {
    final finance = _financePanel.currentState;
    final costs = _costPanel.currentState;
    final title = bi('Projects', 'المشاريع');
    if (loading ||
        error.isNotEmpty ||
        Navigator.of(context).canPop() &&
            ModalRoute.of(context)?.isCurrent == false)
      return guide(title);
    if (project == null)
      return guide(
        title,
        step: bi(
          'Open a project to review its contracts and tasks.',
          'افتح مشروعاً لمراجعة عقوده ومهامه.',
        ),
        topic: GuideTopic.proposal,
      );
    String? next;
    if (draft) {
      if (pendingContracts.isNotEmpty) {
        next = needsCustomer
            ? bi(
                'A draft contract needs billing details. Set up an active AR customer and billing site for this business unit first.',
                'هناك عقد مبدئي يحتاج بيانات الفوترة. جهّز عميلاً نشطاً وموقع فوترة لوحدة الأعمال أولاً.',
              )
            : bi(
                'In Contracts, complete billing details for the draft contract before approving the plan.',
                'في العقود أكمل بيانات الفوترة للعقد المبدئي قبل اعتماد الخطة.',
              );
      } else if (rows('links').isEmpty && rows('shared').isEmpty) {
        next = bi(
          'For contract billing, link the contract in Contracts first.',
          'لفوترة عقد اربطه أولاً من العقود.',
        );
      } else if (!rows('nodes').any((r) => r['kind'] == 'task')) {
        next = bi(
          'Add a task in Work breakdown and define its target, dates and weight.',
          'أضف مهمة في شجرة العمل وحدد المستهدف والتواريخ والوزن.',
        );
      } else {
        next = bi(
          'The plan is a draft. Check weights, targets and contract delivery quantities before plan approval.',
          'الخطة مسودة. راجع الأوزان والمستهدفات وكميات التسليم التعاقدي قبل اعتماد الخطة.',
        );
      }
    } else if (active && finance != null) {
      next = finance.nextStep;
    } else if (active && costs != null) {
      if (!costs.busy && costs.error.isEmpty) {
        next = switch (costs.section) {
          _ when costs.financiallyClosed => bi(
            'This project is financially closed. Check Reconcile and close before entering more costs.',
            'المشروع مقفل مالياً. راجع المطابقة والإقفال قبل إدخال تكاليف إضافية.',
          ),
          'events' when costs.waiting > 0 => bi(
            'The loaded cost history includes items awaiting administrator review. Check the task and evidence in Approvals and history.',
            'توجد بنود تكلفة بانتظار مراجعة المسؤول. راجع المهمة والإثبات في الاعتمادات والسجل.',
          ),
          'funds' => GuideTopic.budget.instructions,
          'invoices' when costs.sources('ap').isEmpty => bi(
            'No AP lines are available for this selection. Check invoice approval, the project segment and any earlier allocation.',
            'لا توجد بنود موردين متاحة للاختيار الحالي. راجع اعتماد الفاتورة ومقطع المشروع وأي توزيع سابق.',
          ),
          'overview'
              when costs
                  .projectRows('portfolio')
                  .any((r) => r['budget'] == null) =>
            bi(
              'Some tasks have no budget in this view. Review Plan task budgets before entering costs.',
              'توجد مهام بدون موازنة في هذه الشاشة. راجع تخطيط موازنات المهام قبل إدخال التكاليف.',
            ),
          'invoices' || 'overview' || 'costs' => GuideTopic.costs.instructions,
          _ => null,
        };
      }
    } else if (active && tab == 'progress') {
      final events = rows('events').where(
        (r) =>
            contractId == null ||
            (contractId == 'internal'
                ? eventContract(r) == null
                : eventContract(r) == contractId),
      );
      if (events.any((r) => r['state'] == 'draft')) {
        next = bi(
          'A draft event is visible. Check its evidence and choose Submit for review when ready.',
          'توجد واقعة مسودة. راجع إثباتها واختر إرسال للمراجعة عند الجاهزية.',
        );
      } else if (events.any(
        (r) => ['submitted', 'review'].contains(r['state']),
      )) {
        next = widget.admin
            ? bi(
                'An event is awaiting review. Check the evidence before approving or rejecting it.',
                'توجد واقعة بانتظار المراجعة. راجع الإثبات قبل الاعتماد أو الرفض.',
              )
            : bi(
                'An event is waiting for administrator review.',
                'توجد واقعة بانتظار مراجعة المسؤول.',
              );
      } else if (events.isEmpty) {
        next = bi(
          'No events are visible. Record work from a task or a signature from a contract line.',
          'لا تظهر وقائع. سجّل التنفيذ من المهمة أو التوقيع من بند العقد.',
        );
      }
    } else if (active && tab == 'work') {
      next = GuideTopic.work.instructions;
    } else if (active && tab == 'contracts') {
      next = bi(
        'Open the contract line to check Signed or Record signature. Review the billing trigger in Line rules.',
        'افتح بند العقد لمراجعة حالة التوقيع أو تسجيله. راجع شرط الفوترة في قواعد البند.',
      );
    }
    return guide(
      '$title · ${_label(tab)}',
      scope: (
        projectId,
        contractId,
        tab,
        finance?.selectionKey,
        costs?.section,
      ),
      step: next,
      topic: switch (tab) {
        _ when draft => GuideTopic.plan,
        'ppm' when costs?.section == 'funds' => GuideTopic.budget,
        'contracts' => GuideTopic.signature,
        'work' || 'progress' => GuideTopic.work,
        'ppm' => GuideTopic.costs,
        'reports' => GuideTopic.recognition,
        _ => GuideTopic.proposal,
      },
    );
  }

  final _scroll = ScrollController();
  final _visited =
      <
        ({
          String tab,
          String? task,
          String? contract,
          String? line,
          double offset,
        })
      >[];
  Data data = {};
  String? projectId, contractId, lineId;
  String? suggestedContract;
  String? costTask;
  double registerOffset = 0;
  int showProjects = 12, showContracts = 12;
  String tab = 'contracts', query = '', error = '', day = '';
  // Match the date used for new costs, even if the server is still on yesterday.
  String get reportingDay => day.isEmpty ? dayKey(DateTime.now()) : day;
  bool loading = false;
  int generation = 0;
  Data? get project => _byId(rows('projects'), projectId);
  bool get active => project?['state'] == 'active';
  bool get draft => project?['state'] == 'draft';
  Iterable<Data> get pendingContracts => rows(
    'contracts',
  ).where((c) => c['draft_link'] == true && c['project_id'] == projectId);
  List<Data> rows(String name) => _rows(data[name]);
  Data? lookup(String name, dynamic id) => _byId(rows(name), id);
  int get scale => data['setup']?['ledger']?['scale'] ?? 2;
  String get currency => _str(data['setup']?['ledger']?['currency']);
  String amount(dynamic value) => '${money(value, scale)} $currency';
  String employee(dynamic id) => lookup('employees', id)?['name'] ?? '—';
  String contract(dynamic id) {
    final c = lookup('contracts', id);
    return c == null ? '—' : '${_ltr(c['reference'])} · ${c['title']}';
  }

  String line(dynamic id) {
    final l = lookup('lines', id);
    return l == null ? _label('internal') : '${_ltr(l['code'])} · ${l['name']}';
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(ProjectsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.company != widget.company ||
        oldWidget.admin != widget.admin) {
      data = {};
      query = '';
      showProjects = showContracts = 12;
      open(null);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void update(VoidCallback change) => setState(change);

  Future<void> refresh() async {
    final turn = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final workspace = await widget.request('load', {
        if (projectId != null) 'project_id': projectId,
        if (projectId != null || day.isNotEmpty) 'day': reportingDay,
      });
      if (mounted && turn == generation) data = workspace as Data;
    } catch (e) {
      if (mounted && turn == generation) error = _projectError(e);
    } finally {
      if (mounted && turn == generation) setState(() => loading = false);
    }
  }

  void open(String? id, {String? suggest, bool costs = false}) {
    _visited.clear();
    if (projectId == null && id != null && _scroll.hasClients) {
      registerOffset = _scroll.offset;
    }
    projectId = id;
    costTask = null;
    suggestedContract = suggest;
    contractId = lineId = null;
    day = '';
    tab = costs ? 'ppm' : 'contracts';
    data = {};
    if (_scroll.hasClients) _scroll.jumpTo(0);
    refresh().then((_) {
      if (!mounted || id != null || registerOffset == 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && projectId == null && _scroll.hasClients) {
          _scroll.jumpTo(
            registerOffset.clamp(0.0, _scroll.position.maxScrollExtent),
          );
        }
      });
    });
  }

  Future<void> edit(
    String action, [
    Data initial = const {},
    String? suggest,
  ]) async {
    if (loading) return;
    final saved = await showWorkspaceDialog<Data>(
      context: context,
      useRootNavigator: false,
      builder: (_) =>
          _ProjectEditor(host: this, action: action, initial: initial),
    );
    if (!mounted || saved == null) return;
    if (action == 'project_create') {
      open(_str(saved['id']), suggest: suggest);
    } else {
      if (action == 'event_save') {
        tab = 'progress';
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
      if (action == 'link_contract' || action == 'link_draft') {
        contractId = suggestedContract = null;
      }
      if (action == 'plan_approve') tab = 'work';
      await refresh();
    }
    if (mounted && error.isEmpty) {
      showFeedback(context, bi('Saved', 'تم الحفظ'));
    }
  }

  Widget button(
    String label,
    VoidCallback? action, {
    String? key,
    bool primary = false,
  }) {
    final value = key == null ? null : ValueKey(key);
    return primary
        ? FilledButton(key: value, onPressed: action, child: Text(label))
        : OutlinedButton(key: value, onPressed: action, child: Text(label));
  }

  void _back() {
    if (projectId == null) {
      widget.onClose();
    } else if (_visited.isEmpty) {
      open(null);
    } else {
      final previous = _visited.removeLast();
      setState(() {
        tab = previous.tab;
        costTask = previous.task;
        contractId = previous.contract;
        lineId = previous.line;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients && tab == previous.tab) {
          _scroll.jumpTo(
            previous.offset.clamp(0.0, _scroll.position.maxScrollExtent),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => WorkspaceBackScope(
    onBack: _back,
    child: GuideWorkspace(
      read: _guidance,
      child: Column(
        children: [
          if (projectId != null)
            Material(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('project-back'),
                      onPressed: _back,
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: Text(bi('Back', 'رجوع')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _label(tab),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: financeOliveDark,
                        ),
                      ),
                    ),
                    const GuideButton(),
                    IconButton.outlined(
                      tooltip: bi('Projects', 'المشاريع'),
                      onPressed: () => open(null),
                      icon: const Icon(Icons.folder_open_outlined),
                    ),
                    const SizedBox(width: 6),
                    BrandHomeButton(
                      compact:
                          MediaQuery.sizeOf(context).width <
                          MediaQuery.textScalerOf(context).scale(690),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    ),
  );

  Widget _body() => ColoredBox(
    color: financeCanvas,
    child: SingleChildScrollView(
      controller: _scroll,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Padding(
            padding: EdgeInsets.all(
              MediaQuery.sizeOf(context).width < 600 ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                projectHeader(),
                const SizedBox(height: 12),
                if (loading) const LinearProgressIndicator(),
                if (error.isNotEmpty)
                  _box([
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    button(bi('Retry', 'إعادة المحاولة'), refresh),
                  ])
                else if (data.isNotEmpty)
                  AbsorbPointer(
                    absorbing: loading,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: projectId == null
                          ? register()
                          : project == null
                          ? [
                              Text(
                                bi('Project unavailable', 'المشروع غير متاح'),
                              ),
                            ]
                          : overview(project!),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  void selectArea(String k, {String? task}) => setState(() {
    if (tab != k || costTask != task) {
      _visited.removeWhere(
        (entry) => entry.tab == tab && entry.task == costTask,
      );
      _visited.add((
        tab: tab,
        task: costTask,
        contract: contractId,
        line: lineId,
        offset: _scroll.hasClients ? _scroll.offset : 0.0,
      ));
    }
    tab = k;
    costTask = task;
    if (task != null && _scroll.hasClients) _scroll.jumpTo(0);
    lineId = null;
    if ((k != 'contracts' &&
            pendingContracts.any((c) => c['id'] == contractId)) ||
        (contractId == 'internal' && k != 'work' && k != 'progress')) {
      contractId = null;
    }
  });

  List<Widget> overview(Data p) => [
    projectNavigation(p),
    const SizedBox(height: 12),
    if (tab == 'contracts' || tab == 'progress')
      _box([
        _heading(bi('Overall project progress', 'إنجاز المشروع بالكامل')),
        progress(data['progress'] ?? {}),
      ]),
    if (tab != 'ppm')
      _wrap([
        button(
          contractId == null
              ? bi('All contracts', 'كل العقود')
              : contractId == 'internal'
              ? _label('internal')
              : contract(contractId),
          () async {
            final choice = await _choose(
              context,
              bi('Filter by contract', 'تصفية حسب العقد'),
              {
                '': bi('All contracts', 'كل العقود'),
                if (tab == 'work' || tab == 'progress')
                  'internal': _label('internal'),
                for (final link in rows('links'))
                  _str(link['contract_id']): contract(link['contract_id']),
                if (tab == 'contracts')
                  for (final c in pendingContracts)
                    _str(c['id']): contract(c['id']),
              },
              contractId ?? '',
            );
            if (choice != null && mounted) {
              setState(() {
                contractId = choice == '' ? null : choice;
                lineId = null;
              });
            }
          },
          key: 'project-filter',
        ),
        if (draft && widget.admin && (tab == 'work' || tab == 'contracts'))
          button(
            _label('plan_approve'),
            pendingContracts.isEmpty
                ? () => edit('plan_approve', {'version': p['version']})
                : null,
            key: 'project-approve',
          ),
        if (!draft && widget.admin && tab == 'contracts')
          button(
            _label(active ? 'project_pause' : 'project_resume'),
            () => edit(active ? 'project_pause' : 'project_resume', {
              'version': p['version'],
            }),
            key: active ? 'project-pause' : 'project-resume',
          ),
      ]),
    if (tab != 'ppm') const SizedBox(height: 12),
    if (tab == 'contracts')
      ...contracts()
    else if (tab == 'work')
      ...tree()
    else if (tab == 'progress')
      ...events()
    else if (tab == 'ppm')
      KeyedSubtree(
        key: ValueKey('$projectId/$day'),
        child: _PpmPanel(
          key: _costPanel,
          host: this,
          refreshVersion: generation,
        ),
      )
    else
      ProjectFinancePanel(
        key: _financePanel,
        tab: tab,
        admin: widget.admin,
        request: widget.request,
        workspace: data,
        project: p,
        contractId: contractId,
        lineId: lineId,
        asOf: day.isEmpty ? null : day,
        onOpenDocument: widget.onOpenDocument,
        refresh: refresh,
      ),
  ];
}

Widget _wrap(List<Widget> children) => Wrap(
  spacing: 12,
  runSpacing: 8,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);
Widget _box(List<Widget> children) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(16),
  decoration: workspaceCard,
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    ),
  ),
);
Widget _badge(String text) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  decoration: BoxDecoration(
    color: financeSelection,
    borderRadius: BorderRadius.circular(6),
  ),
  child: Text(
    text,
    style: const TextStyle(fontWeight: FontWeight.w600, color: ink),
  ),
);
Widget _heading(String label) => Text(
  label,
  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
);
