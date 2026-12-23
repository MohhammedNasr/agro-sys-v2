import 'package:flutter_web_plugins/url_strategy.dart';

void configureHelpUrls() =>
    setUrlStrategy(_WorkspaceUrls(BrowserPlatformLocation()));

/// Keep previously shared /#/settings/... and contract links usable.
class _WorkspaceUrls extends PathUrlStrategy {
  _WorkspaceUrls(this.location) : super(location);
  final PlatformLocation location;

  @override
  String getPath() {
    final hash = location.hash ?? '';
    if (location.pathname == '/' &&
        hash.startsWith('#/') &&
        !hash.startsWith('#//')) {
      return hash.substring(1);
    }
    return super.getPath();
  }
}
