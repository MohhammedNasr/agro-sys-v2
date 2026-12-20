import 'dart:convert';
import 'dart:io';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/finance_implementation.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

SheetRows example() {
  final rows = readSheets(File(template).readAsBytesSync());
  rows['Ledger']![2] = ['Test GL', 'EGP', '2', '1'];
  rows['Legal Entities']![2] = [
    '01',
    'Demo',
    'LE1',
    'EG',
    'Test road',
    'Cairo',
    '',
    '001',
    '',
  ];
  rows['Business Units']![2] = ['BU1', 'Main', '01'];
  rows['Segment Values']!.addAll({
    2: ['Business Line', '01', 'Sales', '', '90', 'Detail', ''],
    3: ['Natural Account', '100000', 'Cash', 'Asset', '110000', 'Detail', ''],
    4: ['Natural Account', '400000', 'Revenue', 'Revenue', '', 'Detail', ''],
    5: ['Cost Center', '010', 'Operations', '', '', 'Detail', ''],
    6: ['Project', '0000', 'None', '', '', 'Detail', ''],
    7: ['Future1', '00', 'None', '', '', 'Detail', ''],
    8: ['Future2', '00', 'None', '', '', 'Detail', ''],
    9: ['Business Line', '90', 'All lines', '', '', 'Parent', ''],
    10: [
      'Natural Account',
      '110000',
      'Current assets',
      'Asset',
      '900000',
      'Parent',
      'Yes',
    ],
    11: ['Natural Account', '900000', 'Assets', 'Asset', '', 'Parent', ''],
    12: ['Company', '01', 'Demo company', '', '90', 'Detail', ''],
    13: ['Company', '90', 'Demo group', '', '', 'Parent', ''],
  });
  return rows;
}

final fixture = setupFromRows(example());
Data journal(String status) => {
  'id': 1,
  'status': status,
  'version': 1,
  'document': {
    'source': 'AR',
    'kind': 'invoice',
    'ref': 'INV1',
    'day': '2026-01-31',
    'description': '=1+1',
    'party': 'Customer',
    'unit': 'BU1',
    'lines': [
      for (final i in [0, 1])
        {
          'codes': [
            '01',
            '01',
            i == 0 ? '100000' : '400000',
            '010',
            '0000',
            '00',
            '00',
          ],
          'dr': i == 0 ? '1234' : '0',
          'cr': i == 0 ? '0' : '1234',
          'note': '',
        },
    ],
  },
};
void main() {
  test(
    'recurring preview offsets from the first day and clamps short months',
    () {
      expect(recurringDates('2028-01-31', months: 1, count: 3), [
        '2028-01-31',
        '2028-02-29',
        '2028-03-31',
      ]);
      expect(recurringDates('2027-11-30', months: 3, count: 3), [
        '2027-11-30',
        '2028-02-29',
        '2028-05-30',
      ]);
      expect(
        recurringDates('2028-02-29', months: 12, count: 5).last,
        '2032-02-29',
      );
      expect(recurringDates('2026-01-01', months: 1, count: 60), hasLength(60));
      for (final n in [0, 1, 61]) {
        expect(
          () => recurringDates('2026-01-01', months: 1, count: n),
          throwsFormatException,
        );
      }
      expect(
        () => recurringDates('2999-12-01', months: 1, count: 2),
        throwsFormatException,
      );
    },
  );
  test(
    'Opening balance templates bind module, month, codes, exact amounts and grouping',
    () {
      for (final module in modules.keys) {
        final sheets = readSheets(
          openingTemplate(fixture, module, '2027-02'),
          headers: openingHeaders,
        );
        final data = sheets['Opening Balances']!;
        List<Data> parse() =>
            openingEntries(sheets, fixture, module, '2027-02');
        expect(parse, throwsFormatException);
        final rows = journal('draft')['document']['lines'];
        for (int i = 0; i < 2; i++) {
          data[i + 2] = [
            'B1',
            'BU1',
            module == 'GL' ? '' : 'ABC',
            ...List<String>.from(rows[i]['codes']),
            i == 0 ? '١٢٫٣٤' : '',
            i == 1 ? '12.34' : '',
            '',
          ];
        }
        final d = parse().single;
        expect(d['kind'], 'opening');
        expect(d['source'], module);
        expect(d['day'], '2027-02-01');
        expect(d['lines'][0]['dr'], '1234');
        expect(
          () => openingEntries(sheets, fixture, module, '2027-03'),
          throwsFormatException,
        );
        expect(
          () => openingEntries(
            sheets,
            fixture,
            module == 'GL' ? 'AR' : 'GL',
            '2027-02',
          ),
          throwsFormatException,
        );
        expect(
          () => openingEntries(
            sheets,
            {
              ...fixture,
              'disabled': {'3:010': true},
            },
            module,
            '2027-02',
          ),
          throwsFormatException,
        );
        data[2]![5] = '110000';
        expect(parse, throwsFormatException);
        data[2]![5] = '100000';
        data[2]![10] = '1.00';
        expect(parse, throwsFormatException);
      }
    },
  );
  test(
    'Disabling persists through approval and preserves historical reporting',
    () {
      final draft = FinanceDraft.fromConfig(fixture)
        ..disabled.addAll(['2:100000', '0:01']);
      final data = FinanceDraft.decode(
        draft.encode(),
      ).configuration(active: fixture);
      expect(enabledValues(data, 2), isNot(contains('100000')));
      expect(enabledUnits(data), isEmpty);
      expect(usesDisabled(data, journal('draft')['document']['lines']), isTrue);
      expect(segmentNodes(data, 2)['100000']!['name'], 'Cash');
      expect(FinanceDraft.fromConfig(data).disabled, draft.disabled);
      final d = FinanceDraft.fromConfig(fixture)
        ..edit(33, ['Business Line', '02', 'New', '', '', 'Detail']);
      final before = d.configuration();
      d.remove(33);
      expect(d.configuration(active: before, canDelete: true), fixture);
      expect(() => d.configuration(active: before), throwsFormatException);
    },
  );
  test('review flags changes to activated names, widths and parent links', () {
    final d = FinanceDraft.fromConfig(fixture);
    expect(d.configuration(active: fixture), fixture);
    d.move(d.analyze().index[('Natural Account', '100000')]!, null);
    expect(() => d.configuration(active: fixture), throwsFormatException);
    final delta = FinanceDraft.fromConfig(fixture);
    delta.sheets['Ledger']![2]![1] = 'USD';
    expect(() => delta.configuration(active: fixture), throwsFormatException);
  });
  test(
    'Arabic supplier descriptions match English parents only after opting in',
    () {
      final d = FinanceDraft.fromConfig(fixture);
      d.edit(99, [
        'Natural Account',
        '210100',
        'Suppliers',
        'Liability',
        '',
        'Parent',
      ]);
      d.rules[2] = 'name';
      d.appendValues({
        valueSheet: {
          1: ['Code', 'Description', 'Account Type'],
          2: ['290101', 'موردو الخدمات', 'Liability'],
        },
      }, 2);
      final i = d.analyze().index[('Natural Account', '290101')]!;
      expect(d.rows[i]![4], '210100');
      expect(d.analyze().status(i), 'suggested');
    },
  );
  test('manual journal search and CSV include batch, completion and month', () {
    final row = journal('draft');
    row['document'].addAll({
      'source': 'GL',
      'kind': 'manual',
      'completed': true,
      'batch': 'Rent-Dec',
      'category': 'عام',
    });
    expect(filterJournals([row], search: 'rent-dec'), hasLength(1));
    final text = utf8.decode(journalCsv([row], fixture));
    expect(text, contains('Rent-Dec'));
    expect(text, contains('Complete'));
    expect(text, contains('2026-01'));
  });
  test(
    'draft export preserves the seven segment graph and literal descriptions',
    () {
      final input = example();
      input[valueSheet]![3]![2] = '=Cash & "bank"';
      final first = FinanceDraft.fromRows(input);
      expect(first.pending, 0);
      final restored = FinanceDraft.decode(
        jsonDecode(jsonEncode(first.encode())),
      );
      expect(restored.configuration(), setupFromRows(input));
      final bytes = implementationXlsx(restored);
      expect(
        FinanceDraft.fromRows(readSheets(bytes)).configuration(),
        restored.configuration(),
      );
      expect(FinanceDraft.fromConfig(fixture).configuration(), fixture);
    },
  );
  test(
    'four levels of supplier accounts require review and never allow parent posting',
    () {
      final d = FinanceDraft.fromConfig(fixture);
      d.appendValues({
        valueSheet: {
          1: ['Code', 'Description'],
          2: ['210101', 'موردو الخدمات'],
          3: ['210000', 'الموردون والمقاولون'],
          4: ['210100', 'الموردون'],
          5: ['200000', 'الالتزامات'],
        },
      }, 2);
      final view = d.analyze();
      int id(String code) => view.index[('Natural Account', code)]!;
      expect(view.depth[id('210101')], 4);
      expect(d.rows[id('210101')]![4], '210100');
      expect(d.rows[id('210101')]![3], 'Liability');
      expect(d.configuration, throwsFormatException);
      expect(() => d.move(id('200000'), id('210100')), throwsFormatException);
      expect(() => d.move(id('210101'), id('110000')), throwsFormatException);
      d.accept(d.suggestions.keys);
      final config = d.configuration();
      expect(config['values']['2']['210100'], isNull);
      expect(config['values']['2']['210101'][0], 'موردو الخدمات');
      for (final parent in ['200000', '210000', '210100']) {
        expect(isParentCode(config, 2, parent), isTrue);
        expect(enabledValues(config, 2).containsKey(parent), isFalse);
      }
      expect(enabledValues(config, 2).containsKey('210101'), isTrue);
      // The import path deliberately ignores cached posting flags on Segment
      // Values. Check the exported review itself, including all three levels.
      final review = readSheets(
        implementationXlsx(d),
        headers: {
          'Hierarchy Review': [
            ...ledgerHeaders[valueSheet]!,
            'Level',
            'Review status',
            'Reason',
            'Enabled',
            'Hierarchy label',
          ],
        },
      )['Hierarchy Review']!;
      expect(
        review.values.singleWhere((r) => r[1] == '210100').last,
        'Parent 3',
      );
      for (final row in review.values.where((r) => r[5] == 'Parent')) {
        expect(row[6], 'No');
        expect(row.last, 'Parent ${row[7]}');
      }
      d.move(id('210101'), id('210000'));
      d.generate(2);
      expect(d.rows[id('210101')]![4], '210000');
      d.edit(100, [...d.rows[id('210101')]!]);
      expect(d.analyze().errors, contains(100));
      expect(d.configuration, throwsFormatException);
    },
  );
  test(
    'ambiguous imported details remain blocked until assigned explicitly',
    () {
      final d = FinanceDraft.fromConfig(fixture);
      d.appendValues({
        valueSheet: {
          1: ['Code', 'Description'],
          2: ['5500', 'New project'],
        },
      }, 4);
      final i = d.unresolved.single;
      d.accept(d.suggestions.keys);
      expect(d.configuration, throwsFormatException);
      d.move(i, null);
      expect(d.configuration()['values']['4']['5500'].first, 'New project');
    },
  );
  test(
    'bundled Excel headings, widths, linked units and codes with leading zeros',
    () {
      expect(fixture['values']['0']['01'][6], '001');
      expect(fixture['widths'], [2, 2, 6, 3, 4, 2, 2]);
      final bad = example();
      bad['Segment Values']![7]![1] = '0';
      expect(() => setupFromRows(bad), throwsFormatException);
      final dup = example();
      dup['Segment Values']![14] = dup['Segment Values']![4]!;
      expect(() => setupFromRows(dup), throwsFormatException);
      final orphan = example();
      orphan['Business Units']![2]![2] = '10';
      expect(() => setupFromRows(orphan), throwsFormatException);
    },
  );
  test(
    'minor units, filter combinations, spreadsheet-safe export and posted totals',
    () {
      expect(minor('٠٫١٠', 2) + minor('0.2', 2), BigInt.from(30));
      expect(() => minor('3.111', 2), throwsFormatException);
      expect(() => minor('-1', 2), throwsFormatException);
      final rows = [journal('draft'), journal('final')];
      expect(
        filterJournals(
          rows,
          source: 'AR',
          status: 'draft',
          search: '010',
          from: '2026-01-31',
          to: '2026-01-31',
        ),
        hasLength(1),
      );
      expect(filterJournals(rows, source: 'AP'), isEmpty);
      expect(filterJournals(rows, from: '2026-02-01'), isEmpty);
      final report = utf8.decode(journalCsv(rows, fixture));
      expect(report, contains("'=1+1"));
      expect(report, contains('01-01-100000-010-0000-00-00'));
      expect(report, contains('12.34'));
      expect(postedBalances(rows).values.first.first, BigInt.from(1234));
    },
  );
  test(
    'only detail codes reach journals even with an overridden Excel flag',
    () {
      expect(
        fixture['values']['2'].keys,
        unorderedEquals(['100000', '400000']),
      );
      expect(fixture['values']['0'].keys, ['01']);
      expect(segmentNodes(fixture, 0)['01']!['name'], 'Demo company');
      expect(fixture['values']['0']['01'][0], 'Demo');
      final trial = postedBalances([journal('final'), journal('draft')]);
      final accounts = segmentBalances(trial, 2, segmentNodes(fixture, 2));
      for (final code in ['900000', '110000', '100000']) {
        expect(accounts[code], [BigInt.from(1234), BigInt.zero]);
      }
      for (final i in [0, 1]) {
        expect(segmentBalances(trial, i, segmentNodes(fixture, i))['90'], [
          BigInt.from(1234),
          BigInt.from(1234),
        ]);
      }
    },
  );

  test(
    'missing parents, detail parents, cycles, type and entity mismatches fail',
    () {
      for (final (row, col, value) in [
        (3, 4, '999999'),
        (3, 4, '400000'),
        (11, 4, '110000'),
        (10, 4, '110000'),
        (11, 3, 'Liability'),
        (12, 5, 'Parent'),
        (13, 5, 'Detail'),
        (3, 5, ''),
        (5, 4, '90'),
        (2, 4, '01'),
      ]) {
        final bad = example();
        bad['Segment Values']![row]![col] = value;
        expect(
          () => setupFromRows(bad),
          throwsFormatException,
          reason: '$row $col $value',
        );
      }
    },
  );

  test('legacy four-column workbook and setup are still readable', () {
    final old = example();
    old['Segment Values']!.removeWhere((i, v) => i >= 9);
    old['Segment Values']!.updateAll((i, v) => v.take(4).toList());
    final setup = setupFromRows(old)..remove('hierarchy');
    expect(segmentNodes(setup, 0)['01']!['name'], 'Demo');
    expect(segmentNodes(setup, 2)['100000']!['type'], 'Detail');
  });

  Future<void> launch(
    WidgetTester tester, {
    bool admin = true,
    double width = 1180,
    double scale = 1,
    List<String>? calls,
    List<Data>? saves,
    List<Data>? drafts,
    List<Data>? history,
    List<Data>? projectEvents,
    List<Data>? periods,
    bool hasJournals = false,
    bool companyHome = false,
    GlobalKey<FinanceHomeState>? homeKey,
    Future<dynamic> Function(String, Data)? apRequest,
    Future<dynamic> Function(String, Data)? arRequest,
  }) async {
    final calendar = periods ?? <Data>[];
    tester.view.physicalSize = Size(width, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: agronovaTheme(reduceMotion: true, finance: true),
        locale: const Locale('ar', 'EG'),
        supportedLocales: const [Locale('ar', 'EG')],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: FinancePage(
            key: homeKey,
            company: 'Demo',
            extraModules: companyHome
                ? const {'المشروعات': <HomeTask>[]}
                : const {},
            admin: admin,
            request: (action, data) async {
              calls?.add(action);
              if (action.startsWith('ar_')) {
                if (arRequest != null) return arRequest(action, data);
                return <Data>[];
              }
              if (action.startsWith('ap_')) {
                if (apRequest != null) return apRequest(action, data);
                return <Data>[];
              }
              if (action == 'period_overview') return calendar;
              if (action == 'op_list' || action == 'op_ledger') return <Data>[];
              if (action == 'period_list' || action == 'period_open') {
                if (action == 'period_open') {
                  calendar.add({...data, 'opened_at': '2026-12-17T00:00:00Z'});
                }
                return calendar
                    .where((p) => p['module'] == data['module'])
                    .toList();
              }
              if (action == 'draft_load')
                return {
                  'version': 1,
                  'revision': 0,
                  'has_journals': hasJournals,
                };
              if (action == 'draft_save') {
                drafts?.add(data['draft'] as Data);
                return {'revision': 1};
              }
              if (action == 'draft_approve') return {'revision': 2};
              if (action == 'draft_activate') {
                return {'revision': 3, 'version': 2};
              }
              if (action == 'load') {
                final setup = apRequest == null
                    ? fixture
                    : setupFromRows(
                        example()
                          ..['Segment Values']![14] = [
                            'Natural Account',
                            '210101',
                            'Trade suppliers',
                            'Liability',
                            '',
                            'Detail',
                            '',
                          ],
                      );
                return {'setup': setup, 'version': 1};
              }
              if (action == 'ppm_load' && projectEvents != null) {
                return {'events': projectEvents};
              }
              if (action == 'list') {
                return history ?? [journal('draft'), journal('final')];
              }
              if (action == 'save') {
                saves?.add(data);
                return {'count': data['count']};
              }
              throw StateError(action);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Home loads the chosen finance action on demand and restores keyboard focus',
    (t) async {
      final calls = <String>[];
      await launch(t, companyHome: true, calls: calls);
      expect(calls, isEmpty);
      await click(t, find.text('AP'));
      expect(calls, isEmpty);
      final payments = find.text('المدفوعات');
      Focus.of(t.element(payments)).requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(calls.first, 'load');
      expect(find.text('قيود السداد'), findsOneWidget);
      await click(t, find.text('رجوع'));
      expect(Focus.of(t.element(payments)).hasFocus, isTrue);
      expect(find.text('الترحيل إلى دفتر الأستاذ العام'), findsOneWidget);
      await click(t, find.text('الفترات المحاسبية'));
      expect(find.text('الفترات المفتوحة في AP (0)'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'all module icons, manual and recurring entry, setup preview and register',
    (t) async {
      await launch(t);
      for (final src in modules.keys) {
        expect(find.byKey(ValueKey('finance-$src')), findsOneWidget);
      }
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيد يدوي'));
      expect(find.text('دفعة القيود'), findsOneWidget);
      expect(find.text('الأرصدة المتوقعة'), findsOneWidget);
      await click(t, find.byKey(const ValueKey('account-0')));
      expect(find.text('مستقبلي ٢'), findsWidgets);
      await click(t, find.text('إلغاء').last);
      await click(t, find.text('حفظ كمسودة'));
      expect(find.textContaining('أكمل المرجع'), findsOneWidget);
      await click(t, find.text('رجوع'));
      await click(t, find.text('إنشاء قيود متكررة'));
      expect(find.text('إنشاء المسودات'), findsOneWidget);
      expect(find.text('ترحيل نهائي'), findsNothing);
      await click(t, find.text('رجوع'));
      await click(t, find.text('الهيكل المالي واستيراد Excel'));
      expect(find.text('تنزيل قالب Excel'), findsOneWidget);
      await click(t, find.text('رجوع'));
      await click(t, find.textContaining('مراجعة قيود الدفاتر'));
      await click(t, find.textContaining('INV1').first);
      expect(find.text('ترحيل نهائي'), findsOneWidget);
      await click(t, find.text('تعديل المسودة'));
      await click(t, find.text('حفظ كمسودة'));
      expect(find.text('تم حفظ المسودة'), findsOneWidget);
    },
  );
  testWidgets(
    'Open Period requires an admin confirmation and shows the selected month',
    (t) async {
      final calls = <String>[];
      await launch(t, calls: calls);
      await click(t, find.text('GL'));
      await click(t, find.text('الفترات المحاسبية'));
      await click(t, find.text('فتح أول فترة'));
      expect(calls, isNot(contains('period_open')));
      await click(t, find.text('إلغاء'));
      await click(t, find.text('فتح أول فترة'));
      await click(t, find.text('تأكيد الفتح'));
      expect(calls.where((v) => v == 'period_open'), hasLength(1));
      expect(find.text('الفترات المفتوحة في GL (1)'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Desktop GL presents batch, journal, then lines and keeps both actions and projection in view',
    (t) async {
      await launch(t, width: 1048);
      await click(t, find.text('إنشاء قيد يدوي'));
      final batch = t.getRect(find.text('دفعة القيود'));
      final journal = t.getRect(find.text('القيد'));
      final rows = t.getRect(find.text('سطور القيد'));
      expect(batch.bottom, lessThan(journal.top));
      expect(journal.bottom, lessThan(rows.top));
      final rail = t.getRect(find.text('الأرصدة المتوقعة'));
      expect(rail.left, greaterThan(batch.right));
      final save = t.getRect(find.text('حفظ كمسودة'));
      expect(save.bottom, lessThan(batch.top));
      await t.enterText(find.byKey(const ValueKey('اسم الدفعة')), 'Autumn');
      await t.enterText(find.byKey(const ValueKey('المرجع')), 'J-100');
      await click(t, find.byKey(const ValueKey('more-دفعة القيود')));
      expect(find.text('حالة الإكمال'), findsOneWidget);
      await click(t, find.text('دفعة القيود'));
      expect(find.text('Autumn'), findsNothing);
      await click(t, find.text('دفعة القيود'));
      expect(find.text('Autumn'), findsOneWidget);
      await click(t, find.byKey(const ValueKey('more-القيد')));
      expect(find.text('LE1'), findsOneWidget);
      await click(t, find.text('توسيع الجدول'));
      expect(find.text('J-100'), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('بيان السطر')).first,
        'Lease',
      );
      await t.enterText(find.byKey(const ValueKey('مدين')).first, '88');
      await click(t, find.text('نسخ الحساب والبيان'));
      expect(find.text('Lease'), findsNWidgets(2));
      expect(find.text('88'), findsOneWidget);
      await click(t, find.text('حذف السطر 2'));
      expect(find.text('Lease'), findsOneWidget);
      for (int i = 0; i < 6; i++) {
        await click(t, find.text('إضافة سطر'));
      }
      await t.ensureVisible(find.byKey(const ValueKey('account-7')));
      await t.pumpAndSettle();
      expect(t.getRect(find.text('الأرصدة المتوقعة')), rail);
      expect(t.getRect(find.text('حفظ كمسودة')), save);
      await click(t, find.text('عرض القيد'));
      expect(find.text('J-100'), findsOneWidget);
      expect(find.text('Autumn'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Full account entry validates the BU, seven detail values and Arabic digits before applying',
    (t) async {
      await launch(t);
      await click(t, find.text('إنشاء قيد يدوي'));
      await click(t, find.byKey(const ValueKey('account-0')));
      await click(t, find.text('إدخال الحساب كاملاً'));
      final code = find.byKey(const ValueKey('full-account'));
      final ok = find.widgetWithText(FilledButton, 'موافق');
      for (final invalid in [
        '01-01-100000',
        '02-01-100000-010-0000-00-00',
        '01-01-110000-010-0000-00-00',
        '01-90-100000-010-0000-00-00',
      ]) {
        await t.enterText(code, invalid);
        await t.pumpAndSettle();
        expect(t.widget<FilledButton>(ok).onPressed, isNull);
      }
      await t.enterText(code, '٠١-٠١-١٠٠٠٠٠-٠١٠-٠٠٠٠-٠٠-٠٠');
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(ok).onPressed, isNotNull);
      await click(t, find.text('عرض المقاطع'));
      expect(find.text('100000'), findsOneWidget);
      await click(t, ok);
      expect(find.text('Cash'), findsWidgets);
      await t.enterText(find.byKey(const ValueKey('مدين')).first, '54.20');
      await t.pumpAndSettle();
      expect(find.text('54.20 EGP'), findsWidgets);
      await click(t, find.byKey(const ValueKey('account-0')));
      await click(t, find.text('إعادة ضبط'));
      await click(t, find.text('إلغاء').last);
      expect(find.text('Cash'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'manual entry uses only a previously opened GL month and completes a balanced draft',
    (t) async {
      final calls = <String>[], saves = <Data>[];
      await launch(t, calls: calls, saves: saves, width: 774);
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيد يدوي'));
      expect(find.text('فتح فترة'), findsNothing);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'ترحيل نهائي'),
            )
            .onPressed,
        isNull,
      );
      await click(t, find.text('رجوع'));
      await click(t, find.text('الفترات المحاسبية'));
      await click(t, find.text('فتح أول فترة'));
      await click(t, find.text('تأكيد الفتح'));
      await click(t, find.text('رجوع'));
      await click(t, find.text('إنشاء قيد يدوي'));
      Future<void> fill(String s, String text, {int i = 0}) async {
        final field = find.byKey(ValueKey(s)).at(i);
        await t.ensureVisible(field);
        await t.enterText(field, text);
        await t.pumpAndSettle();
      }

      await fill('اسم الدفعة', 'B1');
      await fill('المرجع', 'J17');
      await fill('وصف القيد', 'Rent');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'ترحيل نهائي'),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text('J17'), findsOneWidget);
      for (int i = 0; i < 2; i++) {
        await click(t, find.byKey(ValueKey('account-$i')));
        await click(t, find.byKey(const ValueKey('segment-2')));
        expect(find.textContaining('110000'), findsNothing);
        await click(t, find.textContaining(i == 0 ? '100000' : '400000').last);
        await click(t, find.text('موافق'));
        await fill(i == 0 ? 'مدين' : 'دائن', '١٥٫٣٠', i: i);
      }
      expect(find.text('15.30 EGP'), findsWidgets);
      await click(t, find.text('ترحيل نهائي'));
      await click(t, find.text('إلغاء').last);
      expect(saves, isEmpty);
      await click(t, find.text('إكمال'));
      expect(saves.single['final'], false);
      expect(saves.single['document']['batch'], 'B1');
      expect(saves.single['document']['completed'], true);
      expect(saves.single['document']['lines'][1]['cr'], '1530');
      expect(calls.where((s) => s == 'period_open'), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Add Parent 2 and Parent 3 from the selected tree row without enabling posting',
    (t) async {
      final drafts = <Data>[];
      await launch(t, hasJournals: true, drafts: drafts);
      await click(t, find.text('GL'));
      await click(t, find.text('الهيكل المالي واستيراد Excel'));
      await click(t, find.text('بناء التسلسل الهرمي'));
      final scroll = find.byType(Scrollable).first;
      final add2 = find.text('إضافة أب 2');
      await t.scrollUntilVisible(add2, 300, scrollable: scroll);
      await click(t, add2);
      final code = find.byKey(const ValueKey('new-parent-code'));
      final name = find.byKey(const ValueKey('new-parent-description'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('900000'),
        ),
        findsOneWidget,
      );
      await t.enterText(code, '900000');
      await t.enterText(name, 'Stock');
      await click(t, find.text('إضافة إلى المسودة'));
      expect(find.text('هذا الرمز مستخدم بالفعل.'), findsOneWidget);
      await t.enterText(code, '٩١٠٠٠٠');
      await click(t, find.text('إضافة إلى المسودة'));
      expect(find.textContaining('910000   Stock'), findsOneWidget);
      expect(find.text('أب 2'), findsOneWidget);
      await click(t, find.text('إضافة أب 3'));
      await t.enterText(code, '911000');
      await t.enterText(name, 'Parts');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('أب 3'), findsOneWidget);
      expect(drafts, isEmpty);
      await t.scrollUntilVisible(
        find.text('حفظ المسودة'),
        -350,
        scrollable: scroll,
      );
      await click(t, find.text('حفظ المسودة'));
      final setup = FinanceDraft.decode(
        drafts.single,
      ).configuration(active: fixture);
      final nodes = segmentNodes(setup, 2);
      for (final pair in [('910000', '900000'), ('911000', '910000')]) {
        expect(nodes[pair.$1]!['parent'], pair.$2);
        expect(nodes[pair.$1]!['type'], 'Parent');
        expect(nodes[pair.$1]!['account'], 'Asset');
        expect(enabledValues(setup, 2).containsKey(pair.$1), isFalse);
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Parent descriptions are reviewed, then approved and activated separately',
    (t) async {
      final calls = <String>[];
      await launch(t, calls: calls, hasJournals: true);
      await click(t, find.text('GL'));
      await click(t, find.text('الهيكل المالي واستيراد Excel'));
      await click(t, find.text('بناء التسلسل الهرمي'));
      final id = FinanceDraft.fromConfig(
        fixture,
      ).analyze().index[('Natural Account', '900000')]!;
      final card = find.byKey(ValueKey('node-$id'));
      await t.scrollUntilVisible(
        card,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await click(
        t,
        find.descendant(of: card, matching: find.text('تعديل الوصف')),
      );
      final editor = find.byKey(const ValueKey('segment-description'));
      expect(find.text('Assets'), findsOneWidget);
      await t.enterText(editor, 'مجموع الأصول');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.textContaining('900000   مجموع الأصول'), findsOneWidget);
      expect(calls, isNot(contains('draft_save')));
      await t.scrollUntilVisible(
        find.text('المراجعة والاعتماد'),
        -350,
        scrollable: find.byType(Scrollable).first,
      );
      await click(t, find.text('المراجعة والاعتماد'));
      expect(find.textContaining('السابق · Assets'), findsOneWidget);
      expect(find.textContaining('الجديد · مجموع الأصول'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byType(CheckboxListTile),
        450,
        scrollable: find.byType(Scrollable).first,
      );
      await click(t, find.byType(CheckboxListTile));
      await click(t, find.text('اعتماد المسودة'));
      await click(t, find.text('اعتماد المسودة').last);
      expect(calls, containsAllInOrder(['draft_save', 'draft_approve']));
      expect(calls, isNot(contains('draft_activate')));
      await t.scrollUntilVisible(
        find.text('تفعيل النسخة المعتمدة'),
        450,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('تم الاعتماد. النسخة بانتظار التفعيل.'), findsOneWidget);
      await click(t, find.text('تفعيل النسخة المعتمدة'));
      await click(t, find.text('تأكيد التفعيل'));
      expect(calls, contains('draft_activate'));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'implementation approval is explicit and activation is separate',
    (t) async {
      final calls = <String>[];
      await launch(t, calls: calls);
      await click(t, find.text('GL'));
      await click(t, find.text('الهيكل المالي واستيراد Excel'));
      await click(t, find.text('بناء التسلسل الهرمي'));
      expect(find.text('توسيع الكل'), findsOneWidget);
      await click(t, find.text('المراجعة والاعتماد'));
      await t.scrollUntilVisible(
        find.byType(CheckboxListTile),
        450,
        scrollable: find.byType(Scrollable).first,
      );
      await click(t, find.byType(CheckboxListTile));
      await click(t, find.text('اعتماد المسودة'));
      expect(calls, isNot(contains('draft_approve')));
      await click(t, find.text('اعتماد المسودة').last);
      expect(calls, containsAllInOrder(['draft_save', 'draft_approve']));
      expect(calls, isNot(contains('draft_activate')));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'mobile manager at double text size can access account segments without admin actions',
    (t) async {
      await launch(t, width: 360, scale: 2, admin: false);
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيد يدوي'));
      expect(find.text('فتح فترة'), findsNothing);
      expect(find.text('ترحيل نهائي'), findsNothing);
      await click(t, find.byKey(const ValueKey('account-0')));
      await click(t, find.byKey(const ValueKey('segment-2')));
      await click(t, find.textContaining('100000').last);
      await click(t, find.text('موافق'));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'keyboard returns to the selected account after dismissing the popup',
    (t) async {
      await launch(t, width: 774);
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيد يدوي'));
      final button = find.text('اختيار الحساب').first;
      await t.ensureVisible(button);
      final trigger = Focus.of(t.element(button));
      trigger.requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('segment-2')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('segment-2')), findsNothing);
      expect(trigger.hasFocus, isTrue);
    },
  );
  testWidgets(
    'recurring GL previews and submits balanced drafts in the shared editor',
    (t) async {
      final saves = <Data>[], calls = <String>[];
      await launch(t, width: 1366, saves: saves, calls: calls);
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيود متكررة'));
      for (final title in [
        'دفعة القيود',
        'جدول التكرار',
        'القيد',
        'الأرصدة المتوقعة',
        'متكرر',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('فتح فترة'), findsNothing);
      expect(find.text('ترحيل نهائي'), findsNothing);
      Future<void> fill(String label, String text, {int i = 0}) async {
        final f = find.byKey(ValueKey(label)).at(i);
        await t.ensureVisible(f);
        await t.enterText(f, text);
        await t.pumpAndSettle();
      }

      await fill('اسم الدفعة', 'Q-RENT');
      await fill('المرجع', 'RENT');
      await fill('وصف القيد', 'Quarterly rent');
      await fill('عدد القيود', '٦١');
      await click(t, find.text('إنشاء المسودات'));
      expect(saves, isEmpty);
      expect(find.textContaining('من ٢ إلى ٦٠'), findsWidgets);
      await fill('عدد القيود', '٤');
      await click(t, find.text('شهري').first);
      await click(t, find.text('ربع سنوي').last);
      await click(t, find.text('معاينة المواعيد'));
      expect(find.text('RENT/4'), findsOneWidget);
      expect(find.text('فترة غير مفتوحة'), findsNWidgets(4));
      expect(saves, isEmpty);
      await click(t, find.text('رجوع للقيد'));
      for (int i = 0; i < 2; i++) {
        await click(t, find.byKey(ValueKey('account-$i')));
        expect(find.text('مستقبلي ٢'), findsOneWidget);
        await click(t, find.byKey(const ValueKey('segment-2')));
        expect(find.textContaining('110000'), findsNothing);
        await click(t, find.textContaining(i == 0 ? '100000' : '400000').last);
        await click(t, find.text('موافق'));
        await fill(i == 0 ? 'مدين' : 'دائن', '25.50', i: i);
      }
      await click(t, find.text('إنشاء المسودات'));
      final payload = saves.single;
      expect(payload['count'], 4);
      expect(payload['months'], 3);
      expect(payload['final'], isFalse);
      expect(payload['document']['batch'], 'Q-RENT');
      expect(payload['document']['kind'], 'recurring');
      expect(payload['document']['lines'][0]['dr'], '2550');
      expect(find.text('تم إنشاء 4 مسودات'), findsOneWidget);
      expect(calls, isNot(contains('period_open')));
      expect(calls, isNot(contains('post')));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'an existing recurring draft keeps the original reference, date and schedule',
    (t) async {
      final saves = <Data>[];
      final row = journal('draft');
      row['document'].addAll({
        'source': 'GL',
        'kind': 'recurring',
        'ref': 'RENT/2',
        'party': '',
        'batch': 'Annual rent',
        'months': 12,
        'count': 4,
        'occurrence': 2,
      });
      await launch(t, width: 774, saves: saves, history: [row]);
      await click(t, find.text('GL'));
      await click(t, find.textContaining('مراجعة قيود الدفاتر'));
      await click(t, find.textContaining('RENT/2').first);
      await click(t, find.text('تعديل المسودة'));
      expect(find.text('2 من 4'), findsOneWidget);
      expect(find.text('سنوي'), findsOneWidget);
      expect(find.text('Annual rent'), findsOneWidget);
      expect(find.text('إنشاء المسودات'), findsNothing);
      expect(find.text('ترحيل نهائي'), findsNothing);
      expect(find.byKey(const ValueKey('عدد القيود')), findsNothing);
      expect(
        t
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey('المرجع')),
                matching: find.byType(TextField),
              ),
            )
            .readOnly,
        isTrue,
      );
      await click(t, find.text('حفظ كمسودة'));
      expect(saves.single['count'], 1);
      expect(saves.single['id'], row['id']);
      expect(saves.single['version'], row['version']);
      expect(saves.single['document']['day'], '2026-01-31');
      expect(saves.single['document']['ref'], 'RENT/2');
      expect(saves.single['final'], isFalse);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'recurring schedule supports large type and restores keyboard focus on mobile',
    (t) async {
      await launch(t, width: 360, scale: 2, admin: false);
      await click(t, find.text('GL'));
      await click(t, find.text('إنشاء قيود متكررة'));
      expect(find.text('فتح فترة'), findsNothing);
      final button = find.text('معاينة المواعيد');
      await t.ensureVisible(button);
      final trigger = Focus.of(t.element(button));
      trigger.requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('رجوع للقيد'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(trigger.hasFocus, isTrue);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Finance periods apply to a single selected module and route back to Finance',
    (t) async {
      final calendar = <Data>[];
      await launch(t, periods: calendar);
      await click(t, find.text('الفترات المحاسبية'));
      for (final m in modules.keys) {
        expect(find.byKey(ValueKey('period-$m')), findsOneWidget);
      }
      await click(t, find.byKey(const ValueKey('period-AP')));
      await click(t, find.text('فتح أول فترة'));
      expect(find.textContaining('(AP)'), findsOneWidget);
      await click(t, find.text('تأكيد الفتح'));
      expect(calendar.single['module'], 'AP');
      expect(calendar.single['first'], true);
      expect(find.text('تنزيل قالب الأرصدة'), findsOneWidget);
      expect(find.text('رفع الأرصدة للمعاينة'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'فتح فترة'))
            .onPressed,
        isNull,
      );
      await click(t, find.byKey(const ValueKey('period-GL')));
      expect(find.text('الفترات المفتوحة في GL (0)'), findsOneWidget);
      expect(find.text('تنزيل قالب الأرصدة'), findsNothing);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'فتح أول فترة'),
            )
            .onPressed,
        isNotNull,
      );
      await click(t, find.text('رجوع'));
      for (final m in ['AR', 'AP', 'FA', 'CM']) {
        await click(t, find.byKey(ValueKey('finance-$m')));
        if (m == 'FA') await click(t, find.text('عرض المزيد'));
        if (m == 'CM') {
          await click(t, find.text('كشوف البنك والمطابقة البنكية'));
          await click(t, find.text('المهام'));
        }
        await click(t, find.text('الفترات المحاسبية'));
        expect(
          find.text('الفترات المفتوحة في $m (${m == 'AP' ? 1 : 0})'),
          findsOneWidget,
        );
        await click(t, find.text('رجوع'));
        if (m == 'AP') await click(t, find.text('المدفوعات'));
        if (m == 'AR') await click(t, find.text('الفوترة'));
        if (m != 'FA') await click(t, find.text('المهام'));
        await click(
          t,
          find.text(
            m == 'AP'
                ? 'إنشاء قيد سداد'
                : 'إنشاء قيد ${categories[m]!.values.first}',
          ),
        );
        expect(find.text('فتح فترة'), findsNothing);
        expect(find.text('حالة الفترة في $m'), findsOneWidget);
        expect(
          t
                  .widget<OutlinedButton>(
                    find.widgetWithText(OutlinedButton, 'ترحيل نهائي'),
                  )
                  .onPressed !=
              null,
          m == 'AP',
        );
        await click(t, find.text('رجوع'));
        if (m == 'AP' || m == 'AR' || m == 'CM')
          await click(t, find.text('رجوع'));
        expect(find.byKey(ValueKey('finance-$m')), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('GL register checks the journal source even with GL open', (
    t,
  ) async {
    await launch(
      t,
      periods: [
        {
          'module': 'GL',
          'month': '2026-01',
          'opened_at': '2026-01-01T00:00:00Z',
        },
      ],
    );
    await click(t, find.text('GL'));
    await click(t, find.textContaining('مراجعة قيود الدفاتر'));
    await click(t, find.textContaining('INV1').first);
    expect(find.text('حالة الفترة في AR'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'ترحيل نهائي'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('فتح فترة'), findsNothing);
  });
  testWidgets('manager can check periods in large type without opening them', (
    t,
  ) async {
    await launch(t, width: 360, scale: 2, admin: false);
    await t.scrollUntilVisible(
      find.text('الفترات المحاسبية'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await click(t, find.text('الفترات المحاسبية'));
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('period-CM')),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await click(t, find.byKey(const ValueKey('period-CM')));
    expect(find.text('فتح فترة'), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final lang in ['en', 'ar']) {
    testWidgets('AR identifies and finds project drafts in $lang', (t) async {
      appLanguage.value = lang;
      addTearDown(() => appLanguage.value = 'ar');
      final source = bi('Project Module', 'وحدة المشاريع');
      final account = ['01', '01', '100001', '010', '0000', '00', '00'];
      final docs = <Data>[
        for (final id in [11, 12])
          {
            'id': id,
            'customer_id': 1,
            'kind': 'invoice',
            'body': {
              'number': 'INV-$id',
              'description': 'Installation',
              'day': '2026-12-18',
              'due': '2027-01-17',
              'site': 'HQ',
              'amount': '100000000',
              'account': account,
            },
            if (id == 11)
              'project_origin': {
                'project_code': 'P1',
                'project_name': 'AgroNova',
                'contract': 'INSTALL-1700',
                'line_code': '01',
                'line_name': 'Installation',
              },
            'remaining': '0',
            'deferred': '0',
            'applications': [],
          },
      ];
      await launch(
        t,
        width: 1500,
        arRequest: (action, data) async {
          if (action == 'ar_documents') return docs;
          if (action == 'ar_customers') {
            return <Data>[
              {
                'id': 1,
                'profile': {
                  'name': 'Client',
                  'unit': 'BU1',
                  'code': 'C1',
                  'limit': '0',
                  'account': account,
                },
              },
            ];
          }
          throw StateError(action);
        },
      );
      await click(t, find.text('AR'));
      await click(t, find.text(bi('Billing', 'الفوترة')));
      await click(t, find.byKey(const ValueKey('ar-bucket-incomplete')));
      expect(find.text(source), findsOneWidget);
      expect(find.text(bi('Manual', 'يدوي')), findsOneWidget);
      for (final term in [source, 'INSTALL-1700']) {
        await t.enterText(
          find.widgetWithText(
            TextFormField,
            bi('Number, customer or project', 'الرقم أو العميل أو المشروع'),
          ),
          term,
        );
        await t.pumpAndSettle();
        expect(find.text('INV-11'), findsOneWidget);
        expect(find.text('INV-12'), findsNothing);
      }
      await click(t, find.text('INV-11'));
      expect(find.text('INSTALL-1700'), findsOneWidget);
      expect(find.text('P1 · AgroNova'), findsOneWidget);
      expect(find.text('01 · Installation'), findsOneWidget);
      expect(find.text(source), findsOneWidget);
      expect(
        find.textContaining(bi('Complete this draft', 'أكمل هذه المسودة')),
        findsOneWidget,
      );
      expect(find.text(ui('تعديل المسودة')), findsNothing);
      expect(find.text(ui('إكمال المعاملة')), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('INV-11'), findsOneWidget);
      expect(find.text('INV-12'), findsNothing);
      expect(find.text(ui('إنشاء فاتورة عميل')), findsNothing);
      await click(t, find.byKey(const ValueKey('finance-tasks')));
      expect(find.text(ui('إنشاء فاتورة عميل')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(ui('إنشاء فاتورة عميل')), findsNothing);
      expect(find.text('INV-11'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  group('AR invoice review', () {
    Data application(String number, String amount, {bool reversed = false}) => {
      'number': number,
      'amount': amount,
      'reversed': reversed,
      'date': '2026-01-12T11:00:00Z',
    };
    Data item(
      int id,
      String kind,
      String number,
      String amount, {
      int? parent,
      String state = 'final',
      String remaining = '0',
    }) => {
      'id': id,
      'kind': kind,
      'customer_id': 1,
      'parent_id': parent,
      'journal_id': id + 100,
      'journal_status': state,
      'remaining': remaining,
      'applications': [],
      'deferred': '0',
      'reversed': false,
      'body': {
        'day': '2026-01-10',
        'number': number,
        'amount': amount,
        'description': 'Install equipment',
        'due': '2026-02-09',
        'site': 'Main',
        'account': ['01', '01', '400000', '010', '0000', '00', '00'],
      },
    };
    final customer = <String, dynamic>{
      'id': 1,
      'profile': {
        'code': 'C01',
        'name': 'Client',
        'unit': 'BU1',
        'terms': 30,
        'limit': '0',
        'account': ['01', '01', '100000', '010', '0000', '00', '00'],
      },
    };
    final actions = find.byKey(const ValueKey('ar-invoice-actions'));
    Future<void> open(
      WidgetTester t,
      List<Data> docs, {
      List<Data>? extra,
      List<Data>? events,
      bool admin = true,
      double scale = 1,
      String lang = 'en',
      List<String>? calls,
    }) async {
      appLanguage.value = lang;
      addTearDown(() => appLanguage.value = 'ar');
      await launch(
        t,
        admin: admin,
        scale: scale,
        calls: calls,
        projectEvents: events,
        arRequest: (a, d) async => switch (a) {
          'ar_documents' => docs,
          'ar_customers' => [customer],
          _ => throw StateError(a),
        },
        history: [
          for (final row in docs)
            if (row['journal_id'] != null)
              journal(row['journal_status'])
                ..['id'] = row['journal_id']
                ..['document']['kind'] = row['kind']
                ..['document']['ar_document_id'] = row['id']
                ..['document']['lines'][0]['dr'] = row['body']['amount']
                ..['document']['lines'][1]['cr'] = row['body']['amount'],
          ...?extra,
        ],
      );
      await click(t, find.byKey(const ValueKey('finance-AR')));
      await click(t, find.text(bi('Billing', 'الفوترة')));
      await click(t, find.text('INV-01'));
      expect(
        find.text(bi('General Information', 'المعلومات العامة')),
        findsOneWidget,
      );
      expect(find.text(bi('Customers', 'العملاء')), findsOneWidget);
      expect(find.text(bi('Lines', 'البنود')), findsOneWidget);
    }

    Future<void> close(WidgetTester t) async {
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(t.widget<FilledButton>(actions).focusNode!.hasFocus, isTrue);
    }

    testWidgets(
      'shows only linked journals, application shares and independent balances',
      (t) async {
        final inv =
            item(1, 'invoice', 'INV-01', '10000000', remaining: '9987500')
              ..['deferred'] = '5000000'
              ..['body']['deferred'] = [
                '01',
                '01',
                '210100',
                '010',
                '0000',
                '00',
                '00',
              ]
              ..['body']['condition'] = 'Acceptance'
              ..['applications'] = [
                application('RC-1', '2000'),
                application('RC-1', '10000'),
                application('CR-1', '500'),
                application('RC-2', '90000', reversed: true),
              ];
        final docs = [
          inv,
          item(2, 'receipt', 'RC-1', '15000', remaining: '3000'),
          item(3, 'credit', 'CR-1', '500'),
          item(4, 'receipt', 'RC-2', '90000')..['reversed'] = true,
          item(5, 'reversal', 'RV-1', '90000', parent: 4),
          item(6, 'recognition', 'REL-1', '4000000', parent: 1),
          item(7, 'recognition', 'REL-2', '1000000', parent: 1, state: 'draft'),
          item(8, 'recognition', 'REL-OTHER', '4000', parent: 21),
          item(9, 'receipt', 'RC-10', '7000', remaining: '7000'),
          item(10, 'reversal', 'RV-OTHER', '300', parent: 9),
        ];
        final calls = <String>[];
        await open(t, docs, admin: false, calls: calls);
        expect(find.text(ui('إثبات الإيراد')), findsNothing);
        expect(calls, isNot(contains('list')));
        await click(t, actions);
        await click(t, find.text('View Accounting'));
        expect(find.text('Journal ID'), findsNWidgets(7));
        expect(find.textContaining('REL-OTHER'), findsNothing);
        expect(find.textContaining('RV-OTHER'), findsNothing);
        expect(find.textContaining('RC-10'), findsNothing);
        expect(find.textContaining('RV-1'), findsOneWidget);
        expect(find.textContaining('REL-2'), findsOneWidget);
        expect(find.text('120.00'), findsOneWidget);
        expect(find.text('150.00'), findsNWidgets(2));
        expect(find.text('Draft in AR'), findsOneWidget);
        await close(t);
        await click(t, actions);
        await click(t, find.text('View Balance Details'));
        expect(find.text('120.00'), findsOneWidget);
        expect(find.text('5.00'), findsNWidgets(2));
        expect(find.text('99,875.00'), findsOneWidget);
        expect(find.text('99,775.00 EGP Debit'), findsOneWidget);
        expect(find.text('60,000.00'), findsOneWidget);
        expect(find.text('40,000.00'), findsNWidgets(2));
        expect(find.text('50,000.00'), findsNWidgets(3));
        await close(t);
        expect(calls.where((a) => a.startsWith('ar_')), [
          'ar_documents',
          'ar_customers',
        ]);
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'matches project GL adjustments by approved event and both journal IDs',
      (t) async {
        final inv = item(1, 'invoice', 'INV-01', '100000', remaining: '100000')
          ..['project_origin'] = {
            'project_name': 'AgroNova',
            'project_code': 'P1',
            'line_code': '01',
            'line_name': 'Installation',
            'contract': 'INSTALL-1700',
          };
        await open(
          t,
          [inv],
          events: [
            for (final i in [1, 2])
              {
                'stage': 'approved',
                'id': 'event-$i',
                'result': {
                  'journal': 100 + i,
                  'document': 1,
                  'adjustment': 200 + i,
                },
              },
          ],
          extra: [
            for (final i in [1, 2])
              journal('final')
                ..['id'] = 200 + i
                ..['document']['source'] = 'GL'
                ..['document']['ref'] = 'PPM/event-$i',
          ],
        );
        await click(t, actions);
        await click(t, find.text('View Accounting'));
        expect(find.textContaining('Project GL adjustment'), findsOneWidget);
        expect(find.text('201'), findsOneWidget);
        expect(find.text('202'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
    for (final lang in ['ar', 'en']) {
      testWidgets(
        'draft without journals, refresh and keyboard at 200% on phone in $lang',
        (t) async {
          final inv = item(1, 'invoice', 'INV-01', '100000')
            ..['journal_id'] = null
            ..['journal_status'] = null;
          final docs = [inv];
          await open(t, docs, lang: lang, scale: 2);
          t.view.physicalSize = const Size(320, 820);
          await t.pumpAndSettle();
          expect(t.getTopRight(actions).dx, greaterThan(290));
          await click(t, actions);
          await click(
            t,
            find.text(bi('View Accounting', 'عرض القيود المحاسبية')),
          );
          expect(
            find.textContaining(bi('It has no journal', 'لم يُنشأ لها قيد')),
            findsOneWidget,
          );
          await close(t);
          docs[0] = item(1, 'invoice', 'INV-01', '100000', remaining: '99000');
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
          await t.pumpAndSettle();
          await click(t, find.text(bi('Refresh invoice', 'تحديث الفاتورة')));
          expect(find.text('990.00 EGP'), findsOneWidget);
          await click(t, actions);
          await click(
            t,
            find.text(bi('View Balance Details', 'عرض تفاصيل الأرصدة')),
          );
          expect(find.text('990.00'), findsOneWidget);
          await close(t);
          expect(t.takeException(), isNull);
        },
      );
    }
  });

  testWidgets('AR customer entry, billing, completion and linked review', (
    t,
  ) async {
    final clients = <Data>[], docs = <Data>[];
    Future<dynamic> request(String action, Data data) async {
      switch (action) {
        case 'ar_customers':
          return clients;
        case 'ar_documents':
          return docs;
        case 'ar_customer_save':
          clients.add({'id': 1, 'version': 1, 'profile': data['body']});
          return clients.single;
        case 'ar_save':
          docs.add({
            'id': 11,
            'customer_id': data['customer_id'],
            'kind': 'invoice',
            'body': data['body'],
            'version': 1,
            'remaining': '0',
            'deferred': '0',
            'applications': [],
          });
          return docs.single;
        case 'ar_complete':
          docs.single.addAll({
            'version': 2,
            'remaining': '12050',
            'journal_id': 1,
            'journal_status': 'draft',
          });
          return docs.single;
      }
      throw StateError(action);
    }

    await launch(
      t,
      arRequest: request,
      history: [journal('draft')..['document']['ar_document_id'] = 11],
    );
    Future<void> tap(String s) => click(t, find.text(s));
    Future<void> fill(String s, String v) async {
      final f = find.byKey(ValueKey(s));
      await t.ensureVisible(f);
      await t.enterText(f, v);
      await t.pumpAndSettle();
    }

    Future<void> account(String label, String code) async {
      await tap(label);
      await tap('إدخال الحساب كاملاً');
      await fill('full-account', '01-01-$code-010-0000-00-00');
      await click(t, find.widgetWithText(FilledButton, 'موافق'));
    }

    await tap('AR');
    await tap('الفوترة');
    await tap('إضافة أول عميل');
    await fill('رمز العميل', 'C01');
    await fill('اسم العميل', 'مزرعة النيل');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('تجاهل التغييرات؟'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('مزرعة النيل'), findsOneWidget);
    await account('حساب الذمم المدينة', '100000');
    await tap('حفظ العميل');
    expect(clients.single['profile']['code'], 'C01');
    await tap('إنشاء فاتورة عميل');
    await fill('رقم المعاملة', 'INV1');
    await fill('المبلغ (EGP)', '١٢٠٫٥٠');
    await fill('البيان', 'بيع معدات');
    await account('حساب الإيراد', '400000');
    await tap('حفظ مسودة المعاملة');
    expect(docs.single['body']['amount'], '12050');
    expect(docs.single['body']['account'][2], '400000');
    await tap('إكمال المعاملة');
    await tap('تأكيد الإكمال');
    await tap('عرض القيد المرتبط');
    expect(find.text('قيد مرتبط بمعاملة عميل مكتملة'), findsOneWidget);
    expect(find.text('تعديل المسودة'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ar-invoice-actions')), findsOneWidget);
    expect(find.text('INV1'), findsOneWidget);
    await tap('رجوع');
    expect(find.byKey(const ValueKey('finance-tasks')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'AR receipts, partial allocation, revenue release and posting use AR scope',
    (t) async {
      final clients = <Data>[
        {
          'id': 1,
          'version': 1,
          'profile': {
            'unit': 'BU1',
            'name': 'Customer',
            'code': 'C1',
            'active': true,
            'limit': '0',
            'terms': 30,
            'sites': [
              {'name': 'Main'},
            ],
          },
        },
      ];
      Data item(String kind, String num, String amount) => {
        'id': kind == 'invoice' ? 1 : 2,
        'customer_id': 1,
        'version': 1,
        'kind': kind,
        'remaining': amount,
        'applications': [],
        'deferred': kind == 'invoice' ? '700' : '0',
        'journal_id': 4,
        'journal_status': 'draft',
        'reversed': false,
        'body': {
          'amount': amount,
          'day': '2026-01-01',
          'due': '2026-02-01',
          'site': 'Main',
          'number': num,
          'description': 'sale',
          'batch': 'B1',
          'method': 'cash',
          if (kind == 'invoice') ...{
            'deferred': ['01'],
            'condition': 'Delivered',
          },
        },
      };
      final docs = [
        item('invoice', 'INV1', '900'),
        item('receipt', 'R100', '1100'),
      ];
      Data? applied, release, preview;
      Future<dynamic> request(String action, Data d) async {
        if (action == 'ar_customers') return clients;
        if (action == 'ar_documents') return docs;
        if (action == 'ar_apply') {
          applied = d;
          return {'id': 2};
        }
        if (action == 'ar_recognize') {
          release = d;
          return {'id': 1};
        }
        if (action == 'ar_gl_preview') {
          preview = d['parameters'];
          return {
            'count': 0,
            'blocked': 0,
            'rows': [],
            'amount': '0',
            'expected': [],
          };
        }
        throw StateError(action);
      }

      await launch(t, arRequest: request);
      Future<void> tap(String s) => click(t, find.text(s).first);
      await tap('AR');
      await tap('المتحصلات');
      await click(t, find.byKey(const ValueKey('ar-bucket-batches')));
      await tap('B1');
      await tap('R100');
      await tap('تطبيق على فاتورة');
      await tap('الفاتورة والرصيد المتبقي');
      await click(t, find.textContaining('INV1').last);
      await click(t, find.widgetWithText(FilledButton, 'تطبيق على فاتورة'));
      await tap('تأكيد');
      expect(applied?['amount'], '900');
      expect(applied?['target'], 1);
      await tap('رجوع');
      await tap('المهام');
      await tap('إدارة الإيرادات');
      await tap('INV1');
      await tap('إثبات الإيراد');
      await t.enterText(
        find.byKey(const ValueKey('رقم المعاملة الجديدة')),
        'REL1',
      );
      await t.enterText(
        find.byKey(const ValueKey('بيان تحقق الشرط')),
        'Accepted',
      );
      await click(t, find.widgetWithText(FilledButton, 'إثبات الإيراد'));
      await tap('تأكيد');
      expect(release?['body']['amount'], '700');
      await tap('رجوع');
      await tap('المهام');
      await tap('الترحيل إلى دفتر الأستاذ العام');
      await tap('معاينة القيود');
      expect(preview?['source'], 'AR');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Home resets an embedded Billing view and checks unfinished changes',
    (t) async {
      final home = GlobalKey<FinanceHomeState>();
      await launch(t, companyHome: true, homeKey: home);
      await click(t, find.text('AR'));
      await click(t, find.text('الفوترة'));
      await click(t, find.text('إضافة أول عميل'));
      await t.enterText(
        find.byKey(const ValueKey('اسم العميل')),
        'عميل تجريبي',
      );
      await t.pumpAndSettle();
      final cancel = home.currentState!.returnHome();
      await t.pumpAndSettle();
      await click(t, find.text('إلغاء').last);
      expect(await cancel, isFalse);
      expect(find.text('عميل تجريبي'), findsOneWidget);
      final go = home.currentState!.returnHome();
      await t.pumpAndSettle();
      await click(t, find.text('العودة إلى الرئيسية'));
      expect(await go, isTrue);
      expect(find.byKey(const Key('finance-AR')), findsOneWidget);
      await click(t, find.text('الفوترة'));
      expect(await home.currentState!.returnHome(), isTrue);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('finance-AR')), findsOneWidget);
    },
  );

  testWidgets('AR narrow large text, customer form and task navigation', (
    t,
  ) async {
    await launch(t, width: 360, scale: 2, admin: false);
    await click(t, find.byKey(const ValueKey('finance-AR')));
    await click(t, find.text('الفوترة'));
    await click(t, find.text('المهام'));
    await click(t, find.text('إنشاء عميل'));
    expect(find.text('حفظ العميل'), findsOneWidget);
    await click(t, find.text('إلغاء'));
    await click(t, find.text('رجوع'));
    expect(find.text('AR'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'AP supplier, sites, tax and invoice review through explicit approval',
    (t) async {
      final vendors = <Data>[], bills = <Data>[], calls = <String>[];
      Future<dynamic> request(String action, Data d) async {
        switch (action) {
          case 'ap_suppliers':
            return vendors;
          case 'ap_invoices':
            return bills;
          case 'ap_supplier_save':
            vendors.add({'id': 'v1', 'version': 1, 'profile': d['body']});
            return vendors.single;
          case 'ap_invoice_save':
            final b = d['body'];
            if (bills.isNotEmpty) {
              expect(d['id'], bills.single['id']);
              expect(d['version'], bills.single['version']);
              bills.single.addAll({'body': b, 'version': d['version'] + 1});
              return bills.single;
            }
            bills.add({
              'id': 1,
              'version': 1,
              'body': b,
              'supplier_id': d['supplier_id'],
              'supplier_version': d['supplier_version'],
              'created_at': DateTime.now().toIso8601String(),
              'state': 'draft',
              'accounting': {
                'party': 'Farm',
                'ref': 'AP-V01/A01',
                'lines': [
                  {
                    'codes': b['lines'][0]['codes'],
                    'dr': '1101',
                    'cr': '0',
                    'note': '',
                  },
                  {
                    'codes': ['01', '01', '210101', '010', '0000', '00', '00'],
                    'dr': '0',
                    'cr': '1101',
                    'note': '',
                  },
                ],
              },
            });
            return bills.single;
          case 'ap_submit':
            bills.single.addAll({'state': 'submitted', 'version': 2});
            return bills.single;
          case 'ap_approve':
            bills.single.addAll({
              'state': 'approved',
              'version': 3,
              'journal_id': 42,
              'journal_status': 'draft',
            });
            return bills.single;
        }
        throw StateError(action);
      }

      final linked = journal('draft')..['id'] = 42;
      linked['document'].addAll({
        'source': 'AP',
        'kind': 'bill',
        'ref': 'AP-V01/A01',
        'ap_invoice_id': 1,
        'ap_number': 'A01',
        'ap_site': 'Main',
      });
      await launch(
        t,
        apRequest: request,
        calls: calls,
        history: [linked],
        width: 1043,
      );
      Future<void> fill(String label, String value) async {
        final field = find.byKey(ValueKey(label));
        await t.ensureVisible(field);
        await t.enterText(field, value);
        await t.pumpAndSettle();
      }

      await click(t, find.text('AP'));
      await click(t, find.text('الموردون ومواقعهم'));
      await click(t, find.text('المهام'));
      await click(t, find.text('إنشاء مورد'));
      await fill('رمز المورد', 'V01');
      await fill('اسم المورد', 'Farm');
      await fill('اسم الموقع', 'Main');
      await click(t, find.text('حساب الالتزام'));
      expect(find.textContaining('100000'), findsNothing);
      await click(t, find.textContaining('210101'));
      await click(t, find.text('حفظ المورد'));
      expect(vendors.single['profile']['terms'], 30);
      expect(find.text('V01'), findsOneWidget);
      await click(t, find.text('المهام'));
      await click(t, find.text('إنشاء فاتورة'));
      await fill('رقم الفاتورة', 'A01');
      await fill('وصف الفاتورة', 'Goods');
      await fill('الإجمالي شامل الضريبة (EGP)', '11');
      await click(t, find.text('اختيار الحساب'));
      await click(t, find.byKey(const ValueKey('segment-2')));
      expect(find.textContaining('110000'), findsNothing);
      await click(t, find.textContaining('100000').last);
      await click(t, find.text('موافق'));
      await fill('المبلغ قبل الضريبة', '١٠٫٠١');
      await fill('ضريبة %', '10');
      await click(t, find.text('حساب الضريبة'));
      await click(t, find.textContaining('100000').last);
      await click(t, find.byKey(const Key('ap-save')));
      expect(bills, isEmpty);
      expect(find.textContaining('لا يطابق'), findsOneWidget);
      await fill('الإجمالي شامل الضريبة (EGP)', '11.01');
      await click(t, find.byKey(const Key('ap-save')));
      expect(bills.single['version'], 1);
      await fill('وصف الفاتورة', 'Goods revised');
      await click(t, find.text('حفظ وإغلاق'));
      expect(bills.single['version'], 2);
      expect(bills.single['body']['description'], 'Goods revised');
      expect(find.byKey(const Key('ap-save')), findsNothing);
      await click(t, find.text('A01'));
      await click(t, find.text('تعديل الفاتورة'));
      await click(t, find.byKey(const Key('ap-invoice-actions')));
      await click(t, find.text('حفظ ومراجعة'));
      expect(bills.single['body']['total'], '1101');
      expect(bills.single['body']['site'], 'Main');
      expect(bills.single['body']['lines'][0]['rate'], 1000);
      await click(t, find.byKey(const Key('ap-invoice-actions')));
      await click(t, find.text('معاينة القيد'));
      expect(find.text('معاينة القيد'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await click(t, find.text('إرسال للاعتماد'));
      await click(t, find.text('تأكيد'));
      await click(t, find.text('اعتماد الفاتورة'));
      await click(t, find.text('إلغاء'));
      expect(calls, isNot(contains('ap_approve')));
      await click(t, find.text('اعتماد الفاتورة'));
      await click(t, find.text('تأكيد'));
      expect(find.textContaining('قيد 42'), findsOneWidget);
      expect(find.text('تعديل الفاتورة'), findsNothing);
      expect(calls, isNot(contains('post')));
      await click(t, find.byTooltip('رجوع'));
      await click(t, find.text('مرحّلة'));
      expect(find.text('A01'), findsNothing);
      await click(t, find.text('معتمدة'));
      expect(find.text('A01'), findsOneWidget);
      await click(t, find.text('المهام'));
      await click(t, find.text('نظرة عامة على المدفوعات'));
      expect(find.text('A01'), findsOneWidget);
      expect(find.text('قيود السداد'), findsOneWidget);
      await click(t, find.text('A01'));
      await click(t, find.text('فتح القيد المرتبط'));
      expect(find.text('قيد مرتبط بفاتورة معتمدة'), findsOneWidget);
      expect(find.text('تعديل المسودة'), findsNothing);
      expect(find.text('فتح فترة'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('AP large text on mobile, supplier form and payment accordions', (
    t,
  ) async {
    await launch(t, width: 360, scale: 2, admin: false);
    await click(t, find.text('AP'));
    await click(t, find.text('الفواتير'));
    await click(t, find.text('فاتورة جديدة'));
    expect(find.text('بيانات الفاتورة'), findsOneWidget);
    expect(
      t.widget<IconButton>(find.byKey(const Key('ap-save'))).onPressed,
      isNull,
    );
    await click(t, find.text('إنشاء مورد'));
    await click(t, find.text('إضافة موقع'));
    expect(find.byKey(const ValueKey('اسم الموقع')), findsNWidgets(2));
    await click(t, find.text('إلغاء'));
    await click(t, find.text('المهام'));
    await click(t, find.text('نظرة عامة على المدفوعات'));
    await click(t, find.text('قيود السداد'));
    expect(find.text('فتح فترة'), findsNothing);
    expect(t.takeException(), isNull);
  });
  for (final hasJournals in [true, false]) {
    testWidgets(
      'Segment removal follows journal history $hasJournals; disabling remains available',
      (t) async {
        await launch(t, hasJournals: hasJournals);
        await click(t, find.text('GL'));
        await click(t, find.text('الهيكل المالي واستيراد Excel'));
        await click(t, find.text('قيم المقاطع'));
        expect(find.text('إزالة'), hasJournals ? findsNothing : findsWidgets);
        await click(t, find.text('تعطيل').first);
        expect(find.text('معطّل'), findsOneWidget);
        await click(t, find.text('إعادة تفعيل'));
        expect(find.text('معطّل'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  test('GL batch and request are searchable and exported', () {
    final row = journal('draft')
      ..addAll({'gl_batch': 'Batch-AP1', 'gl_request_id': 72155});
    expect(filterJournals([row], search: 'batch-ap1'), hasLength(1));
    expect(filterJournals([row], search: '72155'), hasLength(1));
    final csv = utf8.decode(journalCsv([row], fixture));
    expect(csv, contains('"GL Batch","GL Request"'));
    expect(csv, contains('"Batch-AP1","72155"'));
  });

  for (final mode in ['draft', 'final', 'report']) {
    testWidgets('AP bulk $mode previews the selection before confirmation', (
      t,
    ) async {
      final submits = <Data>[];
      Data? preview, saved;
      final expected = [
        [41, 1, null, ''],
        [42, 3, null, ''],
      ];
      Future<dynamic> request(String action, Data d) async {
        final data = {
          'count': 2,
          'blocked': 0,
          'amount': '3500',
          'rows': <Data>[
            for (final ref in ['AB-41', 'AB-42'])
              {
                'ref': ref,
                'kind': 'bill',
                'day': '2026-11-01',
                'unit': 'BU1',
                'amount': '1750',
                'issue': '',
              },
          ],
        };
        switch (action) {
          case 'ap_gl_preview':
            preview = d['parameters'];
            return {...data, 'expected': expected};
          case 'ap_gl_submit':
            submits.add(d);
            saved = {
              ...data,
              'parameters': d['parameters'],
              'batch': mode == 'report' ? '' : 'BATCH-Z',
              'request_id': 73,
            };
            return saved;
          case 'ap_gl_history':
            return <Data>[
              {
                'id': 73,
                'created_at': '2026-11-01',
                'batch': saved!['batch'],
                'count': 2,
                'mode': preview!['mode'],
                'transfer': preview!['transfer'],
              },
            ];
          case 'ap_gl_report':
            return saved;
          default:
            return <Data>[];
        }
      }

      await launch(t, apRequest: request);
      await click(t, find.text('AP'));
      expect(find.text('إنشاء قيد فاتورة مورد'), findsNothing);
      await click(t, find.text('الترحيل إلى دفتر الأستاذ العام'));
      expect(find.text('Post to General Ledger'), findsOneWidget);
      if (mode == 'final') {
        await click(t, find.byKey(const ValueKey(('وضع المحاسبة', 'draft'))));
        await click(t, find.text('نهائي').last);
      }
      if (mode == 'report') {
        await click(
          t,
          find.byKey(const ValueKey(('نقل إلى الأستاذ العام', 'yes'))),
        );
        await click(t, find.text('لا').last);
      }
      await click(t, find.text('معاينة القيود'));
      expect(preview!['source'], 'AP');
      expect(preview!['transfer'], mode != 'report');
      expect(preview!['post'], mode == 'final');
      expect(preview!['mode'], mode == 'final' ? 'final' : 'draft');
      await click(t, find.text('عرض التفاصيل'));
      expect(find.text('AB-41'), findsOneWidget);
      await click(t, find.text('تقديم الطلب'));
      await click(t, find.text('إلغاء').last);
      expect(submits, isEmpty);
      await click(t, find.text('تقديم الطلب'));
      await click(
        t,
        find.text(mode == 'final' ? 'ترحيل نهائي' : 'تأكيد الطلب'),
      );
      expect(submits.single, {'parameters': preview, 'expected': expected});
      expect(find.text('تقرير الطلب رقم 73'), findsOneWidget);
      await click(t, find.text('سجل الطلبات'));
      await click(t, find.textContaining('طلب 73'));
      expect(find.text('تقرير الطلب رقم 73'), findsOneWidget);
      expect(submits, hasLength(1));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('AP mobile manager can review blocked drafts without posting', (
    t,
  ) async {
    final calls = <String>[];
    await launch(
      t,
      width: 360,
      scale: 2,
      admin: false,
      calls: calls,
      apRequest: (action, d) async {
        if (action == 'ap_gl_preview') {
          return {
            'count': 1,
            'blocked': 1,
            'amount': '77',
            'expected': [],
            'rows': <Data>[
              {
                'ref': 'BLOCK-1',
                'kind': 'payment',
                'day': '2026-11-01',
                'unit': 'BU1',
                'amount': '77',
                'issue': 'disabled_segment',
              },
            ],
          };
        }
        return <Data>[];
      },
    );
    await click(t, find.text('AP'));
    await click(t, find.text('الترحيل إلى دفتر الأستاذ العام'));
    expect(find.text('نهائي'), findsNothing);
    await click(t, find.text('معاينة القيود'));
    expect(find.text('BLOCK-1'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'تقديم الطلب'),
          )
          .onPressed,
      isNull,
    );
    await click(t, find.text('تعديل المعايير'));
    await click(t, find.text('إلغاء'));
    expect(calls, isNot(contains('ap_gl_submit')));
    expect(t.takeException(), isNull);
  });

  testWidgets('trial balance drills from parent to detail and back', (t) async {
    await launch(t);
    await click(t, find.text('GL'));
    await click(t, find.text('ميزان المراجعة'));
    await click(t, find.text('الحساب الكامل').last);
    await click(t, find.text('الحساب الطبيعي').last);
    expect(find.text('Assets'), findsOneWidget);
    expect(find.text('Cash'), findsNothing);
    await click(t, find.text('عرض التفاصيل'));
    expect(find.text('Current assets'), findsOneWidget);
    await click(t, find.text('عرض التفاصيل'));
    expect(find.text('Cash'), findsOneWidget);
    await click(t, find.text('العودة للمستوى الأعلى'));
    expect(find.text('Current assets'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'manager mobile access excludes final posting and supports picker return',
    (t) async {
      await launch(t, admin: false, width: 360, scale: 1.3);
      await click(t, find.text('AP'));
      await click(t, find.text('المدفوعات'));
      await click(t, find.text('المهام'));
      expect(find.text('إنشاء قيد فاتورة مورد'), findsNothing);
      await click(t, find.text('إنشاء قيد سداد'));
      expect(find.text('ترحيل نهائي'), findsNothing);
      await click(t, find.text('الحساب الطبيعي').first);
      expect(find.textContaining('110000'), findsNothing);
      expect(find.textContaining('900000'), findsNothing);
      await click(t, find.textContaining('100000').first);
      expect(find.textContaining('100000'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );
}
