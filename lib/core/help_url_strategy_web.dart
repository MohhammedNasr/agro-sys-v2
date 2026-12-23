import 'package:flutter_web_plugins/url_strategy.dart';

void configureHelpUrls() =>
    setUrlStrategy(_WorkspaceUrls(BrowserPlatformLocation()));

/// Keep previously shared /#/settings/... and contract links usable.
class _WorkspaceUrls extends PathUrlStrategy {
  _WorkspaceUrls(this.location) : super(location);
  final PlatformLocation location;

  @override
  String getPath() => _pathWithLegacyFragment(location.hash);

  // The browser platform may omit the fragment, unlike Flutter's VM stub.
  String _pathWithLegacyFragment(String? hash) {
    if (location.pathname == '/' &&
        hash != null &&
        hash.startsWith('#/') &&
        !hash.startsWith('#//')) {
      return hash.substring(1);
    }
    return super.getPath();
  }
}
