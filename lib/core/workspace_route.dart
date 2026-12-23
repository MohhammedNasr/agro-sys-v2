import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'workspace.dart';
import 'help_links.dart';
import 'page_links.dart';

enum WorkspaceSection {
  overview('/'),
  finance('/finance'),
  settings('/settings'),
  contracts('/settings/contracts'),
  company('/settings/company'),
  employees('/settings/employees'),
  permissions('/settings/permissions'),
  workforce('/settings/site-workers', 'wf_people', 'العاملون بالموقع'),
  housing('/settings/housing', 'wf_homes', 'الكرفانات والسكن'),
  residents('/settings/housing/stays', 'wf_residents', 'سجل التسكين'),
  matches('/settings/housing/matching', 'wf_unmatched', 'مطابقة كشف التسكين'),
  attendance('/attendance', 'sheet', 'الحضور اليومي'),
  attendanceHistory('/attendance/history', 'wf_days', 'سجل الحضور'),
  devices('/settings/attendance-devices', 'wf_devices', 'أجهزة الحضور');

  const WorkspaceSection(this.path, [this.relation, this.registerTitle]);
  final String path;
  final String? relation, registerTitle;
  bool get managerOnly =>
      this == overview || this == finance || relation != null;
  bool canOpen(WorkspaceController controller) =>
      !managerOnly || controller.canManage;
  WorkspaceSection? get parent => switch (this) {
    overview || settings || attendance || finance => null,
    attendanceHistory => attendance,
    residents || matches => housing,
    _ => settings,
  };
  static WorkspaceSection? parse(Uri uri) => PageLinks.task(uri.path)
      ? overview
      : values
            .where((section) => section.path == canonical(uri).path)
            .firstOrNull;

  static Uri canonical(Uri uri) => uri.path == '/setup-and-maintenance'
      ? uri.replace(path: settings.path)
      : uri;
}

enum ContractPage {
  details,
  goals,
  history,
  installation,
  followups,
  summary,
  handover,
  matrix,
}

class ContractAddress {
  const ContractAddress(this.company, this.contract, this.page);
  final String company, contract;
  final ContractPage page;
  Uri get uri => Uri(
    pathSegments: ['', 'companies', company, 'contracts', contract, page.name],
  );
  ContractAddress at(ContractPage destination) =>
      ContractAddress(company, contract, destination);

  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static ContractAddress? parse(Uri uri) {
    final s = uri.pathSegments;
    if (s.length != 5 ||
        s[0] != 'companies' ||
        s[2] != 'contracts' ||
        !_uuid.hasMatch(s[1]) ||
        !_uuid.hasMatch(s[3])) {
      return null;
    }
    final page = ContractPage.values.where((p) => p.name == s[4]).firstOrNull;
    return page == null ? null : ContractAddress(s[1], s[3], page);
  }
}

class WorkspaceRouteParser extends RouteInformationParser<Uri> {
  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) =>
      SynchronousFuture(
        HelpLinks.matches(routeInformation.uri.path)
            ? HelpLinks.route(HelpLinks.category(routeInformation.uri))
            : WorkspaceSection.canonical(
                PageLinks.canonical(routeInformation.uri),
              ),
      );
  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// Nested navigators keep their initial route builder. Expose address changes
/// through an inherited dependency without destroying the underlying forms.
class WorkspaceLocation extends InheritedWidget {
  const WorkspaceLocation({
    super.key,
    required this.location,
    required super.child,
  });
  final Uri location;
  static Uri? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceLocation>()?.location;
  @override
  bool updateShouldNotify(WorkspaceLocation oldWidget) =>
      oldWidget.location != location;
}

class WorkspaceRouter extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  WorkspaceRouter(this.screen, {required this.helpBuilder});
  final Widget Function(Uri location, String query) helpBuilder;
  static const _helpKey = ValueKey('workspace-help');
  // Keep the original screen and its open forms mounted beneath the guide.
  Uri _workspace = Uri(path: '/');
  bool _ready = false;
  String _search = '';
  bool get _inHelp => HelpLinks.matches(currentConfiguration.path);

  void setWorkspaceReady(bool ready) {
    if (_ready == ready) return;
    _ready = ready;
    if (_inHelp) notifyListeners();
  }

  void openHelp(String query) {
    // The search may contain private employee or customer details.
    _search = query;
    go(HelpLinks.route());
  }

  final Widget Function(Uri location, ValueChanged<Uri> go) screen;
  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  @override
  Uri currentConfiguration = Uri(path: '/');

  void go(Uri location) {
    if (location == currentConfiguration) return;
    if (!HelpLinks.matches(location.path)) {
      _workspace = location;
      _search = '';
    }
    currentConfiguration = location;
    notifyListeners();
  }

  @override
  Future<void> setNewRoutePath(Uri configuration) {
    if (configuration != currentConfiguration) {
      // On browser back, dismiss a compact video before changing category.
      // Returning from Help keeps the originating workspace dialog intact.
      if (_inHelp && HelpLinks.matches(configuration.path)) {
        navigatorKey.currentState?.popUntil(
          (r) => r.settings.name == '/help' || r.isFirst,
        );
      } else if (!HelpLinks.matches(configuration.path) &&
          configuration != _workspace) {
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
      go(configuration);
    }
    return SynchronousFuture(null);
  }

  @override
  Future<bool> popRoute() async {
    if (await super.popRoute()) return true;
    if (currentConfiguration.pathSegments.isEmpty) return false;
    go(Uri(path: '/'));
    return true;
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [
      MaterialPage<void>(
        key: const ValueKey('workspace-session'),
        child: WorkspaceLocation(
          location: _workspace,
          child: screen(_workspace, go),
        ),
      ),
      if (_ready && _inHelp)
        MaterialPage<void>(
          key: _helpKey,
          name: '/help',
          child: helpBuilder(currentConfiguration, _search),
        ),
    ],
    onDidRemovePage: (page) {
      if (page.key == _helpKey && _inHelp && _ready) go(_workspace);
    },
  );
}
