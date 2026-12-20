part of 'shell.dart';

extension _WorkspaceHeader on _WorkspaceShellState {
  Widget _workspaceHeader(BuildContext context, {Widget? refreshButton}) {
    final controller = widget.controller;
    final showCompany =
        controller.multipleCompanies ||
        controller.company.name != context.l10n.appName;
    final title = widget.address == null
        ? ui(_label(context, _activeSection))
        : contractPageLabel(context, widget.address!.page);
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey('workspace-header'),
      color: Colors.white,
      shape: const Border(bottom: BorderSide(color: hairline)),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Use the space left by the docked assistant and scaled type.
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final width = constraints.maxWidth;
            final room = width / (scale < 1 ? 1 : scale);
            final back = _showWorkspaceBack;
            final showWordmark = room >= (back ? 440 : 380);
            final showLanguage = room >= (back ? 580 : 520);
            final showAccountName = room >= 780;
            final inlineTitle = room >= (back ? 790 : 720);
            final gap = room >= 780 ? 16.0 : 8.0;
            final edge = room >= 1024
                ? 24.0
                : room >= 600
                ? 16.0
                : 12.0;
            final home = BrandHomeButton(
              onPressed: _goHome,
              compact: !showWordmark,
            );
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: edge, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Physical anchors stay put when switching the app language.
                  Row(
                    textDirection: TextDirection.ltr,
                    children: [
                      if (back) ...[
                        _workspaceBackButton(),
                        const SizedBox(width: 8),
                      ],
                      if (inlineTitle) ...[
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: 178 * scale),
                          child: home,
                        ),
                        SizedBox(width: gap),
                        const _ToolbarDivider(),
                        SizedBox(width: gap),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: showCompany
                                ? _headerCompany(context)
                                : Text(
                                    title,
                                    key: const ValueKey('workspace-title'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: mutedInk,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                          ),
                        ),
                      ] else
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: home,
                          ),
                        ),
                      SizedBox(width: gap),
                      _HeaderTools(
                        showGuideLabel: room >= 1040,
                        showLanguage: showLanguage,
                        refresh: refreshButton ?? _refreshButton(context),
                      ),
                      SizedBox(width: gap),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: showAccountName
                              ? (width * .2).clamp(160.0, 260.0)
                              : 48,
                        ),
                        child: _AccountMenu(
                          key: ValueKey((
                            controller.company.id,
                            controller.role,
                          )),
                          name: controller.currentEmployee.name,
                          role: organizationRoleLabel(context, controller.role),
                          compact: !showAccountName,
                          showLanguage: !showLanguage,
                          openSettings: _openSettings,
                          signOut: widget.onSignOut,
                        ),
                      ),
                    ],
                  ),
                  if (!inlineTitle && showCompany) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _headerCompany(context),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _headerCompany(BuildContext context) {
    final controller = widget.controller;
    final name = Text(
      controller.company.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleSmall,
    );
    if (!controller.multipleCompanies) return name;
    return Tooltip(
      message: context.l10n.shSwitchCompany,
      child: OutlinedButton.icon(
        onPressed: _openCompanyPicker,
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.expand_more, size: 18),
        label: name,
      ),
    );
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 22,
    child: VerticalDivider(width: 1, thickness: 1, color: hairline),
  );
}

/// A single outlined group keeps utility actions distinct from the account.
class _HeaderTools extends StatelessWidget {
  const _HeaderTools({
    required this.showGuideLabel,
    required this.showLanguage,
    required this.refresh,
  });
  final bool showGuideLabel, showLanguage;
  final Widget refresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = WidgetStateProperty.resolveWith<BorderSide>(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(color: financeOliveDark, width: 2)
          : BorderSide.none,
    );
    final style = ButtonStyle(
      side: border,
      minimumSize: const WidgetStatePropertyAll(Size.square(48)),
      foregroundColor: const WidgetStatePropertyAll(financeOliveDark),
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xffc8d2c1)),
        borderRadius: BorderRadius.circular(11),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: style.merge(theme.iconButtonTheme.style),
        ),
        child: OutlinedButtonTheme(
          data: OutlinedButtonThemeData(
            style: style
                .merge(theme.outlinedButtonTheme.style)
                .copyWith(
                  textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                ),
          ),
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisSize: MainAxisSize.min,
            children: [
              GuideButton(showLabel: showGuideLabel),
              const _ToolbarDivider(),
              refresh,
              if (showLanguage) ...[
                const _ToolbarDivider(),
                const LanguageButton(),
              ],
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
    required this.compact,
    required this.showLanguage,
    required this.role,
    required this.openSettings,
    required this.signOut,
  });
  final String name, role;
  final bool compact, showLanguage;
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
        option(
          'account-settings',
          context.l10n.shSettings,
          Icons.settings_outlined,
          widget.openSettings,
          first: true,
        ),
        option(
          'account-tutorials',
          bi('Video help', 'دليل الفيديو'),
          Icons.video_library_outlined,
          () => openTutorials(context),
        ),
        if (widget.showLanguage)
          SizedBox(
            width: menuWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              child: LanguageButton(onChanged: _menu.close),
            ),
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
            minimumSize: const Size.square(48),
            backgroundColor: menu.isOpen ? financeSelection : financeSoft,
            padding: widget.compact
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
              if (!widget.compact) ...[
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
            ],
          ),
        ),
      ),
    );
  }
}
