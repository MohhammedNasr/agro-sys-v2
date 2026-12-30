part of 'finance.dart';

/// Route to work areas only. Drafts, filters, searches and record ids stay local.
extension _FinancePaths on _FinancePageState {
  bool get _hasAssetRegister =>
      !widget.inventoryOnly &&
      widget.warehouseCatalog != null &&
      widget.onNavigate != null;

  String get _stockPath => switch (stockArea) {
    _StockArea.stores => PageLinks.stores,
    _StockArea.transfers => PageLinks.transfers,
    _StockArea.mine => PageLinks.stockTabs[stockTab] ?? PageLinks.inventory,
  };

  String? get _pagePath => switch (page) {
    _Page.home => '/',
    _Page.inventory => _stockPath,
    _Page.operations => PageLinks.operations[operationView],
    _Page.payables => PageLinks.payables[openPosting ? 'posting' : apView.name],
    _Page.receivables => PageLinks.receivables[arView.name],
    _Page.periods => PageLinks.periods,
    _Page.exchangeRates => PageLinks.rates,
    _Page.balance => PageLinks.balance,
    _Page.register => PageLinks.journals,
    _Page.setup => PageLinks.setup,
    _ => null,
  };

  void _publishPage([String? destination]) {
    final path = destination ?? _pagePath;
    final current = widget.webPath;
    if (widget.onNavigate == null ||
        path == null ||
        current == path ||
        // Standalone Finance keeps its tasks local and shares the catalog.
        (current == null
            ? !PageLinks.catalog(path)
            : current != '/' && !PageLinks.task(current))) {
      return;
    }
    _published = PageLinks.catalog(path) && page != _Page.inventory
        ? null
        : path;
    widget.onNavigate!(Uri(path: path));
  }

  void _acceptPath(String path) {
    if (path == _published) {
      _published = null;
      if (path == PageLinks.inventory && widget.admin && !loaded && !busy) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && page == _Page.inventory && !busy) _run(_load);
        });
      }
      return;
    }
    _published = null;
    if (path == PageLinks.projects || path != '/' && !PageLinks.task(path)) {
      return;
    }
    final generation = ++_routeGeneration;
    if (PageLinks.inventoryPage(path)) {
      final inventoryOpen = page == _Page.inventory;
      if (!inventoryOpen) _areaKey = GlobalKey();
      module = path == PageLinks.assets ? 'FA' : 'INV';
      _fromProcurement = false;
      origin = _Page.home;
      page = _Page.inventory;
      stockFromPurchasing = false;
      stockArea = switch (path) {
        PageLinks.stores => _StockArea.stores,
        PageLinks.transfers => _StockArea.transfers,
        _ => _StockArea.mine,
      };
      stockTab = PageLinks.keyFor(PageLinks.stockTabs, path) ?? 'stock';
      stockItem = null;
      if (widget.admin && !loaded && !busy && !PageLinks.catalog(path)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && page == _Page.inventory && !busy) _run(_load);
        });
      }
      return;
    }
    if (widget.inventoryOnly) return;
    // A location supplied by the browser may arrive before the financial
    // configuration. Reuse the existing loading and permission checks.
    page = origin = _Page.home;
    _areaKey = GlobalKey();
    if (path == '/') return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      bool current() =>
          mounted && generation == _routeGeneration && widget.webPath == path;
      if (!current()) return;
      if (!loaded) await _run(_load);
      if (!current() || error.isNotEmpty) return;
      if (setup == null &&
          path != PageLinks.setup &&
          path != PageLinks.periods) {
        updateHome(
          () => error = bi(
            'Set up the financial structure first.',
            'يرجى إعداد الهيكل المالي أولاً.',
          ),
        );
        return;
      }
      final op = PageLinks.keyFor(PageLinks.operations, path);
      final ar = PageLinks.keyFor(PageLinks.receivables, path);
      final ap = PageLinks.keyFor(PageLinks.payables, path);
      if (op != null) {
        _fromProcurement = _procurement.contains(op);
        module = const {'bank_setup', 'reconcile'}.contains(op) ? 'CM' : 'FA';
        operations(op);
      } else if (ar != null) {
        module = 'AR';
        arView = _ArView.values.byName(ar);
        _go(_Page.receivables);
      } else if (ap != null) {
        module = 'AP';
        openPosting = ap == 'posting';
        apView = openPosting ? _ApView.invoices : _ApView.values.byName(ap);
        _go(_Page.payables);
      } else {
        module = 'GL';
        switch (path) {
          case PageLinks.setup:
            _openSetup();
          case PageLinks.periods:
            _showPeriods();
          case PageLinks.rates:
            _showExchangeRates();
          case PageLinks.journals:
            _review();
          case PageLinks.balance:
            _review(balance: true);
        }
      }
    });
  }
}
