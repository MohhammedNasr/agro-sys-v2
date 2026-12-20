/// Public paths are independent of localized display names or YouTube IDs.
abstract final class HelpLinks {
  static const host = 'agro-sys-v2.vercel.app';
  static const categories = <String, String>{
    'getting-started': 'البداية',
    'contracts': 'العقود',
    'projects': 'المشروعات',
    'site': 'الموقع',
    'installations': 'التركيبات',
    'finance': 'الأستاذ العام',
    'inventory': 'المخزون',
    'purchasing': 'المشتريات',
    'customers': 'العملاء',
    'suppliers': 'الموردون',
    'cash': 'النقدية',
    'assets': 'الأصول الثابتة',
  };

  static bool matches(String path) =>
      path == '/help' || path.startsWith('/help/');

  static String? category(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length != 2 || segments.first != 'help') return null;
    return categories[segments.last.toLowerCase()];
  }

  static Uri route([String? name]) {
    if (name == null) return Uri(path: '/help');
    final slug = categories.entries
        .where((e) => e.value == name)
        .firstOrNull
        ?.key;
    return slug == null ? Uri(path: '/help') : Uri(path: '/help/$slug');
  }

  static Uri share(String? name) => Uri.https(host, route(name).path);
}
