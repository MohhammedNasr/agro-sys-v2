import 'package:flutter_web_plugins/url_strategy.dart';
import 'help_links.dart';

void configureHelpUrls() => setUrlStrategy(_HelpUrlStrategy());

/// Only Help has server-side path rewrites. Keep all existing ERP hash links.
class _HelpUrlStrategy extends HashUrlStrategy {
  final PlatformLocation location = BrowserPlatformLocation();

  @override
  String getPath() => HelpLinks.matches(location.pathname)
      ? location.pathname
      : super.getPath();

  @override
  String prepareExternalUrl(String internalUrl) {
    if (HelpLinks.matches(internalUrl)) return internalUrl;
    if (!HelpLinks.matches(location.pathname)) {
      return super.prepareExternalUrl(internalUrl);
    }
    return internalUrl.isEmpty || internalUrl == '/' ? '/' : '/#$internalUrl';
  }
}
