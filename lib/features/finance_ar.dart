part of 'finance.dart';

enum _ArView { billing, receipts, revenue, customers, posting }

enum _ArPage {
  list,
  customer,
  statement,
  entry,
  detail,
  apply,
  recognize,
  reverse,
}

const _arTitles = {
  _ArView.billing: 'الفوترة',
  _ArView.receipts: 'المتحصلات',
  _ArView.revenue: 'إدارة الإيرادات',
  _ArView.customers: 'العملاء وأرصدتهم',
};
const _arMethods = {..._methods, 'electronic': 'دفع إلكتروني'};
const _arBills = {'invoice', 'debit'};
const _arCredits = {'receipt', 'credit'};

class _Receivables extends StatefulWidget implements _PostingSource {
  const _Receivables({
    super.key,
    this.customerEntry,
    required this.initial,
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
    required this.remember,
  });
  @override
  String get module => 'AR';
  final ({Data setup, String unit, ValueChanged<bool> close})? customerEntry;
  final _ArView initial;
  final ValueChanged<_ArView> remember;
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
  State<_Receivables> createState() => _ReceivablesState();
}

class _ReceivablesState extends State<_Receivables>
    with _FinanceFields<_Receivables>, _FinanceTable {
  late _ArView view = widget.initial;
  _ArPage page = _ArPage.list;
  final stack = <(_ArPage, Data?)>[];
  final _views =
      <
        ({
          _ArView view,
          String filter,
          String query,
          String batch,
          String unit,
          int limit,
          bool expanded,
        })
      >[];
  bool busy = false, expanded = false, dirty = false, ready = false;
  String error = '',
      unit = '',
      query = '',
      filter = 'all',
      batch = '',
      target = '';
  int limit = 25;
  Map<int, Data> customers = {};
  List<Data> documents = [];
  final _actionsFocus = FocusNode(debugLabel: 'AR invoice actions');
  Data? current;
  Data form = {};
  int? selected;
  int get scale => widget.setup['ledger']['scale'];
  String get currency => widget.setup['ledger']['currency'];
  Map get units => enabledUnits(widget.setup);
  Data get record => current!;
  Data profile(Data d) => customers[d['customer_id']]!['profile'];
  Map<String, String> get kinds => categories['AR']!;
  BigInt minorOf(Data r, [String key = 'remaining']) => BigInt.parse(r[key]);
  String fmt(Object v) => money(v, scale);
  String get today => dayKey(DateTime.now());
  String name(Data r) => profile(r)['name'];
  String kind(Data r) => kinds[r['kind']]!;
  Data? projectOrigin(Data r) =>
      r['kind'] == 'invoice' ? r['project_origin'] as Data? : null;
  String transactionSource(Data r) => projectOrigin(r) != null
      ? bi('Project Module', 'وحدة المشاريع')
      : ui(r['body']['original'] ?? 'يدوي');
  bool done(Data r) => r['journal_id'] != null;

  @override
  void dispose() {
    _actionsFocus.dispose();
    super.dispose();
  }

  bool open(Data r) => minorOf(r) > BigInt.zero;
  bool due(Data r) =>
      _arBills.contains(r['kind']) &&
      open(r) &&
      (r['body']['due'] as String).compareTo(today) < 0;
  String status(Data r) {
    if (!done(r)) return 'غير مكتملة';
    if (r['reversed'] == true) return 'معكوس';
    if (_arBills.contains(r['kind'])) {
      return !open(r)
          ? 'مسددة'
          : due(r)
          ? 'متأخرة'
          : 'مفتوحة';
    }
    if (_arCredits.contains(r['kind'])) {
      return !open(r)
          ? 'مطبّق بالكامل'
          : r['remaining'] == r['body']['amount']
          ? 'غير مطبّق'
          : 'مطبّق جزئياً';
    }
    return 'مكتملة';
  }

  @override
  void initState() {
    super.initState();
    final entry = widget.customerEntry;
    if (entry != null) {
      unit = entry.unit;
      ready = true;
      _customer();
      stack.clear();
      return;
    }
    if (view != _ArView.posting) _run(_load);
  }

  Future<List<Data>> _read(String action) async {
    final rows = <Data>[];
    while (mounted) {
      final part =
          (await widget.request(action, {
                    if (rows.isNotEmpty) 'before': rows.last['id'],
                  })
                  as List)
              .cast<Data>();
      rows.addAll(part);
      if (part.length < 100) break;
    }
    return rows;
  }

  Future<void> _load() async {
    final docs = await _read('ar_documents');
    final clients = await _read('ar_customers');
    if (!mounted) return;
    documents = docs;
    customers = {for (final c in clients) c['id'] as int: c};
    ready = true;
  }

  bool confirming = false;
  Future<bool> _confirm(String heading, String prompt, String action) async {
    setState(() => confirming = true);
    try {
      return await widget.confirm(heading, prompt, action);
    } finally {
      if (mounted) setState(() => confirming = false);
    }
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (busy || widget.busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await fn();
    } on FormatException catch (e) {
      error = e.message;
    } on PostgrestException catch (e) {
      error =
          _messages[e.message] ??
          'تعذّر تنفيذ طلب العملاء (${e.code}). حدّث البيانات ثم حاول مجدداً.';
    } catch (_) {
      error = 'تعذّر الاتصال بحسابات العملاء. حدّث السجل قبل إعادة المحاولة.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _go(_ArPage next, [Data? row]) {
    setState(() {
      stack.add((page, current));
      page = next;
      current = row;
      error = '';
      dirty = false;
    });
  }

  void _list(_ArView next, {String bucket = 'all'}) {
    setState(() {
      if (view != next && page == _ArPage.list && view != _ArView.posting) {
        _views.removeWhere((entry) => entry.view == view);
        _views.add((
          view: view,
          filter: filter,
          query: query,
          batch: batch,
          unit: unit,
          limit: limit,
          expanded: expanded,
        ));
        expanded = false;
      }
      stack.clear();
      page = _ArPage.list;
      current = null;
      view = next;
      dirty = false;
      error = '';
      query = '';
      batch = '';
      filter = bucket;
      limit = 25;
      if (next != _ArView.posting) widget.remember(next);
    });
  }

  Future<void> _back() async {
    if (dirty &&
        !await widget.confirm(
          'تجاهل التغييرات؟',
          'ستفقد البيانات التي لم تُحفظ.',
          'تجاهل',
        )) {
      return;
    }
    if (!mounted) return;
    if (stack.isEmpty) {
      if (_views.isNotEmpty) {
        final previous = _views.removeLast();
        final posting = view == _ArView.posting;
        setState(() {
          view = previous.view;
          filter = previous.filter;
          query = previous.query;
          batch = previous.batch;
          unit = previous.unit;
          limit = previous.limit;
          expanded = previous.expanded;
          error = '';
          widget.remember(view);
        });
        if (posting) await _run(_load);
        return;
      }
      if (widget.customerEntry != null) {
        widget.customerEntry!.close(false);
        return;
      }
      widget.back();
      return;
    }
    setState(() {
      final previous = stack.removeLast();
      page = previous.$1;
      current = previous.$2;
      error = '';
      dirty = false;
    });
  }

  void _edit(VoidCallback change) {
    setState(() {
      dirty = true;
      change();
    });
  }

  void _detail(Data r) => _go(_ArPage.detail, r);
  void _statement(Data c) => _go(_ArPage.statement, c);
  Future<void> _write(String action, Data payload) async {
    final Data result = await widget.request(action, payload);
    if (!mounted) return;
    dirty = false;
    final customer = action == 'ar_customer_save';
    if (customer && widget.customerEntry != null) {
      widget.customerEntry!.close(true);
      return;
    }
    final id = result['id'];
    _list(customer ? _ArView.customers : view);
    ready = false;
    showFeedback(
      context,
      action == 'ar_customer_save'
          ? 'تم حفظ العميل'
          : action == 'ar_save'
          ? 'تم حفظ المسودة'
          : action == 'ar_apply'
          ? 'تم تطبيق المبلغ'
          : 'تم إنشاء مسودة القيد المرتبط بالمعاملة',
    );
    await _load();
    if (!mounted) return;
    if (customer) {
      unit = '';
      _statement(customers[id]!);
    } else {
      _detail(documents.firstWhere((d) => d['id'] == id));
    }
  }

  String get title => switch (page) {
    _ArPage.list => _arTitles[view]!,
    _ArPage.customer => current == null ? 'إنشاء عميل' : 'تعديل العميل',
    _ArPage.entry =>
      '${current == null ? "إنشاء" : "تعديل"} ${kinds[form['kind']]}',
    _ArPage.statement => 'كشف حساب العميل',
    _ArPage.detail => 'تفاصيل المعاملة',
    _ArPage.apply => 'تطبيق على فاتورة',
    _ArPage.recognize => 'إثبات الإيراد',
    _ArPage.reverse => 'عكس التحصيل',
  };
  Widget _tasks(_ChooseTask choose) {
    Widget group(String s) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 5),
      child: Text(
        ui(s),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
    );
    Widget task(String s, VoidCallback fn) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: TextStyle(
            fontFamily: arabicFont,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        onPressed: choose(fn),
        child: Text(ui(s)),
      ),
    );
    return ColoredBox(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (view == _ArView.billing) ...[
              group('المعاملات'),
              task('إنشاء فاتورة عميل', () => _entry('invoice')),
              task('إنشاء إشعار دائن', () => _entry('credit')),
              task('إنشاء إشعار مدين', () => _entry('debit')),
              task('إدارة المعاملات', () => _list(_ArView.billing)),
            ],
            if (view == _ArView.receipts) ...[
              group('المتحصلات'),
              task('إنشاء تحصيل', () => _entry('receipt')),
              task('إدارة المتحصلات', () => _list(_ArView.receipts)),
              task(
                'دفعات التحصيل',
                () => _list(_ArView.receipts, bucket: 'batches'),
              ),
              task(
                'تطبيق المتحصلات',
                () => _list(_ArView.receipts, bucket: 'available'),
              ),
              task(
                'تطبيق الإشعارات الدائنة',
                () => _list(_ArView.receipts, bucket: 'credits'),
              ),
            ],
            if (view == _ArView.revenue) ...[
              group('إدارة الإيرادات'),
              task('إثبات الإيرادات المؤجلة', () => _list(_ArView.revenue)),
              task(
                'سجل إثبات الإيرادات',
                () => _list(_ArView.revenue, bucket: 'released'),
              ),
            ],
            if (view == _ArView.revenue)
              task('فاتورة بإيراد مؤجل', () => _entry('invoice', defer: true)),
            group(bi('Customers', 'العملاء')),
            task('إنشاء عميل', () => _customer()),
            task('إدارة العملاء وأرصدتهم', () => _list(_ArView.customers)),
            task(
              'الفواتير المتأخرة',
              () => _list(_ArView.billing, bucket: 'overdue'),
            ),
            group('المحاسبة'),
            task(_postingTitle, () => _list(_ArView.posting)),
            task('مراجعة قيود العملاء', widget.review),
            task('الفترات المحاسبية', widget.periods),
            group(bi('View', 'عرض')),
            task('تحديث', () => _run(_load)),
            task(
              expanded
                  ? bi('Show status counts', 'إظهار أعداد الحالات')
                  : 'توسيع الجدول',
              () => setState(() => expanded = !expanded),
            ),
            group('مساحات العمل'),
            for (final e in _arTitles.entries)
              if (e.key != view && e.key != _ArView.customers)
                task(e.value, () => _list(e.key)),
            group('قيود محاسبية مستقلة'),
            for (final k in ['invoice', 'receipt', 'credit'])
              task('إنشاء قيد ${kinds[k]}', () => widget.journal(k)),
          ],
        ),
      ),
    );
  }

  List<Data> get scoped =>
      documents.where((r) => unit == '' || profile(r)['unit'] == unit).toList();
  bool _include(Data r, String key) {
    final k = r['kind'];
    if (view == _ArView.billing) {
      if (!_arBills.contains(k) && k != 'credit') return false;
      return switch (key) {
        'incomplete' => !done(r),
        'open' => _arBills.contains(k) && open(r),
        'overdue' => due(r),
        'credit' => k == 'credit',
        _ => true,
      };
    }
    if (view == _ArView.receipts) {
      return switch (key) {
        'available' => k == 'receipt' && open(r),
        'credits' => k == 'credit' && open(r),
        'batches' =>
          k == 'receipt' &&
              r['body']['batch'] != '' &&
              (batch == '' || r['body']['batch'] == batch),
        'reversed' => k == 'reversal' || r['reversed'] == true,
        _ => k == 'receipt',
      };
    }
    return key == 'released'
        ? k == 'recognition'
        : minorOf(r, 'deferred') > BigInt.zero;
  }

  Widget _buckets(bool vertical) {
    final labels = switch (view) {
      _ArView.billing => {
        'all': 'كل المعاملات',
        'incomplete': 'غير مكتملة',
        'open': 'فواتير مفتوحة',
        'overdue': 'متأخرة السداد',
        'credit': 'إشعارات دائنة',
      },
      _ArView.receipts => {
        'all': 'كل المتحصلات',
        'batches': 'دفعات التحصيل',
        'available': 'تحصيل غير مطبّق',
        'credits': 'دائن غير مطبّق',
        'reversed': 'حركات العكس',
      },
      _ => {'all': 'إيرادات مؤجلة', 'released': 'تم إثباتها'},
    };
    final base = scoped;
    Widget card(String key, String label) {
      final rows = base.where((r) => _include(r, key));
      final active = filter == key;
      final n = key == 'batches'
          ? base
                .where(
                  (r) => r['kind'] == 'receipt' && r['body']['batch'] != '',
                )
                .map((r) => r['body']['batch'])
                .toSet()
                .length
          : rows.length;
      final ageing = ['incomplete', 'available', 'credits'].contains(key);
      final older = ageing
          ? rows
                .where(
                  (r) =>
                      DateTime.parse(
                        today,
                      ).difference(DateTime.parse(r['body']['day'])).inDays >
                      10,
                )
                .length
          : 0;
      return SizedBox(
        width: vertical ? double.infinity : 154,
        child: OutlinedButton(
          key: ValueKey('ar-bucket-$key'),
          onPressed: () => _list(view, bucket: key),
          style: OutlinedButton.styleFrom(
            backgroundColor: active ? financeSoft : Colors.white,
            side: BorderSide(
              color: active ? financeOlive : hairline,
              width: active ? 2 : 1,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          ),
          child: Column(
            children: [
              Text(
                ui(label),
                textAlign: TextAlign.center,
                style: const TextStyle(color: ink, fontSize: 14),
              ),
              Text(
                '$n',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: vertical ? 26 : 20,
                  color: key == 'overdue' && n > 0
                      ? _financeError
                      : financeOliveDark,
                ),
              ),
              if (ageing)
                Text(
                  bi('Over 10 days  ·  $older', 'أكثر من ١٠ أيام  ·  $older'),
                  style: const TextStyle(color: mutedInk, fontSize: 12),
                ),
            ],
          ),
        ),
      );
    }

    final cards = [for (final e in labels.entries) card(e.key, e.value)];
    return vertical
        ? Column(spacing: 8, children: cards)
        : _FinanceHorizontalScroll(child: Row(spacing: 8, children: cards));
  }

  String get needle => query.trim().toLowerCase();
  Widget _ltr(String value) => Text(value, textDirection: TextDirection.ltr);
  Widget _results(
    List<Data> rows,
    List<String> headings,
    List<Widget> Function(Data) cells,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _table(headings, [for (final r in rows.take(limit)) cells(r)]),
      if (rows.length > limit)
        _link(
          'عرض المزيد  ($limit / ${rows.length})',
          () => setState(() => limit += 25),
        ),
    ],
  );
  Widget _transactions(List<Data> rows) {
    final rev = view == _ArView.revenue && page == _ArPage.list;
    final receipts = view == _ArView.receipts && page == _ArPage.list;
    if (receipts && filter == 'batches' && batch == '') {
      final groups = <String, List<Data>>{};
      for (final r in rows) {
        (groups[r['body']['batch']] ??= []).add(r);
      }
      return _table(
        [
          'رقم الدفعة',
          'عدد الإيصالات',
          'مكتملة',
          'إجمالي الإيصالات ($currency)',
        ],
        [
          for (final e in groups.entries)
            [
              _link(e.key, () => setState(() => batch = e.key)),
              _ltr('${e.value.length}'),
              _ltr('${e.value.where(done).length}'),
              _ltr(
                fmt(
                  e.value.fold<BigInt>(
                    BigInt.zero,
                    (sum, r) => sum + minorOf(r['body'], 'amount'),
                  ),
                ),
              ),
            ],
        ],
      );
    }
    return _results(
      rows,
      [
        rev
            ? 'رقم المعاملة'
            : receipts
            ? 'رقم المستند'
            : 'رقم المعاملة',
        if (rev) 'وحدة الأعمال' else if (receipts) 'طريقة التحصيل' else 'الفئة',
        'العميل',
        rev ? 'تاريخ المعاملة' : 'الحالة',
        'المبلغ ($currency)',
        if (!rev || filter != 'released') rev ? 'المؤجل' : 'المتبقي',
        if (!rev) 'التاريخ',
        if (receipts) 'الدفعة' else if (rev) 'البيان' else 'المصدر',
      ],
      (r) {
        final Data b = r['body'];
        return [
          _link(b['number'], () => _detail(r)),
          Text(
            rev
                ? profile(r)['unit']
                : receipts
                ? (_arMethods[b['method']] ?? kind(r))
                : ui(kind(r)),
          ),
          SizedBox(width: 134, child: Text(name(r))),
          rev ? _ltr(b['day']) : Text(ui(status(r))),
          _ltr(_money(b['amount'])),
          if (!rev || filter != 'released')
            _ltr(done(r) ? _money(rev ? r['deferred'] : r['remaining']) : '—'),
          if (!rev) _ltr(b['day']),
          if (receipts)
            Text(b['batch'] ?? '—')
          else if (rev)
            SizedBox(
              width: 190,
              child: Text(b['condition'] ?? b['description']),
            )
          else
            Text(transactionSource(r)),
        ];
      },
    );
  }

  BigInt _balance(int id) => documents
      .where((d) => d['customer_id'] == id)
      .fold(
        BigInt.zero,
        (n, d) =>
            _arBills.contains(d['kind']) ? n + minorOf(d) : n - minorOf(d),
      );
  String _net(int id) {
    final net = _balance(id);
    return '${fmt(net.abs())} ${net.isNegative ? 'دائن' : 'مدين'}';
  }

  Widget _register() {
    if (view == _ArView.customers) {
      final rows = customers.values.where((r) {
        final p = r['profile'];
        return (unit == '' || p['unit'] == unit) &&
            '${p['code']} ${p['name']} ${p['phone']} ${p['tax']}'
                .toLowerCase()
                .contains(needle);
      }).toList();
      return _results(
        rows,
        [
          'رمز العميل',
          'العميل',
          'الرصيد ($currency)',
          'حد الائتمان',
          'وحدة الأعمال',
          'الحالة',
        ],
        (r) {
          final p = r['profile'];
          return [
            _link(p['code'], () => _statement(r)),
            SizedBox(width: 155, child: Text(p['name'])),
            Text(_net(r['id'])),
            _ltr(p['limit'] == '0' ? '—' : fmt(p['limit'])),
            _ltr(p['unit']),
            Text(ui(p['active'] ? 'نشط' : 'متوقف')),
          ];
        },
      );
    }
    final rows = scoped.where((r) {
      final b = r['body'];
      return _include(r, filter) &&
          '${b['number']} ${b['description']} ${name(r)} ${profile(r)['code']} ${b['batch'] ?? ""} ${transactionSource(r)} ${projectOrigin(r)?.values.join(' ') ?? ''}'
              .toLowerCase()
              .contains(needle);
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (batch != '')
          _link(
            'دفعة $batch  ·  عرض كل الدفعات',
            () => setState(() => batch = ''),
          ),
        if (view == _ArView.revenue)
          _heading(
            filter == 'released'
                ? 'سجل إثبات الإيرادات (${rows.length})'
                : 'إيرادات مؤجلة بانتظار تحقق الشرط (${rows.length})',
          ),
        _transactions(rows),
      ],
    );
  }

  Widget _work(bool wide) {
    final cards = view != _ArView.customers && !expanded;
    final grid = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (customers.isEmpty) ...[
          Text(ui('لا يوجد عملاء مسجّلون. أنشئ أول عميل لإدخال المعاملات.')),
          if (view != _ArView.customers)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _link('إضافة أول عميل', () => _customer()),
            ),
          const SizedBox(height: 10),
        ],
        _register(),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _wrap([
          _filter(
            'وحدة الأعمال',
            unit,
            {
              '': 'كل وحدات الأعمال',
              for (final e in (widget.setup['units'] as Map).entries)
                e.key: '${e.key}  ${e.value[0]}',
            },
            (v) => setState(() {
              unit = v;
              limit = 25;
              batch = '';
            }),
            width: 245,
          ),
          SizedBox(
            width: 316,
            child: TextFormField(
              key: ValueKey((view, filter, unit)),
              initialValue: query,
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: view == _ArView.billing
                    ? bi(
                        'Number, customer or project',
                        'الرقم أو العميل أو المشروع',
                      )
                    : uiOpt('بحث بالرقم أو العميل'),
                isDense: true,
              ),
              onChanged: (s) => setState(() {
                query = s;
                limit = 25;
              }),
            ),
          ),
          Text(
            ui('العملة  ·  $currency'),
            style: const TextStyle(color: mutedInk, fontSize: 14),
          ),
        ]),
        const SizedBox(height: 14),
        if (cards && wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 149, child: _buckets(true)),
              const SizedBox(width: 12),
              Expanded(child: grid),
            ],
          )
        else ...[
          if (cards) ...[_buckets(false), const SizedBox(height: 12)],
          grid,
        ],
      ],
    );
  }

  List<Widget> _statementBody() {
    final p = record['profile'];
    final int id = record['id'];
    final rows = documents.where((d) => d['customer_id'] == id).toList();
    final cap = minorOf(p, 'limit');
    final overdue = rows.where(due).fold(BigInt.zero, (s, r) => s + minorOf(r));
    final credit = rows
        .where((r) => _arCredits.contains(r['kind']))
        .fold(BigInt.zero, (s, r) => s + minorOf(r));
    return [
      _panel(p['name'], [
        _wrap([
          RecordValue(label: 'الرمز', value: p['code'], identifier: true),
          RecordValue(
            label: 'وحدة الأعمال',
            value: p['unit'],
            identifier: true,
          ),
          RecordValue(
            label: 'حالة العميل',
            value: ui(p['active'] ? 'نشط' : 'متوقف'),
          ),
          RecordValue(label: 'أجل السداد بالأيام', value: '${p['terms']}'),
          RecordValue(
            label: 'الحد الائتماني',
            value: cap == BigInt.zero ? ui('غير محدد') : fmt(cap),
          ),
        ]),
        const Divider(),
        _wrap([
          RecordValue(label: 'الرصيد ($currency)', value: _net(id)),
          RecordValue(
            label: 'متأخر السداد',
            value: fmt(overdue),
            identifier: true,
          ),
          RecordValue(
            label: 'تحصيل ودائن غير مطبّق',
            value: fmt(credit),
            identifier: true,
          ),
        ]),
        if (cap > BigInt.zero && _balance(id) > cap)
          Text(
            ui('تجاوز العميل حد الائتمان.'),
            style: TextStyle(color: _financeWarning),
          ),
        const SizedBox(height: 10),
        Text(
          ui(
            'يشمل الرصيد المعاملات المكتملة قبل الترحيل النهائي. القيود المستقلة والأرصدة الافتتاحية خارج هذا الكشف.',
          ),
          style: TextStyle(color: mutedInk, fontSize: 14),
        ),
        const Divider(),
        _wrap([
          _link('تعديل العميل', () => _customer(record)),
          if (p['active']) ...[
            _link('إنشاء فاتورة عميل', () => _entry('invoice', client: id)),
            _link('إنشاء تحصيل', () => _entry('receipt', client: id)),
          ],
        ]),
      ]),
      _heading('حركات العميل'),
      _transactions(rows),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (view == _ArView.posting) {
      return _LedgerPosting(source: widget, back: _back);
    }
    final waiting = busy || widget.busy;
    final message = error.isEmpty ? widget.parentError : error;
    final listing = page == _ArPage.list;
    final area = Material(
      color: financeCanvas,
      child: LayoutBuilder(
        builder: (ctx, c) {
          final wide =
              listing &&
              !expanded &&
              c.maxWidth >= 920 &&
              MediaQuery.textScalerOf(ctx).scale(16) <= 20;
          final heading = _wrap([
            OutlinedButton.icon(
              onPressed: _back,
              icon: const Icon(Icons.arrow_back, size: 18),
              label: Text(ui('رجوع')),
            ),
            Text(
              ui(title),
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: financeOliveDark,
              ),
            ),
          ]);
          final content = SingleChildScrollView(
            key: PageStorageKey((view, page, current?['id'], filter, unit)),
            primary: false,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ready)
                  ...switch (page) {
                    _ArPage.list => [_work(wide)],
                    _ArPage.customer => _customerForm(),
                    _ArPage.statement => _statementBody(),
                    _ArPage.entry => _entryForm(),
                    _ArPage.detail => _documentDetail(),
                    _ => _operationForm(),
                  },
              ],
            ),
          );
          return AbsorbPointer(
            absorbing: waiting,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(
                  height: 3,
                  child: ColoredBox(color: financeOlive),
                ),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: page == _ArPage.detail && current?['kind'] == 'invoice'
                      ? _invoiceHeader()
                      : listing && ready
                      ? _taskHeader(heading, _taskButton(ctx, _tasks))
                      : heading,
                ),
                if (waiting && !confirming)
                  const LinearProgressIndicator()
                else
                  const Divider(height: 1),
                if (message != '')
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: c.maxHeight * .2),
                    child: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            ui(message),
                            style: const TextStyle(color: _financeError),
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(child: content),
              ],
            ),
          );
        },
      ),
    );
    return WorkspaceBackScope(
      onBack: () {
        if (!waiting && !confirming) _back();
      },
      child: area,
    );
  }
}
