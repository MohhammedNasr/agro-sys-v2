import 'dart:convert';
import 'package:agronova/core/account_numbers.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/finance_implementation.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'finance_test.dart' show fixture, journal;

void main() {
  test(
    'Changing all seven segment descriptions preserves legal names, posting and codes',
    () {
      final source = jsonEncode(fixture);
      final draft = FinanceDraft.fromConfig(fixture);
      draft.disabled.add('2:100000');
      for (var i = 0; i < 7; i++) {
        for (final id in draft.inSegment(i)) {
          draft.editDescription(id, '  وصف جديد $id  ');
        }
      }
      final next = FinanceDraft.decode(
        draft.encode(),
      ).configuration(active: fixture);
      expect(next['values']['0'], fixture['values']['0']);
      expect(next['units'], fixture['units']);
      for (var i = 0; i < 7; i++) {
        final original = segmentNodes(fixture, i);
        final changed = segmentNodes(next, i);
        expect(changed.keys, unorderedEquals(original.keys));
        for (final code in changed.keys) {
          final id = draft.analyze().index[(segmentNames[i], code)]!;
          expect(changed[code], {...original[code]!, 'name': 'وصف جديد $id'});
          if (i != 0 && changed[code]!['type'] == 'Detail') {
            expect(next['values']['$i'][code][0], 'وصف جديد $id');
          }
        }
      }
      expect(enabledValues(next, 2).containsKey('110000'), isFalse);
      expect(disabledCode(next, 2, '100000'), isTrue);
      expect(jsonEncode(fixture), source);
      final id = draft.inSegment(2).first;
      expect(() => draft.editDescription(id, '   '), throwsFormatException);
      expect(() => draft.editDescription(id, 'a' * 251), throwsFormatException);
      draft.sheets['Legal Entities']![2]![1] = 'Other entity';
      expect(() => draft.configuration(active: fixture), throwsFormatException);
    },
  );
  test(
    'Display natural accounts in number order after the parent sequence changes',
    () {
      final codes = AccountNumbers({
        'numbers': {'100005': '120002', '100006': '120003', '100011': '120004'},
      });
      final source = <String, dynamic>{
        'ledger': <String, dynamic>{},
        'widths': [2, 2, 6],
        'values': {
          '2': {
            for (final key in ['100005', '100006', '100011', '120001'])
              key: [key, 'Asset'],
          },
        },
        'hierarchy': {
          '2': {
            for (final key in ['100005', '100006', '100011', '120001'])
              key: {'parent': '120000'},
          },
        },
      };
      final shown = codes.read(source) as Data;
      for (final field in ['values', 'hierarchy']) {
        expect(
          shown[field]['2'].keys,
          orderedEquals(['120001', '120002', '120003', '120004']),
        );
      }
      expect(codes.write(shown), source);
    },
  );
  test(
    'Next detail keeps its parent, skips reserved numbers and does not enter another group',
    () {
      final draft = FinanceDraft.empty();
      void add(String code, [String type = 'Detail']) => draft.edit(
        draft.next(valueSheet),
        ['Natural Account', code, code, 'Asset', '', type],
      );
      add('120000', 'Parent');
      for (var i = 1; i <= 4; i++) {
        add('12000$i');
      }
      expect(draft.nextChildCode(2), '120005');
      expect(draft.nextChildCode(2, reserved: ['120005']), '120006');
      add('120010', 'Parent');
      expect(
        draft.nextChildCode(
          2,
          reserved: [for (var i = 5; i <= 9; i++) '12000$i'],
        ),
        '120020',
      );
      expect(
        draft.nextChildCode(
          7,
          reserved: [for (var i = 1; i <= 9; i++) '12001$i'],
        ),
        isNull,
      );
      add('009000', 'Parent');
      expect(draft.nextChildCode(8), '009001');
      add('901234567890123400', 'Parent');
      expect(draft.nextChildCode(9), '901234567890123401');
    },
  );
  final numbers = AccountNumbers({
    'numbers': {'100000': '010101', '110000': '110099'},
    'reserved': ['100999', '010101', '110099'],
  });
  test(
    'Published codes roll up to current parents and export while the booked document remains unchanged',
    () {
      final originals = [journal('final'), journal('draft')];
      final before = jsonEncode(originals);
      final chart = numbers.read(fixture) as Data;
      final rows = (numbers.read(originals) as List).cast<Data>();
      final accounts = segmentNodes(chart, 2);
      expect(accounts['010101']!['parent'], '110099');
      expect(accounts.containsKey('100000'), isFalse);
      expect(
        postedBalances(rows)['01-01-010101-010-0000-00-00']!.first,
        BigInt.from(1234),
      );
      expect(
        segmentBalances(postedBalances(rows), 2, accounts)['110099']!.first,
        BigInt.from(1234),
      );
      expect(
        utf8.decode(journalCsv(rows, chart)),
        contains('01-01-010101-010-0000-00-00'),
      );
      expect(filterJournals(rows, search: '010101'), hasLength(2));
      expect(jsonEncode(originals), before);
      expect(numbers.write({'rows': rows})['rows'], originals);
      expect(numbers.write(chart), fixture);
    },
  );
  test(
    'New code maps back to the existing account for AP, AR, FA, CM, repairs and project rules',
    () {
      const original = ['01', '01', '100000', '010', '0000', '00', '00'];
      final request = <String, dynamic>{
        'profile': {
          'liability': '100000',
          'name': '100000',
          'code': '100000',
          'account': original,
        },
        'body': {
          'number': '100000',
          'total': '100000',
          'taxAccount': '100000',
          'lines': [
            {'codes': original, 'note': '100000'},
          ],
        },
        'rule': {
          'deferredAccount': original,
          'revenueAccount': original,
          'assetAccount': original,
        },
        'costAccount': original,
        'reserve': original,
        'expense': original,
        'clearing': original,
        'accrual': original,
        'offset': original,
        'labels': original,
      };
      final displayed = numbers.read(request) as Data;
      expect(displayed['profile']['liability'], '010101');
      expect(displayed['profile']['code'], '100000');
      expect(displayed['body']['total'], '100000');
      expect(displayed['body']['taxAccount'], '010101');
      expect(displayed['rule']['deferredAccount'][2], '010101');
      expect(displayed['labels'][2], '100000');
      expect(displayed['accrual'][2], '010101');
      expect(numbers.write(displayed), request);
      expect(
        () => numbers.write({'liability': '100999'}),
        throwsFormatException,
      );
      expect(() => numbers.write({'codes': original}), throwsFormatException);
    },
  );
  test(
    'GL Excel drafts and disabled keys round trip without moving other segments',
    () {
      final draft = FinanceDraft.fromConfig(fixture);
      draft.disabled.addAll(['2:100000', '1:01']);
      final published = FinanceDraft.decode(numbers.read(draft.encode()));
      expect(published.disabled, containsAll(['2:010101', '1:01']));
      expect(
        published.rows.values.any((r) => r[1] == '010101' && r[4] == '110099'),
        isTrue,
      );
      expect(numbers.write(published.encode()), draft.encode());
    },
  );
  for (final ar in [true, false]) {
    testWidgets(
      'Numbered parents, read-only history and an automatically numbered child · Arabic $ar',
      (t) async {
        final lang = ar ? 'ar' : 'en';
        String label(String en, String arabic) => ar ? arabic : en;
        appLanguage.value = lang;
        addTearDown(() => appLanguage.value = 'ar');
        t.view.physicalSize = Size(ar ? 1366 : 1280, 960);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final entry = NumberedWorkspace((action, data) async {
          expect(action, 'number_list');
          return <String, dynamic>{
            'sequence': 1,
            // Even a stale grant on a cached client must not expose editing.
            'expires': '2099-01-01T12:00:00Z',
            'numbers': {'100000': '010101'},
            'history': [
              <String, dynamic>{
                'old': '100000',
                'new': '010101',
                'reason': 'COA',
                'actor': 'Admin',
                'time': '2026-12-19T19:00:00Z',
              },
            ],
          };
        });
        final api = entry.wrap((action, data) async {
          if (action == 'load')
            return <String, dynamic>{'version': 1, 'setup': fixture};
          if (action == 'draft_load')
            return <String, dynamic>{
              'version': 1,
              'revision': 2,
              'has_journals': true,
            };
          throw StateError(action);
        });
        await t.pumpWidget(
          MaterialApp(
            theme: agronovaTheme(reduceMotion: true, finance: true),
            locale: Locale(lang),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: FinancePage(company: 'Demo', admin: true, request: api),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String name) async {
          expect(find.text(name), findsWidgets, reason: name);
          final f = find.text(name).first;
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: name);
        }

        await tap('GL');
        await tap(
          label(
            'Finance setup and Excel import',
            'الهيكل المالي واستيراد Excel',
          ),
        );
        await tap(label('Segment values', 'قيم المقاطع'));
        await tap(label('Add parent', 'إضافة أب'));
        expect(
          find.text(label('Add group', 'إضافة مستوى تجميع')),
          findsOneWidget,
        );
        await tap(label('Cancel', 'إلغاء'));
        final add2 = label('Add Parent 2', 'إضافة أب 2');
        await t.scrollUntilVisible(
          find.text(add2),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(add2);
        final codeField = find.byKey(const ValueKey('new-parent-code'));
        final description = find.byKey(
          const ValueKey('new-parent-description'),
        );
        expect(
          t
              .widget<EditableText>(
                find.descendant(
                  of: codeField,
                  matching: find.byType(EditableText),
                ),
              )
              .focusNode
              .hasFocus,
          isTrue,
        );
        await t.enterText(codeField, '100000');
        await t.enterText(description, 'Inventory');
        await tap(label('Add to draft', 'إضافة إلى المسودة'));
        expect(
          find.textContaining(
            label('reserved for its history', 'محجوز للحفاظ على تاريخه'),
          ),
          findsOneWidget,
        );
        await tap(label('Cancel', 'إلغاء'));
        expect(codeField, findsNothing);
        expect(find.textContaining('Inventory'), findsNothing);
        await t.scrollUntilVisible(
          find.text(label('Edit description', 'تعديل الوصف')).first,
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        final edit = label('Edit description', 'تعديل الوصف');
        final apply = label('Apply to draft', 'تطبيق على المسودة');
        final field = find.byKey(const ValueKey('segment-description'));
        await tap(edit);
        expect(find.text('Cash'), findsOneWidget);
        expect(t.binding.focusManager.primaryFocus?.context, isNotNull);
        await t.enterText(field, '   ');
        await tap(apply);
        expect(field, findsOneWidget);
        await t.enterText(field, 'Ignore');
        await tap(label('Cancel', 'إلغاء'));
        expect(find.textContaining('010101   Cash'), findsOneWidget);
        await tap(edit);
        await t.enterText(field, 'New cash description');
        await tap(apply);
        expect(
          find.textContaining('010101   New cash description'),
          findsOneWidget,
        );
        await tap(label('Add child account', 'إضافة حساب تابع'));
        expect(find.textContaining('· 110001'), findsOneWidget);
        await tap(label('Cancel', 'إلغاء'));
        expect(
          find.text(label('Change account code', 'تغيير رمز الحساب')),
          findsNothing,
        );
        expect(
          find.text(label('Correct unused code', 'تصحيح رمز غير مستخدم')),
          findsNothing,
        );
        expect(find.text(label('Parent 1', 'أب 1')), findsOneWidget);
        expect(find.text(label('Parent 2', 'أب 2')), findsOneWidget);
        expect(
          find.text(
            label(
              'Reporting only · No posting',
              'للتقارير فقط · الترحيل ممنوع',
            ),
          ),
          findsNWidgets(2),
        );
        await tap(label('Account code history', 'سجل تغييرات رموز الحسابات'));
        expect(find.textContaining('→ 010101'), findsOneWidget);
        await tap(label('Add child account', 'إضافة حساب تابع'));
        await t.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          ),
          'New detail',
        );
        await tap(label('Add to draft', 'إضافة إلى المسودة'));
        expect(find.textContaining('110001   New detail'), findsOneWidget);
        expect(find.textContaining('110000 Current assets'), findsOneWidget);
      },
    );
  }
}
