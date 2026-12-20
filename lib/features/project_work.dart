part of 'projects.dart';

extension _ProjectWork on _ProjectsPageState {
  Widget progress(Data metrics, {dynamic target}) {
    final missing = metrics['executed_pct'] == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _wrap([
          for (final k in ['planned', 'executed', 'accepted'])
            _metric(
              k,
              metrics['${k}_pct'],
              metrics['${k}_qty'],
              target,
              stage: metrics['stage_line_id'] != null,
            ),
          if (target != null &&
              metrics['accepted_qty'] != null &&
              metrics['executed_qty'] != null) ...[
            RecordValue(
              label: bi('Pending execution', 'بانتظار التنفيذ'),
              value: _difference(target, metrics['executed_qty']),
              identifier: true,
            ),
            RecordValue(
              label: metrics['stage_line_id'] != null
                  ? bi('Awaiting stage check', 'بانتظار تأكيد المرحلة')
                  : bi('Awaiting acceptance', 'منفذ بانتظار القبول'),
              value: _difference(
                metrics['executed_qty'],
                metrics['accepted_qty'],
              ),
              identifier: true,
            ),
          ],
        ]),
        if (missing)
          Text(
            bi(
              'Not calculable. Check weights and targets.',
              'غير قابل للحساب. راجع الأوزان والمستهدفات.',
            ),
          ),
      ],
    );
  }

  Widget _metric(
    String kind,
    dynamic pct,
    dynamic qty,
    dynamic target, {
    bool stage = false,
  }) {
    final n = double.tryParse(_str(pct));
    final percent = n == null ? '—' : '${_num(n.toStringAsFixed(2))}%';
    final count = qty == null || target == null
        ? ''
        : '  ·  ${_num(qty)} / ${_num(target)}';
    return SizedBox(
      width: 205,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecordValue(
            label: stage && kind == 'accepted'
                ? bi('Stage verified', 'تأكيد المرحلة')
                : _label(kind),
            value: '$percent$count',
            identifier: true,
          ),
          if (n != null) ...[
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: (n / 100).clamp(0.0, 1.0),
              color: switch (kind) {
                'planned' => mutedInk,
                'executed' => financeOlive,
                _ => financeOliveDark,
              },
              backgroundColor: hairline,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> contracts() => [
    for (final f in rows(
      'shared',
    ).where((f) => f['project_id'] == projectId && f['owner_id'] != projectId))
      _box([
        _heading(contract(f['contract_id'])),
        _wrap([
          _badge(_pp('funding')),
          RecordValue(label: _pp('allocation'), value: amount(f['amount'])),
          RecordValue(
            label: _pp('task'),
            value: _str(lookup('nodes', f['task_id'])?['name']),
          ),
          button(
            bi('Open issuing project', 'فتح المشروع صاحب العقد'),
            () => open(f['owner_id']),
          ),
        ]),
      ]),
    for (final c in pendingContracts)
      if (contractId == null || contractId == c['id'])
        _box([
          _wrap([
            const Icon(Icons.link_rounded, color: financeOlive),
            _heading(contract(c['id'])),
            _badge(_label('pending_billing')),
          ]),
          Text(
            bi(
              'Linked as a draft. Add the customer, billing site and value before approving the plan or invoicing.',
              'العقد مرتبط مبدئياً. أضف العميل وموقع الفوترة والقيمة قبل اعتماد الخطة أو إصدار فواتير.',
            ),
          ),
          if (!needsCustomer)
            _wrap([
              button(
                _label('complete_billing'),
                () => edit('link_contract', {'contract_id': c['id']}),
                key: 'project-billing-${c['id']}',
                primary: true,
              ),
            ]),
        ]),
    if (draft) ...[
      if (suggestion != null) ...[
        RecordValue(
          label: bi(
            'Selected contract · not yet linked',
            'العقد المحدد · لم يُربط بعد',
          ),
          value: contract(suggestedContract),
        ),
        const SizedBox(height: 10),
      ],
      _wrap([
        if (rows('contracts').any((c) => c['project_id'] == null))
          button(
            _label('link_draft'),
            () => edit('link_draft', {
              if (suggestion != null) 'contract_id': suggestedContract,
            }),
            key: 'project-link-draft',
            primary: needsCustomer,
          ),
        if (rows('contracts').any((c) => c['project_id'] == null))
          button(
            _label('link_contract'),
            needsCustomer
                ? null
                : () => edit('link_contract', {
                    if (suggestion != null) 'contract_id': suggestedContract,
                  }),
            key: 'project-link',
            primary: !needsCustomer,
          ),
        if (widget.onCreateContract != null)
          button(bi('Create contract', 'إنشاء عقد'), () async {
            await widget.onCreateContract!();
            if (mounted) await refresh();
          }),
      ]),
      const SizedBox(height: 12),
      if (needsCustomer) customerPrompt(),
    ],
    if (rows('links').isEmpty &&
        pendingContracts.isEmpty &&
        rows('shared').isEmpty)
      Text(
        bi(
          'No linked contracts. The original register is unchanged.',
          'لا توجد عقود مرتبطة. يحتفظ سجل العقود ببياناته.',
        ),
      ),
    for (final link in rows('links'))
      if (contractId == null || contractId == link['contract_id'])
        contractBox(link),
  ];

  Widget contractBox(Data link) {
    final id = _str(link['contract_id']);
    final customer = lookup('customers', link['customer_id'])?['profile'];
    final lines = rows('lines').where((l) => l['contract_id'] == id);
    final allocated = lines.fold(
      BigInt.zero,
      (total, line) => total + BigInt.parse(_str(line['amount'])),
    );
    return _box([
      _wrap([
        _heading(contract(id)),
        _badge(bi('Linked', 'مرتبط')),
        if (draft)
          button(
            _label('line_create'),
            () => edit('line_create', {'contract_id': id}),
            key: 'project-add-line-$id',
          ),
      ]),
      _wrap([
        RecordValue(
          label: bi('Client on contract', 'العميل في العقد'),
          value: lookup('contracts', id)?['client'] ?? '—',
        ),
        RecordValue(
          label: _label('customer_id'),
          value: customer?['name'] ?? '—',
        ),
        RecordValue(label: _label('site'), value: link['site']),
        RecordValue(
          label: bi('Contract value', 'قيمة العقد'),
          value: amount(link['total']),
          identifier: true,
        ),
        RecordValue(
          label: bi('Allocated', 'قيمة البنود'),
          value: amount(allocated),
          identifier: true,
        ),
      ]),
      if (allocated.toString() != _str(link['total']))
        Text(
          bi(
            'Review the unallocated contract value before plan approval.',
            'راجع فرق قيمة العقد قبل اعتماد الخطة.',
          ),
        ),
      for (final l in lines) ...[
        const Divider(),
        _wrap([
          _heading(line(l['id'])),
          RecordValue(
            label: _label('quantity'),
            value: '${_num(l["quantity"])} ${l["uom"]}',
          ),
          RecordValue(
            label: bi('Unit price', 'سعر الوحدة'),
            value: amount(l['price']),
            identifier: true,
          ),
          RecordValue(
            label: bi('Line amount', 'قيمة البند'),
            value: amount(l['amount']),
            identifier: true,
          ),
          RecordValue(
            label: _label('obligation'),
            value:
                lookup('obligations', l['obligation_id'])?['code'] ??
                l['obligation'] ??
                '—',
          ),
          if (l['start_date'] != null)
            RecordValue(
              label: bi('Effective dates', 'فترة السريان'),
              value: '${l["start_date"]} – ${l["end_date"]}',
              identifier: true,
            ),
        ]),
        progress(l, target: l['target']),
        _wrap([
          if (draft)
            button(
              _label('line_save'),
              () => edit('line_save', {
                for (final k in [
                  'contract_id',
                  'id',
                  'version',
                  'code',
                  'name',
                  'uom',
                  'quantity',
                  'start_date',
                  'end_date',
                ])
                  k: l[k],
                'price': money(l['price'], scale),
                'obligation': lookup(
                  'obligations',
                  l['obligation_id'],
                )?['code'],
              }),
              key: 'project-edit-line-${l["id"]}',
            ),
          if (l['version'] != null)
            RecordValue(
              label: bi('Version', 'الإصدار'),
              value: _str(l['version']),
            ),
          button(
            _label('rules'),
            () => update(() {
              contractId = id;
              lineId = _str(l['id']);
              tab = 'rules';
            }),
            key: 'project-rules-${l["id"]}',
          ),
          if (l['signed'] == true)
            _badge(bi('Signed', 'تم التوقيع'))
          else if (active)
            button(
              _label('signed'),
              () => edit('event_save', {'kind': 'signed', 'line_id': l['id']}),
              key: 'project-sign-${l["id"]}',
            ),
        ]),
      ],
    ]);
  }

  List<Widget> tree() {
    final nodes = rows('nodes');
    final visible = <String>{};
    for (final node in nodes) {
      if (contractId != null &&
          (node['kind'] != 'task' ||
              (contractId == 'internal'
                  ? (node['line_id'] ?? node['stage_line_id']) != null
                  : lookup(
                          'lines',
                          node['line_id'] ?? node['stage_line_id'],
                        )?['contract_id'] !=
                        contractId))) {
        continue;
      }
      Data? current = node;
      while (current != null && visible.add(_str(current['id']))) {
        current = _byId(nodes, current['parent_id']);
      }
    }
    Iterable<Widget> branch(dynamic parent, int depth) sync* {
      for (final node in nodes.where(
        (n) => n['parent_id'] == parent && visible.contains(_str(n['id'])),
      )) {
        yield nodeCard(node, depth);
        yield* branch(node['id'], depth + 1);
      }
    }

    return [
      if (draft) ...[
        _wrap([
          button(
            _label('node_create'),
            () => edit('node_create'),
            key: 'project-add-node',
            primary: true,
          ),
          Text(
            bi(
              'Weights at each level must total 100%.',
              'يجب أن يكون مجموع أوزان الأشقاء ١٠٠٪.',
            ),
          ),
        ]),
        const SizedBox(height: 12),
      ],
      if (visible.isEmpty)
        Text(
          bi(
            'No work items for this selection.',
            'لا توجد عناصر عمل لهذا الاختيار.',
          ),
        ),
      if (contractId != null)
        Text(
          bi(
            'Parent progress includes all work in that branch.',
            'يعرض تقدم العنصر الأب كل الأعمال في فرعه.',
          ),
        ),
      ...branch(null, 0),
    ];
  }

  Widget nodeCard(Data n, int depth) {
    final task = n['kind'] == 'task', id = _str(n['id']);
    final overdue =
        (day.isEmpty ? dayKey(DateTime.now()) : day).compareTo(
              _str(n['end_date']),
            ) >
            0 &&
        (num.tryParse(_str(n['executed_pct'])) ?? 100) < 100;
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: depth.clamp(0, 4) * (compact ? 8.0 : 22.0),
      ),
      child: _box([
        _wrap([
          _badge(_label(n['kind'])),
          _heading(n['name']),
          if (overdue)
            Text(
              bi('Overdue', 'متأخر'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (draft) ...[
            button(
              _label('node_save'),
              () => edit('node_save', n),
              key: 'project-edit-$id',
            ),
            if (!task)
              button(
                bi('Add child', 'إضافة عنصر فرعي'),
                () => edit('node_create', {
                  'parent_id': id,
                  'kind': n['kind'] == 'phase' ? 'package' : 'task',
                  'start_date': n['start_date'],
                  'end_date': n['end_date'],
                }),
                key: 'project-child-$id',
              ),
          ],
        ]),
        _wrap([
          RecordValue(
            label: _label('weight'),
            value: _num(n['weight']),
            identifier: true,
          ),
          RecordValue(
            label: _label('owner_id'),
            value: employee(n['owner_id']),
          ),
          RecordValue(
            label: bi('Baseline', 'خط الأساس'),
            value: '${n["start_date"]} – ${n["end_date"]}',
            identifier: true,
          ),
          if (task) ...[
            RecordValue(
              label: bi('Measure', 'طريقة القياس'),
              value: _label(n['method']),
            ),
            RecordValue(
              label: _label('line_id'),
              value: line(n['line_id'] ?? n['stage_line_id']),
            ),
            if (n['stage_line_id'] != null)
              _badge(bi('Internal stage', 'مرحلة داخلية'))
            else if (n['method'] == 'devices' && n['plan_method'] != null)
              _badge(bi('Contract delivery', 'تسليم تعاقدي')),
          ],
        ]),
        if (task && n['plan_method'] != null)
          _planDetails(n, day.isEmpty ? dayKey(DateTime.now()) : day),
        progress(n, target: task ? n['target'] : null),
        if (task && active)
          _wrap([
            for (final kind in ['execute', 'accept'])
              button(
                kind == 'accept' && n['stage_line_id'] != null
                    ? _stageCheck()
                    : _label(kind),
                () => edit('event_save', {'kind': kind, 'node_id': id}),
                key: 'project-event-$kind-$id',
                primary: kind == 'execute',
              ),
            if (data['ppm_available'] == true || data['shared'] is List)
              button(
                bi('Task costs', 'تكاليف المهمة'),
                () => selectArea('ppm', task: id),
                key: 'work-cost-$id',
              ),
          ]),
      ]),
    );
  }

  String? eventContract(Data event) {
    final node = lookup('nodes', event['node_id']);
    return event['contract_id'] ??
        lookup(
          'lines',
          event['line_id'] ?? node?['line_id'] ?? node?['stage_line_id'],
        )?['contract_id'];
  }

  List<Widget> events() {
    final events = rows('events').where(
      (r) =>
          contractId == null ||
          (contractId == 'internal'
              ? eventContract(r) == null
              : eventContract(r) == contractId),
    );
    return [
      _wrap([
        button(_label('work'), () => update(() => tab = 'work')),
        if (!active && !draft)
          Text(bi('Recording is paused.', 'تسجيل الوقائع متوقف مؤقتاً.'))
        else if (draft)
          Text(
            bi(
              'Approve the plan to start recording events.',
              'اعتمد الخطة لبدء تسجيل الوقائع.',
            ),
          )
        else
          Text(
            bi(
              'Record work and acceptance from a task, and signatures from a contract line.',
              'سجّل التنفيذ والقبول من المهمة والتوقيع من بند العقد.',
            ),
          ),
      ]),
      const SizedBox(height: 12),
      if (events.isEmpty) Text(bi('No events yet.', 'لا توجد وقائع بعد.')),
      for (final event in events) eventCard(event),
    ];
  }

  Widget eventCard(Data event) {
    final id = _str(event['id']), state = _str(event['state']);
    final review = ['review', 'submitted'].contains(state);
    final correcting = event['correction_of'] != null;
    final document = lookup('documents', event['document_id']);
    final contract = eventContract(event);
    final node = lookup('nodes', event['node_id']);
    final ids = (event['unit_ids'] as List?) ?? const [];
    final version = {'id': id, 'version': event['version']};
    return _box([
      _wrap([
        _heading(_str(event['reference'])),
        _badge(_label(state)),
        Text(switch (event['kind']) {
          'signed' => bi('Signature', 'توقيع'),
          'execute' => bi('Work completed', 'تنفيذ'),
          _ =>
            node?['stage_line_id'] != null
                ? bi('Stage check', 'تأكيد المرحلة')
                : bi('Acceptance', 'قبول'),
        }),
        if (correcting) _badge(bi('Correction', 'تصحيح')),
      ]),
      _wrap([
        RecordValue(
          label: _label('day'),
          value: event['day'],
          identifier: true,
        ),
        RecordValue(
          label: node == null ? _label('line_id') : _label('task'),
          value: node?['name'] ?? line(event['line_id']),
        ),
        if (event['quantity'] != null)
          RecordValue(
            label: _label('quantity'),
            value: _num(event['quantity']),
            identifier: true,
          ),
        if (ids.isNotEmpty)
          RecordValue(
            label: _label('devices'),
            value: ids.map((u) => lookup('units', u)?['code'] ?? u).join(', '),
            identifier: true,
            selectable: true,
          ),
        if (_str(event['milestone']) != '')
          RecordValue(label: _label('milestone'), value: event['milestone']),
        if (_str(event['period']) != '')
          RecordValue(label: _label('period'), value: event['period']),
        RecordValue(
          label: _label('evidence'),
          value: event['evidence'],
          selectable: true,
        ),
        if (correcting)
          RecordValue(
            label: bi('Original reference', 'مرجع الأصل'),
            value:
                lookup('events', event['correction_of'])?['reference'] ?? '—',
          ),
        if (_str(event['reason']) != '')
          RecordValue(
            label: state == 'rejected'
                ? bi('Rejection reason', 'سبب الرفض')
                : bi('Reason', 'السبب'),
            value: event['reason'],
          ),
        if (_str(event['reject_reason']) != '')
          RecordValue(
            label: bi('Rejection reason', 'سبب الرفض'),
            value: event['reject_reason'],
          ),
        if (event['created_by'] != null)
          RecordValue(
            label: bi('Recorded by', 'سجّلها'),
            value: employee(event['created_by']),
          ),
        if (event['delta'] != null && event['kind'] != 'signed')
          RecordValue(
            label: bi('Approved change', 'التغيّر المعتمد'),
            value: _num(event['delta']),
            identifier: true,
          ),
        if (event['approved_by'] != null)
          RecordValue(
            label: bi('Approver', 'المعتمد'),
            value: employee(event['approved_by']),
          ),
      ]),
      if (document != null && contract != null)
        _wrap([
          button(
            document['filename'],
            widget.onOpenDocument == null
                ? null
                : () => widget.onOpenDocument!(contract, document['id']),
          ),
        ]),
      _wrap([
        if (active && state == 'draft')
          button(
            _label('event_submit'),
            () => edit('event_submit', version),
            key: 'project-submit-$id',
            primary: true,
          ),
        if (active && widget.admin && review) ...[
          button(
            _label('event_approve'),
            () => edit('event_approve', version),
            key: 'project-approve-$id',
            primary: true,
          ),
          button(
            _label('event_reject'),
            () => edit('event_reject', version),
            key: 'project-reject-$id',
          ),
        ],
        if (active && state == 'approved' && !correcting && node != null)
          button(
            _label('correction'),
            () => edit('event_save', {
              'correction_of': id,
              'kind': event['kind'],
              'node_id': event['node_id'],
              if (event['milestone'] != null) 'milestone': event['milestone'],
              if (event['period'] != null) 'period': event['period'],
            }),
            key: 'project-correct-$id',
          ),
      ]),
    ]);
  }
}

// Quantities have up to six decimal places, independent of the ledger scale.
BigInt _scaledQuantity(dynamic v) {
  final parts = _str(v).split('.');
  return BigInt.parse(
    parts.first +
        (parts.length > 1 ? parts.last : '').padRight(6, '0').substring(0, 6),
  );
}

String _difference(dynamic target, dynamic used) {
  final result = _scaledQuantity(target) - _scaledQuantity(used);
  return result.isNegative ? '—' : _num(money(result, 6));
}
