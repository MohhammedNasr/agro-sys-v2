part of 'finance.dart';

String get _generalTitle => bi('General Information', 'المعلومات العامة');
String get _customersTitle => bi('Customers', 'العملاء');
String get _linesTitle => bi('Lines', 'البنود');

// AR applications identify their source by the unique company document
// number. Recognition and reversal documents instead carry a parent ID.
class _InvoiceActivity {
  _InvoiceActivity(this.invoice, List<Data> documents) {
    final customer = documents.where(
      (d) =>
          d['customer_id'] == invoice['customer_id'] && d['journal_id'] != null,
    );
    final byNumber = {
      for (final d in customer)
        if (_arCredits.contains(d['kind'])) d['body']['number'] as String: d,
    };
    for (final Data a in invoice['applications']) {
      final d = byNumber[a['number']];
      if (d == null) {
        missingSource = true;
        continue;
      }
      final amount = BigInt.parse(a['amount']);
      final int id = d['id'];
      shares[id] = (shares[id] ?? BigInt.zero) + amount;
      if (a['reversed'] != true) {
        if (d['kind'] == 'credit') {
          credits += amount;
        } else {
          receipts += amount;
        }
      }
    }
    final related =
        customer
            .where(
              (d) => switch (d['kind']) {
                'recognition' => d['parent_id'] == invoice['id'],
                'receipt' || 'credit' => shares.containsKey(d['id']),
                'reversal' => shares.containsKey(d['parent_id']),
                _ => false,
              },
            )
            .toList()
          ..sort((a, b) {
            final order = (a['body']['day'] as String).compareTo(
              b['body']['day'],
            );
            return order != 0 ? order : (a['id'] as int).compareTo(b['id']);
          });
    if (invoice['journal_id'] != null) linked.add(invoice);
    linked.addAll(related);
  }

  final Data invoice;
  final linked = <Data>[];
  final shares = <int, BigInt>{};
  bool missingSource = false;
  BigInt receipts = BigInt.zero, credits = BigInt.zero;
  Iterable<Data> get releases =>
      linked.where((d) => d['kind'] == 'recognition');
}

class _InvoiceJournals {
  final byId = <int, Data>{};
  final adjustmentByDocument = <int, int>{};
  bool projectLookupFailed = false;
}

extension _ArInvoice on _ReceivablesState {
  String _money(Object n) => GroupedAmount.display(fmt(n));

  String get _invoiceNumber => record['body']['number'];
  String get _missingLink => bi(
    'Some linked records could not be loaded. Refresh the invoice and try again.',
    'تعذّر تحميل بعض السجلات المرتبطة. حدّث الفاتورة وحاول مرة أخرى.',
  );

  Future<void> _refreshInvoice() async {
    final id = record['id'];
    await _load();
    if (!mounted) return;
    final updated = documents.where((d) => d['id'] == id).firstOrNull;
    if (updated == null) {
      _list(view);
      throw FormatException(
        bi('Invoice no longer available.', 'لم تعد الفاتورة متاحة.'),
      );
    }
    current = updated;
  }

  Widget _invoiceHeader() {
    final narrow = MediaQuery.textScalerOf(context).scale(16) > 22;
    Widget menuLabel(String text) => ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.max(112, MediaQuery.sizeOf(context).width - 122),
      ),
      child: Text(text),
    );
    final actions = MenuAnchor(
      childFocusNode: _actionsFocus,
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.menu_book_outlined),
          onPressed: () => _invoiceDialog(accounting: true),
          child: menuLabel(bi('View Accounting', 'عرض القيود المحاسبية')),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.account_balance_wallet_outlined),
          onPressed: () => _invoiceDialog(accounting: false),
          child: menuLabel(bi('View Balance Details', 'عرض تفاصيل الأرصدة')),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.refresh),
          onPressed: () => _run(_refreshInvoice),
          child: menuLabel(bi('Refresh invoice', 'تحديث الفاتورة')),
        ),
      ],
      builder: (ctx, controller, child) => FilledButton.icon(
        key: const ValueKey('ar-invoice-actions'),
        focusNode: _actionsFocus,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_drop_down),
        label: Text(bi('Actions', 'الإجراءات')),
      ),
    );
    final title = Text(
      '${bi('Invoice', 'فاتورة')}  \u2066$_invoiceNumber\u2069',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: financeOliveDark,
      ),
    );
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        color: due(record) ? const Color(0xfffff0d2) : financeSelection,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          ui(status(record)),
          style: TextStyle(
            color: due(record) ? _financeWarning : financeOliveDark,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (ctx, c) {
        final compact = narrow || c.maxWidth < 650;
        final back = compact
            ? IconButton.outlined(
                tooltip: ui('رجوع'),
                onPressed: _back,
                icon: const Icon(Icons.arrow_back),
              )
            : OutlinedButton.icon(
                onPressed: _back,
                icon: const Icon(Icons.arrow_back, size: 18),
                label: Text(ui('رجوع')),
              );
        // Keep the action menu at the physical top right in both languages.
        return Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment:
                    compact && Directionality.of(ctx) == TextDirection.rtl
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start,
                children: [
                  back,
                  if (!compact) ...[
                    const SizedBox(width: 14),
                    Flexible(child: title),
                    const SizedBox(width: 12),
                    chip,
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth - 60),
              child: actions,
            ),
          ],
        );
      },
    );
  }

  Widget _facts(List<Widget> fields, {int columns = 4}) => LayoutBuilder(
    builder: (ctx, c) {
      final space = MediaQuery.textScalerOf(ctx).scale(160);
      final n = ((c.maxWidth + 16) / (space + 16)).floor().clamp(1, columns);
      return Wrap(
        spacing: 16,
        runSpacing: 14,
        children: [
          for (final field in fields)
            SizedBox(width: (c.maxWidth - 16 * (n - 1)) / n, child: field),
        ],
      );
    },
  );

  RecordValue _id(String label, String value) => RecordValue(
    label: label,
    value: value,
    identifier: true,
    selectable: true,
  );

  List<Widget> _invoiceSections() {
    final r = record;
    final Data b = r['body'];
    final p = profile(r);
    final origin = projectOrigin(r);
    final dueDays = DateTime.parse(
      b['due'] + 'T00:00:00Z',
    ).difference(DateTime.parse(b['day'] + 'T00:00:00Z')).inDays;
    final terms = dueDays == 0
        ? bi('Due immediately', 'مستحقة فوراً')
        : bi('Net $dueDays days', '$dueDays يومًا');
    final total = _money(b['amount']);
    return [
      _panel(_generalTitle, [
        _facts([
          _id(bi('Invoice number', 'رقم الفاتورة'), _invoiceNumber),
          RecordValue(
            label: bi('Source', 'المصدر'),
            value: transactionSource(r),
          ),
          _id('وحدة الأعمال', p['unit']),
          _id(bi('Invoice total', 'إجمالي الفاتورة'), '$total $currency'),
          _id('تاريخ المعاملة', b['day']),
          RecordValue(label: 'الحالة', value: ui(status(r))),
          RecordValue(
            label: 'حالة القيد',
            value: done(r)
                ? ui(_states[r['journal_status']]!)
                : bi('No journal yet', 'لم يُنشأ قيد بعد'),
          ),
          _id(
            bi('Outstanding', 'المبلغ المتبقي'),
            done(r) ? '${_money(r['remaining'])} $currency' : '—',
          ),
        ]),
        if (origin != null) ...[
          const Divider(height: 26),
          _facts([
            RecordValue(
              label: bi('Project', 'المشروع'),
              value: "${origin['project_code']} · ${origin['project_name']}",
            ),
            _id(bi('Contract', 'العقد'), origin['contract']),
            RecordValue(
              label: bi('Contract line', 'بند العقد'),
              value: "${origin['line_code']} · ${origin['line_name']}",
            ),
          ], columns: 3),
        ],
      ]),
      _panel(_customersTitle, [
        _facts([
          RecordValue(
            label: bi('Bill-to customer', 'العميل المفوتر له'),
            value: p['name'],
            selectable: true,
          ),
          _id('رمز العميل', p['code']),
          RecordValue(
            label: bi('Bill-to site', 'موقع الفوترة'),
            value: b['site'],
          ),
          RecordValue(label: bi('Payment terms', 'شروط السداد'), value: terms),
          _id('تاريخ الاستحقاق', b['due']),
        ], columns: 5),
        if (!done(r) &&
            minorOf(p, 'limit') > BigInt.zero &&
            _balance(r['customer_id']) + minorOf(b, 'amount') >
                minorOf(p, 'limit'))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              ui('يتجاوز رصيد العميل بعد الإكمال حد الائتمان.'),
              style: const TextStyle(color: _financeWarning),
            ),
          ),
      ]),
      _panel(_linesTitle, [
        _table(
          [
            bi('Line', 'البند'),
            bi('Description', 'البيان'),
            bi('Revenue policy', 'سياسة الإيراد'),
            bi('Amount ($currency)', 'المبلغ ($currency)'),
          ],
          [
            [
              _ltr('1'),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: SelectableText(b['description']),
              ),
              Text(
                b['deferred'] != null
                    ? bi('Deferred', 'مؤجل')
                    : bi('No deferral', 'دون تأجيل'),
              ),
              _ltr(total),
            ],
          ],
        ),
        const SizedBox(height: 12),
        _facts([
          if (p['account'] != null)
            _id('حساب الذمم المدينة', p['account'].join('-')),
          if (b['account'] != null) _id('حساب الإيراد', b['account'].join('-')),
          if (b['deferred'] != null)
            _id('حساب الإيراد المؤجل', b['deferred'].join('-')),
          if (b['condition'] != null)
            RecordValue(label: 'شرط إثبات الإيراد', value: b['condition']),
        ], columns: b['deferred'] != null ? 4 : 2),
      ]),
    ];
  }

  Future<void> _invoiceDialog({required bool accounting}) async {
    final activity = _InvoiceActivity(record, documents);
    final entries = accounting ? _invoiceJournals(activity) : null;
    await showWorkspaceDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 1020),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PopupHeading(
                title: accounting
                    ? bi('Invoice accounting', 'قيود الفاتورة')
                    : bi('Balance details', 'تفاصيل الأرصدة'),
                onClose: () => Navigator.pop(ctx),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _wrap([
                        _ltr(_invoiceNumber),
                        Text(name(record)),
                        Text(
                          currency,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      if (!done(record))
                        Text(
                          bi(
                            'This invoice is incomplete. It has no journal and has not changed the customer balance.',
                            'الفاتورة غير مكتملة. لم يُنشأ لها قيد ولم تؤثر في رصيد العميل.',
                          ),
                        )
                      else ...[
                        if (activity.missingSource)
                          Text(
                            _missingLink,
                            style: const TextStyle(color: _financeError),
                          ),
                        if (entries != null)
                          FutureBuilder<_InvoiceJournals>(
                            future: entries,
                            builder: (context, snapshot) {
                              if (snapshot.hasError) {
                                return Text(
                                  _missingLink,
                                  style: const TextStyle(color: _financeError),
                                );
                              }
                              if (!snapshot.hasData) {
                                return const LinearProgressIndicator();
                              }
                              final journals = snapshot.requireData;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (journals.projectLookupFailed)
                                    Text(
                                      bi(
                                        'Could not check Projects for additional GL adjustments.',
                                        'تعذّر التحقق من قيود التسوية الإضافية للمشاريع.',
                                      ),
                                      style: const TextStyle(
                                        color: _financeWarning,
                                      ),
                                    ),
                                  for (final d in activity.linked) ...[
                                    _accountingEntry(
                                      d,
                                      journals.byId[d['journal_id']],
                                      activity,
                                    ),
                                    if (journals.adjustmentByDocument[d['id']]
                                        case final int id)
                                      _accountingEntry(
                                        d,
                                        journals.byId[id],
                                        activity,
                                        adjustment: id,
                                      ),
                                  ],
                                ],
                              );
                            },
                          )
                        else
                          ..._balanceDetails(activity),
                      ],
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

  Future<_InvoiceJournals> _invoiceJournals(_InvoiceActivity activity) async {
    final results = _InvoiceJournals();
    final arDocuments = {
      for (final d in activity.linked) d['journal_id'] as int: d['id'] as int,
    };
    // Project funding can post a separate tax or FX journal. Only admins
    // receive the event result with the explicit pair of journal IDs.
    final glRefs = <int, String>{};
    if (widget.admin &&
        arDocuments.isNotEmpty &&
        projectOrigin(activity.invoice) != null &&
        activity.invoice['body']['deferred'] == null) {
      try {
        final Data project = await widget.request('ppm_load', {'day': today});
        for (final Data event in project['events']) {
          final Data? result = event['result'];
          if (event['stage'] != 'approved' ||
              result == null ||
              result['adjustment'] == null ||
              result['document'] == null ||
              arDocuments[result['journal']] != result['document'])
            continue;
          final int id = result['adjustment'];
          glRefs[id] = 'PPM/${event['id']}';
          results.adjustmentByDocument[result['document']] = id;
        }
      } catch (_) {
        results.projectLookupFailed = true;
      }
    }
    // Jump over gaps in the descending GL register with its exclusive cursor.
    final pending = {...arDocuments.keys, ...glRefs.keys};
    while (mounted && pending.isNotEmpty) {
      final next = pending.reduce(math.max);
      final page = await widget.request('list', {'before': next + 1}) as List;
      for (final Data row in page) {
        final Data doc = row['document'];
        final int id = row['id'];
        if (!pending.contains(id)) continue;
        if (arDocuments.containsKey(id)
            ? doc['source'] == 'AR' && doc['ar_document_id'] == arDocuments[id]
            : doc['source'] == 'GL' && doc['ref'] == glRefs[id]) {
          results.byId[id] = row;
          pending.remove(id);
        }
      }
      // Missing links must be reported, never retried in a loop.
      pending.remove(next);
    }
    return results;
  }

  Widget _accountingEntry(
    Data d,
    Data? journal,
    _InvoiceActivity activity, {
    int? adjustment,
  }) {
    final Data body = d['body'];
    final type = adjustment != null
        ? bi('Project GL adjustment', 'قيد تسوية المشروع في الأستاذ العام')
        : d['kind'] == 'recognition'
        ? bi('Revenue recognition', 'إثبات الإيراد')
        : ui(kind(d));
    final share =
        activity.shares[d['kind'] == 'reversal' ? d['parent_id'] : d['id']];
    final reversed = d['reversed'] == true || d['kind'] == 'reversal';
    final lines = journal?['document']['lines'] as List?;
    return _panel('$type  ·  \u2066${body['number']}\u2069', [
      _wrap([
        _id(bi('Journal ID', 'رقم القيد'), '${adjustment ?? d['journal_id']}'),
        _id('تاريخ القيد', journal?['document']['day'] ?? body['day']),
        if (journal != null || adjustment == null)
          RecordValue(
            label: 'حالة القيد',
            value: ui(
              journal != null
                  ? _journalStatus(journal)
                  : _states[d['journal_status']]!,
            ),
          ),
        if (journal?['gl_batch'] != null)
          _id('دفعة الأستاذ العام', journal!['gl_batch']),
        if (share != null && adjustment == null)
          _id(
            reversed
                ? bi('Reversed on this invoice', 'المعكوس على هذه الفاتورة')
                : bi('Applied to this invoice', 'المطبّق على هذه الفاتورة'),
            _money(share),
          ),
      ]),
      const SizedBox(height: 12),
      if (lines == null)
        Text(_missingLink, style: const TextStyle(color: _financeError))
      else
        _table(
          [
            bi('Account', 'الحساب'),
            bi('Account name', 'اسم الحساب'),
            bi('Debit ($currency)', 'مدين ($currency)'),
            bi('Credit ($currency)', 'دائن ($currency)'),
          ],
          [
            for (final line in lines)
              [
                SelectableText(
                  line['codes'].join('-'),
                  textDirection: TextDirection.ltr,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 270),
                  child: Text(
                    widget.setup['values']['2'][line['codes'][2]]?[0] ?? '—',
                  ),
                ),
                _ltr(_money(line['dr'])),
                _ltr(_money(line['cr'])),
              ],
          ],
        ),
    ]);
  }

  List<Widget> _balanceDetails(_InvoiceActivity activity) {
    final r = activity.invoice;
    final amount = minorOf(r['body'], 'amount');
    final deferred = minorOf(r, 'deferred');
    final applications = r['applications'] as List;
    final net = _balance(r['customer_id']);
    final deferredInvoice = r['body']['deferred'] != null;
    final released = activity.releases.toList();
    final posted = released
        .where((d) => d['journal_status'] == 'final')
        .fold(BigInt.zero, (sum, d) => sum + minorOf(d['body'], 'amount'));
    final remaining = <int, BigInt>{};
    var running = amount;
    for (final d in released) {
      running -= minorOf(d['body'], 'amount');
      remaining[d['id']] = running;
    }
    return [
      _panel(bi('Invoice balance', 'رصيد الفاتورة'), [
        _facts([
          _id(bi('Invoice total', 'إجمالي الفاتورة'), _money(amount)),
          if (!activity.missingSource) ...[
            _id(
              bi('Receipts applied', 'التحصيلات المطبقة'),
              _money(activity.receipts),
            ),
            _id(
              bi('Credits applied', 'الإشعارات الدائنة المطبقة'),
              _money(activity.credits),
            ),
          ] else
            _id(
              bi('Total applied', 'إجمالي المطبق'),
              _money(amount - minorOf(r)),
            ),
          _id(bi('Outstanding', 'المبلغ المتبقي'), _money(r['remaining'])),
        ]),
        if (applications.isNotEmpty) ...[
          const SizedBox(height: 14),
          _table(
            ['المستند المقابل', 'التاريخ', 'المبلغ ($currency)', 'الحالة'],
            [
              for (final a in applications)
                [
                  _ltr(a['number']),
                  _ltr(a['date'].substring(0, 10)),
                  _ltr(_money(a['amount'])),
                  Text(ui(a['reversed'] ? 'معكوس' : 'مطبّق')),
                ],
            ],
          ),
        ],
      ]),
      _panel(bi('Revenue', 'الإيراد'), [
        _facts([
          if (deferredInvoice) ...[
            _id(
              bi('Originally deferred', 'المؤجل عند الفوترة'),
              _money(amount),
            ),
            _id(
              bi('Recognized in AR', 'المثبت في حسابات العملاء'),
              _money(amount - deferred),
            ),
            _id(
              bi('Of which posted to GL', 'منه مرحّل للأستاذ العام'),
              _money(posted),
            ),
          ] else
            RecordValue(
              label: 'سياسة الإيراد',
              value: bi('No deferral', 'دون تأجيل'),
            ),
          _id(bi('Unearned revenue', 'الإيراد غير المكتسب'), _money(deferred)),
        ]),
        if (released.isNotEmpty) ...[
          const SizedBox(height: 14),
          _table(
            [
              bi('Recognition', 'مستند الإثبات'),
              'التاريخ',
              'حالة القيد',
              bi('Recognized', 'المثبت'),
              bi('Unearned after release', 'المؤجل بعد الإثبات'),
            ],
            [
              for (final d in released)
                [
                  _ltr(d['body']['number']),
                  _ltr(d['body']['day']),
                  Text(ui(_states[d['journal_status']]!)),
                  _ltr(_money(d['body']['amount'])),
                  _ltr(_money(remaining[d['id']]!)),
                ],
            ],
          ),
        ],
        if (deferredInvoice && running != deferred)
          Text(_missingLink, style: const TextStyle(color: _financeError)),
      ]),
      _facts([
        _id(
          bi(
            'Customer balance · all transactions',
            'رصيد العميل لكل المعاملات',
          ),
          '${_money(net.abs())} $currency ${net.isNegative ? ui('دائن') : ui('مدين')}',
        ),
        _id('تاريخ الاستحقاق', r['body']['due']),
      ], columns: 2),
      const SizedBox(height: 10),
      Text(
        bi(
          'AR includes completed transactions, even before final posting. Revenue recognition does not change the amount due.',
          'تشمل الأرصدة المعاملات المكتملة حتى قبل الترحيل النهائي. إثبات الإيراد لا يغيّر المبلغ المستحق على العميل.',
        ),
        style: const TextStyle(color: mutedInk),
      ),
    ];
  }
}
