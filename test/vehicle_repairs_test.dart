import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/repairs.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'finance_test.dart' show fixture;

const from = '2026-01-01', to = '2026-01-31';
Data report(int id, int asset) => {
  'id': id,
  'vehicle': 'V$asset',
  'asset_id': asset,
  'reported': from,
  'employee': 'Driver',
  'unit': 'BU1',
  'description': 'Repair engine',
  'odometer': 1250,
  'maintenance': 'unscheduled',
  'fault': 'engine',
  'status': 'open',
  'version': 1,
};
Data job(int id, int repair) => {
  'id': id,
  'repair_id': repair,
  'can_bill': true,
  'route': 'direct',
  'cost_type': 'labor',
  'supplier_id': 's',
  'ref': 'JOB$id',
  'description': 'Replace belt',
  'invoice_number': 'VND$id',
  'invoice_date': to,
  'filename': 'doc.pdf',
  'amount': '400000',
};
Data move(
  int id,
  int amount, {
  String source = 'invoice',
  String status = 'final',
}) => {
  'request_id': id,
  'net': '$amount',
  'day': to,
  'source': source,
  'status': status,
};
Data snapshot() => {
  'repairs': [report(1, 2)],
  'requests': [job(1, 1)],
};

void main() {
  test(
    'Receipt matches once, filters by supplier, preserves own draft and excludes another unit',
    () {
      final b = RepairBook({
        ...snapshot(),
        'requests': [
          {...job(1, 1), 'route': 'procurement'},
        ],
        'movements': [
          {
            ...move(1, 400000, source: 'receipt'),
            'receipt_id': 3,
            'remaining': '50000',
          },
          {
            ...move(1, 350000, source: 'settlement'),
            'receipt_id': 3,
            'invoice_id': 5,
          },
          {
            ...move(1, 1000, source: 'receipt', status: 'draft'),
            'receipt_id': 4,
            'remaining': '1000',
          },
        ],
      });
      final v = b.analyze(from, to).single;
      expect(v.total, BigInt.from(400000));
      expect(v.pending, BigInt.from(1000));
      expect(v.rate, isNull);
      expect(b.candidates('s', 'BU1').single['remaining'], '50000');
      expect(
        b.candidates('s', 'BU1', invoice: 5).single['remaining'],
        '400000',
      );
      expect(b.candidates('s', 'wrong'), isEmpty);
      expect(b.candidates('other', 'BU1'), isEmpty);
      expect(b.analyze(from, to, filters: {'supplier': 'other'}), isEmpty);
    },
  );
  test(
    'Direct charges count one incident, net linked credits by day and reserve once',
    () {
      final b = RepairBook({
        ...snapshot(),
        'requests': [
          {...job(1, 1), 'linked': 1, 'cost_type': 'parts'},
          {...job(2, 1), 'linked': 2},
          job(3, 1),
        ],
        'movements': [
          move(1, 300000),
          move(2, 100000),
          {...move(1, -50000, source: 'credit'), 'day': '2026-02-01'},
        ],
      });
      final v = b.analyze(from, to).single;
      expect(v.count, 1);
      expect(v.unscheduled, BigInt.from(400000));
      expect(v.pending, BigInt.from(400000));
      expect(b.candidates('s', 'BU1').single['tag']['requestId'], 3);
      final late = b.analyze('2026-02-01', '2026-02-28').single;
      expect(late.count, 0);
      expect(late.total, BigInt.from(-50000));
    },
  );
  test(
    'Overlaps, repeats, rental, threshold and peer group with a zero-cost peer',
    () {
      final b = RepairBook({
        'repairs': [
          {...report(1, 2), 'stopped': from, 'ready': '2026-01-05'},
          {...report(2, 2), 'stopped': '2026-01-03', 'ready': '2026-01-06'},
          report(3, 3),
          {...report(4, 2), 'maintenance': 'scheduled'},
        ],
        'requests': [
          for (final i in [1, 3, 4]) {...job(i, i), 'linked': i},
          for (final i in [5, 6])
            {
              ...job(i, 1),
              'linked': i,
              'cost_type': 'rental',
              'rental_start': '2026-01-02',
              'rental_end': '2026-01-07',
            },
        ],
        'movements': [
          move(1, 400000),
          move(3, 200000),
          move(4, 50000),
          move(5, 25000),
          move(6, 15000),
        ],
        'peers': [
          for (final i in [2, 3, 4, 5])
            {
              'asset_id': i,
              'vehicle': 'V$i',
              'model': 'Truck',
              'model_year': 2023,
              'usage': i == 5 ? 'city' : 'farm',
              'threshold': 350000,
            },
        ],
        'readings': [
          for (final i in [2, 3, 4, 5]) ...[
            {'asset_id': i, 'day': from, 'km': 0},
            {'asset_id': i, 'day': to, 'km': 1000},
          ],
        ],
      });
      final v = b.analyze(from, to, filters: {'asset': '2'}).single;
      expect(v.count, 3);
      expect(v.repeats, 1);
      expect(v.total, BigInt.from(490000));
      expect(v.days(v.down), 5);
      expect(v.days(v.rented), 6);
      expect(v.lateRental, isTrue);
      expect(v.overLimit, isTrue);
      expect(v.rate, 400000);
      expect(v.average, 100000);
      expect(v.variance, 300);
      expect(
        b.analyze(from, to, filters: {'asset': '5'}).single.variance,
        isNull,
      );
      expect(
        b.analyze(from, to, filters: {'maintenance': 'scheduled'}).single.total,
        BigInt.from(50000),
      );
      expect(() => b.analyze(to, from), throwsFormatException);
    },
  );
  test(
    'Same reading, missing readings and zero comparison do not produce a variance',
    () {
      final b = RepairBook({
        ...snapshot(),
        'readings': [
          for (final d in [from, to]) {'asset_id': 2, 'day': d, 'km': 150},
        ],
      });
      final v = b.analyze(from, to).single..average = 0;
      expect(v.km, isNull);
      expect(v.rate, isNull);
      expect(v.variance, isNull);
    },
  );
  Future<void> open(WidgetTester t, String lang) async {
    appLanguage.value = lang;
    addTearDown(() => appLanguage.value = 'ar');
    t.view.physicalSize = const Size(1440, 940);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: agronovaTheme(reduceMotion: true, finance: true),
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: FinancePage(
            company: 'Demo',
            admin: true,
            request: (action, data) async {
              switch (action) {
                case 'load':
                  return {'setup': fixture, 'version': 1};
                case 'draft_load':
                  return {'revision': 0, 'version': 1, 'has_journals': true};
                case 'recode_status':
                case 'recode_approve':
                  fail('The retired correction endpoint must not be called');
                case 'op_list':
                  return <Data>[
                    {
                      'id': 1,
                      'code': 'Main',
                      'kind': 'book',
                      'state': 'active',
                      'body': {
                        'unit': 'BU1',
                        'life': '60',
                        'description': 'Corporate',
                      },
                    },
                    {
                      'id': 2,
                      'code': 'V2',
                      'kind': 'asset',
                      'state': 'posted',
                      'journal_status': 'final',
                      'body': {
                        'number': 'V2',
                        'book': 'Main',
                        'description': 'Truck',
                        'employee': 'Driver',
                        'unit': 'BU1',
                      },
                    },
                  ];
                case 'repair_load':
                  return snapshot();
                case 'ap_suppliers':
                  return <Data>[
                    {
                      'id': 's',
                      'version': 1,
                      'profile': {
                        'code': 'V001',
                        'active': true,
                        'name': 'Factory',
                        'terms': 30,
                        'sites': [
                          {'name': 'Main', 'address': 'HQ'},
                        ],
                        'liability': '210102',
                        'method': 'transfer',
                      },
                    },
                  ];
                default:
                  return <Data>[];
              }
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label).first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull, reason: label);
  }

  testWidgets(
    'FA repair log shows analysis, direct notice and service PR for same vehicle',
    (t) async {
      await open(t, 'en');
      await tap(t, 'FA');
      await tap(t, 'Repair Log');
      await tap(t, 'Vehicle Repair & Rental Analysis');
      expect(find.text('Verify odometer reading'), findsWidgets);
      await tap(t, 'Back');
      await tap(t, 'R-1');
      await tap(t, 'Direct invoice');
      expect(find.text('Send to AP'), findsWidgets);
      await tap(t, 'Cancel');
      await tap(t, 'Create purchase requisition');
      expect(find.text('2 · V2'), findsWidgets);
    },
  );
  testWidgets('Arabic AP notice opens a prefilled draft without submitting', (
    t,
  ) async {
    await open(t, 'ar');
    await tap(t, 'AP');
    await tap(t, 'الفواتير');
    await tap(t, 'وارد الإصلاحات · 1');
    expect(find.text('doc.pdf'), findsWidgets);
    await tap(t, 'إنشاء مسودة فاتورة');
    expect(find.text('VND1'), findsWidgets);
    expect(find.textContaining('R-1'), findsWidgets);
  });
  testWidgets('Legacy GL setup no longer offers code corrections', (t) async {
    await open(t, 'ar');
    await tap(t, 'GL');
    await tap(t, 'الهيكل المالي واستيراد Excel');
    await tap(t, 'قيم المقاطع');
    await t.dragUntilVisible(
      find.text('أب 1'),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await t.pumpAndSettle();
    expect(find.text('تصحيح رمز غير مستخدم'), findsNothing);
    expect(find.text('تغيير رمز الحساب'), findsNothing);
    expect(find.text('أب 1'), findsOneWidget);
    expect(find.text('أب 2'), findsOneWidget);
  });
}
