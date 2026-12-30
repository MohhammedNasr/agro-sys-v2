import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/features/finance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_entry_test.dart' show app;
import 'finance_test.dart' show fixture;

void main() {
  late List<(String, Data)> writes;
  late List<String> reads;

  Future<void> launch(
    WidgetTester t, {
    bool admin = true,
    int books = 1,
    String? stage,
    bool stale = false,
    bool financialOnly = false,
    double width = 1366,
    double scale = 1,
    bool usd = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 800);
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
    });
    appLanguage.value = 'ar';
    writes = [];
    reads = [];
    final row = <String, dynamic>{
      'id': financialOnly ? -91 : 18,
      'version': 5,
      'status': 'active',
      'store': financialOnly ? null : 11,
      'editable': admin,
      'quantity': 2,
      'direct': true,
      'financeOnly': financialOnly,
      if (stage != null) ...{
        'financeId': 91,
        'financeVersion': 7,
        'financeNumber': '710',
        'financeState': stage,
      },
      'payload': {
        'number': 'LABEL-X',
        'units': '2',
        'description': 'مكتب خشب',
        'category': 'Desk',
        'sharedBarcode': 'TAG-9988',
        'assetTracking': 'quantity',
        'location': 'مقر الدقي',
        'serviceDate': '2026-11-01',
      },
      'purchases': [
        {
          'price': '100.25',
          'currency': usd ? 'USD' : 'EGP',
          'quantity': '2',
          'supplier': 'مورد',
          'invoice': 'INV01',
        },
      ],
    };
    await t.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (ctx) => MediaQuery(
              data: MediaQuery.of(
                ctx,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: FinancePage(
                company: 'Test',
                admin: admin,
                webPath: '/assets',
                onNavigate: (_) {},
                warehouseCatalog: (a, x) async {
                  reads.add(a);
                  expect(a, 'register');
                  expect(x['unified'], true);
                  expect(x['limit'], 20);
                  expect(x['kind'], 'asset');
                  return {
                    'count': 1,
                    'quantity': 2,
                    'rows': [row],
                    'more': false,
                  };
                },
                request: (a, x) async {
                  reads.add(a);
                  if (a == 'load') return {'setup': fixture, 'version': 1};
                  if (a == 'inv_load') {
                    return {
                      'employee': 'actor',
                      'admin': true,
                      'stores': [
                        {'id': 11, 'role': 'admin', 'state': 'active'},
                      ],
                    };
                  }
                  if (a == 'op_list') {
                    expect(x['assetContext'], row['financeId'] ?? 0);
                    return <Data>[
                      for (int n = 1; n <= books; n++)
                        {
                          'id': n,
                          'kind': 'book',
                          'code': 'B$n',
                          'state': 'active',
                          'body': {'description': 'دفتر $n', 'unit': 'BU1'},
                        },
                      {
                        'id': 20,
                        'code': 'Desk',
                        'state': 'active',
                        'kind': 'category',
                        'body': {
                          'description': 'مكاتب',
                          'book': 'B1',
                          'life': '60',
                          'unit': 'BU1',
                        },
                      },
                      if (stage != null)
                        {
                          'id': 91,
                          'version': stale ? 9 : 7,
                          'code': 'FC-001',
                          'kind': 'asset',
                          'state': stage,
                          if (!financialOnly) ...{
                            'catalogId': 18,
                            'catalogVersion': 5,
                          },
                          'body': {
                            'book': 'B1',
                            'unit': 'BU1',
                            'number': '710',
                            'units': '2',
                            'description': 'مكتب خشب',
                            'location': 'مقر الدقي',
                            'category': 'Desk',
                            'life': '60',
                            'residual': '0',
                            'cost': '40000',
                            'origin': financialOnly ? 'PO' : 'Warehouse',
                            'serial': 'TAG-9988',
                            'day': '2026-11-01',
                          },
                        },
                    ];
                  }
                  writes.add((a, x));
                  return {
                    'saved': true,
                    'id': 91,
                    'version': 8,
                    'assetNumber': '710',
                  };
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('إضافة أصل'), admin ? findsOneWidget : findsNothing);
    if (find.text('مكتب خشب').evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text('مكتب خشب'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.pumpAndSettle();
    }
    expect(find.text('مكتب خشب'), findsOneWidget);
    expect(find.text('إضافة أصل يدوياً'), findsNothing);
    expect(find.text('ربط بالدفتر'), findsNothing);
    expect(reads, isNot(contains('op_list')));
    expect(reads, isNot(contains('load')));
    expect(
      find.byKey(const ValueKey('edit-18')),
      admin && !financialOnly ? findsOneWidget : findsNothing,
    );
    if (!admin) expect(reads, isNot(contains('inv_load')));
    final action = find.text('المحاسبة');
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(writes, isEmpty);
  }

  Future<void> save(WidgetTester t) async {
    final button = find.text('حفظ المسودة');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(writes, hasLength(1));
    expect(reads.where((e) => e == 'register'), hasLength(2));
  }

  for (final admin in [true, false]) {
    testWidgets('one physical record and one explicit save, admin=$admin', (
      t,
    ) async {
      await launch(t, admin: admin);
      await save(t);
      final (a, x) = writes.single;
      expect(a, 'inbox_complete');
      expect(x['id'], 18);
      expect(x['version'], 5);
      final b = x['body'];
      expect(b['book'], 'B1');
      expect(b['cost'], '20050');
      expect(b['life'], '60');
      expect(b['serial'], 'TAG-9988');
      expect(b['invoice'], 'INV01');
      expect(b['units'], '2');
      expect(b['day'], '2026-11-01');
      expect(b['queue'], 'new');
    });
  }
  testWidgets(
    'hold stays on hold using existing financial ID and ledger cost',
    (t) async {
      await launch(t, stage: 'hold');
      await save(t);
      final (a, x) = writes.single;
      expect(a, 'op_prepare');
      expect(x['id'], 91);
      expect(x['version'], 7);
      expect(x['body']['queue'], 'hold');
      expect(x['body']['cost'], '40000');
    },
  );
  testWidgets('posted PO record has no physical editor, no new submission', (
    t,
  ) async {
    await launch(t, stage: 'posted', financialOnly: true);
    expect(find.text('تفاصيل الأصل'), findsWidgets);
    expect(find.text('حفظ المسودة'), findsNothing);
    expect(find.text('حذف'), findsNothing);
    expect(find.text('تعديل'), findsNothing);
  });
  testWidgets('stale draft cannot be overwritten', (t) async {
    await launch(t, stage: 'new', stale: true);
    expect(find.textContaining('تم تعديل الأصل'), findsOneWidget);
    expect(find.text('حفظ المسودة'), findsNothing);
  });
  testWidgets(
    'narrow phone, explicit book choice and no implied exchange rate',
    (t) async {
      await launch(t, width: 360, books: 2, usd: true);
      expect(find.text('حفظ المسودة'), findsNothing);
      await t.tap(find.textContaining('B1 ·'));
      await t.pumpAndSettle();
      await save(t);
      expect(writes.single.$2['body']['cost'], '');
    },
  );
  testWidgets('unconfigured book does not hide assets or create drafts', (
    t,
  ) async {
    await launch(t, books: 0, width: 390, scale: 1.6);
    expect(find.textContaining('يلزم تفعيل دفتر'), findsOneWidget);
    expect(find.text('حفظ المسودة'), findsNothing);
  });
}
