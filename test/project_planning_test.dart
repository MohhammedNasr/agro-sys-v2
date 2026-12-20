import 'package:agronova/core/finance.dart';
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'projects_test.dart' show projectSample, launch, tap, enter;

void main() {
  Future<void> pick(WidgetTester t, String field, String value) async {
    await tap(t, 'project-field-$field');
    await tap(t, 'project-option-$value');
  }

  Data draft() {
    final sample = projectSample();
    sample['planning_version'] = 1;
    sample['projects'][0]['state'] = 'draft';
    sample['nodes'][1]['calendar'] = 'daily';
    return sample;
  }

  testWidgets(
    'Approval identifies repeated delivery targets before locking the plan',
    (t) async {
      final sample = draft();
      sample['links'][0]['total'] = '100000000';
      sample['nodes'] = <Data>[
        for (final i in [1, 2, 3, 4, 5])
          {
            ...sample['nodes'][1] as Data,
            'id': 't$i',
            'parent_id': null,
            'weight': 20,
          },
      ];
      await launch(t, sample);
      await tap(t, 'project-open-p');
      await tap(t, 'project-approve');
      expect(
        find.textContaining('total 50 devices. This line requires 10.'),
        findsOneWidget,
      );
      expect(find.textContaining('Internal stage'), findsOneWidget);
      expect(find.textContaining('Unallocated 900,000.00'), findsOneWidget);
      sample['links'][0]['total'] = '10000000';
      await tap(t, 'Cancel', label: true);
      for (final row in sample['nodes'].take(4)) {
        row['stage_line_id'] = row.remove('line_id');
      }
      await tap(t, 'project-approve');
      expect(find.textContaining('Approve the baseline'), findsOneWidget);
    },
  );

  testWidgets(
    'Quantity plan edits validate dates, whole units and exact totals, and store stage role',
    (t) async {
      final saved = <Data>[];
      await launch(
        t,
        draft(),
        save: (a, p) async {
          saved.add(p);
          return {'id': 't1', 'version': 2};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-work');
      await tap(t, 'project-edit-t1');
      expect(find.text('Time-based'), findsOneWidget);
      await tap(t, 'project-field-line_id');
      expect(find.byKey(const ValueKey('project-option-')), findsNothing);
      await tap(t, 'project-option-l1');
      await pick(t, 'device_role', 'stage');
      await pick(t, 'plan_method', 'quantity');
      await enter(t, 'schedule_quantity_day_0', '2026-01-31');
      await enter(t, 'schedule_quantity_value_0', '4.5');
      await tap(t, 'project-save');
      expect(find.textContaining('whole devices'), findsOneWidget);
      await enter(t, 'schedule_quantity_value_0', '4');
      await tap(t, 'project-save');
      expect(find.textContaining('add up'), findsOneWidget);
      await tap(t, 'plan-add');
      await enter(t, 'schedule_quantity_day_1', '2026-01-31');
      await enter(t, 'schedule_quantity_value_1', '6');
      await tap(t, 'project-save');
      expect(find.textContaining('in order'), findsOneWidget);
      expect(saved, isEmpty);
      await enter(t, 'schedule_quantity_day_1', '2026-02-28');
      await tap(t, 'project-save');
      expect(saved.single['plan_method'], 'quantity');
      expect(saved.single['device_role'], 'stage');
      expect(saved.single['plan_entries'], [
        {'day': '2026-01-31', 'value': '4'},
        {'day': '2026-02-28', 'value': '6'},
      ]);
      expect(saved.single.keys.any((k) => k.startsWith('schedule_')), isFalse);
    },
  );
  testWidgets(
    'Arabic plan can be edited at 200 percent without losing measured device count',
    (t) async {
      final sample = draft(), saved = <Data>[];
      sample['nodes'][1].addAll({
        'stage_line_id': 'l1',
        'line_id': null,
        'plan_method': 'milestone',
        'plan_entries': [
          {'day': '2026-01-31', 'name': 'التجهيز', 'value': '35'},
          {'day': '2026-02-28', 'name': 'التركيب', 'value': '65'},
        ],
      });
      await launch(
        t,
        sample,
        language: 'ar',
        narrow: true,
        save: (a, p) async {
          saved.add(p);
          return {'id': 't1', 'version': 2};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-work');
      await tap(t, 'حسب المراحل', label: true);
      expect(find.textContaining('المخطط التراكمي 35%'), findsOneWidget);
      await tap(t, 'project-edit-t1');
      expect(find.text('حسب المراحل'), findsWidgets);
      expect(find.text('التجهيز'), findsOneWidget);
      await enter(t, 'schedule_milestone_value_0', '٣٠');
      await tap(t, 'project-save');
      expect(saved, isEmpty);
      await enter(t, 'schedule_milestone_value_1', '٧٠');
      await tap(t, 'project-save');
      expect(saved.single['line_id'], 'l1');
      expect(saved.single['method'], 'devices');
      expect(saved.single['target'], 10);
      expect(saved.single['plan_entries'][1]['value'], '70');
    },
  );
  testWidgets(
    'Switching from milestones to time discards only schedule fields in payload',
    (t) async {
      final saved = <Data>[];
      await launch(
        t,
        draft(),
        save: (a, p) async {
          saved.add(p);
          return {'id': 't1', 'version': 2};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-work');
      await tap(t, 'project-edit-t1');
      await pick(t, 'plan_method', 'milestone');
      await enter(t, 'schedule_milestone_name_0', 'Inspection');
      await tap(t, 'plan-add');
      await tap(t, 'plan-remove');
      await pick(t, 'plan_method', 'time');
      await pick(t, 'calendar', 'weekdays');
      await tap(t, 'project-save');
      expect(saved.single['plan_entries'], isEmpty);
      expect(saved.single['calendar'], 'weekdays');
      expect(saved.single['plan_method'], 'time');
      expect(saved.single['method'], 'devices');
      expect(find.byKey(const ValueKey('project-save')), findsNothing);
    },
  );
  testWidgets(
    'Internal checks do not consume the same pivot in a delivery picker',
    (t) async {
      final sample = projectSample();
      sample['planning_version'] = 1;
      sample['nodes'][1].addAll({
        'stage_line_id': 'l1',
        'line_id': null,
        'plan_method': 'time',
      });
      sample['nodes'][2]['line_id'] = 'l1';
      sample['events'] = <Data>[
        for (final event in sample['events'])
          {...event as Data, 'line_id': null},
      ];
      await launch(t, sample);
      await tap(t, 'project-open-p');
      expect(find.byKey(const ValueKey('project-tab-ppm')), findsNothing);
      await tap(t, 'project-tab-work');
      expect(find.text('Verify stage'), findsOneWidget);
      await tap(t, 'project-event-execute-t2');
      await enter(t, 'day', '2026-02-20');
      await tap(t, 'project-choose-units');
      expect(find.byKey(const ValueKey('project-option-u1')), findsOneWidget);
      expect(find.byKey(const ValueKey('project-option-u7')), findsNothing);
    },
  );
}
