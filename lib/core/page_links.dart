/// Stable page addresses. Never put a draft, search, invoice number, employee
/// name, financial value or session token in the browser's navigation history.
abstract final class PageLinks {
  static const projects = '/projects';
  static const assets = '/assets';
  static const items = '/items';
  static const inventory = '/inventory';
  static const stores = '/warehouses';
  static const transfers = '/inventory/transfers';

  static const stockTabs = {
    'stock': inventory,
    'positions': '/inventory/locations',
    'docs': '/inventory/documents',
    'purchases': '/inventory/purchases',
    'movements': '/inventory/movements',
    'reorder': '/inventory/reorder',
    'loans': '/inventory/loans',
  };

  static const operations = {
    // Existing bookmarks open the corresponding tools in Assets.
    // The shared asset register itself is always at /assets.
    'inquiry': '/finance/fixed-assets',
    'asset': '/finance/assets',
    'book': '/finance/asset-books',
    'category': '/finance/asset-categories',
    'source': '/finance/asset-sources',
    'adjust': '/finance/asset-adjustments',
    'depreciation': '/finance/asset-depreciation',
    'move': '/finance/asset-transfers',
    'disposal': '/finance/asset-retirements',
    'event': '/finance/asset-history',
    'repairs': '/finance/repairs',
    'bank_setup': '/finance/banks',
    'reconcile': '/finance/reconciliation',
    'pr': '/purchasing/requests',
    'order': '/purchasing/orders',
    'receipt': '/purchasing/receipts',
  };
  static const receivables = {
    'billing': '/finance/billing',
    'receipts': '/finance/receipts',
    'revenue': '/finance/revenue',
    'customers': '/finance/customers',
    'posting': '/finance/receivables-posting',
  };
  static const payables = {
    'invoices': '/finance/invoices',
    'payments': '/finance/payments',
    'suppliers': '/finance/suppliers',
    'posting': '/finance/payables-posting',
  };
  static const setup = '/finance/setup';
  static const rates = '/finance/exchange-rates';
  static const periods = '/finance/periods';
  static const balance = '/finance/trial-balance';
  static const journals = '/finance/journals';

  static bool catalog(String? path) => path == assets || path == items;
  static bool warehouse(String? path) =>
      path == stores || path == transfers || stockTabs.containsValue(path);
  static bool inventoryPage(String? path) => catalog(path) || warehouse(path);
  static bool task(String? path) =>
      path == projects ||
      inventoryPage(path) ||
      operations.containsValue(path) ||
      receivables.containsValue(path) ||
      payables.containsValue(path) ||
      const {setup, rates, periods, balance, journals}.contains(path);
  static String? keyFor(Map<String, String> routes, String? path) =>
      routes.entries.where((e) => e.value == path).firstOrNull?.key;
  static Uri canonical(Uri uri) {
    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (task(path)) return Uri(path: path);
    return uri.replace(path: path.isEmpty ? '/' : path);
  }
}
