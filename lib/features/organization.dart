import '../core/paging.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/design.dart';
import '../core/form_drafts.dart';
import '../core/workspace.dart';
import '../l10n/l10n.dart';

const _roles = ['admin', 'manager', 'employee', 'viewer'];

String organizationRoleLabel(BuildContext context, String role) {
  final l10n = context.l10n;
  return switch (role) {
    'admin' => l10n.orgRoleAdmin,
    'manager' => l10n.orgRoleManager,
    'employee' => l10n.orgRoleEmployee,
    'viewer' => l10n.orgRoleViewer,
    _ => l10n.orgUnassignedRole,
  };
}

String? _required(BuildContext context, String? value) =>
    (value ?? '').trim().isEmpty ? context.l10n.orgRequired : null;

class CompanyPage extends StatefulWidget {
  const CompanyPage({super.key, required this.controller});

  final WorkspaceController controller;

  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  bool _editing = false;

  Future<void> _openEditor([Company? company]) async {
    if (_editing || !widget.controller.canAdmin) return;
    _editing = true;
    try {
      final saved = await showWorkspaceDialog<bool>(
        inlineGuide: true,
        useRootNavigator: false,
        context: context,
        builder: (_) =>
            _CompanyForm(controller: widget.controller, company: company),
      );
      if (mounted && saved == true) {
        final l10n = context.l10n;
        showFeedback(
          context,
          company == null ? l10n.orgCompanyCreated : l10n.orgCompanySaved,
        );
      }
    } finally {
      _editing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = widget.controller;
    final company = controller.company;
    return _OrganizationPage(
      title: l10n.orgCompany,
      action: controller.canAdmin
          ? FilledButton.icon(
              onPressed: _openEditor,
              icon: const Icon(Icons.add),
              label: Text(l10n.orgAddCompany),
            )
          : null,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 20,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        company.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    RecordValue(
                      label: l10n.orgCompanyCode,
                      value: company.code,
                      identifier: true,
                      selectable: true,
                    ),
                  ],
                ),
              ),
              if (controller.canAdmin)
                ActionFooter(
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => _openEditor(company),
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l10n.orgEditCompany),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _CurrentMembership(controller: controller),
      ],
    );
  }
}

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key, required this.controller});

  final WorkspaceController controller;

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage>
    with VisibleWorkspacePage<EmployeesPage> {
  @override
  void refreshOnReturn() => _workspaceChanged();

  static const _pageSize = registerPageSize;

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _rosterFocus = FocusNode(canRequestFocus: false, skipTraversal: true);
  Timer? _debounce;
  String? _companyId;
  DateTime? _lastUpdated;
  bool _directory = false;
  bool _editing = false;
  bool _pending = false;
  bool _datePicking = false;
  String _role = 'all';
  String _membership = 'all';
  DateTime? _createdFrom;
  DateTime? _createdTo;
  int _page = 0;
  int _generation = 0;
  int _filterRevision = 0;
  Object? _loadError;
  RecordPage<Employee>? _result;

  WorkspaceController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_workspaceChanged);
    _workspaceChanged();
  }

  @override
  void didUpdateWidget(EmployeesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == _controller) return;
    oldWidget.controller.removeListener(_workspaceChanged);
    _controller.addListener(_workspaceChanged);
    _workspaceChanged(force: true);
  }

  @override
  void dispose() {
    _controller.removeListener(_workspaceChanged);
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _rosterFocus.dispose();
    super.dispose();
  }

  void _workspaceChanged({bool force = false}) {
    final companyId = _controller.hasCompany ? _controller.company.id : null;
    final directory = companyId != null && _controller.canManage;
    final scopeChanged =
        force || companyId != _companyId || directory != _directory;
    final quiet = !scopeChanged && _controller.quietUpdate;
    if (quiet &&
        (!pageVisible ||
            _editing ||
            _datePicking ||
            _pending ||
            _rosterFocus.hasFocus)) {
      return;
    }
    if (scopeChanged) {
      _result = null;
      _search.clear();
      _resetFilters();
      _page = 0;
      _companyId = companyId;
      _directory = directory;
    } else if (_lastUpdated == _controller.lastUpdatedAt) {
      return;
    }
    _lastUpdated = _controller.lastUpdatedAt;
    _load(quiet: quiet);
  }

  void _resetFilters() {
    _role = 'all';
    _membership = 'all';
    _createdFrom = null;
    _createdTo = null;
    _filterRevision++;
  }

  void _filter({bool debounce = false}) {
    _page = 0;
    _load(debounce: debounce);
  }

  void _load({bool debounce = false, bool quiet = false}) {
    _debounce?.cancel();
    final generation = ++_generation;
    if (!quiet) {
      setState(() {
        _loadError = null;
        _pending = _directory;
      });
    }
    if (!_directory) return;
    Future<void> fetch() async {
      try {
        final result = await _controller.loadEmployeePage(
          query: _search.text,
          role: _role == 'all' ? null : _role,
          active: switch (_membership) {
            'active' => true,
            'inactive' => false,
            _ => null,
          },
          createdFrom: _createdFrom,
          createdTo: _createdTo,
          page: _page,
          pageSize: _pageSize,
        );
        if (!mounted || generation != _generation) return;
        if (quiet && (_editing || _datePicking || _rosterFocus.hasFocus)) {
          return;
        }
        setState(() {
          _result = result;
          _loadError = null;
          _page = result.page;
          _pending = false;
        });
      } catch (error) {
        if (!mounted || quiet || generation != _generation) return;
        setState(() {
          _loadError = error;
          _pending = false;
        });
      }
    }

    if (debounce) {
      _debounce = Timer(const Duration(milliseconds: 280), fetch);
    } else {
      unawaited(fetch());
    }
  }

  Future<void> _openEditor([Employee? employee]) async {
    if (_editing || !_controller.canAdmin) return;
    _editing = true;
    try {
      final message = await showWorkspaceDialog<String>(
        inlineGuide: true,
        useRootNavigator: false,
        context: context,
        builder: (_) =>
            _EmployeeForm(controller: _controller, employee: employee),
      );
      if (mounted && message != null) showFeedback(context, message);
    } finally {
      _editing = false;
    }
  }

  bool _filtersExpanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final employees = _result?.records ?? const <Employee>[];
    final filtered =
        _search.text.trim().isNotEmpty ||
        _role != 'all' ||
        _membership != 'all' ||
        _createdFrom != null ||
        _createdTo != null;
    final total = _result?.total ?? 0;
    final pages = total == 0 ? 1 : (total - 1) ~/ _pageSize + 1;
    final page = _result?.page ?? 0;
    final number = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    return _OrganizationPage(
      title: _directory ? l10n.orgEmployees : l10n.orgMembership,
      action: _controller.canAdmin
          ? FilledButton.icon(
              onPressed: _openEditor,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: Text(l10n.orgAddEmployee),
            )
          : null,
      children: [
        if (_directory) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 320,
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => _filter(debounce: true),
                    onSubmitted: (_) => _filter(),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      labelText: l10n.orgSearchEmployees,
                      hintText: l10n.orgSearchHint,
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: l10n.orgClearSearch,
                              onPressed: () {
                                _search.clear();
                                _filter();
                                _searchFocus.requestFocus();
                              },
                              icon: const Icon(Icons.clear),
                            ),
                    ),
                  ),
                ),
                WorkspaceFilterToggle(
                  expanded: _filtersExpanded,
                  count: [
                    _role != 'all',
                    _membership != 'all',
                    _createdFrom != null,
                    _createdTo != null,
                  ].where((v) => v).length,
                  onPressed: () =>
                      setState(() => _filtersExpanded = !_filtersExpanded),
                ),
                if (_filtersExpanded) ...[
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(('role', _filterRevision)),
                      initialValue: _role,
                      barrierDismissible: false,
                      isExpanded: true,
                      itemHeight: null,
                      decoration: InputDecoration(labelText: l10n.orgRole),
                      items: [
                        popupCloseMenuItem<String>(),
                        DropdownMenuItem(
                          value: 'all',
                          child: Text(l10n.orgAllRoles),
                        ),
                        for (final role in _roles)
                          DropdownMenuItem(
                            value: role,
                            child: Text(
                              ui(organizationRoleLabel(context, role)),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        _role = value;
                        _filter();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(('membership', _filterRevision)),
                      initialValue: _membership,
                      barrierDismissible: false,
                      isExpanded: true,
                      itemHeight: null,
                      decoration: InputDecoration(labelText: l10n.orgAccess),
                      items: [
                        popupCloseMenuItem<String>(),
                        DropdownMenuItem(
                          value: 'all',
                          child: Text(l10n.orgAllMemberships),
                        ),
                        DropdownMenuItem(
                          value: 'active',
                          child: Text(l10n.orgActive),
                        ),
                        DropdownMenuItem(
                          value: 'inactive',
                          child: Text(l10n.orgInactive),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        _membership = value;
                        _filter();
                      },
                    ),
                  ),
                  _dateFilter(context, from: true),
                  _dateFilter(context, from: false),
                ],
                if (filtered)
                  TextButton(
                    onPressed: () {
                      _search.clear();
                      _resetFilters();
                      _filter();
                      _searchFocus.requestFocus();
                    },
                    child: Text(l10n.orgClearFilters),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_pending) ...[
            LinearProgressIndicator(semanticsLabel: l10n.orgEmployeesLoading),
            const SizedBox(height: 8),
          ],
          if (_loadError != null) ...[
            _Panel(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(l10n.orgEmployeesLoadError),
                    ),
                    Text(context.errorText(_loadError!)),
                    TextButton(onPressed: _load, child: Text(l10n.orgRetry)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
        if (!_directory)
          if (_controller.hasCompany)
            _CurrentMembership(controller: _controller, showAccess: true)
          else
            Text(l10n.orgMembershipUnavailable),
        if (_directory &&
            (employees.isNotEmpty || !_pending && _loadError == null))
          _Panel(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    constraints.maxWidth >= 700 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 20;
                if (employees.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        filtered ? l10n.orgNoResults : l10n.orgNoEmployees,
                      ),
                    ),
                  );
                }
                return Focus(
                  focusNode: _rosterFocus,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (columns) const _RosterHeader(),
                      for (final (index, employee) in employees.indexed)
                        KeyedSubtree(
                          key: ValueKey(employee.id),
                          child: Column(
                            children: [
                              if (columns || index > 0)
                                const Divider(height: 1),
                              _RosterRow(
                                employee: employee,
                                columns: columns,
                                onEdit: _controller.canAdmin
                                    ? () => _openEditor(employee)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (_directory && _result != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(l10n.orgEmployeeCount(number.format(total))),
              ),
              WorkspacePager(
                page: page,
                totalPages: pages,
                hasNext: page + 1 < pages,
                enabled: !_pending,
                onChanged: (value) {
                  _page = value;
                  _load();
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _dateFilter(BuildContext context, {required bool from}) {
    final l10n = context.l10n;
    final label = from ? l10n.orgCreatedFrom : l10n.orgCreatedTo;
    final date = from ? _createdFrom : _createdTo;
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today_outlined),
      label: Text(
        ui(
          date == null
              ? label
              : l10n.orgDateFilterValue(
                  label,
                  DateFormat.yMMMd(
                    Localizations.localeOf(context).toString(),
                  ).format(date),
                ),
        ),
      ),
      onPressed: () => _pickDate(from: from, title: label, current: date),
    );
  }

  Future<void> _pickDate({
    required bool from,
    required String title,
    DateTime? current,
  }) async {
    if (_datePicking) return;
    _datePicking = true;
    final companyId = _companyId;
    DateTime? selected;
    try {
      selected = await showWorkspaceDialog<DateTime>(
        useRootNavigator: false,
        context: context,
        builder: (context) {
          final l10n = context.l10n;
          final form = GlobalKey<FormState>();
          DateTime? result;
          void accept() {
            if (form.currentState?.validate() != true) return;
            form.currentState!.save();
            Navigator.of(context).pop(result);
          }

          return AlertDialog(
            title: PopupHeading(
              title: title,
              onClose: () => Navigator.of(context).pop(),
            ),
            content: SingleChildScrollView(
              child: Form(
                key: form,
                child: InputDatePickerFormField(
                  initialDate: current,
                  firstDate: from
                      ? DateTime(1900)
                      : _createdFrom ?? DateTime(1900),
                  lastDate: from
                      ? _createdTo ?? DateTime(2100)
                      : DateTime(2100),
                  fieldLabelText: title,
                  onDateSaved: (date) => result = date,
                ),
              ),
            ),
            actionsPadding: EdgeInsets.zero,
            actions: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ActionFooter(
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.orgCancel),
                      ),
                      FilledButton(
                        onPressed: accept,
                        child: Text(l10n.orgApplyFilter),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      );
    } finally {
      _datePicking = false;
    }
    if (!mounted || selected == null || companyId != _companyId) return;
    if (from) {
      _createdFrom = selected;
    } else {
      _createdTo = selected;
    }
    _filter();
  }
}

class PermissionsPage extends StatelessWidget {
  const PermissionsPage({super.key, required this.controller});

  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final shared = l10n.orgReadPermissions;
    final descriptions = {
      'admin': l10n.orgAdminPermissions,
      'manager': l10n.orgManagerPermissions,
      'employee': shared,
      'viewer': shared,
    };
    return _OrganizationPage(
      title: l10n.orgPermissions,
      children: [
        _CurrentMembership(controller: controller),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            children: [
              for (final (index, role) in _roles.indexed) ...[
                if (index > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              ui(organizationRoleLabel(context, role)),
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          if (controller.role == role)
                            _StatusLabel(l10n.orgYourRole),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(descriptions[role]!),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _OrganizationPage extends StatelessWidget {
  const _OrganizationPage({
    required this.title,
    required this.children,
    this.action,
  });

  final String title;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final heading = Semantics(
          header: true,
          child: Text(ui(title), style: theme.textTheme.headlineMedium),
        );
        return SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 32 : 16),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide &&
                      action != null &&
                      MediaQuery.textScalerOf(context).scale(16) <= 20)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: heading),
                        const SizedBox(width: 16),
                        action!,
                      ],
                    )
                  else ...[
                    heading,
                    if (action != null) ...[
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: action,
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  ...children,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }
}

class _CurrentMembership extends StatelessWidget {
  const _CurrentMembership({required this.controller, this.showAccess = false});

  final WorkspaceController controller;
  final bool showAccess;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final employee = controller.currentEmployee;
    return _Panel(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Wrap(
          spacing: 40,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RecordValue(label: l10n.orgEmployeeName, value: employee.name),
            RecordValue(
              label: l10n.orgWorkEmail,
              value: employee.email,
              identifier: true,
              selectable: true,
            ),
            RecordValue(
              label: l10n.orgYourRole,
              value: organizationRoleLabel(context, employee.role),
            ),
            if (showAccess)
              _StatusLabel(
                employee.active ? l10n.orgActive : l10n.orgInactive,
                muted: !employee.active,
              ),
          ],
        ),
      ),
    );
  }
}

class _RosterHeader extends StatelessWidget {
  const _RosterHeader();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: DefaultTextStyle(
          style: theme.textTheme.labelLarge!,
          child: Row(
            children: [
              Expanded(flex: 4, child: Text(l10n.orgEmployeeName)),
              Expanded(flex: 2, child: Text(l10n.orgRole)),
              Expanded(flex: 2, child: Text(l10n.orgAccess)),
              const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}

class _RosterRow extends StatelessWidget {
  const _RosterRow({
    required this.employee,
    required this.columns,
    required this.onEdit,
  });

  final Employee employee;
  final bool columns;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final identity = Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(employee.name, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            employee.email,
            textDirection: TextDirection.ltr,
            textAlign: Directionality.of(context) == TextDirection.rtl
                ? TextAlign.right
                : TextAlign.left,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    final role = Text(ui(organizationRoleLabel(context, employee.role)));
    final status = _StatusLabel(
      employee.active ? l10n.orgActive : l10n.orgInactive,
      muted: !employee.active,
    );
    final action = onEdit == null
        ? const SizedBox(width: 48)
        : CompactIconAction(
            onPressed: onEdit,
            icon: Icons.edit_outlined,
            tooltip: l10n.orgEditEmployeeNamed(employee.name),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: columns
          ? Row(
              children: [
                Expanded(flex: 4, child: identity),
                Expanded(flex: 2, child: role),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: status,
                  ),
                ),
                action,
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      identity,
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 4,
                        children: [role, status],
                      ),
                    ],
                  ),
                ),
                if (onEdit != null) action,
              ],
            ),
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel(this.label, {this.muted = false});

  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: muted ? const Color(0xfffbe7e2) : colors.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          ui(label),
          style: theme.textTheme.labelMedium?.copyWith(
            color: muted ? const Color(0xff812d23) : colors.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class _CompanyForm extends StatefulWidget {
  const _CompanyForm({required this.controller, this.company});

  final WorkspaceController controller;
  final Company? company;

  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm>
    with _OrganizationForm<_CompanyForm> {
  @override
  WorkspaceController get controller => widget.controller;

  late Company? _company = widget.company;
  late String _id;
  late final _name = TextEditingController(text: widget.company?.name);
  late final _code = TextEditingController(text: widget.company?.code);

  @override
  void initState() {
    super.initState();
    // Allocate the create ID when the form opens and reuse it for every retry.
    _id = widget.company?.id ?? controller.newId();
    _restoreDraft('company', widget.company?.id, (draft) {
      if (widget.company == null) _id = draft.id;
      if (draft.values['name'] case final String name) _name.text = name;
      if (draft.values['code'] case final String code) _code.text = code;
      return draft.version != widget.company?.version;
    });
  }

  @override
  FormDraft get _snapshot => FormDraft(
    id: _id,
    version: _staleDraftVersion ?? _company?.version,
    values: {'name': _name.text, 'code': _code.text},
  );

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final code = _code.text.trim();
    final company = _company;
    await run(() async {
      if (company == null) {
        await controller.createCompany(id: _id, name: name, code: code);
      } else {
        await controller.updateCompany(
          id: company.id,
          version: company.version,
          name: name,
          code: code,
        );
      }
      await _clearDraft();
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  Future<void> _review() => run(() async {
    await controller.refresh();
    if (!mounted) return;
    checkWorkspace();
    if (controller.loadError case final error?) throw error;
    final latest = controller.company;
    setState(() {
      _company = latest;
      reviewed = true;
      _canReview = false;
      _staleDraftVersion = null;
    });
    _stageDraft();
  });

  @override
  bool get dirty =>
      _name.text != (widget.company?.name ?? '') ||
      _code.text != (widget.company?.code ?? '');

  @override
  List<Widget> get savedValues {
    final l10n = context.l10n;
    return [
      RecordValue(label: l10n.orgCompanyName, value: _company!.name),
      RecordValue(
        label: l10n.orgCompanyCode,
        value: _company!.code,
        identifier: true,
        selectable: true,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final creating = widget.company == null;
    return dialog(
      title: creating ? l10n.orgAddCompany : l10n.orgEditCompany,
      submitLabel: creating ? l10n.orgAddCompany : l10n.orgSave,
      save: _save,
      refresh: creating ? null : _review,
      fields: [
        TextFormField(
          key: _nameField,
          focusNode: _nameFocus,
          controller: _name,
          enabled: _editable,
          onChanged: (_) => _stageDraft(),
          autofocus: true,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: l10n.orgCompanyName),
          validator: (value) => _required(context, value),
        ),
        const SizedBox(height: 16),
        TextFormField(
          key: _secondField,
          focusNode: _secondFieldFocus,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          controller: _code,
          enabled: _editable,
          onChanged: (_) => _stageDraft(),
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: l10n.orgCompanyCode),
          validator: (value) => _required(context, value),
          onFieldSubmitted: (_) => submit(_save),
        ),
      ],
    );
  }
}

class _EmployeeForm extends StatefulWidget {
  const _EmployeeForm({required this.controller, this.employee});

  final WorkspaceController controller;
  final Employee? employee;

  @override
  State<_EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<_EmployeeForm>
    with _OrganizationForm<_EmployeeForm> {
  @override
  WorkspaceController get controller => widget.controller;

  late Employee? _employee = widget.employee;
  late String _id;
  late final _name = TextEditingController(text: widget.employee?.name);
  late final _email = TextEditingController(text: widget.employee?.email);
  late String _role = widget.employee?.role ?? 'employee';
  late bool _active = widget.employee?.active ?? true;

  @override
  void initState() {
    super.initState();
    _id = widget.employee?.id ?? controller.newId();
    _restoreDraft('employee', widget.employee?.id, (draft) {
      if (widget.employee == null) {
        _id = draft.id;
        if (draft.values['email'] case final String email) _email.text = email;
      }
      if (draft.values['name'] case final String name) _name.text = name;
      if (draft.values['role'] case final String role
          when _roles.contains(role)) {
        _role = role;
      }
      if (draft.values['active'] case final bool active) _active = active;
      return draft.version != widget.employee?.version;
    });
  }

  @override
  FormDraft get _snapshot => FormDraft(
    id: _id,
    version: _staleDraftVersion ?? _employee?.version,
    values: {
      'name': _name.text,
      if (widget.employee == null) 'email': _email.text,
      'role': _role,
      'active': _active,
    },
  );

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<bool> _confirm(List<String> changes, String name) async =>
      await showWorkspaceDialog<bool>(
        useRootNavigator: false,
        context: context,
        builder: (context) {
          final l10n = context.l10n;
          return AlertDialog(
            title: PopupHeading(
              title: l10n.orgConfirmAccess,
              onClose: () => Navigator.of(context).pop(false),
            ),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RecordValue(label: l10n.orgEmployeeName, value: name),
                  const SizedBox(height: 12),
                  RecordValue(label: l10n.orgCompanyName, value: companyName),
                  const SizedBox(height: 16),
                  for (final change in changes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(change),
                    ),
                ],
              ),
            ),
            actionsPadding: EdgeInsets.zero,
            actions: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ActionFooter(
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(l10n.orgCancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        child: Text(l10n.orgApply),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ) ??
      false;

  Future<void> _save() async {
    final l10n = context.l10n;
    final name = _name.text.trim();
    final employee = _employee;
    if (employee != null) {
      final changes = [
        if (_role != employee.role)
          l10n.orgRoleChange(
            organizationRoleLabel(context, employee.role),
            organizationRoleLabel(context, _role),
          ),
        if (_active != employee.active)
          _active ? l10n.orgRestoreAccess : l10n.orgRemoveAccess,
      ];
      if (changes.isNotEmpty && !await _confirm(changes, employee.name)) return;
      if (!mounted) return;
    }
    await run(() async {
      if (employee == null) {
        await controller.createEmployee(
          id: _id,
          name: name,
          email: _email.text.trim(),
          role: _role,
        );
      } else {
        await controller.updateEmployee(
          id: employee.id,
          version: employee.version,
          name: name,
          role: _role,
          active: _active,
        );
      }
      await _clearDraft();
      if (mounted) {
        Navigator.of(
          context,
        ).pop(employee == null ? l10n.orgEmployeeAdded : l10n.orgEmployeeSaved);
      }
    });
  }

  Future<void> _review() => run(() async {
    await controller.refresh();
    if (!mounted) return;
    checkWorkspace();
    if (controller.loadError case final error?) throw error;
    final latest = await controller.loadEmployeeRecord(_id);
    if (!mounted) return;
    checkWorkspace();
    if (latest == null) throw const _RecordUnavailable();
    setState(() {
      _employee = latest;
      reviewed = true;
      _canReview = false;
      _staleDraftVersion = null;
    });
    _stageDraft();
  });

  @override
  bool get dirty =>
      _name.text != (widget.employee?.name ?? '') ||
      _email.text != (widget.employee?.email ?? '') ||
      _role != (widget.employee?.role ?? 'employee') ||
      _active != (widget.employee?.active ?? true);

  @override
  List<Widget> get savedValues {
    final l10n = context.l10n;
    final employee = _employee!;
    return [
      RecordValue(label: l10n.orgEmployeeName, value: employee.name),
      RecordValue(
        label: l10n.orgRole,
        value: organizationRoleLabel(context, employee.role),
      ),
      RecordValue(
        label: l10n.orgAccess,
        value: employee.active ? l10n.orgActive : l10n.orgInactive,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final creating = widget.employee == null;
    return dialog(
      title: creating ? l10n.orgAddEmployee : l10n.orgEditEmployee,
      submitLabel: creating ? l10n.orgAddEmployee : l10n.orgSave,
      save: _save,
      refresh: creating ? null : _review,
      fields: [
        RecordValue(label: l10n.orgCompanyName, value: companyName),
        const SizedBox(height: 16),
        TextFormField(
          key: _nameField,
          focusNode: _nameFocus,
          controller: _name,
          enabled: _editable,
          onChanged: (_) => _stageDraft(),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: l10n.orgFullName),
          validator: (value) => _required(context, value),
        ),
        const SizedBox(height: 16),
        if (creating)
          TextFormField(
            key: _secondField,
            focusNode: _secondFieldFocus,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            controller: _email,
            enabled: _editable,
            onChanged: (_) => _stageDraft(),
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.orgWorkEmail,
              helperText: l10n.orgEmailHint,
              helperMaxLines: 2,
            ),
            validator: (value) {
              final missing = _required(context, value);
              if (missing != null) return missing;
              return RegExp(r'^[^\s@]+@[^\s@]+$').hasMatch(value!.trim())
                  ? null
                  : l10n.orgEmailInvalid;
            },
          )
        else
          RecordValue(
            label: l10n.orgWorkEmail,
            value: _email.text,
            identifier: true,
            selectable: true,
          ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey(_draftRestored),
          initialValue: _role,
          barrierDismissible: false,
          isExpanded: true,
          isDense: false,
          itemHeight: null,
          decoration: InputDecoration(labelText: l10n.orgRole),
          items: [
            popupCloseMenuItem<String>(),
            for (final role in _roles)
              DropdownMenuItem(
                value: role,
                child: Text(ui(organizationRoleLabel(context, role))),
              ),
          ],
          onChanged: !_editable
              ? null
              : (role) {
                  if (role == null) return;
                  setState(() => _role = role);
                  _stageDraft();
                },
        ),
        if (!creating) ...[
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.orgCompanyAccess),
            subtitle: Text(_active ? l10n.orgActive : l10n.orgInactive),
            value: _active,
            onChanged: !_editable
                ? null
                : (active) {
                    setState(() => _active = active);
                    _stageDraft();
                  },
          ),
        ],
      ],
    );
  }
}

class _RecordUnavailable implements Exception {
  const _RecordUnavailable();
}

class _WorkspaceChanged implements Exception {
  const _WorkspaceChanged();
}

enum _CloseChoice { discard, keepDraft }

mixin _OrganizationForm<T extends StatefulWidget> on State<T> {
  WorkspaceController get controller;

  final _form = GlobalKey<FormState>();
  late final String _companyId;
  late final String companyName;
  bool busy = false;
  String? _error;
  bool reviewed = false;
  List<Widget> get savedValues;
  bool get dirty;

  final _nameField = GlobalKey<FormFieldState<String>>();
  final _nameFocus = FocusNode();
  final _secondFieldFocus = FocusNode();
  final _secondField = GlobalKey<FormFieldState<String>>();
  String? _guideStep() {
    final employee = widget is _EmployeeForm;
    final labels = context.l10n;
    if (_nameField.currentState?.isValid == false) {
      final name = employee ? labels.orgFullName : labels.orgCompanyName;
      return bi('Enter $name.', 'أدخل $name.');
    }
    if (_secondField.currentState?.isValid == false) {
      return employee
          ? labels.orgEmailInvalid
          : bi('Enter the company code.', 'أدخل رمز الشركة.');
    }
    return null;
  }

  bool _closing = false;
  bool _submitting = false;
  bool _canReview = false;
  bool _restoringDraft = false;
  bool _draftRestored = false;
  int? _staleDraftVersion;
  FormDraftAutosave? _draftAutosave;
  Timer? _draftTimer;
  FormDraft? _pendingDraft;

  FormDraft get _snapshot;
  bool get _editable => !busy && !_restoringDraft;

  void _restoreDraft(
    String entity,
    String? recordId,
    bool Function(FormDraft) apply,
  ) {
    final userId = controller.repository.userId;
    if (userId == null) return;
    _restoringDraft = true;
    final autosave = FormDraftAutosave(
      FormDraftKey(
        userId: userId,
        companyId: _companyId,
        entity: entity,
        recordId: recordId,
      ),
    );
    _draftAutosave = autosave;
    autosave.addListener(_draftStatusChanged);
    unawaited(() async {
      final draft = await autosave.restore();
      if (!mounted) return;
      setState(() {
        _restoringDraft = false;
        if (draft == null) return;
        _draftRestored = true;
        if (apply(draft)) {
          _staleDraftVersion = draft.version;
          _canReview = true;
          _error = context.l10n.conflict;
        }
      });
    }());
  }

  void _draftStatusChanged() {
    if (mounted) setState(() {});
  }

  void _stageDraft() {
    if (_draftAutosave == null || _restoringDraft) return;
    _pendingDraft = dirty ? _snapshot : null;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 250), _flushPendingDraft);
  }

  void _flushPendingDraft() {
    if (_draftTimer == null) return;
    _draftTimer?.cancel();
    _draftTimer = null;
    final autosave = _draftAutosave!;
    final snapshot = _pendingDraft;
    _pendingDraft = null;
    if (snapshot == null) {
      unawaited(autosave.clear());
    } else {
      autosave.stage(snapshot);
    }
  }

  Future<bool> _clearDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    _pendingDraft = null;
    return await _draftAutosave?.clear() ?? true;
  }

  @override
  void dispose() {
    _draftAutosave?.removeListener(_draftStatusChanged);
    _flushPendingDraft();
    _draftAutosave?.dispose();
    _nameFocus.dispose();
    _secondFieldFocus.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (busy || _closing) return;
    if (!dirty) {
      Navigator.of(context).pop();
      return;
    }
    _closing = true;
    final l10n = context.l10n;
    final choice = await showWorkspaceDialog<_CloseChoice>(
      useRootNavigator: false,
      context: context,
      builder: (context) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: PopupHeading(
          title: l10n.orgDiscardTitle,
          onClose: () => Navigator.of(context).pop(),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ActionFooter(
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.orgContinueEditing),
                  ),
                  if (_draftAutosave != null)
                    FilledButton(
                      onPressed: () =>
                          Navigator.of(context).pop(_CloseChoice.keepDraft),
                      child: Text(l10n.orgKeepLocalDraft),
                    ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: () =>
                        Navigator.of(context).pop(_CloseChoice.discard),
                    child: Text(l10n.orgDiscard),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == _CloseChoice.keepDraft) {
      final autosave = _draftAutosave!;
      _flushPendingDraft();
      autosave.stage(_snapshot);
      final saved = await autosave.flush();
      _closing = false;
      if (!mounted) return;
      if (saved) {
        Navigator.of(context).pop();
      } else {
        showFeedback(context, l10n.orgLocalDraftUnavailable, error: true);
      }
      return;
    }
    if (choice == _CloseChoice.discard) {
      final cleared = await _clearDraft();
      if (mounted) {
        if (cleared) {
          Navigator.of(context).pop();
        } else {
          showFeedback(
            context,
            context.l10n.orgLocalDraftUnavailable,
            error: true,
          );
        }
      }
    }
    _closing = false;
  }

  @override
  void initState() {
    super.initState();
    _companyId = controller.company.id;
    companyName = controller.company.name;
  }

  void checkWorkspace() {
    if (!controller.hasCompany ||
        controller.company.id != _companyId ||
        !controller.canAdmin) {
      throw const _WorkspaceChanged();
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      _error = null;
    });
    try {
      checkWorkspace();
      await work();
    } catch (error) {
      if (!mounted) return;
      final l10n = context.l10n;
      setState(() {
        if (error is PostgrestException &&
            (error.code == 'P0001' || error.code == '40001')) {
          _canReview = true;
        }
        _error = switch (error) {
          _WorkspaceChanged() => l10n.orgWorkspaceChanged,
          _RecordUnavailable() => l10n.orgRecordUnavailable,
          _ => context.errorText(error),
        };
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit(Future<void> Function() save) async {
    if (!_editable || _submitting || _closing || _canReview && _error != null) {
      return;
    }
    final errors = _form.currentState!.validateGranularly();
    if (errors.isEmpty) {
      _submitting = true;
      try {
        await save();
      } finally {
        _submitting = false;
      }
    } else {
      final name = _nameField.currentState!;
      final target = errors.contains(name) ? name : errors.first;
      final focus = target == name ? _nameFocus : _secondFieldFocus;
      focus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (target.mounted) Scrollable.ensureVisible(target.context);
      });
    }
  }

  Widget dialog({
    required String title,
    required String submitLabel,
    required Future<void> Function() save,
    required List<Widget> fields,
    Future<void> Function()? refresh,
  }) {
    final l10n = context.l10n;
    final content = Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...fields,
          if (_draftAutosave case final autosave?)
            if (switch (autosave.value) {
                  FormDraftStatus.restored => l10n.orgLocalDraftRestored,
                  FormDraftStatus.saved => l10n.orgLocalDraftSaved,
                  FormDraftStatus.unavailable => l10n.orgLocalDraftUnavailable,
                  _ => null,
                }
                case final draftMessage?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(liveRegion: true, child: Text(draftMessage)),
              ),
          if (reviewed) ...[
            const SizedBox(height: 16),
            const Divider(),
            Semantics(
              liveRegion: true,
              header: true,
              child: Text(
                l10n.orgCurrentValues,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final field in savedValues) ...[
              const SizedBox(height: 8),
              field,
            ],
            const SizedBox(height: 8),
            Text(l10n.orgReviewDraft),
          ],
          if (_error case final message?) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                ui(message),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            if (_canReview && refresh != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: busy ? null : refresh,
                  child: Text(l10n.orgReview),
                ),
              ),
          ],
          if (busy) ...[
            const SizedBox(height: 16),
            Semantics(liveRegion: true, child: Text(l10n.orgSaving)),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
    final actions = [
      TextButton(onPressed: busy ? null : _close, child: Text(l10n.orgCancel)),
      FilledButton(
        onPressed: !_editable || (_canReview && refresh != null)
            ? null
            : () => submit(save),
        child: Text(
          ui(_error == l10n.networkFailure ? l10n.orgRetry : submitLabel),
        ),
      ),
    ];
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: MediaQuery.sizeOf(context).width < 600
            ? Dialog.fullscreen(
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: PopupHeading(
                          title: title,
                          guideStep: _guideStep,
                          onClose: busy ? null : _close,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [content],
                        ),
                      ),
                      ActionFooter(actions: actions),
                    ],
                  ),
                ),
              )
            : AlertDialog(
                title: PopupHeading(
                  title: title,
                  guideStep: _guideStep,
                  onClose: busy ? null : _close,
                ),
                content: SingleChildScrollView(
                  child: SizedBox(width: 440, child: content),
                ),
                actionsPadding: EdgeInsets.zero,
                actions: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [ActionFooter(actions: actions)],
                  ),
                ],
              ),
      ),
    );
  }
}
