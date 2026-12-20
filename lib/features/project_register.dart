part of 'projects.dart';

extension _ProjectRegister on _ProjectsPageState {
  Data? get suggestion {
    final c = lookup('contracts', suggestedContract);
    return c?['project_id'] == null ? c : null;
  }

  bool get needsCustomer =>
      data['setup'] != null &&
      !rows('customers').any((c) {
        final profile = c['profile'];
        return profile['active'] == true &&
            (project == null || profile['unit'] == project!['unit']) &&
            _rows(profile['sites']).isNotEmpty;
      });

  Widget projectHeader() {
    final home = projectId == null;
    if (project != null) return projectBar(project!);
    return WorkspaceBanner(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (home)
                BrandHomeButton(
                  onPressed: widget.onClose,
                  light: true,
                  compact:
                      MediaQuery.sizeOf(context).width <
                      MediaQuery.textScalerOf(context).scale(650),
                )
              else
                IconButton.outlined(
                  style: WorkspaceBanner.iconStyle,
                  tooltip: bi('Projects', 'المشاريع'),
                  onPressed: () => open(null),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  home
                      ? (widget.company == 'AgroNova' ? '' : widget.company)
                      : '${widget.company}   /   ${bi("Projects", "المشاريع")}',
                  style: const TextStyle(
                    color: Color(0xffe5edcd),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const GuideButton(light: true),
              IconButton.outlined(
                style: WorkspaceBanner.iconStyle,
                tooltip: bi('Refresh', 'تحديث'),
                onPressed: loading ? null : refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _wrap([
            Text(
              project?['name'] ?? bi('Projects', 'المشاريع'),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (project != null) _badge(_label(project!['state'])),
          ]),
        ],
      ),
    );
  }

  Widget customerPrompt() => _box([
    _wrap([
      const Icon(Icons.person_add_alt_1_outlined, color: financeOlive),
      Text(
        bi('Billing setup', 'إعداد الفوترة'),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ]),
    Text(
      bi(
        'You can link a contract as a draft now. Before approval, add an active AR customer and billing site in the project’s business unit, then enter the contract value.',
        'يمكنك ربط العقد مبدئياً الآن. قبل الاعتماد، أضف عميلاً مالياً نشطاً وموقع فوترة في وحدة أعمال المشروع ثم أدخل قيمة العقد.',
      ),
      style: const TextStyle(color: mutedInk),
    ),
    if (widget.onCreateCustomer != null)
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: button(bi('Create AR customer', 'إنشاء عميل مالي'), () async {
          final saved = await widget.onCreateCustomer!(
            data['setup'],
            _str(project?['unit']),
          );
          if (!mounted || saved != true) return;
          showFeedback(context, bi('Customer saved', 'تم حفظ العميل'));
          await refresh();
        }, key: 'project-customer'),
      ),
  ]);

  Future<void> startFrom(Data c) async {
    final id = _str(c['id']);
    final drafts = rows('projects').where((p) => p['state'] == 'draft');
    if (drafts.isNotEmpty) {
      final selected = await _choose(
        context,
        bi('Choose a draft project', 'اختر مسودة مشروع'),
        {
          for (final p in drafts)
            _str(p['id']): '${_ltr(p["code"])} · ${p["name"]}',
          'new': _label('project_create'),
        },
        '',
      );
      if (selected == null || !mounted) return;
      if (selected != 'new') {
        open(selected, suggest: id);
        return;
      }
    }
    await edit('project_create', {'name': _str(c['title'])}, id);
  }

  Widget _record(Data c) {
    final linked = c['project_id'] != null;
    final linkedProject = lookup('projects', c['project_id']);
    return WorkspaceOption(
      key: ValueKey('project-contract-${c["id"]}'),
      icon: linked ? Icons.link_rounded : Icons.description_outlined,
      label: contract(c['id']),
      detail: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_str(c['client']).isNotEmpty) Text(c['client']),
          const SizedBox(height: 6),
          _wrap([
            _badge(
              c['draft_link'] == true
                  ? _label('pending_billing')
                  : linked
                  ? bi('Linked', 'مرتبط')
                  : bi('Unlinked', 'غير مرتبط'),
            ),
            if (linkedProject != null)
              Text(_str(linkedProject['name']))
            else if (!linked && data['setup'] != null)
              Text(
                bi('Start or select a project', 'إنشاء مشروع أو اختياره'),
                style: const TextStyle(
                  color: financeOliveDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
            for (final id
                in rows('shared')
                    .where(
                      (s) =>
                          s['contract_id'] == c['id'] &&
                          s['project_id'] != c['project_id'],
                    )
                    .map((s) => s['project_id'])
                    .toSet())
              _badge(_str(lookup('projects', id)?['name'])),
          ]),
        ],
      ),
      onPressed: linked
          ? () => open(_str(c['project_id']))
          : data['setup'] == null
          ? null
          : () => startFrom(c),
    );
  }

  List<Widget> register() {
    final term = contractSearchKey(query);
    final projects = rows('projects')
        .where(
          (r) =>
              contractSearchKey('${r["code"]} ${r["name"]}').contains(term) ||
              rows('contracts').any(
                (c) =>
                    c['project_id'] == r['id'] &&
                    contractSearchKey(
                      '${c["reference"]} ${c["title"]} ${c["client"]}',
                    ).contains(term),
              ) ||
              rows('shared').any(
                (s) =>
                    s['project_id'] == r['id'] &&
                    contractSearchKey(
                      contract(s['contract_id']),
                    ).contains(term),
              ),
        )
        .toList();
    final contracts = rows('contracts')
        .where(
          (r) => contractSearchKey(
            '${r["reference"]} ${r["title"]} ${r["client"]}',
          ).contains(term),
        )
        .toList();
    final moreLabel = bi('Show more', 'عرض المزيد');
    final none = bi('No matches.', 'لا توجد نتائج.');
    final projectList = _box([
      _heading(
        '${bi("Project register", "سجل المشاريع")}  ·  ${projects.length}',
      ),
      if (projects.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Column(
            children: [
              const Icon(
                Icons.account_tree_outlined,
                size: 36,
                color: financeOlive,
              ),
              const SizedBox(height: 12),
              Text(
                query.isEmpty
                    ? bi('No projects yet.', 'لا توجد مشاريع بعد.')
                    : none,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (query.isEmpty &&
                  contracts.isNotEmpty &&
                  data['setup'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    bi(
                      'Select an existing contract or create a blank draft.',
                      'اختر عقداً قائماً أو أنشئ مسودة جديدة.',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: mutedInk),
                  ),
                ),
            ],
          ),
        ),
      for (final p in projects.take(showProjects))
        LayoutBuilder(
          builder: (context, box) {
            final id = _str(p['id']);
            final entry = WorkspaceOption(
              key: ValueKey('project-open-$id'),
              label: '${_ltr(p["code"])} · ${p["name"]}',
              detail: _wrap([
                _badge(_label(p['state'])),
                Text('${p["unit"]} · ${employee(p["manager_id"])}'),
                Text(
                  '${p["start_date"]} – ${p["end_date"]}',
                  textDirection: TextDirection.ltr,
                ),
              ]),
              onPressed: () => open(id),
            );
            if (!['active', 'paused'].contains(p['state']) ||
                !(data['ppm_available'] == true || data['shared'] is List)) {
              return entry;
            }
            final shortcut = OutlinedButton.icon(
              key: ValueKey('project-costs-$id'),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 19),
              onPressed: () => open(id, costs: true),
              label: Text(bi('Costs', 'التكاليف')),
            );
            return box.maxWidth < MediaQuery.textScalerOf(context).scale(480)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [entry, shortcut],
                  )
                : Row(
                    spacing: 10,
                    children: [
                      Expanded(child: entry),
                      shortcut,
                    ],
                  );
          },
        ),
      if (projects.length > showProjects)
        button(moreLabel, () => update(() => showProjects += 12)),
    ]);
    final contractList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _box([
          _heading(
            '${bi("Existing contracts", "العقود القائمة")}  ·  ${contracts.length}',
          ),
          if (contracts.isEmpty)
            Text(
              query.isEmpty
                  ? bi('No contracts yet.', 'لا توجد عقود بعد.')
                  : none,
            ),
          for (final c in contracts.take(showContracts)) _record(c),
          if (contracts.length > showContracts)
            button(moreLabel, () => update(() => showContracts += 12)),
        ]),
        if (needsCustomer) customerPrompt(),
      ],
    );
    return [
      _box([
        _wrap([
          SizedBox(
            width: 430,
            child: TextFormField(
              key: const ValueKey('project-search'),
              initialValue: query,
              decoration: InputDecoration(
                labelText: bi(
                  'Project, contract or client',
                  'المشروع أو العقد أو العميل',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => update(() {
                query = v.trim();
                showContracts = showProjects = 12;
              }),
            ),
          ),
          FilledButton.icon(
            key: const ValueKey('project-create'),
            icon: const Icon(Icons.add_rounded),
            label: Text(_label('project_create')),
            onPressed: data['setup'] == null
                ? null
                : () => edit('project_create'),
          ),
        ]),
        if (data['setup'] == null)
          Text(
            bi(
              'Activate the ledger and business units in Finance first.',
              'فعّل الأستاذ ووحدات الأعمال في المالية أولاً.',
            ),
          ),
      ]),
      LayoutBuilder(
        builder: (ctx, box) {
          if (box.maxWidth < 820 ||
              MediaQuery.textScalerOf(ctx).scale(16) > 23) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [projectList, contractList],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: projectList),
              const SizedBox(width: 16),
              Expanded(flex: 5, child: contractList),
            ],
          );
        },
      ),
    ];
  }
}
