part of 'finance.dart';

enum _ApView { invoices, suppliers, payments, supplier, invoice, detail }

const _methods = {'transfer': 'تحويل بنكي', 'cheque': 'شيك', 'cash': 'نقدي'};
const _invoiceStates = {
  'draft': 'مسودة',
  'submitted': 'بانتظار الاعتماد',
  'approved': 'معتمدة',
};
const _postingTitle = 'الترحيل إلى دفتر الأستاذ العام';

class _Payables extends StatefulWidget implements _PostingSource {
  @override
  String get module => 'AP';
  const _Payables({
    super.key,
    required this.initialView,
    required this.initialPosting,
    required this.onSection,
    required this.setup,
    required this.request,
    required this.admin,
    required this.confirm,
    required this.back,
    required this.review,
    required this.reviewJournal,
    required this.periods,
    required this.journal,
    required this.busy,
    required this.parentError,
  });
  final ValueChanged<_ApView> onSection;
  final _ApView initialView;
  final bool initialPosting;
  @override
  final Data setup;
  @override
  final bool admin, busy;
  @override
  final String parentError;
  @override
  final Future<dynamic> Function(String, Data) request;
  @override
  final Future<bool> Function(String, String, String) confirm;
  @override
  final VoidCallback review;
  final VoidCallback back, periods;
  final ValueChanged<int> reviewJournal;
  final ValueChanged<String> journal;
  @override
  State<_Payables> createState() => _PayablesState();
}

class _Distribution {
  _Distribution(
    this.codes, {
    this.net = '',
    this.rate = '0',
    this.note = '',
    this.repair,
  });
  Data? repair;
  bool get matched => repair?['receiptId'] != null;
  List<String> codes;
  String net, rate, note;
  BigInt get basis => minor(rate, 2);
  BigInt tax(int scale) =>
      (minor(net, scale) * basis + BigInt.from(5000)) ~/ BigInt.from(10000);
}

class _PayablesState extends State<_Payables>
    with _FinanceFields<_Payables>, _FinanceTable {
  _ApView view = _ApView.invoices;
  bool showExtra = false;
  String _savedInvoice = '';
  String get _invoiceSnapshot => jsonEncode([
    supplier?['id'],
    body,
    for (final l in lines) [l.codes, l.net, l.rate, l.note, l.repair],
  ]);
  bool get editingDraft =>
      view == _ApView.supplier ||
      (view == _ApView.invoice && _savedInvoice != _invoiceSnapshot);
  void _updateInvoice(VoidCallback change) => setState(change);
  final _trail = <({_ApView view, String query, String filter, int limit})>[];
  bool posting = false;
  bool busy = false, startInvoice = false;
  String error = '', query = '', filter = 'all', paymentFilter = 'draft';
  int limit = 25;
  List<Data> suppliers = [], invoices = [], payments = [];
  Data? current, supplier;
  Data profile = {}, body = {};
  List<_Distribution> lines = [];
  RepairBook? repairInbox;
  bool showInbox = false;
  String repairUnit = '';
  int get scale => widget.setup['ledger']['scale'];
  String get currency => widget.setup['ledger']['currency'];
  Map get units => enabledUnits(widget.setup);
  Map values(int i) => enabledValues(widget.setup, i);
  String amount(Object n) => money(n, scale);
  bool get dashboard => const [
    _ApView.invoices,
    _ApView.payments,
    _ApView.suppliers,
  ].contains(view);

  @override
  void initState() {
    super.initState();
    view = widget.initialView;
    posting = widget.initialPosting;
    if (!posting) _run(_load);
  }

  Future<List<Data>> _pages(String action) async {
    final rows = <Data>[];
    while (mounted) {
      final batch =
          (await widget.request(action, {
                    if (rows.isNotEmpty) 'before': rows.last['id'],
                  })
                  as List)
              .cast<Data>();
      rows.addAll(batch);
      if (batch.length < 100) break;
    }
    return rows;
  }

  Future<void> _load() async {
    final result = await Future.wait([
      widget.request('ap_suppliers', {}),
      _pages('ap_invoices'),
      if (view == _ApView.payments) _pages('list'),
    ]);
    if (!mounted) return;
    suppliers = (result[0] as List).cast<Data>();
    invoices = result[1];
    if (view == _ApView.invoices) await _loadInbox();
    if (result.length == 3) {
      payments = (result[2] as List<Data>)
          .where(
            (r) =>
                r['document']['source'] == 'AP' &&
                r['document']['kind'] == 'payment',
          )
          .toList();
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (busy || widget.busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await work();
    } on FormatException catch (e) {
      error = e.message;
    } on PostgrestException catch (e) {
      error =
          repairMessage(e) ??
          _messages[e.message] ??
          'تعذر إتمام طلب الموردين (${e.code}). حدّث البيانات وحاول مرة أخرى.';
    } catch (_) {
      error =
          'تعذر الاتصال بحسابات الموردين. تحقق من الاتصال وحدّث الصفحة قبل إعادة المحاولة.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _go(_ApView next, {Data? row, String bucket = 'all'}) {
    setState(() {
      if (dashboard && next != view) {
        _trail.removeWhere((item) => item.view == view);
        _trail.add((view: view, query: query, filter: filter, limit: limit));
      }
      current = row;
      view = next;
      error = '';
      if (dashboard) {
        if (_trail.isNotEmpty && _trail.last.view == view) _trail.removeLast();
        query = '';
        filter = bucket;
        limit = 25;
      }
    });
    if (dashboard) widget.onSection(next);
    if (next == _ApView.payments) _run(_load);
  }

  Future<void> _back() async {
    if (view == _ApView.invoice &&
        editingDraft &&
        !await widget.confirm(
          bi('Discard changes?', 'تجاهل التغييرات؟'),
          bi(
            'Changes since the last save will be lost.',
            'ستفقد التغييرات منذ آخر حفظ.',
          ),
          bi('Discard', 'تجاهل'),
        )) {
      return;
    }
    if (!mounted) return;
    if (view == _ApView.invoice && current != null) {
      _go(_ApView.detail, row: current);
      return;
    }
    if (_trail.isNotEmpty) {
      final previous = _trail.removeLast();
      setState(() {
        view = previous.view;
        query = previous.query;
        filter = previous.filter;
        limit = previous.limit;
        error = '';
        current = null;
      });
      widget.onSection(view);
      return;
    }
    if (dashboard) {
      widget.back();
      return;
    }
    _go(view == _ApView.supplier ? _ApView.suppliers : _ApView.invoices);
  }

  void _open(Data row) {
    showExtra = false;
    _go(_ApView.detail, row: row);
  }

  Widget _tasks(_ChooseTask choose) {
    Widget group(String text) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(
        ui(text),
        style: const TextStyle(color: ink, fontWeight: FontWeight.bold),
      ),
    );
    Widget link(String label, VoidCallback action, {bool selected = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: AlignmentDirectional.centerStart,
              foregroundColor: financeOlive,
              backgroundColor: selected ? financeSelection : Colors.white,
              side: BorderSide(color: selected ? financeOlive : hairline),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: choose(action),
            child: Text(ui(label)),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group('الفواتير'),
        link('إنشاء فاتورة', () => _invoice()),
        link(
          'إدارة الفواتير',
          () => _go(_ApView.invoices),
          selected: view == _ApView.invoices,
        ),
        link(
          'طلبات الاعتماد',
          () => _go(_ApView.invoices, bucket: 'submitted'),
        ),
        group('الموردون'),
        link('إنشاء مورد', () => _supplier()),
        link(
          'إدارة الموردين',
          () => _go(_ApView.suppliers),
          selected: view == _ApView.suppliers,
        ),
        group('المدفوعات'),
        link(
          'نظرة عامة على المدفوعات',
          () => _go(_ApView.payments),
          selected: view == _ApView.payments,
        ),
        if (currency == 'EGP')
          link(
            bi('Pay USD invoice', 'سداد فاتورة بالدولار'),
            () => _go(_ApView.invoices, bucket: 'posted'),
          ),
        link('إنشاء قيد سداد', () => widget.journal('payment')),
        group('المحاسبة'),
        link('مراجعة قيود الموردين', widget.review),
        link(
          _postingTitle,
          () => setState(() {
            posting = true;
          }),
        ),
        link('إنشاء قيد إشعار دائن', () => widget.journal('credit')),
        link('تحديث', () => _run(_load)),
        group('فترات الموردين'),
        link('الفترات المحاسبية', widget.periods),
      ],
    );
  }

  Widget _search(String label) => TextFormField(
    key: ValueKey((view, filter)),
    initialValue: query,
    decoration: InputDecoration(
      prefixIcon: const Icon(Icons.search),
      labelText: uiOpt(label),
    ),
    onChanged: (s) => setState(() {
      query = s;
      limit = 25;
    }),
  );
  Widget _more(int count) => count <= limit
      ? const SizedBox.shrink()
      : Align(
          alignment: AlignmentDirectional.centerStart,
          child: _link(
            'عرض المزيد ($limit / $count)',
            () => setState(() => limit += 25),
          ),
        );
  String get needle => query.trim().toLowerCase();

  bool _matches(Data r, String key) => switch (key) {
    'all' => true,
    'recent' =>
      DateTime.tryParse(
            r['created_at'] ?? '',
          )?.isAfter(DateTime.now().subtract(const Duration(hours: 24))) ??
          false,
    'posted' => r['journal_status'] == 'final',
    _ => r['state'] == key,
  };
  String _status(Data r) => _invoiceStates[r['state']]!;
  String _ledgerStatus(Data r) => _states[r['journal_status']] ?? 'لم يُنشأ';
  List<Widget> _invoiceList() {
    const buckets = {
      'all': 'كل الفواتير',
      'recent': 'آخر ٢٤ ساعة',
      ..._invoiceStates,
      'posted': 'مرحّلة',
    };
    final rows = invoices.where((r) {
      final b = r['body'];
      return _matches(r, filter) &&
          [
            b['number'],
            r['accounting']['party'],
            b['site'],
            b['po'],
            b['unit'],
            b['description'],
          ].join(' ').toLowerCase().contains(needle);
    }).toList();
    return [
      LayoutBuilder(
        builder: (ctx, c) {
          final fit =
              (c.maxWidth + 8) / MediaQuery.textScalerOf(ctx).scale(124);
          final count = fit >= 6
              ? 6
              : fit >= 3
              ? 3
              : fit >= 2
              ? 2
              : 1;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in buckets.entries)
                SizedBox(
                  width: math.min(188, (c.maxWidth + 8) / count - 8),
                  child: _ApMetric(
                    label: item.value,
                    count: invoices.where((r) => _matches(r, item.key)).length,
                    selected: filter == item.key,
                    onTap: () => setState(() {
                      filter = item.key;
                      limit = 25;
                    }),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      _wrap([
        SizedBox(
          width: 360,
          child: _search('بحث برقم الفاتورة أو المورد أو أمر الشراء'),
        ),
        FilledButton.icon(
          onPressed: () => _invoice(),
          icon: const Icon(Icons.add),
          label: Text(ui('فاتورة جديدة')),
        ),
        _link('سجل الموردين', () => _go(_ApView.suppliers)),
        _inboxButton(),
      ]),
      if (showInbox) ..._inboxRows(),
      const SizedBox(height: 14),
      _invoiceTable(rows.take(limit)),
      if (invoices.isEmpty && !busy && suppliers.isEmpty && error.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _wrap([
            Text(ui('ابدأ بإضافة مورد وموقع وحساب التزام.')),
            _link('إضافة المورد الأول', () => _supplier()),
          ]),
        ),
      _more(rows.length),
    ];
  }

  Widget _invoiceTable(Iterable<Data> rows) => _table(
    [
      'رقم الفاتورة',
      'المبلغ ($currency)',
      'المورد',
      'موقع المورد',
      'حالة الفاتورة',
      'حالة القيد',
      'تاريخ الفاتورة',
      'الاستحقاق',
      'وحدة الأعمال',
      'تاريخ الإنشاء',
      'أمر الشراء',
    ],
    [
      for (final r in rows)
        [
          _link(r['body']['number'], () => _open(r)),
          Text(_apMoney(r['body']['total']), textDirection: TextDirection.ltr),
          Text(r['accounting']['party']),
          Text(r['body']['site']),
          Text(ui(_status(r))),
          Text(ui(_ledgerStatus(r))),
          Text(r['body']['invoiceDay']),
          Text(r['body']['due']),
          Text(r['body']['unit']),
          Text((r['created_at'] as String).split('T').first),
          Text(r['body']['po'] ?? ''),
        ],
    ],
  );
  List<Widget> _supplierList() {
    final rows = suppliers.where((r) {
      final p = r['profile'];
      return [
        p['code'],
        p['name'],
        p['taxId'],
        p['sites'],
      ].join(' ').toLowerCase().contains(needle);
    }).toList();
    return [
      _wrap([
        SizedBox(
          width: 330,
          child: _search('البحث برمز المورد أو اسمه أو موقعه'),
        ),
        FilledButton.icon(
          onPressed: () => _supplier(),
          icon: const Icon(Icons.add),
          label: Text(ui('مورد جديد')),
        ),
      ]),
      const SizedBox(height: 16),
      _table(
        [
          'الرمز',
          'اسم المورد',
          'الحالة',
          'عدد المواقع',
          'الرقم الضريبي',
          'أيام السداد',
          'طريقة السداد',
          'حساب الالتزام',
        ],
        [
          for (final r in rows.take(limit))
            [
              _link(r['profile']['code'], () => _supplier(r)),
              Text(r['profile']['name']),
              Text(ui(r['profile']['active'] ? 'نشط' : 'موقوف')),
              Text(r['profile']['sites'].length.toString()),
              Text(r['profile']['taxId']),
              Text(r['profile']['terms'].toString()),
              Text(ui(_methods[r['profile']['method']]!)),
              Text(r['profile']['liability']),
            ],
        ],
      ),
      _more(rows.length),
    ];
  }

  List<Widget> _payments() {
    final rows = payments.where((r) => r['status'] == paymentFilter).toList();
    final approved = invoices.where((r) => r['state'] == 'approved').toList()
      ..sort((a, b) => a['body']['due'].compareTo(b['body']['due']));
    final inactive = suppliers.where((r) => r['profile']['active'] == false);
    return [
      _panel('قيود السداد', [
        _wrap([
          for (final k in _states.keys)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: k == paymentFilter
                    ? financeSelection
                    : Colors.white,
                side: BorderSide(
                  color: k == paymentFilter ? financeOlive : hairline,
                ),
              ),
              onPressed: () => setState(() {
                paymentFilter = k;
                limit = 25;
              }),
              child: Text(
                ui(
                  '${_states[k]} (${payments.where((r) => r['status'] == k).length})',
                ),
              ),
            ),
          _link('فتح سجل القيود', widget.review),
        ]),
        const SizedBox(height: 12),
        _table(
          [
            'المرجع',
            'المورد',
            'التاريخ',
            'المبلغ ($currency)',
            'الحالة',
            'وحدة الأعمال',
          ],
          [
            for (final r in rows.take(limit))
              [
                _link(
                  r['document']['ref'],
                  () => widget.reviewJournal(r['id']),
                ),
                Text(r['document']['party']),
                Text(r['document']['day']),
                Text(
                  amount(
                    r['document']['ap_cash'] ??
                        total(r['document']['lines'], 'dr'),
                  ),
                ),
                Text(ui(_journalStatus(r))),
                Text(r['document']['unit']),
              ],
          ],
        ),
        _more(rows.length),
      ], hint: 'قيود محاسبية فقط. لا تُرسل أي تعليمات إلى البنك.'),
      _panel(
        'استحقاقات الفواتير المعتمدة',
        [_invoiceTable(approved.take(limit)), _more(approved.length)],
        hint: currency == 'EGP'
            ? bi(
                'Open a posted invoice to apply a USD payment. Amounts here are before payments.',
                'افتح فاتورة مرحّلة لسدادها بالدولار. المبالغ هنا قبل خصم الدفعات.',
              )
            : 'حسب تاريخ الاستحقاق، قبل خصم أي مدفوعات.',
      ),
      _panel('مواقع الموردين الموقوفين', [
        _table(
          ['اسم المورد', 'الموقع', 'العنوان'],
          [
            for (final r in inactive)
              for (final s in r['profile']['sites'])
                [
                  _link(r['profile']['name'], () => _supplier(r)),
                  Text(s['name']),
                  Text(s['address']),
                ],
          ],
        ),
      ]),
    ];
  }

  Data _newSite() => {'name': '', 'address': ''};
  void _supplier([Data? row]) {
    startInvoice = view == _ApView.invoice && current == null;
    final p = row?['profile'];
    profile = p == null
        ? {
            'code': '',
            'name': '',
            'taxId': '',
            'email': '',
            'phone': '',
            'bank': '',
            'terms': '30',
            'active': true,
            'method': 'transfer',
            'liability': '',
            'sites': [_newSite()],
          }
        : {
            ...Map<String, dynamic>.from(p),
            'terms': p['terms'].toString(),
            'sites': [for (final s in p['sites']) Map<String, dynamic>.from(s)],
          };
    _go(_ApView.supplier, row: row);
  }

  Data get _version => current == null
      ? {}
      : {'id': current!['id'], 'version': current!['version']};
  Future<void> _saveSupplier() async {
    final p = profile;
    final days = int.tryParse(western(p['terms']));
    if (!RegExp(r'^[A-Za-z0-9_-]{1,30}$').hasMatch(p['code'].trim())) {
      throw const FormatException(
        'أدخل رمزاً من حروف إنجليزية أو أرقام أو - أو _.',
      );
    }
    if (p['name'].trim().isEmpty ||
        days == null ||
        days < 0 ||
        days > 999 ||
        p['liability'] == '') {
      throw FormatException(_messages['invalid_supplier']!);
    }
    final names = <String>{};
    for (final s in p['sites']) {
      final name = s['name'].trim().toLowerCase();
      if (name == '' || !names.add(name)) {
        throw FormatException(_messages['invalid_site']!);
      }
    }
    final saved = await widget.request('ap_supplier_save', {
      ..._version,
      'body': {
        for (final e in p.entries)
          e.key: e.value is String ? e.value.trim() : e.value,
        'terms': days,
        'sites': [
          for (final s in p['sites'])
            {'name': s['name'].trim(), 'address': s['address'].trim()},
        ],
      },
    });
    if (!mounted) return;
    _go(_ApView.suppliers);
    showFeedback(context, 'تم حفظ المورد');
    await _load();
    if (mounted && startInvoice && active.any((s) => s['id'] == saved['id'])) {
      _invoice();
      _selectSupplier(active.firstWhere((s) => s['id'] == saved['id']));
    }
  }

  List<Widget> _supplierForm() {
    final p = profile;
    final List sites = p['sites'];
    final accounts = {
      for (final e in values(2).entries)
        if (e.value[1] == 'Liability') e.key: e.value,
    };
    return [
      _panel(
        'بيانات المورد',
        [
          _wrap([
            _text(
              'رمز المورد',
              p['code'],
              (v) => p['code'] = v,
              max: 30,
              locked: current != null,
              width: 180,
            ),
            _text('اسم المورد', p['name'], (v) => p['name'] = v, width: 340),
            _text('الرقم الضريبي', p['taxId'], (v) => p['taxId'] = v),
            _text('الهاتف', p['phone'], (v) => p['phone'] = v),
            _text('البريد الإلكتروني', p['email'], (v) => p['email'] = v),
            _filter(
              'حالة المورد',
              p['active'] ? 'on' : 'off',
              const {'on': 'نشط', 'off': 'موقوف'},
              (s) => setState(() => p['active'] = s == 'on'),
            ),
          ]),
        ],
        hint:
            'رمز فريد وثابت، مثال V001. إيقاف المورد يمنع استخدامه في فواتير جديدة.',
      ),
      _panel('شروط السداد والمحاسبة', [
        _wrap([
          _text(
            'مهلة السداد بالأيام',
            p['terms'],
            (v) => p['terms'] = v,
            width: 180,
            max: 3,
            numeric: true,
          ),
          _filter(
            'طريقة السداد',
            p['method'],
            _methods,
            (s) => setState(() => p['method'] = s),
          ),
          _text('اسم البنك', p['bank'], (v) => p['bank'] = v),
          _picker(
            'حساب الالتزام',
            accounts,
            p['liability'],
            (s) => p['liability'] = s,
            width: 350,
          ),
        ]),
        if (accounts.isEmpty)
          Text(ui('أضف حساب التزام تفصيلياً إلى الدليل أولاً.')),
      ]),
      _panel('مواقع المورد', [
        for (final s in sites)
          Padding(
            key: ObjectKey(s),
            padding: const EdgeInsets.only(bottom: 12),
            child: _wrap([
              _text('اسم الموقع', s['name'], (v) => s['name'] = v, max: 100),
              _text(
                'العنوان',
                s['address'],
                (v) => s['address'] = v,
                width: 380,
                max: 250,
              ),
              if (sites.length > 1)
                _link('حذف الموقع', () => setState(() => sites.remove(s))),
            ]),
          ),
        if (sites.length < 25)
          _link('إضافة موقع', () => setState(() => sites.add(_newSite()))),
      ], hint: 'يجب تسجيل موقع واحد على الأقل.'),
      ActionFooter(
        actions: [
          _link('إلغاء', _back),
          FilledButton(
            onPressed: () => _run(_saveSupplier),
            child: Text(ui('حفظ المورد')),
          ),
        ],
      ),
    ];
  }

  List<Data> get active =>
      suppliers.where((s) => s['profile']['active'] == true).toList();
  List<String> _defaults() => [
    body['unit'] == '' ? '' : widget.setup['units'][body['unit']][1],
    for (int i = 1; i < 7; i++)
      i != 2 && values(i).length == 1 ? values(i).keys.first : '',
  ];
  void _due() {
    final int days = supplier?['profile']['terms'] ?? 0;
    final d = DateTime.parse(body['invoiceDay']);
    body['due'] = dayKey(DateTime(d.year, d.month, d.day + days));
  }

  void _selectSupplier(Data s) {
    supplier = s;
    final sites = s['profile']['sites'] as List;
    if (!sites.any((site) => site['name'] == body['site'])) {
      body['site'] = sites.first['name'];
    }
    if (body['taxAccount'] == s['profile']['liability']) {
      body['taxAccount'] = '';
    }
    _due();
  }

  void _invoice([Data? row]) {
    showExtra = false;
    final today = dayKey(DateTime.now());
    final b = row?['body'];
    body = b == null
        ? {
            'number': '',
            'site': '',
            'unit': units.length == 1 ? units.keys.first : '',
            'total': '',
            'day': today,
            'due': today,
            'invoiceDay': today,
            'description': '',
            'po': '',
            'taxAccount': '',
          }
        : {
            ...Map<String, dynamic>.from(b),
            'total': amount(b['total']),
            if (b['usd'] != null) 'usd': money(b['usd'], 2),
          };
    supplier = null;
    if (row != null) {
      final match = active
          .where((s) => s['id'] == row['supplier_id'])
          .firstOrNull;
      if (match != null) {
        _selectSupplier(match);
        if (match['version'] == row['supplier_version']) body['due'] = b['due'];
      } else {
        body['site'] = '';
      }
    } else if (active.length == 1) {
      _selectSupplier(active.single);
    }
    lines = b == null
        ? [_Distribution(_defaults())]
        : [
            for (final l in b['lines'])
              _Distribution(
                List<String>.from(l['codes']),
                net: amount(l['net']),
                rate: money(l['rate'], 2),
                note: l['note'],
                repair: l['repair'],
              ),
          ];
    _savedInvoice = _invoiceSnapshot;
    _go(_ApView.invoice, row: row);
  }

  Widget _date(String label, String key) => OutlinedButton.icon(
    onPressed: () async {
      final day = await _pickDate(context, body[key]);
      if (day != null && mounted) {
        setState(() {
          body[key] = day;
          if (key == 'invoiceDay') _due();
        });
      }
    },
    icon: const Icon(Icons.calendar_today_outlined, size: 18),
    label: Text(ui('$label   \u2066${body[key]}\u2069')),
  );

  Data _invoicePayload() {
    final s = supplier;
    if (s == null ||
        body['unit'] == '' ||
        body['number'].trim() == '' ||
        body['description'].trim() == '') {
      throw const FormatException(
        'اختر المورد ووحدة الأعمال وأدخل رقم الفاتورة ووصفها.',
      );
    }
    if (body['due'].compareTo(body['invoiceDay']) < 0) {
      throw FormatException(_messages['invalid_invoice_date']!);
    }
    final gross = minor(body['total'], scale);
    if (body['usd'] != null &&
        apFxAmount(minor(body['usd'], 2), body['invoiceRate'], scale) !=
            gross) {
      throw FormatException(_messages['fx_basis']!);
    }
    final items = <Data>[];
    var sum = BigInt.zero;
    var taxable = false;
    for (final line in lines) {
      if (line.codes.contains('')) {
        throw FormatException(_messages['unknown_segment']!);
      }
      if (line.codes[2] == s['profile']['liability']) {
        throw const FormatException(
          'اختر حساباً مديناً مختلفاً عن حساب التزام المورد.',
        );
      }
      final net = minor(line.net, scale), rate = line.basis;
      if (net <= BigInt.zero) {
        throw const FormatException('أدخل مبلغاً موجباً لكل سطر.');
      }
      if (rate > BigInt.from(10000)) {
        throw FormatException(_messages['invalid_tax']!);
      }
      taxable = taxable || rate > BigInt.zero;
      sum += net + line.tax(scale);
      items.add({
        'net': '$net',
        'rate': rate.toInt(),
        'note': line.note.trim(),
        'codes': line.codes,
        if (line.repair != null) 'repair': line.repair,
      });
    }
    if (taxable && body['taxAccount'] == '') {
      throw FormatException(_messages['invalid_tax']!);
    }
    if (sum != gross) throw FormatException(_messages['invoice_total']!);
    return {
      'supplier_id': s['id'],
      'supplier_version': s['version'],
      'body': {
        ...body,
        'number': body['number'].trim(),
        'description': body['description'].trim(),
        'total': '$gross',
        if (body['usd'] != null) ...{
          'usd': minor(body['usd'], 2).toString(),
          'invoiceRate': western(body['invoiceRate']),
        },
        'lines': items,
        if (!taxable) 'taxAccount': '',
      },
    };
  }

  Future<void> _change(
    String action, {
    Data? fields,
    _AfterSave after = _AfterSave.review,
  }) async {
    final result = await widget.request(action, {..._version, ...?fields});
    if (!mounted) return;
    _go(_ApView.invoices);
    showFeedback(context, switch (action) {
      'ap_submit' => 'أُرسلت الفاتورة للاعتماد',
      'ap_approve' => 'اعتُمدت الفاتورة وأُنشئت مسودة قيد المورد',
      'ap_return' => 'أُعيدت الفاتورة إلى المسودات',
      _ => 'حُفظت مسودة الفاتورة',
    });
    await _load();
    if (mounted && after != _AfterSave.close) {
      final row = invoices.where((r) => r['id'] == result['id']).firstOrNull;
      if (row == null) return;
      if (after == _AfterSave.edit && row['state'] == 'draft') {
        _invoice(row);
      } else {
        _open(row);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (posting) {
      return _LedgerPosting(
        source: widget,
        back: widget.initialPosting
            ? widget.back
            : () {
                setState(() => posting = false);
                _run(_load);
              },
      );
    }
    final title = switch (view) {
      _ApView.invoices => 'الفواتير',
      _ApView.suppliers => 'الموردون',
      _ApView.payments => 'المدفوعات  ·  نظرة عامة',
      _ApView.supplier => current == null ? 'إنشاء مورد' : 'تعديل المورد',
      _ApView.invoice => current == null ? 'إنشاء فاتورة' : 'تعديل الفاتورة',
      _ApView.detail => 'تفاصيل الفاتورة',
    };
    final message = error.isNotEmpty ? error : widget.parentError;
    final waiting = busy || widget.busy;
    final invoice = view == _ApView.invoice || view == _ApView.detail;
    final header = invoice
        ? _invoiceToolbar()
        : _wrap([
            OutlinedButton.icon(
              onPressed: _back,
              icon: const Icon(Icons.arrow_back, size: 18),
              label: Text(ui('رجوع')),
            ),
            Text(
              ui('$title   ·   AP'),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 21,
                color: financeOliveDark,
              ),
            ),
          ]);
    return WorkspaceBackScope(
      onBack: () {
        if (!waiting) _back();
      },
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: financeCanvas,
          border: Border(top: BorderSide(color: financeOlive, width: 3)),
        ),
        child: AbsorbPointer(
          absorbing: waiting,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: dashboard
                    ? _taskHeader(header, _taskButton(context, _tasks))
                    : header,
              ),
              if (waiting)
                const LinearProgressIndicator()
              else
                const Divider(height: 1),
              if (message.isNotEmpty)
                Material(
                  color: const Color(0xfffff2ec),
                  child: ListTile(
                    title: Text(ui(message)),
                    trailing: IconButton(
                      tooltip: ui('إغلاق'),
                      onPressed: () => setState(() => error = ''),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  key: PageStorageKey((view, current?['id'], filter)),
                  primary: false,
                  padding: invoice
                      ? const EdgeInsets.fromLTRB(12, 10, 12, 28)
                      : const EdgeInsets.fromLTRB(16, 14, 16, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...switch (view) {
                        _ApView.invoices => _invoiceList(),
                        _ApView.payments => _payments(),
                        _ApView.suppliers => _supplierList(),
                        _ApView.invoice || _ApView.detail => _invoiceSections(),
                        _ApView.supplier => _supplierForm(),
                      },
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApMetric extends StatelessWidget {
  const _ApMetric({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? financeSelection : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(
          color: selected ? financeOlive : hairline,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
              child: Text(
                ui(label),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '$count',
                style: TextStyle(
                  color: selected ? financeOlive : ink,
                  fontSize: 30,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Container(
              alignment: Alignment.center,
              color: selected ? financeOlive : financeSoft,
              child: Icon(
                Icons.arrow_drop_down,
                size: 20,
                color: selected ? Colors.white : mutedInk,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
