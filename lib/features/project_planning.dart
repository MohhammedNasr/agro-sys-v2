part of 'projects.dart';

String _planLabel(String method) => switch (method) {
  'quantity' => bi('Quantity-based', 'حسب الكمية'),
  'milestone' => bi('Milestone-based', 'حسب المراحل'),
  _ => bi('Time-based', 'حسب الوقت'),
};

String _stageCheck() => bi('Verify stage', 'تأكيد إنجاز المرحلة');
String _planTitle() => bi('Planning method', 'طريقة التخطيط');

// All schedules use the same six-place precision as the task target.
BigInt? _planNumber(String text) {
  if (!RegExp(r'^\d{1,12}(\.\d{1,6})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return BigInt.parse(
    parts.first + (parts.length == 1 ? '' : parts.last).padRight(6, '0'),
  );
}

String _planAmount(BigInt n) => _num(money(n, 6));

extension _BaselineEditor on _ProjectEditorState {
  bool get planning => host.data['planning_version'] == 1;
  String get plan => value('plan_method');
  bool get byWeight => plan == 'milestone';
  String get prefix => 'schedule_${plan}_';
  int get rowCount => planCounts[plan] ?? 1;
  bool get byDevice => method == 'devices';
  bool get isStage => byDevice && value('device_role') == 'stage';
  bool get stageEvent => eventNode?['stage_line_id'] != null;
  bool get percentageMeasure => method == 'manual' || method == 'milestone';

  // Approval checks all contract lines, even when the screen is filtered.
  List<String> get planIssues {
    if (!planning || action != 'plan_approve') return const [];
    final issues = <String>[];
    for (final line in host.rows('lines')) {
      final id = line['id'];
      if (id == null) continue;
      final tasks = host
          .rows('nodes')
          .where((n) => n['line_id'] == id || n['stage_line_id'] == id);
      if (tasks.isEmpty || tasks.any((n) => n['method'] != 'devices')) continue;
      final expected = _planNumber(_num(line['quantity']));
      if (expected == null) continue;
      var total = BigInt.zero;
      for (final task in tasks.where((t) => t['line_id'] == id)) {
        final count = _planNumber(_num(task['target']));
        if (count == null) return issues;
        total += count;
      }
      if (total == expected) continue;
      final name = '${host.contract(line["contract_id"])} · ${host.line(id)}';
      final actual = _planAmount(total), required = _planAmount(expected);
      issues.add(
        bi(
          '$name\nDelivery targets total $actual devices. This line requires $required. In Work breakdown, edit each device task. Choose Internal stage for work on the same devices and Contract delivery for handover.',
          '$name\nإجمالي مستهدفات التسليم $actual جهازًا والمطلوب $required. عدّل مهام الأجهزة في شجرة العمل. اختر «مرحلة داخلية» للأعمال المتكررة على الأجهزة نفسها و«تسليم تعاقدي» للتسليم النهائي.',
        ),
      );
    }
    String formatValue(BigInt amount) =>
        '${GroupedAmount.display(money(amount, host.scale))} ${host.currency}';
    for (final link in host.rows('links')) {
      final total = BigInt.tryParse(_str(link['total']));
      if (total == null) continue;
      final id = link['contract_id'];
      final assigned = host
          .rows('lines')
          .where((l) => l['contract_id'] == id)
          .fold(
            BigInt.zero,
            (sum, line) => sum + BigInt.parse(_str(line['amount'])),
          );
      if (total == assigned) continue;
      final gap = formatValue((total - assigned).abs());
      final name = host.contract(id);
      final difference = total > assigned
          ? bi('Unallocated', 'غير مخصص')
          : bi('Excess', 'زيادة');
      issues.add(
        bi(
          '$name\nContract value ${formatValue(total)}. Lines total ${formatValue(assigned)}. $difference $gap. Review the signed amounts under Contracts → Edit line or Add contract line.',
          '$name\nقيمة العقد ${formatValue(total)}. مجموع البنود ${formatValue(assigned)}. $difference $gap. راجع المبالغ المتفق عليها في العقود ثم اختر تعديل البند أو إضافة بند عقد.',
        ),
      );
    }
    return issues;
  }

  void initPlan(Data initial) {
    if (!planning) return;
    fields['plan_method'] = initial['plan_method'] ?? 'time';
    fields['device_role'] = initial['stage_line_id'] == null
        ? 'delivery'
        : 'stage';
    if (initial['stage_line_id'] != null) {
      fields['line_id'] = initial['stage_line_id'];
    }
    final entries = _rows(initial['plan_entries']);
    if (entries.isNotEmpty) planCounts[plan] = entries.length;
    for (final (i, entry) in entries.indexed) {
      for (final k in ['day', 'value', 'name']) {
        if (entry[k] != null) fields['$prefix${k}_$i'] = entry[k];
      }
    }
  }

  BigInt get scheduled => List.generate(
    rowCount,
    (i) => _planNumber(value('${prefix}value_$i')) ?? BigInt.zero,
  ).fold(BigInt.zero, (a, b) => a + b);
  BigInt? get requiredTotal => _planNumber(byWeight ? '100' : value('target'));
  String get summary {
    final actual = _planAmount(scheduled);
    final total = requiredTotal;
    final goal = total == null ? '—' : _planAmount(total);
    final unit = byWeight ? '%' : '';
    return bi(
      'Scheduled $actual$unit of $goal$unit',
      'المخطط $actual$unit من $goal$unit',
    );
  }

  void savePlan(Data out) {
    if (!planning) return;
    out.removeWhere((key, _) => key.startsWith('schedule_'));
    out['device_role'] = task && isStage ? 'stage' : 'delivery';
    out['plan_method'] = task ? plan : 'time';
    final rows = <Data>[];
    out['plan_entries'] = rows;
    if (!task || plan == 'time') return;
    String previous = '';
    final names = <String>{};
    for (int i = 0; i < rowCount; i++) {
      final day = value('${prefix}day_$i'), amount = value('${prefix}value_$i');
      final name = value('${prefix}name_$i');
      if (day.compareTo(value('start_date')) < 0 ||
          day.compareTo(value('end_date')) > 0 ||
          day.compareTo(previous) < 0 ||
          (!byWeight && day == previous)) {
        throw FormatException(
          bi(
            'Row ${i + 1} needs a date in order within the task dates. Combine quantities due on the same day.',
            'راجع تاريخ الصف ${i + 1}. رتّب التواريخ ضمن مدة المهمة واجمع كميات اليوم نفسه.',
          ),
        );
      }
      if (byWeight && !names.add(name.toLowerCase())) {
        throw FormatException(
          bi(
            'Use a different name for each planned milestone.',
            'استخدم اسمًا مختلفًا لكل مرحلة مخططة.',
          ),
        );
      }
      if (!byWeight && byDevice && !RegExp(r'^\d+(\.0+)?$').hasMatch(amount)) {
        throw FormatException(
          bi(
            'Schedule whole devices only.',
            'أدخل عددًا صحيحًا من الأجهزة لكل تاريخ.',
          ),
        );
      }
      rows.add({'day': day, 'value': amount, if (byWeight) 'name': name});
      previous = day;
    }
    if (scheduled != requiredTotal) {
      final issue = byWeight
          ? bi(
              'Milestone weights must total 100%.',
              'يجب أن يكون مجموع أوزان المراحل ١٠٠٪.',
            )
          : bi(
              'Quantities must add up to the task target.',
              'يجب أن يساوي مجموع الكميات مستهدف المهمة.',
            );
      throw FormatException('$summary. $issue');
    }
  }

  List<Widget> planFields() => [
    if (byDevice) ...[
      select('device_role', bi('Device task role', 'دور مهمة الأجهزة'), {
        'delivery': bi('Contract delivery', 'تسليم تعاقدي'),
        'stage': bi('Internal stage', 'مرحلة داخلية'),
      }),
      Text(
        isStage
            ? bi(
                'Keep the contract line selected to track its devices. Internal checks do not trigger billing or revenue.',
                'احتفظ ببند العقد المحدد لمتابعة أجهزته. تأكيد المرحلة الداخلية لا يفعّل الفوترة أو إثبات الإيراد.',
              )
            : bi(
                'Use delivery for final handover. Delivery targets must total the line quantity. Use internal stages for earlier work.',
                'اختر التسليم للاستلام النهائي. يجب أن يساوي مجموع مستهدفات التسليم كمية البند. استخدم المراحل الداخلية للأعمال السابقة.',
              ),
      ),
    ],
    const Divider(),
    select('plan_method', _planTitle(), {
      for (final k in ['time', if (!percentageMeasure) 'quantity', 'milestone'])
        k: _planLabel(k),
    }),
    if (plan == 'time') ...[
      select('calendar', bi('Baseline calendar', 'تقويم الخطة'), {
        'daily': bi('Every day', 'كل الأيام'),
        'weekdays': bi('Monday to Friday', 'من الاثنين إلى الجمعة'),
      }),
      Text(
        bi(
          'Planned progress follows elapsed days between the task dates.',
          'تعتمد النسبة المخططة على الأيام المنقضية بين تاريخي المهمة.',
        ),
      ),
    ] else ...[
      Text(
        byWeight
            ? bi(
                'Give each milestone a name, due date and share of this task. Its weight counts on the due date.',
                'حدد اسم كل مرحلة وتاريخها ووزنها داخل المهمة. يُحتسب الوزن في موعد المرحلة.',
              )
            : bi(
                'Enter the additional quantity due on each date. For a monthly plan choose the last day of each month.',
                'أدخل الكمية الإضافية المستحقة في كل تاريخ. للخطة الشهرية اختر آخر يوم من كل شهر.',
              ),
      ),
      for (int i = 0; i < rowCount; i++)
        _box([
          _wrap([
            if (byWeight)
              input(
                '${prefix}name_$i',
                bi('Milestone ${i + 1}', 'المرحلة ${i + 1}'),
                max: 80,
              ),
            input(
              '${prefix}day_$i',
              bi('Due date ${i + 1}', 'تاريخ الاستحقاق ${i + 1}'),
              date: true,
              max: 10,
            ),
            input(
              '${prefix}value_$i',
              byWeight
                  ? bi('Weight in task (%)', 'الوزن داخل المهمة (%)')
                  : bi('Quantity ${i + 1}', 'الكمية ${i + 1}'),
              numeric: true,
              live: true,
              max: 19,
            ),
          ]),
        ]),
      _wrap([
        if (rowCount < 366)
          OutlinedButton.icon(
            key: const ValueKey('plan-add'),
            onPressed: () => change(() => planCounts[plan] = rowCount + 1),
            icon: const Icon(Icons.add),
            label: Text(
              byWeight
                  ? bi('Add planned milestone', 'إضافة مرحلة مخططة')
                  : bi('Add date', 'إضافة تاريخ'),
            ),
          ),
        if (rowCount > 1)
          OutlinedButton.icon(
            key: const ValueKey('plan-remove'),
            onPressed: () => change(() {
              final i = rowCount - 1;
              for (final k in ['day', 'value', 'name']) {
                final key = '$prefix${k}_$i';
                fields.remove(key);
                controllers[key]?.clear();
              }
              planCounts[plan] = i;
            }),
            icon: const Icon(Icons.remove),
            label: Text(bi('Remove last row', 'حذف آخر صف')),
          ),
        Text(
          summary,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: scheduled == requiredTotal
                ? financeOlive
                : Theme.of(context).colorScheme.error,
          ),
        ),
      ]),
      Text(
        bi(
          'Only approved evidence changes actual progress.',
          'يتغير الإنجاز الفعلي بالوقائع المعتمدة فقط.',
        ),
      ),
    ],
  ];
}

Widget _planDetails(Data task, String asOf) {
  final mode = _str(task['plan_method']);
  final rows = _rows(task['plan_entries']);
  final title = _planLabel(mode);
  if (rows.isEmpty) {
    final calendar = task['calendar'] == 'weekdays'
        ? bi('Monday to Friday', 'من الاثنين إلى الجمعة')
        : bi('Every day', 'كل الأيام');
    return RecordValue(label: _planTitle(), value: '$title · $calendar');
  }
  final target = _planNumber(
    mode == 'milestone' ? '100' : _str(task['target']),
  );
  BigInt total = BigInt.zero;
  return Material(
    color: Colors.transparent,
    child: ExpansionTile(
      key: PageStorageKey('baseline-${task['id']}'),
      title: Text(title),
      subtitle: Text(
        bi('View schedule · As of $asOf', 'عرض الخطة · حتى $asOf'),
      ),
      leading: const Icon(Icons.date_range_outlined),
      children: rows.map<Widget>((row) {
        final day = _str(row['day']);
        final qty = _planNumber(_str(row['value'])) ?? BigInt.zero;
        total += qty;
        final pct = target == null || target == BigInt.zero
            ? '—'
            : _num(
                (100 * total.toDouble() / target.toDouble()).toStringAsFixed(2),
              );
        final suffix = mode == 'milestone' ? '%' : '';
        return ListTile(
          leading: Icon(
            day.compareTo(asOf) <= 0
                ? Icons.today_outlined
                : Icons.schedule_outlined,
          ),
          title: Text(
            [
              day,
              if (mode == 'milestone') row['name'],
              '+${_planAmount(qty)}$suffix',
            ].join('  ·  '),
          ),
          subtitle: Text(bi('Cumulative plan $pct%', 'المخطط التراكمي $pct%')),
        );
      }).toList(),
    ),
  );
}
