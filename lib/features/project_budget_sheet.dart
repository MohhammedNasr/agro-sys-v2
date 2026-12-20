part of 'projects.dart';

// Submit only edited cells, using the same optimistic revisions as a single plan.
class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet({required this.panel});
  final _PpmPanelState panel;
  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  _PpmPanelState get panel => widget.panel;
  _ProjectsPageState get host => panel.host;
  late String month;
  String category = 'Direct', reason = '', error = '', query = '';
  String requestKey = const Uuid().v4();
  bool busy = false;
  List<Data>? review;
  final edits = <String, String>{};
  final issues = <String, String>{};
  List<Data> get tasks => panel.projectRows('tasks');
  List<Data>? laterFunds;
  List<Data> get funds => laterFunds ?? panel.projectRows('funds');
  final warnings = <String, String>{};
  String get heading => bi('Plan task budgets', 'تخطيط موازنات المهام');
  @override
  void initState() {
    super.initState();
    month = host.reportingDay.substring(0, 7);
  }

  Map<String, Data> get current => {
    for (final f in funds)
      if (_str(f['period']).startsWith(month) && f['category'] == category)
        f['task_id']: f,
  };
  String cash(dynamic n) =>
      n == null ? '—' : GroupedAmount.display(money(n, host.scale));
  String? date(Data task) {
    final start = [
      '$month-01',
      _str(task['start']),
      _str(host.project?['cutover']),
    ]..sort();
    final end = _str(task['end']);
    final first = start.last;
    return first.startsWith(month) && (end == '' || first.compareTo(end) <= 0)
        ? first
        : null;
  }

  void change(VoidCallback update) => setState(() {
    update();
    requestKey = const Uuid().v4();
    issues.clear();
    warnings.clear();
    error = '';
  });
  Future<void> switchPlan(bool period) async {
    final choice = period
        ? await _calendar(
            context,
            bi('Select budget month', 'اختر شهر الموازنة'),
            '$month-01',
          )
        : await _choose(context, _pp('category'), {
            'Direct': 'Direct',
            for (final f in funds)
              if (_str(f['category']).isNotEmpty) f['category']: f['category'],
          }, category);
    if (!mounted || choice == null) return;
    final target = period ? choice.substring(0, 7) : choice;
    if (target == (period ? month : category)) return;
    if (edits.isNotEmpty) {
      final discard = await showWorkspaceDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (ctx) => AlertDialog(
          title: Text(
            bi('Discard unsaved amounts?', 'تجاهل المبالغ غير المحفوظة؟'),
          ),
          actions: [
            host.button(
              bi('Keep editing', 'متابعة التعديل'),
              () => Navigator.pop(ctx, false),
            ),
            host.button(bi('Discard', 'تجاهل'), () => Navigator.pop(ctx, true)),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    if (period && target.compareTo(host.reportingDay.substring(0, 7)) > 0) {
      setState(() => busy = true);
      try {
        final fresh =
            await host.widget.request('ppm_load', {'day': '$target-01'})
                as Data;
        if (!mounted) return;
        laterFunds = _rows(
          fresh['funds'],
        ).where((r) => r['project_id'] == host.projectId).toList();
      } catch (e) {
        if (mounted) setState(() => error = _ppError(e));
        return;
      } finally {
        if (mounted) setState(() => busy = false);
      }
    } else if (period) {
      laterFunds = null;
    }
    change(() {
      if (period) {
        month = target;
      } else {
        category = target;
      }
      edits.clear();
      reason = '';
      query = '';
    });
  }

  BigInt? parsed(String s) {
    if (s.trim().isEmpty) return null;
    try {
      final n = minor(GroupedAmount.raw(s.trim()), host.scale);
      return n.isNegative || n.toString().length > 15 ? null : n;
    } on FormatException {
      return null;
    }
  }

  List<Data> changed() {
    final plans = current;
    final result = <Data>[];
    for (final t in tasks) {
      final id = t['id'], text = edits[id];
      if (text == null || text.trim().isEmpty) continue;
      final n = parsed(text);
      final row = plans[id];
      if (n == null || date(t) == null) {
        issues[id] = bi('Enter a valid amount.', 'أدخل مبلغاً صحيحاً.');
        continue;
      }
      if (row?['budget'] != null && n == _minorValue(row?['budget'])) continue;
      final revision = int.tryParse(_str(row?['revisions']?['cost'])) ?? 0;
      final index = result.length + 1;
      result.add({
        'kind': 'budget',
        'task': id,
        'day': date(t),
        'category': category,
        'basis': 'cost',
        'amount': n.toString(),
        'revision': revision,
        'control': row?['control_mode'] ?? 'advisory',
        'ref': 'BUD-$month-${requestKey.substring(0, 8)}-$index',
        if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    }
    if (issues.isNotEmpty) {
      throw FormatException(
        bi(
          'Check the highlighted task amounts.',
          'راجع المبالغ المحددة للمهام.',
        ),
      );
    }
    if (result.isEmpty) {
      throw FormatException(
        bi(
          'Enter a new or changed amount first.',
          'أدخل مبلغاً جديداً أو معدلاً أولاً.',
        ),
      );
    }
    if (result.length > 500) {
      throw FormatException(
        bi(
          'Review up to 500 changes at once.',
          'راجع حتى ٥٠٠ تعديل في المرة الواحدة.',
        ),
      );
    }
    if (result.any((r) => r['revision'] > 0) && reason.trim().length < 3) {
      throw FormatException(_ppError('ppm_reason'));
    }
    return result;
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
      issues.clear();
    });
    try {
      final rows = review ?? changed();
      final payload = <String, dynamic>{
        'rows': rows,
        'request_key': requestKey,
      };
      if (review == null) {
        if (panel.admin) {
          final result =
              await host.widget.request('ppm_preview', payload) as Data;
          if (!mounted) return;
          final checks = _rows(result['rows']);
          if (checks.length != rows.length) {
            throw FormatException(
              bi(
                'Incomplete review. Try again.',
                'المراجعة غير مكتملة. أعد المحاولة.',
              ),
            );
          }
          for (final entry in checks.indexed) {
            final warning = entry.$2['result']?['warning'];
            if (warning != null) {
              warnings[rows[entry.$1]['task']] = _ppError(warning);
            }
            final problem = entry.$2['error'];
            if (problem != null) {
              issues[rows[entry.$1]['task']] = _ppError(problem);
            }
          }
          if (issues.isNotEmpty) {
            throw FormatException(
              bi(
                'Review the errors on the affected tasks.',
                'راجع الأخطاء على المهام المحددة.',
              ),
            );
          }
        }
        setState(() => review = rows);
      } else {
        await host.widget.request(
          panel.admin ? 'ppm_apply' : 'ppm_submit',
          payload,
        );
        if (mounted) {
          Navigator.pop(
            context,
            panel.admin
                ? bi(
                    'Saved ${rows.length} task budgets for $month.',
                    'حُفظت موازنات ${rows.length} مهام لشهر $month.',
                  )
                : bi(
                    'Sent ${rows.length} budgets for approval.',
                    'أُرسلت ${rows.length} موازنات للاعتماد.',
                  ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is FormatException ? e.message : _ppError(e);
          if (issues.isNotEmpty) query = '';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget item(Data task, Data? plan, Data? changeRow, bool wide) {
    final id = _str(task['id']);
    final allowed = date(task);
    final original = plan?['budget'];
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(task['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
        if (warnings[id] != null)
          Text(warnings[id]!, style: const TextStyle(color: Color(0xff874600))),
        if (allowed == null)
          Text(
            bi('Outside this month', 'خارج هذا الشهر'),
            style: const TextStyle(color: mutedInk),
          )
        else
          Text(
            '${_pp("actual")}  ${cash(plan?["actual"] ?? 0)} · ${_pp(plan?["control_mode"] ?? "advisory")}',
            style: const TextStyle(color: mutedInk, fontSize: 14),
          ),
      ],
    );
    final prior = RecordValue(
      label: bi('Current budget', 'الموازنة الحالية'),
      value: cash(original),
      identifier: true,
    );
    final entry = changeRow != null
        ? RecordValue(
            label: bi('New budget', 'الموازنة الجديدة'),
            value: cash(changeRow['amount']),
            identifier: true,
          )
        : TextFormField(
            key: ValueKey('budget-$id'),
            enabled: allowed != null,
            initialValue: edits[id],
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [GroupedAmount()],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: bi('New budget', 'الموازنة الجديدة'),
              suffixText: host.currency,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              errorText: issues[id],
              errorMaxLines: 5,
            ),
            onChanged: (v) => change(() {
              if (v.trim().isEmpty) {
                edits.remove(id);
              } else {
                edits[id] = v;
              }
            }),
          );
    return Padding(
      key: ValueKey((month, category, id)),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: wide
          ? Row(
              spacing: 16,
              children: [
                Expanded(flex: 4, child: title),
                Expanded(flex: 2, child: prior),
                Expanded(flex: 3, child: entry),
              ],
            )
          : Column(
              spacing: 10,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [title, prior, if (allowed != null) entry],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plans = current;
    final reviewing = review != null;
    final changes = {for (final row in review ?? <Data>[]) row['task']: row};
    final visible = tasks
        .where(
          (t) => reviewing
              ? changes.containsKey(t['id'])
              : contractSearchKey(t['name']).contains(query),
        )
        .toList();
    final total = tasks.fold(
      BigInt.zero,
      (sum, t) =>
          sum +
          (parsed(edits[t['id']] ?? '') ??
              _minorValue(plans[t['id']]?['budget'])),
    );
    final revise = edits.keys.any((id) => plans[id]?['budget'] != null);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880, maxHeight: 780),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: reviewing
                      ? bi('Review budgets', 'مراجعة الموازنات')
                      : heading,
                  onClose: busy ? null : () => Navigator.pop(context),
                ),
                Flexible(
                  child: AbsorbPointer(
                    absorbing: busy,
                    child: LayoutBuilder(
                      builder: (ctx, c) => SingleChildScrollView(
                        key: ValueKey((reviewing, month, category)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            if (!reviewing) ...[
                              _wrap([
                                OutlinedButton.icon(
                                  key: const ValueKey('budget-month'),
                                  icon: const Icon(
                                    Icons.calendar_month_outlined,
                                  ),
                                  label: Text(_ltr(month)),
                                  onPressed: () => switchPlan(true),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.expand_more),
                                  label: Text('${_pp("category")} · $category'),
                                  onPressed: () => switchPlan(false),
                                ),
                                if (tasks.length > 6)
                                  SizedBox(
                                    width: 224,
                                    child: TextFormField(
                                      key: ValueKey(issues.isEmpty),
                                      initialValue: query,
                                      decoration: InputDecoration(
                                        labelText: bi(
                                          'Find task',
                                          'بحث عن مهمة',
                                        ),
                                        prefixIcon: const Icon(Icons.search),
                                      ),
                                      onChanged: (v) => setState(
                                        () => query = contractSearchKey(v),
                                      ),
                                    ),
                                  ),
                              ]),
                              Text(
                                bi(
                                  'Enter the full monthly budget for each task you want to change. Blank amounts keep the current plan.',
                                  'أدخل كامل الموازنة الشهرية لكل مهمة تريد تعديلها. اترك المبلغ فارغاً للإبقاء على الموازنة الحالية.',
                                ),
                              ),
                            ] else ...[
                              Text(
                                '${host.project?["name"]} · $month · $category · ${host.currency}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                panel.admin
                                    ? bi(
                                        'Only the changes below will be saved. No journals will be created.',
                                        'ستُحفظ التغييرات التالية فقط دون إنشاء قيود.',
                                      )
                                    : bi(
                                        'These changes will go to an administrator for approval.',
                                        'ستُرسل التغييرات للمسؤول لاعتمادها.',
                                      ),
                              ),
                              if (revise) Text(reason),
                            ],
                            if (visible.isEmpty)
                              Text(
                                bi(
                                  'No matching tasks.',
                                  'لا توجد مهام مطابقة.',
                                ),
                              ),
                            for (final t in visible) ...[
                              item(
                                t,
                                plans[t['id']],
                                changes[t['id']],
                                c.maxWidth >=
                                    MediaQuery.textScalerOf(ctx).scale(620),
                              ),
                              const Divider(height: 1),
                            ],
                            if (!reviewing && revise)
                              TextFormField(
                                key: const ValueKey('budget-reason'),
                                initialValue: reason,
                                decoration: InputDecoration(
                                  labelText: bi(
                                    'Reason for revisions *',
                                    'سبب التعديلات *',
                                  ),
                                ),
                                onChanged: (v) => change(() => reason = v),
                              ),
                            if (reviewing)
                              host.button(
                                bi('Edit amounts', 'تعديل المبالغ'),
                                () => setState(() {
                                  review = null;
                                  error = '';
                                }),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (error != '')
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
                ActionFooter(
                  actions: [
                    Text(
                      '${bi("Month total", "إجمالي الشهر")}  ${_ltr(cash(total))} ${host.currency}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    host.button(
                      !reviewing
                          ? bi('Review', 'مراجعة')
                          : panel.admin
                          ? bi('Save budgets', 'حفظ الموازنات')
                          : bi('Send for approval', 'إرسال للاعتماد'),
                      busy ? null : submit,
                      key: reviewing ? 'budget-confirm' : 'budget-review',
                      primary: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
