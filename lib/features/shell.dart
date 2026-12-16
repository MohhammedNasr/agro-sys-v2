import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../core/design.dart';
import '../core/workspace.dart';
import '../core/workspace_route.dart';
import '../l10n/l10n.dart';
import 'contracts.dart';
import 'organization.dart';
import 'site_workforce.dart';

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
  Route<dynamic>? _overlay;
  final _menuFocus = FocusNode();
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
    if (selected != null &&
        (!selected.managerOnly || widget.controller.canManage)) {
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
    for (final focus in _settingFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  void _select(
    WorkspaceSection section, {
    String? contractFilter,
    String? siteId,
    String? unitId,
  }) {
    _closeOverlay();
    final destination = Uri(
      path: section.path,
      queryParameters: siteId == null
          ? null
          : {'site': siteId, 'unit': ?unitId},
    );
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

  void _backFrom(WorkspaceSection from) {
    final parent = from.parent!;
    _select(
      parent,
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
      WorkspaceSection.overview => l10n.shOverview,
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
    WorkspaceSection.overview => Icons.dashboard_outlined,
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

  Widget _nav({
    bool inDrawer = false,
    bool showRefresh = false,
    ContractRecord? record,
    VoidCallback? pickFromDrawer,
  }) {
    final controller = widget.controller;
    final address = widget.address;
    final current = switch (_activeSection) {
      WorkspaceSection.overview => WorkspaceSection.overview,
      WorkspaceSection.attendance ||
      WorkspaceSection.attendanceHistory => WorkspaceSection.attendance,
      _ => WorkspaceSection.settings,
    };
    final items = <(String, String, IconData, bool, VoidCallback)>[
      if (address == null)
        for (final section in [
          if (controller.canManage) ...[
            WorkspaceSection.overview,
            WorkspaceSection.attendance,
          ],
          WorkspaceSection.settings,
        ])
          (
            'nav-${section.name}',
            _label(context, section),
            _icon(section),
            section == current,
            () => _select(
              section,
              siteId: _registerLocations[section]?.queryParameters['site'],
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
      color: _sidebar,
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
                        if (!inDrawer)
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              10,
                              8,
                              4,
                              24,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Brand(),
                                if (showRefresh) _refreshButton(context),
                              ],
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
                                switch (key) {
                                  'contract-installation' => 'التشغيل',
                                  'contract-summary' => 'التقارير',
                                  _ => 'ملف العقد',
                                },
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
                                          ? actionBlue
                                          : ink,
                                      backgroundColor: selected
                                          ? selectionFill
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
                                            ? const BorderSide(
                                                color: keyboardFocus,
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
                                      color: selected ? actionBlue : mutedInk,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        label,
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              color: selected
                                                  ? actionBlue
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

  Future<T?> _showOverlay<T>(WidgetBuilder builder) async {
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
          child: WorkspaceDialogSurface(child: Builder(builder: builder)),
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
        final target = section.managerOnly && !controller.canManage
            ? WorkspaceSection.settings
            : section;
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
          backgroundColor: _sidebar,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 12, 0),
                  child: PopupHeading(
                    title: context.l10n.appName,
                    style: Theme.of(context).textTheme.headlineMedium,
                    onClose: _closeOverlay,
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

  Widget _refreshButton(BuildContext context) => IconButton(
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
          horizontal: wide ? 24 : 8,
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
            else ...[
              Icon(
                widget.address == null
                    ? Icons.domain_outlined
                    : Icons.description_outlined,
                size: 20,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: widget.address == null
                  ? _companyName(context)
                  : Text(
                      record == null
                          ? context.l10n.ctrFile
                          : '${record.title}  ·  ${record.reference}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
            ),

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
                  if (group.value.any(
                    (s) => !s.managerOnly || widget.controller.canManage,
                  ))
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
                                  (s) =>
                                      !s.managerOnly ||
                                      widget.controller.canManage,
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
                                      _label(context, section),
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

  Widget _feature(WorkspaceSection section) {
    final controller = widget.controller;
    return switch (section) {
      WorkspaceSection.settings => _settingsPage(context),
      WorkspaceSection.overview => _Overview(
        controller: controller,
        openContracts: (status) =>
            _select(WorkspaceSection.contracts, contractFilter: status),
      ),
      WorkspaceSection.contracts => ContractsPage(
        controller: controller,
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
                      if (!controller.hasCompany || controller.role.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      final page = _feature(section);
                      if (section.parent == null) return page;
                      return PopScope<Object?>(
                        canPop: false,
                        onPopInvokedWithResult: (didPop, _) {
                          if (!didPop && _activeSection == section) {
                            _backFrom(section);
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                                  label: Text(
                                    section.parent == WorkspaceSection.settings
                                        ? context.l10n.shBackToSettings
                                        : 'العودة إلى ${_label(context, section.parent!)}',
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
          (s) => !s.managerOnly || controller.canManage,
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
              ContractFilePage(
                key: ValueKey((address.company, address.contract)),
                controller: controller,
                companyId: address.company,
                contractId: address.contract,
                page: address.page,
                workspaceBuilder: (record, child, refreshButton) => Title(
                  color: actionBlue,
                  title: record == null
                      ? context.l10n.ctrFile
                      : '${record.title} · ${_contractPageLabel(address.page)} | AgroNova',
                  child: _layout(
                    child,
                    record: record,
                    scoped: true,
                    refreshButton: refreshButton,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1024;
        final showBrandOnce =
            wide &&
            !scoped &&
            !controller.multipleCompanies &&
            controller.company.name == context.l10n.appName;
        final error = controller.loadError;
        return Scaffold(
          body: Row(
            children: [
              if (wide && !hidden)
                SizedBox(
                  width: 232,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: const BoxDecoration(
                      border: BorderDirectional(
                        end: BorderSide(color: hairline),
                      ),
                    ),
                    child: _nav(showRefresh: showBrandOnce, record: record),
                  ),
                )
              else
                const SizedBox.shrink(),
              Expanded(
                child: SafeArea(
                  child: Column(
                    children: [
                      if (!hidden && !showBrandOnce)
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
        );
      },
    );
  }
}

// The menu route treats the close control as a nonselectable header.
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
                foregroundColor: actionBlue,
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
                  labelText: widget.searchLabel,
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

class _Overview extends StatelessWidget {
  const _Overview({required this.controller, required this.openContracts});

  final WorkspaceController controller;
  final ValueChanged<String> openContracts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final lastUpdated = controller.lastUpdatedAt?.toLocal();
    final counts = [
      (label: l10n.shActiveContracts, status: 'active'),
      (label: l10n.shDraftContracts, status: 'draft'),
    ];
    final locale = Localizations.localeOf(context).toString();
    final numberFormat = NumberFormat.decimalPattern(locale);

    final scaler = MediaQuery.textScalerOf(context);
    final metadata = [
      _ReportDetail(label: l10n.shPeriodLabel, value: l10n.shPeriodAll),
      if (lastUpdated != null)
        _ReportDetail(
          label: l10n.shLastUpdatedLabel,
          value: l10n.shDateAndTime(
            DateFormat.yMMMMd(locale).format(lastUpdated),
            MaterialLocalizations.of(context).formatTimeOfDay(
              TimeOfDay.fromDateTime(lastUpdated),
              alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                context,
              ),
            ),
          ),
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;
        final padding = compact ? 16.0 : 32.0;
        final title = Semantics(
          header: true,
          child: Text(
            l10n.shOverview,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontSize: compact ? 26 : 30,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
        );
        final contentWidth = (constraints.maxWidth - 2 * padding).clamp(
          0.0,
          1024.0,
        );
        final typeScale = scaler.scale(16) / 16;
        final wideHeader = contentWidth >= 720 * typeScale;
        final tiles = [
          for (final metric in counts)
            _OverviewMetric(
              label: metric.label,
              value: numberFormat.format(
                controller.contractCount(metric.status),
              ),
              onOpen: () => openContracts(metric.status),
            ),
        ];
        final details = Wrap(spacing: 28, runSpacing: 12, children: metadata);
        return SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: contentWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wideHeader)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 32),
                        Flexible(child: details),
                      ],
                    )
                  else ...[
                    title,
                    const SizedBox(height: 20),
                    details,
                  ],
                  const SizedBox(height: 20),
                  const Divider(height: 1),
                  const SizedBox(height: 24),
                  if (contentWidth >= 520 * typeScale)
                    Row(
                      children: [
                        Expanded(child: tiles.first),
                        const SizedBox(width: 16),
                        Expanded(child: tiles.last),
                      ],
                    )
                  else ...[
                    tiles.first,
                    const SizedBox(height: 12),
                    tiles.last,
                  ],
                  const SizedBox(height: 16),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => openContracts('all'),
                      child: Text(l10n.shOpenRegister),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ReportDetail extends StatelessWidget {
  const _ReportDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: mutedInk),
          ),
          const SizedBox(height: 3),
          Text(value, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    required this.onOpen,
  });

  final String label;
  final String value;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onOpen,
      style:
          OutlinedButton.styleFrom(
            backgroundColor: theme.colorScheme.surface,
            foregroundColor: actionBlue,
            padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 16, 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.focused)
                    ? keyboardFocus
                    : theme.dividerColor,
                width: states.contains(WidgetState.focused) ? 2 : 1,
              ),
            ),
          ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontSize: 36,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.arrow_forward_ios, size: 16),
        ],
      ),
    );
  }
}
