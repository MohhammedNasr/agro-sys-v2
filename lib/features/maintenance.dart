part of 'shell.dart';

String get _maintenanceTitle => bi('Setup and Maintenance', 'الإعداد والصيانة');

extension _Maintenance on _WorkspaceShellState {
  Widget _maintenancePage(BuildContext context, List<HomeTask> finance) {
    final controller = widget.controller;
    if (!controller.canAdmin) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    HomeTask link(WorkspaceSection section) => (
      label: ui(_label(context, section)),
      icon: _icon(section),
      open: () {
        if (!controller.canAdmin) return;
        _navigators[section]?.currentState?.popUntil((route) => route.isFirst);
        _select(
          section,
          source: WorkspaceSection.maintenance,
          siteId: _registerLocations[section]?.queryParameters['site'],
        );
      },
    );
    final sections = {
      bi('Company and access', 'الشركة والصلاحيات'): [
        link(WorkspaceSection.company),
        link(WorkspaceSection.employees),
        link(WorkspaceSection.permissions),
      ],
      bi('Financial setup', 'الإعداد المالي'): finance,
      bi('Site operations', 'إدارة الموقع'): [
        link(WorkspaceSection.workforce),
        link(WorkspaceSection.housing),
        link(WorkspaceSection.devices),
      ],
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1160),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: financeSoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: financeSelection),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            _maintenanceTitle,
                            key: const ValueKey('maintenance-title'),
                            style: text.headlineMedium?.copyWith(
                              color: financeOliveDark,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          controller.company.name,
                          style: text.bodyLarge?.copyWith(color: mutedInk),
                        ),
                      ],
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: Text(bi('Back to Home', 'العودة إلى الرئيسية')),
                      onPressed: () => _select(WorkspaceSection.overview),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (context, bounds) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final columns = ((bounds.maxWidth + 18) / (300 * scale + 18))
                    .floor()
                    .clamp(1, 3);
                final width = (bounds.maxWidth - (columns - 1) * 18) / columns;
                return Wrap(
                  spacing: 18,
                  runSpacing: 20,
                  children: [
                    for (final section in sections.entries)
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                section.key,
                                style: text.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            for (final task in section.value) ...[
                              const SizedBox(height: 10),
                              WorkspaceOption(
                                label: task.label,
                                icon: task.icon,
                                onPressed: task.open,
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
