import 'package:agronova/core/finance.dart';
import 'package:agronova/core/grouped_amount.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'projects_test.dart' show projectSample, launch, tap;

Future<void> budgetEntry(WidgetTester t) async {
  await tap(t, 'project-tab-ppm');
  await tap(t, 'ppm-tab-funds');
  await tap(t, 'ppm-budget');
  Future<void> type(String key, String text) async {
    final target = find.byKey(ValueKey('ppm-field-$key'));
    await t.ensureVisible(target);
    await t.enterText(target, text);
    await t.pumpAndSettle();
  }

  await type('ref', 'Jan-control');
  await t.sendKeyEvent(LogicalKeyboardKey.tab);
  await t.pumpAndSettle();
  await type('day', '2026-01-10');
  await type('amount', '٧٥٠٠٠');
  expect(find.text('75,000'), findsOneWidget);
  await tap(t, 'ppm-save');
  await tap(t, 'ppm-save');
  expect(find.byKey(const ValueKey('ppm-save')), findsNothing);
}

void main() {
  testWidgets(
    'Allocate one eligible AP line to the selected project and device',
    (t) async {
      final sample = projectSample()..['ppm_available'] = true;
      final log = <String>[];
      await launch(
        t,
        sample,
        request: (a, b) async {
          if (a == 'ppm_load' || (a == 'load' && b['project_id'] != null)) {
            expect(b['day'], dayKey(DateTime.now()));
          }
          if (a == 'load') return sample;
          log.add(a);
          if (a == 'ppm_load')
            return <String, dynamic>{
              'features': [],
              'tasks': [
                {
                  'id': 't1',
                  'project_id': 'p',
                  'project': 'PR-007',
                  'start': '2026-01-01',
                  'end': '2026-12-31',
                  'name': 'Install',
                },
              ],
              'portfolio': [
                {'project_id': 'p', 'actual': 6500000, 'etc': 500000},
                {'project_id': 'other', 'actual': 100000000},
              ],
              'funding': [
                {'project_id': 'p', 'recognized': 10000000, 'billed': 10000000},
              ],
              'invoices': [
                for (final s in ['0000', '0001'])
                  {
                    'id': s == '0000' ? 1 : 2,
                    'number': 'AP-$s',
                    'version': 3,
                    'distribution': 1,
                    'account_type': 'Expense',
                    'segment': s,
                    'day': '2026-01-15',
                    'unit': 'BU1',
                    'status': 'draft',
                    'supplier': 'Local',
                    'amount': '1250050',
                  },
              ],
            };
          final row = b['rows'][0];
          expect(row['invoice'], 1);
          expect(row['day'], '2026-01-15');
          expect(row['splits'], [
            {'task': 't1', 'amount': '1250050'},
          ]);
          expect(row['device'], 'u1');
          return <String, dynamic>{
            'rows': [
              {
                'row': 1,
                'result': {'amount': 1250050},
              },
            ],
          };
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-ppm');
      expect(find.textContaining('35,000.00'), findsOneWidget);
      await tap(t, 'cost-financials');
      expect(find.textContaining('70,000.00'), findsOneWidget);
      await tap(t, 'cost-financials');
      await tap(t, 'cost-quick-ap');
      expect(find.textContaining('AP-0001'), findsNothing);
      await tap(t, 'ppm-field-device');
      await tap(t, 'project-option-u1');
      await tap(t, 'ppm-save');
      expect(find.text('Allocate and post invoice'), findsOneWidget);
      await tap(t, 'ppm-save');
      expect(log, ['ppm_load', 'ppm_preview', 'ppm_apply', 'ppm_load']);
      await tap(t, 'cost-add');
      await tap(t, 'cost-start-gl');
      expect(find.byKey(const ValueKey('ppm-save')), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  test('Exact money, paste, decimals, group edits and Arabic input', () {
    TextEditingValue value(String s, [int? offset]) => TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: offset ?? s.length),
    );
    TextEditingValue edit(String a, String b, [int? offset]) =>
        const GroupedAmount().formatEditUpdate(value(a), value(b, offset));
    expect(edit('999', '1000').text, '1,000');
    expect(edit('100,000', '100,0000').text, '1,000,000');
    expect(edit('', '١٬٠٠٠٬٠٠٠٫٥٠').text, '1,000,000.50');
    expect(edit('1,000', '1,000.').text, '1,000.');
    expect(edit('1,000', '19,000', 2).selection.baseOffset, 2);
    expect(edit('', '12,50').text, '12,50');
    expect(() => minor(GroupedAmount.raw('12,50'), 2), throwsFormatException);
    expect(minor(GroupedAmount.raw('١٬٠٠٠٬٠٠٠٫٥٠'), 2), BigInt.from(100000050));
    expect(money('-1', 2), '-0.01');
  });
  for (final lang in ['ar', 'en']) {
    testWidgets('PPM controls $lang at 360px and double text', (t) async {
      final sample = projectSample()..['ppm_available'] = true;
      final log = <String>[];
      await launch(
        t,
        sample,
        narrow: true,
        language: lang,
        request: (a, b) async {
          if (a == 'load') return sample;
          log.add(a);
          if (a == 'ppm_load') {
            return <String, dynamic>{
              'features': [],
              'tasks': [
                {
                  'id': 't1',
                  'name': 'Install',
                  'project_id': 'p',
                  'project': 'P1',
                },
              ],
              'portfolio': [
                {
                  'project_id': 'p',
                  'task_id': 't1',
                  'project': 'P1',
                  'actual': 3200000,
                  'progress': {'accepted_pct': 40},
                },
              ],
              'funds': [
                {'project_id': 'p', 'task_id': 't1', 'budget': 7500000},
              ],
            };
          }
          expect(b['rows'][0]['amount'], '7500000');
          return <String, dynamic>{
            'rows': [
              {
                'row': 1,
                'result': {'amount': 7500000},
              },
            ],
          };
        },
      );
      await tap(t, 'project-open-p');
      await budgetEntry(t);
      expect(log, ['ppm_load', 'ppm_preview', 'ppm_apply', 'ppm_load']);
      for (final k in [
        'costs',
        'purchases',
        'capacity',
        'funding',
        'events',
        'portfolio',
      ]) {
        await tap(t, 'ppm-tab-$k');
      }
      expect(t.takeException(), isNull);
    });
  }
}
