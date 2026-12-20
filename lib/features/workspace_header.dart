part of 'shell.dart';

extension _WorkspaceHeader on _WorkspaceShellState {
  Widget _workspaceHeader(
    BuildContext context,
    double width,
    bool wide, {
    ContractRecord? record,
    Widget? refreshButton,
  }) {
    final c = widget.controller;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final compact = width < (_showWorkspaceBack ? 960 : 835) * scale;
    final showCompany =
        c.multipleCompanies || c.company.name != context.l10n.appName;
    final secondRow = compact && (showCompany || width < 510 * scale);
    final moveLanguage = compact && width < 410 * scale;
    final language = LanguageButton(compact: compact, separateLabel: true);
    final menu = wide
        ? _sidebarButton()
        : IconButton.outlined(
            focusNode: _menuFocus,
            tooltip: context.l10n.shMenu,
            onPressed: () => _openDrawer(record),
            icon: const Icon(Icons.menu_rounded),
          );
    final account = _AccountMenu(
      key: ValueKey((c.company.id, c.role)),
      name: c.currentEmployee.name,
      role: organizationRoleLabel(context, c.role),
      openMaintenance: c.canAdmin
          ? () => _select(WorkspaceSection.maintenance)
          : null,
      openSettings: () => _select(WorkspaceSection.settings),
      signOut: widget.onSignOut,
    );
    return Material(
      color: Colors.white,
      shape: const Border(bottom: BorderSide(color: hairline)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 16 : 8,
            vertical: compact ? 5 : 10,
          ),
          child: Column(
            children: [
              // The account stays in the upper-right corner in both languages.
              // Each control keeps its own locale's reading direction.
              Row(
                textDirection: TextDirection.ltr,
                children: [
                  menu,
                  if (_showWorkspaceBack) ...[
                    SizedBox(width: compact ? 4 : 10),
                    _workspaceBackButton(),
                  ],
                  SizedBox(width: compact ? 3 : 8),
                  BrandHomeButton(onPressed: _goHome, compact: compact),
                  if (!compact) ...[
                    const SizedBox(width: 16),
                    const SizedBox(
                      height: 24,
                      child: VerticalDivider(width: 1),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: showCompany
                          ? _companyName(context)
                          : Text(
                              widget.address != null
                                  ? context.l10n.ctrFile
                                  : switch (_activeSection) {
                                      WorkspaceSection.maintenance => bi(
                                        'Administration',
                                        'إدارة النظام',
                                      ),
                                      WorkspaceSection.settings => bi(
                                        'Workspace',
                                        'مساحة العمل',
                                      ),
                                      _ => ui(_label(context, _activeSection)),
                                    },
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(color: mutedInk),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  if (!secondRow) GuideButton(showLabel: width >= 1320 * scale),
                  if (!compact) const SizedBox(width: 8),
                  if (!secondRow) refreshButton ?? _refreshButton(context),
                  SizedBox(width: compact ? 0 : 6),
                  if (!moveLanguage) language,
                  SizedBox(width: compact ? 6 : 14),
                  if (compact)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: account,
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width * .23),
                      child: account,
                    ),
                ],
              ),
              if (secondRow)
                if (moveLanguage) ...[
                  if (showCompany) _companyName(context),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      const GuideButton(),
                      refreshButton ?? _refreshButton(context),
                      language,
                    ],
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: showCompany
                            ? _companyName(context)
                            : Text(ui(_label(context, _activeSection))),
                      ),
                      const GuideButton(),
                      refreshButton ?? _refreshButton(context),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountMenu extends StatefulWidget {
  const _AccountMenu({
    super.key,
    required this.name,
    required this.role,
    required this.openMaintenance,
    required this.openSettings,
    required this.signOut,
  });
  final String name, role;
  final VoidCallback? openMaintenance;
  final VoidCallback openSettings, signOut;

  @override
  State<_AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<_AccountMenu> {
  final _anchor = FocusNode();
  final _first = FocusNode();
  final _menu = MenuController();

  @override
  void dispose() {
    _anchor.dispose();
    _first.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menuWidth = (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 344.0);
    final name = widget.name.trim().isEmpty ? widget.role : widget.name;
    Widget option(
      String key,
      String label,
      IconData icon,
      VoidCallback action, {
      bool first = false,
    }) => SizedBox(
      width: menuWidth,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: WorkspaceOption(
          key: ValueKey(key),
          focusNode: first ? _first : null,
          label: label,
          icon: icon,
          onPressed: () {
            _menu.close();
            action();
          },
        ),
      ),
    );

    return MenuAnchor(
      controller: _menu,
      childFocusNode: _anchor,
      consumeOutsideTap: true,
      reservedPadding: const EdgeInsets.all(8),
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        side: const WidgetStatePropertyAll(BorderSide(color: hairline)),
        elevation: const WidgetStatePropertyAll(6),
      ),
      onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _menu.isOpen) _first.requestFocus();
      }),
      menuChildren: [
        SizedBox(
          width: menuWidth,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: theme.textTheme.titleMedium),
                Text(
                  widget.role,
                  style: theme.textTheme.bodyMedium?.copyWith(color: mutedInk),
                ),
              ],
            ),
          ),
        ),
        if (widget.openMaintenance case final open?)
          option(
            'account-maintenance',
            _maintenanceTitle,
            Icons.admin_panel_settings_outlined,
            open,
            first: true,
          ),
        option(
          'account-settings',
          context.l10n.shSettings,
          Icons.settings_outlined,
          widget.openSettings,
          first: widget.openMaintenance == null,
        ),
        const Divider(indent: 10, endIndent: 10),
        option(
          'account-sign-out',
          context.l10n.shSignOut,
          Icons.logout_rounded,
          widget.signOut,
        ),
      ],
      builder: (context, menu, _) => Tooltip(
        message: bi('Account menu · $name', 'قائمة الحساب · $name'),
        child: OutlinedButton(
          key: const ValueKey('account-menu'),
          focusNode: _anchor,
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          style: OutlinedButton.styleFrom(
            backgroundColor: menu.isOpen ? financeSelection : financeSoft,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 15,
                backgroundColor: financeOlive,
                child: Icon(
                  Icons.person_outline_rounded,
                  size: 21,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: financeOliveDark,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                menu.isOpen ? Icons.expand_less : Icons.expand_more,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
