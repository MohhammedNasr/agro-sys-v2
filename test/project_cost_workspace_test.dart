import 'package:agronova/core/finance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'projects_test.dart' show projectSample, launch, tap;

final day = dayKey(DateTime.now());
final month = day.substring(0, 7);

Data workspace() => {
  'features': [],
  'tasks': [
    for (final i in [1, 2, 3])
      {
        'project_id': 'p',
        'project': 'PR-007',
        'id': 't$i',
        'name': 'Task $i',
        'start': '2026-01-01',
        'end': '2099-12-31',
      },
    {
      'project_id': 'other',
      'project': 'OTHER',
      'id': 'x',
      'name': 'Hidden task',
    },
  ],
  'portfolio': [
    for (final i in [1, 2, 3])
      {
        'project_id': 'p',
        'task_id': 't$i',
        'task': 'Task $i',
        'actual': 0,
        if (i == 1) ...{'budget': 50000, 'available': 50000},
      },
  ],
  'funds': [
    {
      'project_id': 'p',
      'task_id': 't1',
      'period': '$month-01',
      'category': 'Direct',
      'control_mode': 'block',
      'budget': 50000,
      'available': 50000,
      'revisions': {'cost': 3},
    },
  ],
  'invoices': [
    {
      'id': 4,
      'distribution': 1,
      'number': 'AP-4',
      'version': 2,
      'segment': '0000',
      'unit': 'BU1',
      'amount': '150000',
      'account_type': 'Expense',
      'status': 'draft',
      'day': day,
      'supplier': 'Nova',
    },
  ],
};

Future<void> start(
  WidgetTester t,
  List<(String, Data)> calls, {
  bool admin = true,
  bool narrow = false,
}) async {
  final data = projectSample()..['ppm_available'] = true;
  await launch(
    t,
    data,
    admin: admin,
    language: narrow ? 'ar' : 'en',
    narrow: narrow,
    request: (a, b) async {
      if (a == 'load') return data;
      if (a == 'ppm_load') return workspace();
      calls.add((a, b));
      return <String, dynamic>{
        'rows': [
          for (final row in b['rows'])
            {
              'row': 1,
              'result': {'amount': row['amount'] ?? 150000},
            },
        ],
      };
    },
  );
  await tap(t, 'project-costs-p');
  expect(find.text('Hidden task'), findsNothing);
}

Future<void> type(WidgetTester t, String key, String value) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.enterText(f, value);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets(
    'Work breakdown opens just the selected task and clears the filter on request',
    (t) async {
      final calls = <(String, Data)>[];
      await start(t, calls);
      await tap(t, 'project-tab-work');
      await tap(t, 'work-cost-t2');
      expect(find.byKey(const ValueKey('task-cost-t2')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-cost-t1')), findsNothing);
      await tap(t, 'cost-show-all');
      expect(find.byKey(const ValueKey('task-cost-t1')), findsOneWidget);
      await tap(t, 'project-back');
      expect(find.byKey(const ValueKey('work-cost-t2')), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('task-cost-t1')), findsOneWidget);
      expect(calls, isEmpty);
    },
  );
  testWidgets('Mobile supplier allocation review keeps all actions reachable', (
    t,
  ) async {
    final calls = <(String, Data)>[];
    await start(t, calls, narrow: true);
    await tap(t, 'task-cost-t2');
    await tap(t, 'cost-start-ap');
    await tap(t, 'ppm-save');
    expect(calls.single.$1, 'ppm_preview');
    expect(calls.single.$2['rows'][0]['splits'][0]['task'], 't2');
    await tap(t, 'ppm-edit-review');
    expect(find.byKey(const ValueKey('ppm-field-0.task')), findsOneWidget);
  });
  for (final admin in [true, false]) {
    testWidgets(
      'Monthly plan keeps unedited amounts and control mode · admin $admin',
      (t) async {
        final calls = <(String, Data)>[];
        await start(t, calls, admin: admin, narrow: !admin);
        await tap(t, 'cost-plan');
        await type(t, 'budget-t1', '١٠٠٠');
        await type(t, 'budget-t2', '600.35');
        await tap(t, 'budget-review');
        expect(calls, isEmpty);
        await type(t, 'budget-reason', 'New scope');
        await tap(t, 'budget-review');
        expect(calls.length, admin ? 1 : 0);
        await tap(t, 'budget-confirm');
        expect(
          calls.map((v) => v.$1),
          admin ? ['ppm_preview', 'ppm_apply'] : ['ppm_submit'],
        );
        final rows = calls.last.$2['rows'] as List;
        expect(rows.length, 2);
        expect(rows.first['revision'], 3);
        expect(rows.first['control'], 'block');
        expect(rows.first['amount'], '100000');
        expect(rows.last['amount'], '60035');
        expect(rows.last['revision'], 0);
        expect(rows.first['ref'], isNot(rows.last['ref']));
        expect(calls.first.$2, calls.last.$2);
      },
    );
  }
  testWidgets('Split from a task, edit the review, and block duplicates', (
    t,
  ) async {
    final calls = <(String, Data)>[];
    await start(t, calls);
    await type(t, 'cost-task-search', 'Task 1');
    expect(find.byKey(const ValueKey('task-cost-t2')), findsNothing);
    await tap(t, 'task-cost-t1');
    await tap(t, 'cost-start-ap');
    await type(t, 'ppm-field-0.amount', '1250.25');
    expect(find.textContaining('249.75'), findsOneWidget);
    await tap(t, 'ppm-add');
    expect(find.text('249.75'), findsOneWidget);
    await tap(t, 'ppm-field-1.task');
    await tap(t, 'project-option-t1');
    await tap(t, 'ppm-save');
    expect(calls, isEmpty);
    await tap(t, 'ppm-field-1.task');
    await tap(t, 'project-option-t2');
    await tap(t, 'ppm-save');
    expect(find.textContaining('entire invoice journal'), findsOneWidget);
    await tap(t, 'ppm-edit-review');
    expect(find.text('249.75'), findsOneWidget);
    await tap(t, 'ppm-save');
    await tap(t, 'ppm-save');
    expect(calls.map((x) => x.$1), ['ppm_preview', 'ppm_preview', 'ppm_apply']);
    expect(calls.last.$2['rows'][0]['splits'], [
      {'task': 't1', 'amount': '125025'},
      {'task': 't2', 'amount': '24975'},
    ]);
  });
  testWidgets(
    'Field cost request keeps the task, managers cannot post or assign invoices',
    (t) async {
      final calls = <(String, Data)>[];
      await start(t, calls, admin: false);
      await tap(t, 'task-cost-t2');
      expect(find.byKey(const ValueKey('cost-start-ap')), findsNothing);
      await tap(t, 'cost-start-site');
      expect(find.byKey(const ValueKey('ppm-save')), findsNothing);
      await type(t, 'ppm-field-description', 'Site visit');
      await type(t, 'ppm-field-rate', '1234');
      await tap(t, 'ppm-request-approval');
      expect(calls.single.$1, 'ppm_submit');
      expect(calls.single.$2['rows'][0]['task'], 't2');
      expect(calls.single.$2['rows'][0]['rate'], '123400');
    },
  );
}
