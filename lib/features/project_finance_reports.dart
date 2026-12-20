part of 'finance.dart';

extension _ProjectFinanceReports on _ProjectFinanceState {
  Data versionRef(Data row) => {'id': row['id'], 'version': row['version']};

  Map<String, String> get states => {
    'reserved': bi('Reserved', 'محجوز'),
    'draft': bi('Invoice draft', 'مسودة فاتورة'),
    'complete': bi('Completed', 'مكتمل'),
    'cancelled': bi('Cancelled', 'ملغى'),
    'review': bi('Correction required', 'مطلوب تصحيح'),
    'reviewed': bi('Reviewed', 'تمت المراجعة'),
  };

  String kindName(String kind) => switch (kind) {
    'invoice' => bi('Invoice', 'فاتورة'),
    'recognition' => bi('Revenue recognition', 'إثبات إيراد'),
    'asset' => bi('Contract asset', 'أصل عقد'),
    'settlement' => bi('Contract asset settlement', 'تسوية أصل العقد'),
    'correction' => bi('Correction', 'تصحيح'),
    _ => kind,
  };

  String why(String? reason) => switch (reason) {
    'opening' => bi('Reviewed opening invoice', 'فاتورة افتتاحية تمت مطابقتها'),
    'due' => bi('Amount due', 'فرق مستحق'),
    'no_delta' => bi('No additional amount due', 'لا فرق مستحق'),
    'correction' => bi(
      'Reduction requires a linked correction. No automatic reversal.',
      'يحتاج الانخفاض إلى تصحيح مرتبط بالأصل. لن يُنشأ عكس تلقائي.',
    ),
    'tracking' => bi('Tracking only', 'متابعة فقط'),
    'before_cutover' => bi('Before the cutover date', 'قبل تاريخ بدء الاحتساب'),
    'awaiting_invoice' => bi(
      'Complete the deferred invoice first.',
      'أكمل الفاتورة المؤجلة أولاً.',
    ),
    'awaiting_asset' => bi(
      'Awaiting contract asset settlement setup',
      'بانتظار إعداد تسوية أصل العقد',
    ),
    'policy_pending' => bi(
      'Awaiting finance policy approval',
      'بانتظار اعتماد السياسة المالية',
    ),
    'no_evidence' => bi(
      'No qualifying approved evidence',
      'لا يوجد دليل معتمد يحقق الشرط',
    ),
    'blocked' => bi(
      'Blocked. Review the approved version and linked documents.',
      'التنفيذ محجوب. راجع النسخة المعتمدة والمستندات المرتبطة.',
    ),
    _ => reason ?? '',
  };

  String percent(Object value) {
    final decimal = num.tryParse(value.toString());
    if (decimal == null) return '—';
    final text = decimal.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '$text%';
  }

  String billedPercent(Data row) {
    final value = BigInt.tryParse(row['amount'].toString());
    final billed = BigInt.tryParse(row['billed'].toString());
    if (value == null || value <= BigInt.zero || billed == null) return '—';
    final pct = (billed * BigInt.from(10000) + value ~/ BigInt.two) ~/ value;
    return percent(money(pct, 2));
  }

  List<Widget> progressMetrics(Data row) => [
    for (final e in {
      'planned_pct': bi('Planned', 'المخطط'),
      'executed_pct': bi('Executed', 'المنفذ'),
      'accepted_pct': bi('Accepted', 'المقبول'),
    }.entries)
      RecordValue(
        label: e.value,
        value: row[e.key] == null
            ? bi('Unavailable', 'غير قابل للحساب')
            : percent(row[e.key]),
        identifier: row[e.key] != null,
      ),
    if (row['billed'] != null)
      RecordValue(
        label: bi('Billed share', 'نسبة الفوترة'),
        value: billedPercent(row),
        identifier: true,
      ),
  ];

  List<Data> linked(Data proposal) =>
      rows('links').where((l) => l['proposal_id'] == proposal['id']).toList();

  List<Widget> calculation(Data item) => [
    if (item['reason'] != null)
      Text(
        why(item['reason']),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    const SizedBox(height: 8),
    _wrap([
      for (final e in {
        'target': bi('Cumulative target', 'المستهدف التراكمي'),
        'used': bi('Used', 'السابق'),
        'reserved': bi('Reserved', 'المحجوز'),
        'delta': bi('Difference', 'الفرق'),
        'amount': bi('Proposal ($currency)', 'المقترح ($currency)'),
      }.entries)
        RecordValue(label: e.value, value: fmt(item[e.key]), identifier: true),
    ]),
    const SizedBox(height: 12),
    journalLines(item['lines'] ?? []),
  ];

  Future<T?> sheet<T>(
    String title,
    List<Widget> Function(BuildContext, StateSetter) body,
  ) => showWorkspaceDialog<T>(
    context: context,
    useRootNavigator: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, box) {
                final content = body(ctx, update);
                final header = PopupHeading(
                  title: title,
                  onClose: () => Navigator.pop(ctx),
                );
                final scale = MediaQuery.textScalerOf(ctx).scale(1);
                // Keep the controls in view unless the keyboard or large text
                // leaves too little room to read the actual document.
                final pinned =
                    box.maxHeight >= 340 * scale && box.maxWidth >= 280 * scale;
                final footer = pinned && content.lastOrNull is ActionFooter
                    ? content.removeLast()
                    : null;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (pinned) header,
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!pinned) header,
                            const SizedBox(height: 12),
                            ...content,
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    ?footer,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> preview({bool simulation = false}) async {
    final params = {'line_id': selection, 'day': day};
    final ticket = epoch;
    final Data view = await request('pf_preview', {
      ...params,
      if (simulation) 'rule': rulePayload(),
    });
    if (!mounted || epoch != ticket) return;
    final canReserve = [
      'billing',
      'revenue',
    ].any((k) => ['due', 'correction'].contains(view[k]?['reason']));
    final reserve = await sheet<bool>(
      bi('Financial preview', 'المعاينة المالية'),
      (ctx, _) => [
        Text(lineTitle(line)),
        Text(
          bi(
            'Preview only. No invoice, journal or reservation has been created.',
            'معاينة فقط. لم تُنشأ فاتورة أو قيد أو حجز.',
          ),
        ),
        _wrap([
          RecordValue(
            label: bi('Customer', 'العميل'),
            value: customer?['name'] ?? '—',
          ),
          RecordValue(
            label: bi('Period date', 'تاريخ الفترة'),
            value: day,
            identifier: true,
          ),
          RecordValue(
            label: bi('Company segment', 'مقطع الشركة'),
            value: customer?['account']?.first ?? '—',
            identifier: true,
          ),
        ]),
        for (final path in ['billing', 'revenue'])
          if (view[path] != null) ...[
            heading(
              path == 'billing'
                  ? bi('Billing', 'الفوترة')
                  : bi('Revenue', 'الإيراد'),
            ),
            ...calculation(view[path]),
          ],
        const SizedBox(height: 12),
        ActionFooter(
          actions: [
            OutlinedButton(
              autofocus: true,
              onPressed: () => Navigator.pop(ctx),
              child: Text(bi('Close', 'إغلاق')),
            ),
            if (!simulation && canReserve)
              FilledButton(
                key: const ValueKey('pf-evaluate'),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(bi('Create proposals', 'إنشاء المقترحات')),
              ),
          ],
        ),
      ],
    );
    if (reserve == true && mounted && epoch == ticket) {
      await write(
        'pf_evaluate',
        {...params, 'preview': view},
        bi(
          'Proposals updated. No documents created.',
          'حُدّثت المقترحات دون إنشاء مستندات.',
        ),
      );
    }
  }

  List<Widget> sourceEvidence(Data item) {
    final ids = item['event_ids'] as List? ?? const [];
    final events = rows('events').isNotEmpty
        ? rows('events')
        : workspaceRows('events');
    final rule = rows(
      'rules',
    ).where((r) => r['id'] == item['rule_id']).firstOrNull;
    return [
      if (rule != null)
        RecordValue(
          label: bi('Rule version', 'نسخة القاعدة'),
          value: "${rule['version']} · ${rule['rule']['effective']}",
          identifier: true,
        ),
      for (final event in events.where((e) => ids.contains(e['id']))) ...[
        const Divider(),
        _wrap([
          RecordValue(
            label: bi('Event reference', 'مرجع الواقعة'),
            value: event['reference'] ?? '—',
            identifier: true,
            selectable: true,
          ),
          RecordValue(
            label: bi('Date', 'التاريخ'),
            value: event['day'],
            identifier: true,
          ),
          if (event['node_id'] != null)
            RecordValue(
              label: bi('Task', 'المهمة'),
              value: byId('nodes', event['node_id'])?['name'] ?? '—',
            ),
          if (event['evidence'] != null)
            RecordValue(
              label: bi('Evidence', 'الدليل'),
              value: event['evidence'],
              selectable: true,
            ),
          if (event['approved_by'] != null)
            RecordValue(
              label: bi('Approved by', 'المعتمد'),
              value:
                  byId('employees', event['approved_by'])?['name'] ??
                  event['approved_by'],
            ),
          if (event['document_id'] != null &&
              event['contract_id'] != null &&
              widget.onOpenDocument != null)
            OutlinedButton.icon(
              key: ValueKey("pf-document-${event['id']}"),
              icon: const Icon(Icons.description_outlined),
              label: Text(
                byId('documents', event['document_id'])?['filename'] ??
                    bi('Open evidence', 'فتح الدليل'),
              ),
              onPressed: () => widget.onOpenDocument!(
                event['contract_id'],
                event['document_id'],
              ),
            )
          else if (event['document_id'] != null)
            RecordValue(
              label: bi('Source document', 'مستند المصدر'),
              value:
                  byId('documents', event['document_id'])?['filename'] ??
                  event['document_id'].toString(),
              selectable: true,
            ),
          if ((event['unit_ids'] as List?)?.isNotEmpty == true)
            RecordValue(
              label: bi('Units', 'الوحدات'),
              value: (event['unit_ids'] as List)
                  .map((id) => byId('units', id)?['code'] ?? id)
                  .join(' · '),
              identifier: true,
            ),
        ]),
      ],
    ];
  }

  List<Widget> documentDetails(Data link) => [
    const Divider(),
    _wrap([
      RecordValue(
        label: bi('Document', 'المستند'),
        value: link['number'] ?? '—',
        identifier: true,
        selectable: true,
      ),
      RecordValue(
        label: bi('Date', 'التاريخ'),
        value: link['day'] ?? '—',
        identifier: true,
      ),
      RecordValue(
        label: bi('Amount ($currency)', 'المبلغ ($currency)'),
        value: fmt(link['amount']),
        identifier: true,
      ),
      if (link['body']?['description'] != null)
        RecordValue(
          label: bi('Description', 'البيان'),
          value: link['body']['description'],
        ),
      if (link['journal_id'] != null) ...[
        RecordValue(
          label: bi('Journal', 'القيد'),
          value: link['ref'] ?? link['journal_id'].toString(),
          identifier: true,
          selectable: true,
        ),
        RecordValue(
          label: bi('GL status', 'حالة الأستاذ'),
          value: link['journal_status'] == 'final'
              ? bi('Posted', 'مرحّل')
              : bi('Awaiting posting', 'بانتظار الترحيل'),
        ),
      ] else
        Text(
          bi(
            'Draft. No customer balance change yet.',
            'مسودة. لم يتغير رصيد العميل بعد.',
          ),
        ),
    ]),
    journalLines(link['lines'] ?? []),
  ];

  Future<void> review(Data proposal) async {
    final ticket = epoch;
    final Data latest = await request('pf_review', {'id': proposal['id']});
    if (!mounted || epoch != ticket) return;
    if (latest['state'] != 'reserved' ||
        latest['version'] != proposal['version']) {
      await load();
      throw FormatException(issue('pf_stale'));
    }
    final invoice = ['invoice', 'settlement'].contains(latest['kind']);
    final title = invoice
        ? bi('Create invoice draft', 'إنشاء مسودة فاتورة')
        : bi('Confirm revenue recognition', 'تأكيد إثبات الإيراد');
    final impact = invoice
        ? bi(
            'Saving the draft does not change the customer balance. Complete it separately to create the linked journal.',
            'حفظ المسودة لا يغيّر رصيد العميل. أكملها في خطوة منفصلة لإنشاء القيد المرتبط.',
          )
        : bi(
            'Recognition updates the available balance and creates a draft journal. GL balances change only after posting.',
            'يغيّر الإثبات الرصيد المتاح وينشئ مسودة قيد. تتغير أرصدة الأستاذ بعد الترحيل فقط.',
          );
    final allocations = (latest['allocations'] as List? ?? const [])
        .cast<Data>();
    String number = '',
        description = line['name'],
        date = latest['day'],
        validation = '';
    final approved = await sheet<bool>(
      bi('Review proposal', 'مراجعة المقترح'),
      (ctx, update) => [
        Text(lineTitle(line)),
        _wrap([
          RecordValue(
            label: bi('Customer', 'العميل'),
            value: customer?['name'] ?? '—',
          ),
          RecordValue(
            label: bi('Billing site', 'موقع الفوترة'),
            value: line['site'] ?? '—',
          ),
          RecordValue(
            label: bi('Currency', 'العملة'),
            value: currency,
            identifier: true,
          ),
        ]),
        ...sourceEvidence(latest),
        heading(kindName(latest['kind'])),
        ...calculation(latest),
        if (allocations.isNotEmpty) ...[
          heading(bi('Invoice allocation', 'التوزيع على الفواتير')),
          for (final a in allocations)
            _wrap([
              RecordValue(
                label: bi('Invoice', 'الفاتورة'),
                value: a['number'],
                identifier: true,
              ),
              if (a['available'] != null)
                RecordValue(
                  label: bi('Available', 'المتاح'),
                  value: fmt(a['available']),
                  identifier: true,
                ),
              RecordValue(
                label: bi('Allocated', 'المخصص'),
                value: fmt(a['amount']),
                identifier: true,
              ),
            ]),
          if (allocations.length > 1)
            Text(
              bi(
                'Each invoice gets its own entry. The reference will end in -1, -2 and so on.',
                'ينشأ قيد لكل فاتورة. يُضاف رقم تسلسلي مثل ‎-1 و‎-2 إلى المرجع.',
              ),
            ),
        ],
        Text(impact),
        if (latest['kind'] == 'invoice' || widget.admin) ...[
          const SizedBox(height: 12),
          _wrap([
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(date),
              onPressed: () async {
                final d = await _pickDate(ctx, date);
                if (d != null && ctx.mounted) update(() => date = d);
              },
            ),
            SizedBox(
              width: 250,
              child: TextFormField(
                key: const ValueKey('pf-number'),
                autofocus: true,
                textDirection: TextDirection.ltr,
                maxLength: 60,
                onChanged: (v) => number = v.trim(),
                decoration: InputDecoration(
                  labelText: bi('Document number *', 'رقم المستند *'),
                  counterText: '',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ),
            SizedBox(
              width: 330,
              child: TextFormField(
                key: const ValueKey('pf-description'),
                initialValue: description,
                maxLength: 160,
                onChanged: (v) => description = v.trim(),
                decoration: InputDecoration(
                  labelText: bi('Description *', 'البيان *'),
                  counterText: '',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ),
          ]),
          if (validation.isNotEmpty)
            Text(validation, style: const TextStyle(color: _financeError)),
          ActionFooter(
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(bi('Cancel', 'إلغاء')),
              ),
              FilledButton(
                key: ValueKey("pf-execute-${latest['id']}"),
                child: Text(title),
                onPressed: () async {
                  if (number.isEmpty ||
                      description.isEmpty ||
                      date.compareTo(latest['day']) < 0) {
                    update(
                      () => validation = bi(
                        'Enter a reference, description and date on or after the event.',
                        'أدخل مرجعاً وبياناً وتاريخاً لا يسبق الواقعة.',
                      ),
                    );
                    return;
                  }
                  final ok = await confirm(
                    title,
                    "$number · $date · ${fmt(latest['amount'])} $currency\n$impact",
                    dialogContext: ctx,
                  );
                  if (ctx.mounted && ok) Navigator.pop(ctx, true);
                },
              ),
            ],
          ),
        ] else
          Text(issue('access_denied')),
      ],
    );
    if (!mounted || epoch != ticket || approved != true) return;
    await write(
      'pf_execute',
      {
        ...versionRef(latest),
        'day': date,
        'number': number,
        'description': description,
        if (allocations.isNotEmpty)
          'allocations': [
            for (final a in allocations)
              {'doc_id': a['doc_id'], 'amount': a['amount']},
          ],
      },
      invoice
          ? bi(
              'Draft $number saved in AR → Billing → Incomplete.',
              'حُفظت المسودة ‎$number‎ في حسابات العملاء ← الفوترة ← غير مكتملة.',
            )
          : bi(
              'Revenue recognized. Journal awaits posting.',
              'أُثبت الإيراد. القيد بانتظار الترحيل.',
            ),
    );
  }

  Future<void> resolve(Data item, {required bool correction}) async {
    final label = correction
        ? bi('Record correction review', 'تسجيل مراجعة التصحيح')
        : bi('Release reservation', 'إلغاء الحجز');
    String reason = '';
    final ok = await sheet<bool>(
      label,
      (ctx, update) => [
        Text(
          correction
              ? bi(
                  'Document the finance review. The original entries remain unchanged. Use an approved linked correction for any reversal.',
                  'وثّق المراجعة المالية. تظل القيود الأصلية كما هي. استخدم تصحيحاً معتمداً مرتبطاً بالأصل لأي عكس.',
                )
              : bi(
                  'The amount will become available for a new proposal.',
                  'سيتاح المبلغ لمقترح جديد.',
                ),
        ),
        TextFormField(
          key: const ValueKey('pf-reason'),
          autofocus: true,
          maxLength: 300,
          decoration: InputDecoration(labelText: bi('Reason *', 'السبب *')),
          onChanged: (v) => update(() => reason = v.trim()),
        ),
        ActionFooter(
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(bi('Back', 'رجوع')),
            ),
            FilledButton(
              key: const ValueKey('pf-confirm'),
              onPressed: reason.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(label),
            ),
          ],
        ),
      ],
    );
    if (ok == true && mounted) {
      await write(
        correction ? 'pf_correct' : 'pf_cancel',
        {...versionRef(item), 'reason': reason},
        correction
            ? bi('Review recorded.', 'سُجّلت المراجعة.')
            : bi('Reservation released.', 'أُلغي الحجز.'),
      );
    }
  }

  Future<void> completeOrPost(Data proposal, [Data? link]) async {
    final post = link != null;
    final label = post
        ? bi('Post journal', 'ترحيل القيد')
        : bi('Complete invoice', 'إكمال الفاتورة');
    final impact = post
        ? bi(
            'Final posting changes the GL balances and cannot be edited.',
            'يغيّر الترحيل النهائي أرصدة الأستاذ ولا يمكن تعديل القيد بعد الترحيل.',
          )
        : bi(
            'The customer balance will increase. A draft journal will await posting.',
            'سيزيد رصيد العميل وستنشأ مسودة قيد بانتظار الترحيل.',
          );
    final ok = await confirm(
      label,
      impact,
      content: [
        if (post)
          ...documentDetails(link)
        else ...[
          for (final l in linked(proposal)) ...documentDetails(l),
          journalLines(proposal['lines'] ?? []),
        ],
      ],
    );
    if (!mounted || !ok) return;
    await write(
      post ? 'pf_post' : 'pf_complete',
      post ? {'journal_id': link['journal_id']} : versionRef(proposal),
      post
          ? bi('Journal posted.', 'رُحّل القيد.')
          : bi(
              'Invoice completed. Journal awaits posting.',
              'اكتملت الفاتورة. القيد بانتظار الترحيل.',
            ),
    );
  }

  List<Widget> proposalActions(Data p) {
    final id = p['id'], state = p['state'];
    final docs = linked(p);
    return [
      if (state == 'reserved') ...[
        FilledButton(
          key: ValueKey('pf-review-$id'),
          onPressed: () => run(() => review(p)),
          child: Text(bi('Review proposal', 'مراجعة المقترح')),
        ),
        OutlinedButton(
          key: ValueKey('pf-cancel-$id'),
          onPressed: () => run(() => resolve(p, correction: false)),
          child: Text(bi('Release reservation', 'إلغاء الحجز')),
        ),
      ],
      if (state == 'review' && widget.admin)
        OutlinedButton(
          key: ValueKey('pf-correct-$id'),
          onPressed: () => run(() => resolve(p, correction: true)),
          child: Text(bi('Review correction', 'مراجعة التصحيح')),
        ),
      if (state == 'draft' && widget.admin)
        FilledButton(
          key: ValueKey('pf-complete-$id'),
          onPressed: () => run(() => completeOrPost(p)),
          child: Text(bi('Complete invoice', 'إكمال الفاتورة')),
        ),
      for (final link in docs) ...[
        OutlinedButton(
          onPressed: () => sheet<void>(
            bi('Document and journal', 'المستند والقيد'),
            (ctx, _) => documentDetails(link),
          ),
          child: Text(
            link['number'] ?? link['ref'] ?? '—',
            textDirection: TextDirection.ltr,
          ),
        ),
        if (link['journal_id'] != null) ...[
          Text(
            link['journal_status'] == 'final'
                ? bi('Posted', 'مرحّل')
                : bi('Awaiting posting', 'بانتظار الترحيل'),
          ),
          if (widget.admin && link['journal_status'] == 'draft')
            FilledButton(
              key: ValueKey("pf-post-${link['journal_id']}"),
              onPressed: () => run(() => completeOrPost(p, link)),
              child: Text(bi('Post journal', 'ترحيل القيد')),
            ),
        ],
      ],
    ];
  }

  List<Widget> trace(Data p) => [
    heading('${kindName(p['kind'])} · ${p['day']}'),
    Text(states[p['state']] ?? ''),
    if (p['review_note'] != null)
      RecordValue(
        label: bi('Review note', 'ملاحظة المراجعة'),
        value: p['review_note'],
      ),
    if (p['reviewer'] != null)
      RecordValue(
        label: bi('Reviewed by', 'راجعه'),
        value: byId('employees', p['reviewer'])?['name'] ?? '—',
      ),
    ...sourceEvidence(p),
    ...calculation(p),
    for (final link in linked(p)) ...documentDetails(link),
  ];

  List<Data> get filteredProposals => rows('proposals')
      .where(
        (p) =>
            p['line_id'] == selection &&
            (status.isEmpty || p['state'] == status),
      )
      .toList();
  List<Widget> proposalView() {
    final proposals = filteredProposals;
    final offset = math.min(page, math.max(0, (proposals.length - 1) ~/ 10));
    return [
      _wrap([
        FilledButton(
          key: const ValueKey('pf-preview'),
          onPressed: () => run(preview),
          child: Text(bi('Preview amounts', 'معاينة المبالغ')),
        ),
        _filter(
          bi('Proposal status', 'حالة المقترح'),
          status,
          {'': bi('All statuses', 'كل الحالات'), ...states},
          (v) => change(() {
            status = v;
            page = 0;
          }),
          width: 240,
        ),
      ]),
      Text(
        bi(
          'Approved events can reserve amounts. Each distribution uses a separate invoice. Preview contractual dates before creating any new proposals.',
          'قد تحجز الوقائع المعتمدة مبالغ. لكل توزيع فاتورة مستقلة. عاين المواعيد التعاقدية قبل إنشاء مقترحات جديدة.',
        ),
      ),
      if (proposals.isEmpty)
        EmptyNotice(
          bi(
            'No proposals for this selection.',
            'لا توجد مقترحات لهذا الاختيار.',
          ),
        ),
      for (final p in proposals.skip(offset * 10).take(10)) ...[
        const Divider(height: 24),
        _wrap([
          RecordValue(
            label: kindName(p['kind']),
            value: '${fmt(p['amount'])} $currency',
            identifier: true,
          ),
          RecordValue(
            label: bi('Date', 'التاريخ'),
            value: p['day'],
            identifier: true,
          ),
          RecordValue(
            label: bi('Status', 'الحالة'),
            value: states[p['state']] ?? '—',
          ),
          OutlinedButton(
            onPressed: () => sheet<void>(
              bi('Proposal details', 'تفاصيل المقترح'),
              (ctx, _) => trace(p),
            ),
            child: Text(bi('Evidence and amounts', 'الأدلة والمبالغ')),
          ),
          ...proposalActions(p),
        ]),
      ],
      WorkspacePager(
        page: offset,
        hasNext: (offset + 1) * 10 < proposals.length,
        onChanged: (v) => change(() => page = v),
      ),
    ];
  }

  List<Widget> reportView() {
    final ids = lines
        .where((l) => selection.isEmpty || l['id'] == selection)
        .map((l) => l['id'])
        .toSet();
    final entries = rows('summary')
        .where(
          (s) =>
              ids.contains(s['line_id']) &&
              (obligation.isEmpty || s['obligation_id'] == obligation),
        )
        .toList();
    final labels = {
      'billing_due': bi('Billing target', 'المستهدف للفوترة'),
      'revenue_due': bi('Revenue target', 'المستهدف للإثبات'),
      'billed': bi('Billed', 'المفوتر'),
      'recognized': bi('Revenue recognized', 'الإيراد المثبت'),
      'posted_billing': bi('Billing posted', 'الفوترة المرحّلة'),
      'posted_revenue': bi('Revenue posted', 'الإيراد المرحّل'),
      'receivable': bi('Receivables', 'الذمم المدينة'),
      'deferred': bi('Deferred', 'المؤجل'),
      'asset': bi('Contract asset', 'أصل العقد'),
    };
    final pageIndex = math.min(page, math.max(0, (entries.length - 1) ~/ 10));
    void periodFilter(String value) {
      change(() {
        period = value;
        page = 0;
        reloadRequired = true;
      });
      run(load);
    }

    return [
      _wrap([
        _filter(
          bi('Performance obligation', 'التزام الأداء'),
          obligation,
          {
            '': bi('All obligations', 'كل الالتزامات'),
            for (final l in lines.where((l) => ids.contains(l['id'])))
              if (l['obligation_id'] != null)
                l['obligation_id']:
                    byId('obligations', l['obligation_id'])?['code'] ??
                    l['name'],
          },
          (v) => change(() {
            obligation = v;
            page = 0;
          }),
          width: 284,
        ),
        dateField(
          bi('Select period', 'اختر الفترة'),
          period.isEmpty ? day : '$period-01',
          (v) => periodFilter(v.substring(0, 7)),
          key: 'pf-period',
        ),
        if (period.isNotEmpty)
          OutlinedButton(
            onPressed: () => periodFilter(''),
            child: Text(bi('Clear period', 'مسح الفترة')),
          ),
      ]),
      heading(
        '${bi('Reconciliation', 'المطابقة')} · $currency · ${period.isEmpty ? bi('All periods', 'كل الفترات') : bi('Through $period', 'حتى $period')}',
      ),
      if (entries.isEmpty)
        EmptyNotice(
          bi(
            'No balances match these filters.',
            'لا توجد أرصدة بهذه المرشحات.',
          ),
        ),
      if (entries.length > 1)
        _wrap([
          for (final e in labels.entries)
            RecordValue(
              label: e.value,
              value: entries.any((s) => s[e.key] == null)
                  ? '—'
                  : fmt(
                      entries.fold<BigInt>(
                        BigInt.zero,
                        (sum, row) => sum + BigInt.parse(row[e.key].toString()),
                      ),
                    ),
              identifier: true,
            ),
        ]),
      for (final entry in entries.skip(pageIndex * 10).take(10)) ...[
        const Divider(height: 24),
        heading(lineTitle(byId('lines', entry['line_id'])!)),
        if (entry['issue'] != null)
          Text(
            issue(entry['issue']),
            style: const TextStyle(color: _financeWarning),
          ),
        _wrap([
          ...progressMetrics(entry),
          RecordValue(
            label: bi('Line value', 'قيمة البند'),
            value: fmt(entry['amount']),
            identifier: true,
          ),
          RecordValue(
            label: bi('Performance obligation', 'التزام الأداء'),
            value: byId('obligations', entry['obligation_id'])?['code'] ?? '—',
          ),
        ]),
        const SizedBox(height: 12),
        _wrap([
          for (final e in labels.entries)
            OutlinedButton(
              key: ValueKey("pf-metric-${entry['line_id']}-${e.key}"),
              onPressed: () => sheet<void>(e.value, (ctx, _) {
                final proposals = rows(
                  'proposals',
                ).where((p) => p['line_id'] == entry['line_id']);
                final linkedIds = proposals.map((p) => p['id']).toSet();
                final extra = rows('links').where(
                  (l) =>
                      l['line_id'] == entry['line_id'] &&
                      !linkedIds.contains(l['proposal_id']),
                );
                return [
                  RecordValue(
                    label: e.value,
                    value: '${fmt(entry[e.key])} $currency',
                    identifier: true,
                  ),
                  heading(bi('Line activity', 'حركات البند')),
                  if (proposals.isEmpty && extra.isEmpty)
                    EmptyNotice(
                      bi('No linked documents.', 'لا توجد مستندات مرتبطة.'),
                    ),
                  for (final p in proposals) ...trace(p),
                  for (final link in extra) ...documentDetails(link),
                ];
              }),
              child: RecordValue(
                label: e.value,
                value: fmt(entry[e.key]),
                identifier: true,
              ),
            ),
        ]),
      ],
      WorkspacePager(
        page: pageIndex,
        hasNext: (pageIndex + 1) * 10 < entries.length,
        onChanged: (v) => change(() => page = v),
      ),
    ];
  }
}
