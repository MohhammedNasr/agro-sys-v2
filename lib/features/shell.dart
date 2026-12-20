import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/design.dart';
import '../core/account_numbers.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../core/assistant_panel.dart';
import '../core/workspace.dart';
import '../core/workspace_route.dart';
import '../l10n/l10n.dart';
import 'contracts.dart';
import 'finance.dart';
import 'installation_documents.dart';
import 'projects.dart';
import 'organization.dart';
import 'site_workforce.dart';

part 'workspace_header.dart';
part 'maintenance.dart';

const _settingsGroups = {
  'إدارة الشركة': [
    WorkspaceSection.contracts,
    WorkspaceSection.company,
    WorkspaceSection.employees,
    WorkspaceSection.permissions,
  ],
  'إدارة الموقع': [
    WorkspaceSection.workforce,
    WorkspaceSection.housing,
    WorkspaceSection.devices,
  ],
};

const _sidebar = Color(0xffF3F5F8);

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.controller,
    required this.onSignOut,
    this.address,
    this.location,
    this.onNavigate,
  });
  final ContractAddress? address;
  final Uri? location;
  final ValueChanged<Uri>? onNavigate;
  final WorkspaceController controller;
  final Future<void> Function() onSignOut;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  final _numbered = <(String, WorkspaceSection), NumberedWorkspace>{};
  NumberedWorkspace _accountNumbers(String companyId) {
    final repository = widget.controller.repository;
    return NumberedWorkspace((action, data) async {
      try {
        return await repository.client.rpc(
          'finance_numbering',
          params: {'p_company': companyId, 'p_action': action, 'p_data': data},
        );
      } on PostgrestException catch (e) {
        if (action == 'number_list' && e.code == 'PGRST202') {
          return <String, dynamic>{};
        }
        rethrow;
      }
    });
  }

  Route<dynamic>? _overlay;
  final _menuFocus = FocusNode();
  final _sidebarFocus = FocusNode();
  bool _sidebarOpen = false;
  final _workspaceTrail = <Uri>[];
  final _overview = GlobalKey<FinanceHomeState>();
  final _finance = GlobalKey<FinanceHomeState>();
  final _maintenance = GlobalKey<FinanceHomeState>();

  GuideSnapshot _guidance() {
    final section = _activeSection;
    if (!widget.controller.hasCompany ||
        widget.address != null ||
        _overlay != null) {
      return guide('AgroNova');
    }
    final state = switch (section) {
      WorkspaceSection.overview => _overview.currentState,
      WorkspaceSection.finance => _finance.currentState,
      WorkspaceSection.maintenance => _maintenance.currentState,
      _ => null,
    };
    if (_navigators[section]?.currentState?.canPop() == true) {
      return state?.dialogGuidance ?? guide('AgroNova');
    }
    if (state != null) return state.guidance;
    return guide(
      ui(_label(context, section)),
      topic: GuideTopic.home,
      scope: section,
    );
  }

  final _entry =
      ValueNotifier<({WorkspaceSection source, WorkspaceSection target})?>(
        null,
      );
  final _settingFocus = {
    for (final sections in _settingsGroups.values)
      for (final section in sections) section: FocusNode(),
  };
  Uri _localLocation = Uri(path: '/');
  final _registerLocations = <WorkspaceSection, Uri>{};
  Uri get _location => widget.location ?? _localLocation;
  final _navigators = <WorkspaceSection, GlobalKey<NavigatorState>>{};

  WorkspaceSection get _activeSection {
    final selected = WorkspaceSection.parse(_location);
    if (selected != null && selected.canOpen(widget.controller)) {
      return selected;
    }
    return widget.controller.canManage
        ? WorkspaceSection.overview
        : WorkspaceSection.settings;
  }

  String _contractFilter = 'all';
  bool _refreshing = false;

  @override
  void dispose() {
    final route = _overlay;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    _menuFocus.dispose();
    _sidebarFocus.dispose();
    _entry.dispose();
    for (final focus in _settingFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  void _select(
    WorkspaceSection section, {
    WorkspaceSection? source,
    String? contractFilter,
    String? siteId,
    String? unitId,
    bool returning = false,
  }) {
    if (!section.canOpen(widget.controller)) return;
    _closeOverlay();
    if (source != null || _entry.value?.target == section) {
      _entry.value = source == null ? null : (source: source, target: section);
    }
    final destination = Uri(
      path: section.path,
      queryParameters: siteId == null
          ? null
          : {'site': siteId, 'unit': ?unitId},
    );
    if (!returning && destination != _location && section.parent == null) {
      if (section == WorkspaceSection.overview) {
        _workspaceTrail.clear();
      } else if (widget.address == null) {
        _workspaceTrail.remove(_location);
        _workspaceTrail.add(_location);
      }
    }
    if (contractFilter != null || widget.location == null) {
      setState(() {
        if (contractFilter != null) {
          _contractFilter = contractFilter;
          _navigators[WorkspaceSection.contracts] = GlobalKey<NavigatorState>();
        }
        if (widget.location == null) _localLocation = destination;
      });
    }
    widget.onNavigate?.call(destination);
  }

  Future<void> _goHome() async {
    _closeOverlay();
    final home = widget.controller.canManage
        ? WorkspaceSection.overview
        : WorkspaceSection.settings;
    // A finance task launched from Home still lives at the root URL.
    // Reset that view even when the router has no new URL to navigate to.
    final overview = _overview.currentState;
    if (home == WorkspaceSection.overview &&
        overview != null &&
        !await overview.returnHome()) {
      return;
    }
    if (!mounted || !home.canOpen(widget.controller)) return;
    _workspaceTrail.clear();
    _select(home);
  }

  bool get _showWorkspaceBack =>
      widget.address == null &&
      widget.controller.canManage &&
      _activeSection != WorkspaceSection.overview &&
      _activeSection.parent == null;

  void _previousWorkspace() {
    while (_workspaceTrail.isNotEmpty) {
      final uri = _workspaceTrail.removeLast();
      final section = WorkspaceSection.parse(uri);
      if (section == null ||
          uri == _location ||
          !section.canOpen(widget.controller))
        continue;
      _select(
        section,
        returning: true,
        siteId: uri.queryParameters['site'],
        unitId: uri.queryParameters['unit'],
      );
      return;
    }
    _select(WorkspaceSection.overview, returning: true);
  }

  Widget _workspaceBackButton() => IconButton.outlined(
    key: const ValueKey('workspace-back'),
    tooltip: bi('Back', 'رجوع'),
    icon: const Icon(Icons.arrow_back_rounded),
    onPressed: () async {
      final section = _activeSection;
      final nav = _navigators[section]?.currentState;
      if (nav != null && await nav.maybePop()) return;
      if (mounted && section == _activeSection) _previousWorkspace();
    },
  );

  WorkspaceSection _parentOf(WorkspaceSection from) {
    final entry = _entry.value;
    if (entry != null &&
        entry.target == from &&
        entry.source.canOpen(widget.controller)) {
      return entry.source;
    }
    return from.parent!;
  }

  void _backFrom(WorkspaceSection from) {
    final parent = _parentOf(from);
    _select(
      parent,
      returning: true,
      siteId: parent.relation == null
          ? null
          : _location.queryParameters['site'],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _activeSection == WorkspaceSection.settings) {
        _settingFocus[from]?.requestFocus();
      }
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.controller.refresh();
      if (mounted && widget.controller.loadError == null) {
        showFeedback(context, context.l10n.wsUpdated);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String _label(BuildContext context, WorkspaceSection section) {
    final l10n = context.l10n;
    return switch (section) {
      WorkspaceSection.overview => 'الرئيسية',
      WorkspaceSection.maintenance => _maintenanceTitle,
      WorkspaceSection.finance => 'المالية',
      WorkspaceSection.settings => l10n.shSettings,
      WorkspaceSection.contracts => l10n.shContracts,
      WorkspaceSection.company => l10n.shCompany,
      WorkspaceSection.employees =>
        widget.controller.canManage ? l10n.shEmployees : l10n.shMembership,
      WorkspaceSection.workforce ||
      WorkspaceSection.housing ||
      WorkspaceSection.residents ||
      WorkspaceSection.matches ||
      WorkspaceSection.attendance ||
      WorkspaceSection.attendanceHistory ||
      WorkspaceSection.devices => section.registerTitle!,
      WorkspaceSection.permissions => l10n.shPermissions,
    };
  }

  IconData _icon(WorkspaceSection section) => switch (section) {
    WorkspaceSection.overview => Icons.home_outlined,
    WorkspaceSection.maintenance => Icons.admin_panel_settings_outlined,
    WorkspaceSection.finance => Icons.account_balance_outlined,
    WorkspaceSection.settings => Icons.settings_outlined,
    WorkspaceSection.contracts => Icons.description_outlined,
    WorkspaceSection.company => Icons.domain_outlined,
    WorkspaceSection.employees => Icons.people_outline,
    WorkspaceSection.workforce => Icons.badge_outlined,
    WorkspaceSection.housing => Icons.home_work_outlined,
    WorkspaceSection.residents => Icons.bed_outlined,
    WorkspaceSection.matches => Icons.fact_check_outlined,
    WorkspaceSection.attendance => Icons.calendar_today_outlined,
    WorkspaceSection.attendanceHistory => Icons.history,
    WorkspaceSection.devices => Icons.devices_outlined,
    WorkspaceSection.permissions => Icons.admin_panel_settings_outlined,
  };

  String _contractPageLabel(ContractPage page) => switch (page) {
    ContractPage.details => context.l10n.scopeDetails,
    ContractPage.goals => context.l10n.ctrGoals,
    ContractPage.history => context.l10n.ctrHistory,
    ContractPage.installation => 'سجل التركيبات',
    ContractPage.followups => 'متابعات فاطمة',
    ContractPage.summary => 'ملخص التركيبات',
    ContractPage.handover => 'التركيب والتسليم',
    ContractPage.matrix => 'الزون والمقاول',
  };

  void _openContract(ContractRecord record) {
    if (widget.controller.company.id != record.companyId) return;
    _closeOverlay();
    widget.onNavigate?.call(
      ContractAddress(
        record.companyId,
        record.id,
        record.kind == 'installation'
            ? ContractPage.installation
            : ContractPage.details,
      ).uri,
    );
  }

  void _leaveContract() {
    _closeOverlay();
    widget.onNavigate?.call(Uri(path: '/'));
  }

  bool get _usesOlive =>
      widget.address != null ||
      _activeSection == WorkspaceSection.contracts ||
      _activeSection == WorkspaceSection.overview ||
      _activeSection == WorkspaceSection.maintenance ||
      _activeSection == WorkspaceSection.finance;

  final _oliveThemes = <bool, ThemeData>{};
  ThemeData _workspaceTheme(BuildContext context) {
    if (!_usesOlive) return Theme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return _oliveThemes.putIfAbsent(
      reduced,
      () => agronovaTheme(finance: true, reduceMotion: reduced),
    );
  }

  Widget _sidebarButton() => IconButton.outlined(
    key: const ValueKey('sidebar-toggle'),
    focusNode: _sidebarOpen ? _sidebarFocus : _menuFocus,
    tooltip: _sidebarOpen
        ? bi('Hide sidebar', 'إخفاء الشريط الجانبي')
        : bi('Show sidebar', 'إظهار الشريط الجانبي'),
    onPressed: () {
      setState(() => _sidebarOpen = !_sidebarOpen);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final node = _sidebarOpen ? _sidebarFocus : _menuFocus;
        if (node.context != null) node.requestFocus();
      });
    },
    icon: const Icon(Icons.menu_rounded),
  );

  Widget _nav({
    bool inDrawer = false,
    bool hasHeader = false,
    bool showRefresh = false,
    ContractRecord? record,
    VoidCallback? pickFromDrawer,
  }) {
    final controller = widget.controller;
    final address = widget.address;
    final current = switch (_activeSection) {
      WorkspaceSection.overview => WorkspaceSection.overview,
      WorkspaceSection.maintenance => WorkspaceSection.maintenance,
      WorkspaceSection.finance => WorkspaceSection.finance,
      WorkspaceSection.attendance ||
      WorkspaceSection.attendanceHistory => WorkspaceSection.attendance,
      _ => WorkspaceSection.settings,
    };
    final items = <(String, String, IconData, bool, VoidCallback)>[
      if (address == null)
        for (final section in [
          if (controller.canManage) ...[
            WorkspaceSection.overview,
            WorkspaceSection.finance,
            WorkspaceSection.attendance,
          ],
          WorkspaceSection.settings,
        ])
          (
            'nav-${section.name}',
            _label(context, section),
            _icon(section),
            section == current,
            section == WorkspaceSection.overview
                ? _goHome
                : () => _select(
                    section,
                    siteId:
                        _registerLocations[section]?.queryParameters['site'],
                  ),
          )
      else ...[
        if (record != null)
          for (final (page, icon) in [
            if (record.kind == 'installation') ...[
              (ContractPage.installation, Icons.format_list_bulleted),
              (ContractPage.followups, Icons.fact_check_outlined),
              (ContractPage.summary, Icons.bar_chart_outlined),
              (ContractPage.handover, Icons.assignment_turned_in_outlined),
              (ContractPage.matrix, Icons.table_chart_outlined),
            ],
            (ContractPage.details, Icons.description_outlined),
            (ContractPage.goals, Icons.flag_outlined),
            (ContractPage.history, Icons.history),
          ])
            (
              'contract-${page.name}',
              _contractPageLabel(page),
              icon,
              address.page == page,
              () {
                _closeOverlay();
                widget.onNavigate?.call(address.at(page).uri);
              },
            ),
        (
          'company-workspace',
          context.l10n.scopeCompany,
          Icons.domain_outlined,
          false,
          _leaveContract,
        ),
      ],
    ];
    return Material(
      color: _usesOlive ? financeSoft : _sidebar,
      child: SafeArea(
        top: !inDrawer,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final theme = Theme.of(context);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 24).clamp(
                    0,
                    double.infinity,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!inDrawer && !hasHeader)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 4,
                              bottom: 20,
                            ),
                            child: IconButtonTheme(
                              data: IconButtonThemeData(
                                style: theme.iconButtonTheme.style?.copyWith(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                runSpacing: 4,
                                children: [
                                  _sidebarButton(),
                                  BrandHomeButton(
                                    onPressed: _goHome,
                                    compact:
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(16) >
                                        17,
                                  ),
                                  if (showRefresh) ...[
                                    const GuideButton(),
                                    _refreshButton(context),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        if (widget.onNavigate != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: OutlinedButton(
                              key: const ValueKey('contract-picker'),
                              onPressed: pickFromDrawer ?? _openContractPicker,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      record?.reference ??
                                          context.l10n.scopePicker,
                                      textDirection: record != null
                                          ? TextDirection.ltr
                                          : null,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.expand_more, size: 18),
                                ],
                              ),
                            ),
                          ),
                        for (final (key, label, icon, selected, open)
                            in items) ...[
                          if (key == 'contract-installation' ||
                              key == 'contract-summary' ||
                              key == 'contract-details')
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                12,
                                12,
                                12,
                                3,
                              ),
                              child: Text(
                                ui(switch (key) {
                                  'contract-installation' => 'التشغيل',
                                  'contract-summary' => 'التقارير',
                                  _ => 'ملف العقد',
                                }),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: mutedInk,
                                ),
                              ),
                            ),
                          if (key == 'company-workspace')
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Divider(),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: Semantics(
                              selected: selected,
                              child: TextButton(
                                key: ValueKey(key),
                                onPressed: open,
                                style:
                                    TextButton.styleFrom(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      foregroundColor: selected
                                          ? theme.colorScheme.primary
                                          : ink,
                                      backgroundColor: selected
                                          ? theme.colorScheme.secondaryContainer
                                          : Colors.transparent,
                                      minimumSize: const Size(48, 38),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                    ).copyWith(
                                      side: WidgetStateProperty.resolveWith(
                                        (states) =>
                                            states.contains(WidgetState.focused)
                                            ? BorderSide(
                                                color:
                                                    theme.colorScheme.primary,
                                                width: 2,
                                              )
                                            : BorderSide.none,
                                      ),
                                    ),
                                child: Row(
                                  children: [
                                    Icon(
                                      icon,
                                      size: 18,
                                      color: selected
                                          ? theme.colorScheme.primary
                                          : mutedInk,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        ui(label),
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              color: selected
                                                  ? theme.colorScheme.primary
                                                  : ink,
                                              decoration: TextDecoration.none,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: _AccountFooter(
                        name: controller.currentEmployee.name,
                        role: organizationRoleLabel(context, controller.role),
                        onSignOut: () {
                          _closeOverlay();
                          widget.onSignOut();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<T?> _showOverlay<T>(
    WidgetBuilder builder, {
    bool isPage = false,
  }) async {
    if (_overlay != null) return null;
    final navigator = Navigator.of(context);
    final route = DialogRoute<T>(
      context: context,
      barrierDismissible: false,
      useSafeArea: false,
      animationStyle: interactionMotion(context),
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeOverlay,
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: Theme(
            data: _workspaceTheme(context),
            child: WorkspaceDialogSurface(
              isPage: isPage,
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    );
    _overlay = route;
    try {
      return await navigator.push(route);
    } finally {
      if (identical(_overlay, route)) _overlay = null;
    }
  }

  void _closeOverlay() {
    final route = _overlay;
    if (route != null && route.isCurrent) route.navigator?.pop();
  }

  Future<void> _openCompanyPicker() async {
    final controller = widget.controller;
    final selected = await _showOverlay<Company>(
      (_) => SafeArea(
        child: _WorkspacePicker<Company>(
          heading: context.l10n.shSwitchCompany,
          searchLabel: context.l10n.wsCompanySearch,
          emptyLabel: context.l10n.wsNoCompanies,
          codeLabel: context.l10n.orgCompanyCode,
          current: controller.company.id,
          id: (c) => c.id,
          title: (c) => c.name,
          code: (c) => c.code,
          load: (q, n, size) =>
              controller.loadCompaniesPage(query: q, page: n, pageSize: size),
        ),
      ),
    );
    if (mounted &&
        selected != null &&
        controller.hasCompany &&
        selected.id != controller.company.id) {
      final navigate = widget.onNavigate;
      final section = _activeSection;
      await controller.selectCompany(selected.id);
      if (controller.hasCompany &&
          controller.company.id == selected.id &&
          navigate != null) {
        // Site and housing filters belong to the company that issued them.
        final target = section.canOpen(controller)
            ? section
            : WorkspaceSection.settings;
        navigate(Uri(path: target.path));
      }
    }
  }

  bool _contractPickerOpen = false;
  Future<void> _openContractPicker([BuildContext? parent]) async {
    if (_contractPickerOpen) return;
    _contractPickerOpen = true;
    try {
      await _chooseContract(parent);
    } finally {
      _contractPickerOpen = false;
    }
  }

  Future<void> _chooseContract(BuildContext? parent) async {
    final c = widget.controller;
    final company = c.company.id;
    var manageContracts = false;
    Widget picker(BuildContext pickerContext) => SafeArea(
      child: _WorkspacePicker<ContractRecord>(
        emptyAction: c.canManage
            ? FilledButton.icon(
                icon: const Icon(Icons.folder_open_outlined, size: 19),
                onPressed: () {
                  manageContracts = true;
                  Navigator.of(pickerContext).pop();
                },
                label: Text(context.l10n.shOpenRegister),
              )
            : null,
        heading: context.l10n.scopePicker,
        searchLabel: context.l10n.ctrSearch,
        emptyLabel: context.l10n.ctrEmpty,
        codeLabel: context.l10n.ctrReference,
        current: widget.address?.contract,
        id: (r) => r.id,
        title: (r) => r.title,
        code: (r) => r.reference,
        load: (q, n, size) async {
          final result = await c.loadContractPage(
            query: q,
            page: n,
            pageSize: size,
          );
          return RecordPage(
            records: result.records,
            total: result.total,
            page: result.page,
          );
        },
      ),
    );
    final selection = parent == null
        ? _showOverlay<ContractRecord>(picker)
        : showWorkspaceDialog<ContractRecord>(context: parent, builder: picker);
    final chosen = await selection;
    if (!mounted || !c.hasCompany || c.company.id != company) return;
    if (manageContracts) {
      _select(WorkspaceSection.contracts);
    } else if (chosen != null) {
      _openContract(chosen);
    }
  }

  Future<void> _openDrawer(ContractRecord? record) async {
    final controller = widget.controller;
    await _showOverlay<void>(
      (context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Drawer(
          backgroundColor: _usesOlive ? financeSoft : _sidebar,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 12, 0),
                  child: Row(
                    children: [
                      IconButton.outlined(
                        tooltip: bi('Hide sidebar', 'إخفاء الشريط الجانبي'),
                        onPressed: _closeOverlay,
                        icon: const Icon(Icons.menu_rounded),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PopupHeading(
                          title: context.l10n.appName,
                          style: Theme.of(context).textTheme.headlineMedium,
                          onClose: _closeOverlay,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: controller,
                    builder: (context, _) {
                      if (!controller.hasCompany) {
                        return const SizedBox.shrink();
                      }
                      return _nav(
                        inDrawer: true,
                        record: record,
                        pickFromDrawer: () => _openContractPicker(context),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && _menuFocus.canRequestFocus) _menuFocus.requestFocus();
  }

  Widget _companyName(BuildContext context) {
    final controller = widget.controller;
    final name = Text(
      controller.company.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium,
    );
    if (!controller.multipleCompanies) return name;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Tooltip(
        message: context.l10n.shSwitchCompany,
        child: TextButton(
          onPressed: _openCompanyPicker,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: name),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _refreshButton(BuildContext context) => IconButton.outlined(
    tooltip: context.l10n.shRefresh,
    onPressed: _refresh,
    icon: _refreshing
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.refresh, size: 20),
  );

  Widget _toolbar(
    BuildContext context, {
    required bool wide,
    Widget? refreshButton,
    ContractRecord? record,
  }) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: wide ? (_sidebarOpen ? 24 : 12) : 8,
          vertical: 8,
        ),
        child: Row(
          children: [
            if (!wide)
              IconButton(
                focusNode: _menuFocus,
                tooltip: l10n.shMenu,
                onPressed: () => _openDrawer(record),
                icon: const Icon(Icons.menu),
              )
            else if (!_sidebarOpen) ...[
              _sidebarButton(),
              const SizedBox(width: 12),
            ] else ...[
              Icon(
                widget.address == null
                    ? Icons.domain_outlined
                    : Icons.description_outlined,
                size: 20,
              ),
              const SizedBox(width: 8),
            ],
            if (_showWorkspaceBack) ...[
              _workspaceBackButton(),
              const SizedBox(width: 8),
            ],
            if (!_sidebarOpen || !wide) ...[
              BrandHomeButton(
                onPressed: _goHome,
                compact:
                    !wide || MediaQuery.textScalerOf(context).scale(16) > 24,
              ),
              const SizedBox(width: 8),
            ],
            if (!widget.controller.multipleCompanies &&
                widget.controller.company.name == l10n.appName)
              const Spacer()
            else
              Expanded(
                child: widget.address == null
                    ? _companyName(context)
                    : Text(
                        ui(
                          record == null
                              ? context.l10n.ctrFile
                              : '${record.title}  ·  ${record.reference}',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
              ),

            const GuideButton(),
            refreshButton ?? _refreshButton(context),
          ],
        ),
      ),
    );
  }

  Widget _settingsPage(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final inset = bounds.maxWidth >= 600 ? 28.0 : 16.0;
        final width = (bounds.maxWidth - 2 * inset).clamp(0.0, 1050.0);
        final twoColumns =
            width >= 750 && MediaQuery.textScalerOf(context).scale(16) < 22;
        final groupWidth = twoColumns ? (width - 20) / 2 : width;
        return ListView(
          padding: EdgeInsets.all(inset),
          children: [
            Semantics(
              header: true,
              child: Text(
                context.l10n.shSettings,
                style: theme.textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 20,
              runSpacing: 20,
              children: [
                for (final group in _settingsGroups.entries)
                  if (group.value.any((s) => s.canOpen(widget.controller)))
                    SizedBox(
                      width: groupWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(group.key, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          Material(
                            color: Colors.white,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              side: const BorderSide(color: hairline),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              children: [
                                for (final section in group.value.where(
                                  (s) => s.canOpen(widget.controller),
                                )) ...[
                                  if (section != group.value.first)
                                    const Divider(height: 1),
                                  ListTile(
                                    key: ValueKey('settings-${section.name}'),
                                    focusNode: _settingFocus[section],
                                    leading: Icon(
                                      _icon(section),
                                      size: 20,
                                      color: mutedInk,
                                    ),
                                    title: Text(
                                      ui(_label(context, section)),
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                    trailing: const Icon(
                                      Icons.chevron_right,
                                      size: 18,
                                      color: mutedInk,
                                    ),
                                    onTap: () {
                                      _navigators[section]?.currentState
                                          ?.popUntil((route) => route.isFirst);
                                      _select(
                                        section,
                                        siteId: _registerLocations[section]
                                            ?.queryParameters['site'],
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _openProjects() async {
    final controller = widget.controller;
    if (!controller.canManage) return;
    final company = controller.company;
    final client = controller.repository.client;
    final numbers = _accountNumbers(company.id);
    await _showOverlay<void>(
      (ctx) => Scaffold(
        body: SafeArea(
          child: ProjectsPage(
            key: ValueKey(company.id),
            company: company.name,
            admin: controller.canAdmin,
            onClose: _closeOverlay,
            onCreateCustomer: (setup, unit) => showWorkspaceDialog<bool>(
              context: ctx,
              useRootNavigator: false,
              builder: (dialog) => Scaffold(
                body: SafeArea(
                  child: FinancePage(
                    company: company.name,
                    admin: controller.canAdmin,
                    customerEntry: (
                      setup: setup,
                      unit: unit,
                      close: (saved) => Navigator.pop(dialog, saved),
                    ),
                    request: numbers.wrap(
                      (action, data) => client.rpc(
                        'finance_ar',
                        params: {
                          'p_company': company.id,
                          'p_action': action,
                          'p_data': data,
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            onCreateContract: () => createProjectContract(ctx, controller),
            onOpenDocument: (contractId, documentId) =>
                openInstallationDocument(ctx, client, contractId, documentId),
            request: numbers.wrap(
              (action, data) => client.rpc(
                action.startsWith('pc_')
                    ? 'projects_control'
                    : action.startsWith('ppm_')
                    ? 'projects_ppm'
                    : action.startsWith('pf_')
                    ? 'projects_finance'
                    : 'projects_workspace',
                params: {
                  'p_company': company.id,
                  'p_action': action,
                  'p_data': data,
                },
              ),
            ),
          ),
        ),
      ),
      isPage: true,
    );
  }

  Map<String, List<HomeTask>> _companyModules() {
    HomeTask link(WorkspaceSection target) => (
      label: _label(context, target),
      icon: _icon(target),
      open: () => _select(
        target,
        source: WorkspaceSection.overview,
        siteId: _registerLocations[target]?.queryParameters['site'],
      ),
    );
    return {
      'المشروعات': [
        (
          label: bi('Manage projects', 'إدارة المشاريع'),
          icon: Icons.account_tree_outlined,
          open: _openProjects,
        ),
        (
          label: context.l10n.shContracts,
          icon: Icons.folder_open_outlined,
          open: () => _select(
            WorkspaceSection.contracts,
            source: WorkspaceSection.overview,
            contractFilter: 'all',
          ),
        ),
        (
          label: context.l10n.shActiveContracts,
          icon: Icons.assignment_turned_in_outlined,
          open: () => _select(
            WorkspaceSection.contracts,
            source: WorkspaceSection.overview,
            contractFilter: 'active',
          ),
        ),
        (
          label: context.l10n.shDraftContracts,
          icon: Icons.edit_note_outlined,
          open: () => _select(
            WorkspaceSection.contracts,
            source: WorkspaceSection.overview,
            contractFilter: 'draft',
          ),
        ),
      ],
      'الموقع': [
        link(WorkspaceSection.attendance),
        link(WorkspaceSection.attendanceHistory),
        link(WorkspaceSection.workforce),
        link(WorkspaceSection.housing),
        link(WorkspaceSection.devices),
      ],
      'الشركة': [
        link(WorkspaceSection.company),
        link(WorkspaceSection.employees),
        link(WorkspaceSection.permissions),
      ],
    };
  }

  String _backLabel(WorkspaceSection section) => switch (_parentOf(section)) {
    WorkspaceSection.overview => bi('Back to Home', 'العودة إلى الرئيسية'),
    WorkspaceSection.maintenance => bi(
      'Back to Setup and Maintenance',
      'العودة إلى الإعداد والصيانة',
    ),
    WorkspaceSection.settings => context.l10n.shBackToSettings,
    final parent => ui('العودة إلى ${_label(context, parent)}'),
  };

  Widget _feature(WorkspaceSection section) {
    final controller = widget.controller;
    final company = controller.company;
    return switch (section) {
      WorkspaceSection.settings => _settingsPage(context),
      WorkspaceSection.overview ||
      WorkspaceSection.finance ||
      WorkspaceSection.maintenance => FinancePage(
        key: section == WorkspaceSection.overview
            ? _overview
            : section == WorkspaceSection.maintenance
            ? _maintenance
            : _finance,
        useWorkspaceHeader: section != WorkspaceSection.finance,
        exitWorkspace: section == WorkspaceSection.overview
            ? null
            : _previousWorkspace,
        maintenanceBuilder: section == WorkspaceSection.maintenance
            ? _maintenancePage
            : null,
        employeeName: controller.currentEmployee.name,
        taskCounts: () async => await controller.repository.client.rpc(
          'finance_operations',
          params: {'p_company': company.id, 'p_action': 'op_tasks'},
        ),
        extraModules: section == WorkspaceSection.overview
            ? _companyModules()
            : const {},
        company: company.name,
        admin: controller.canAdmin,
        request: _numbered
            .putIfAbsent((
              company.id,
              section,
            ), () => _accountNumbers(company.id))
            .wrap(
              (action, data) =>
                  action == 'op_pr' && data['body']?['supplier'] != null
                  ? controller.repository.client.rpc(
                      'procurement_requisition',
                      params: {'p_company': company.id, 'p_data': data},
                    )
                  : controller.repository.client.rpc(
                      action.startsWith('inv_')
                          ? 'inventory_workspace'
                          : action.startsWith('repair_')
                          ? 'finance_repairs'
                          : action == 'ppm_load'
                          ? 'projects_ppm'
                          : action.startsWith('ap_fx_')
                          ? 'finance_ap_fx'
                          : action.startsWith('fx_')
                          ? 'finance_exchange_rates'
                          : action.startsWith('op_')
                          ? 'finance_operations'
                          : action.startsWith('draft_')
                          ? 'finance_draft'
                          : action.startsWith('period_')
                          ? 'finance_periods'
                          : action.startsWith('ap_gl_') ||
                                action.startsWith('ar_gl_') ||
                                action == 'list'
                          ? 'finance_ap_gl'
                          : action.startsWith('ar_')
                          ? 'finance_ar'
                          : action.startsWith('ap_')
                          ? 'finance_ap'
                          : 'finance_workspace',
                      params: {
                        'p_company': company.id,
                        'p_action': action,
                        'p_data': data,
                      },
                    ),
            ),
      ),
      WorkspaceSection.contracts => ContractsPage(
        controller: controller,
        backLabel: _backLabel(section),
        onBack: () => _backFrom(section),
        initialStatus: _contractFilter,
        onOpenContract: widget.onNavigate == null ? null : _openContract,
      ),
      WorkspaceSection.company => CompanyPage(controller: controller),
      WorkspaceSection.employees => EmployeesPage(controller: controller),
      WorkspaceSection.workforce ||
      WorkspaceSection.housing ||
      WorkspaceSection.residents ||
      WorkspaceSection.matches ||
      WorkspaceSection.attendance ||
      WorkspaceSection.attendanceHistory ||
      WorkspaceSection.devices =>
        controller.canManage
            ? SiteWorkforcePage(
                controller: controller,
                section: section,
                siteId: _registerLocations[section]?.queryParameters['site'],
                unitId: _registerLocations[section]?.queryParameters['unit'],
                onOpen: (section, {siteId, unitId}) =>
                    _select(section, siteId: siteId, unitId: unitId),
              )
            : const SizedBox.shrink(),
      WorkspaceSection.permissions => PermissionsPage(controller: controller),
    };
  }

  Widget _sectionNavigator(WorkspaceSection section, {required bool active}) {
    final key = _navigators[section]!;
    final controller = widget.controller;
    return Offstage(
      key: ValueKey(section),
      offstage: !active,
      child: ExcludeFocus(
        excluding: !active,
        child: TickerMode(
          enabled: active,
          // A nested route masks earlier semantics within its own container.
          // Scope it to the content pane so the company picker and menu stay accessible.
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            child: NavigatorPopHandler<Object?>(
              enabled: active,
              onPopWithResult: (result) {
                if (active) key.currentState?.maybePop(result);
              },
              child: Navigator(
                key: key,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => ListenableBuilder(
                    listenable: controller,
                    builder: (_, _) {
                      if (!controller.hasCompany ||
                          controller.role.isEmpty ||
                          !section.canOpen(controller)) {
                        return const SizedBox.shrink();
                      }
                      final page = _feature(section);
                      if (section.parent == null) {
                        if (controller.canManage &&
                            (section == WorkspaceSection.settings ||
                                section == WorkspaceSection.attendance)) {
                          return WorkspaceBackScope(
                            onBack: _previousWorkspace,
                            child: page,
                          );
                        }
                        return page;
                      }
                      return WorkspaceBackScope(
                        onBack: () => _backFrom(section),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (section != WorkspaceSection.contracts)
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(
                                    18,
                                    16,
                                    18,
                                    4,
                                  ),
                                  child: TextButton.icon(
                                    key: const ValueKey('settings-back'),
                                    onPressed: () => _backFrom(section),
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      size: 18,
                                    ),
                                    label: ValueListenableBuilder(
                                      valueListenable: _entry,
                                      builder: (context, _, _) =>
                                          Text(_backLabel(section)),
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(child: page),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.loading ||
            !controller.hasCompany ||
            controller.role.isEmpty) {
          return Scaffold(
            body: Center(
              child: CircularProgressIndicator(
                semanticsLabel: context.l10n.loadingWorkspace,
              ),
            ),
          );
        }
        final address = widget.address;
        final activeSection = _activeSection;
        if (address == null) {
          if (activeSection.relation != null &&
              _registerLocations[activeSection] != _location) {
            _registerLocations[activeSection] = _location;
            _navigators[activeSection] = GlobalKey<NavigatorState>();
          }
          _navigators.putIfAbsent(activeSection, GlobalKey<NavigatorState>.new);
        }
        final visibleNavigators = _navigators.keys.where(
          (s) => s.canOpen(controller),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (visibleNavigators.isNotEmpty)
              Offstage(
                offstage: address != null,
                child: ExcludeFocus(
                  excluding: address != null,
                  child: _layout(
                    Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final section in visibleNavigators)
                          _sectionNavigator(
                            section,
                            active: address == null && section == activeSection,
                          ),
                      ],
                    ),
                    hidden: address != null,
                  ),
                ),
              ),
            if (address != null)
              Theme(
                data: _workspaceTheme(context),
                child: ContractFilePage(
                  key: ValueKey((address.company, address.contract)),
                  controller: controller,
                  companyId: address.company,
                  contractId: address.contract,
                  page: address.page,
                  onSelectPage: (page) =>
                      widget.onNavigate?.call(address.at(page).uri),
                  onBackToContracts: () => widget.onNavigate?.call(
                    Uri(path: WorkspaceSection.contracts.path),
                  ),
                  workspaceBuilder: (record, child, refreshButton) => Title(
                    color: financeOlive,
                    title: record == null
                        ? context.l10n.ctrFile
                        : '${record.title} · ${ui(_contractPageLabel(address.page))} | AgroNova',
                    child: _layout(
                      child,
                      record: record,
                      scoped: true,
                      refreshButton: refreshButton,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _layout(
    Widget content, {
    ContractRecord? record,
    Widget? refreshButton,
    bool scoped = false,
    bool hidden = false,
  }) {
    final controller = widget.controller;
    return Theme(
      data: _workspaceTheme(context),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1024;
          final hasHeader =
              !hidden &&
              (scoped ||
                  _activeSection == WorkspaceSection.contracts ||
                  _activeSection == WorkspaceSection.overview ||
                  _activeSection == WorkspaceSection.maintenance ||
                  _activeSection == WorkspaceSection.settings);
          final showBrandOnce =
              wide &&
              _sidebarOpen &&
              !scoped &&
              !controller.multipleCompanies &&
              controller.company.name == context.l10n.appName;
          final error = controller.loadError;
          return Scaffold(
            body: GuideWorkspace(
              key: ValueKey((controller.company.id, controller.role)),
              read: _guidance,
              directory: () => widget.controller.canManage
                  ? (_overview.currentState ?? _finance.currentState)
                            ?.guideDirectory ??
                        const []
                  : const [],
              child: Column(
                children: [
                  if (hasHeader)
                    LayoutBuilder(
                      builder: (context, available) => _workspaceHeader(
                        context,
                        available.maxWidth,
                        wide,
                        record: record,
                        refreshButton: refreshButton,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  Expanded(
                    child: Row(
                      children: [
                        if (wide && _sidebarOpen && !hidden)
                          SizedBox(
                            width: 232,
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: const BoxDecoration(
                                border: BorderDirectional(
                                  end: BorderSide(color: hairline),
                                ),
                              ),
                              child: _nav(
                                hasHeader: hasHeader,
                                showRefresh: showBrandOnce,
                                record: record,
                              ),
                            ),
                          )
                        else
                          const SizedBox.shrink(),
                        Expanded(
                          child: SafeArea(
                            child: Column(
                              children: [
                                if (!hidden && !showBrandOnce && !hasHeader)
                                  _toolbar(
                                    context,
                                    wide: wide,
                                    record: record,
                                    refreshButton: refreshButton,
                                  ),
                                if (error != null)
                                  _RefreshError(
                                    refreshing: _refreshing,
                                    onRetry: _refresh,
                                  ),
                                Expanded(
                                  key: const ValueKey('feature-content'),
                                  child: content,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AccountFooter extends StatelessWidget {
  const _AccountFooter({
    required this.name,
    required this.role,
    required this.onSignOut,
  });

  final String name;
  final String role;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: hairline)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 8, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              excludeSemantics: true,
              label: '$name، $role',
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tooltip(
                      message: name,
                      excludeFromSemantics: true,
                      child: Text(
                        name,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(color: ink),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      role,
                      style: text.bodySmall?.copyWith(color: mutedInk),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onSignOut,
              icon: const Icon(Icons.logout, size: 18),
              label: Text(context.l10n.shSignOut),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                foregroundColor: Theme.of(context).colorScheme.primary,
                textStyle: text.labelMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspacePicker<T> extends StatefulWidget {
  const _WorkspacePicker({
    required this.heading,
    required this.searchLabel,
    this.emptyAction,
    required this.emptyLabel,
    required this.codeLabel,
    required this.current,
    required this.id,
    required this.title,
    required this.code,
    required this.load,
  });
  final Widget? emptyAction;
  final String heading, searchLabel, emptyLabel, codeLabel;
  final String? current;
  final String Function(T) id, title, code;
  final Future<RecordPage<T>> Function(String query, int page, int size) load;
  @override
  State<_WorkspacePicker<T>> createState() => _WorkspacePickerState<T>();
}

class _WorkspacePickerState<T> extends State<_WorkspacePicker<T>> {
  static const pageSize = 20;
  RecordPage<T>? _page;
  Object? _error;
  bool _busy = true;
  String _query = '';
  int _generation = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  void _load(int number, {bool debounce = false}) {
    _timer?.cancel();
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    Future<void> fetch() async {
      try {
        final response = await widget.load(_query, number, pageSize);
        if (mounted && generation == _generation) {
          setState(() {
            _page = response;
            _busy = false;
          });
        }
      } catch (error) {
        if (mounted && generation == _generation) {
          setState(() {
            _error = error;
            _busy = false;
          });
        }
      }
    }

    if (debounce) {
      _timer = Timer(const Duration(milliseconds: 180), fetch);
    } else {
      unawaited(fetch());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final theme = Theme.of(context);
    final page = _page;
    final pages = page == null ? 0 : (page.total / pageSize).ceil();
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Dialog(
      insetPadding: phone ? const EdgeInsets.all(8) : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: phone ? double.infinity : 540,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PopupHeading(
                title: widget.heading,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: InputDecoration(
                  labelText: uiOpt(widget.searchLabel),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) {
                  _query = value;
                  _load(0, debounce: true);
                },
              ),
              SizedBox(
                height: 3,
                child: _busy ? const LinearProgressIndicator() : null,
              ),
              if (_error != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          context.errorText(_error!),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _load(page?.page ?? 0),
                        child: Text(t.retry),
                      ),
                    ],
                  ),
                ),
              if (!_busy && _error == null && page?.total == 0) ...[
                EmptyNotice(
                  _query.trim().isEmpty ? widget.emptyLabel : t.ctrNoResults,
                ),
                if (_query.trim().isEmpty && widget.emptyAction != null)
                  ActionFooter(actions: [widget.emptyAction!]),
              ],
              if (page != null)
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: page.records.length,
                    itemBuilder: (context, index) {
                      final item = page.records[index];
                      final current = widget.id(item) == widget.current;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: WorkspaceOption(
                          key: ValueKey(widget.id(item)),
                          selected: current,
                          label: widget.title(item),
                          detail: RecordValue(
                            label: widget.codeLabel,
                            value: widget.code(item),
                            identifier: true,
                          ),
                          onPressed: _busy || _error != null
                              ? null
                              : () => Navigator.of(context).pop(item),
                        ),
                      );
                    },
                  ),
                ),
              if (page != null)
                WorkspacePager(
                  page: page.page,
                  totalPages: pages,
                  hasNext: page.page + 1 < pages,
                  enabled: !_busy,
                  onChanged: _load,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RefreshError extends StatelessWidget {
  const _RefreshError({required this.refreshing, required this.onRetry});

  final bool refreshing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Material(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 16,
          vertical: 4,
        ),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  l10n.shRefreshError,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
              TextButton(
                onPressed: refreshing ? null : onRetry,
                child: Text(l10n.shRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
