import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/finance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_entry_test.dart' show app;

void main() {
  void laptop(WidgetTester t) {
    appLanguage.value = 'ar';
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1366, 768);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Future<void> move(WidgetTester t, {bool back = false}) async {
    final list = find.byType(ListView).first;
    final scroll = t.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    for (int i = 0; i < 4; i++) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await t.pumpAndSettle();
    }
    final f = find.byTooltip(back ? 'الصفحة السابقة' : 'الصفحة التالية');
    expect(f, findsOneWidget);
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  for (final kind in ['asset', 'item']) {
    testWidgets(
      'The $kind register requests a single 20-row page, then follows the requested cursor',
      (t) async {
        laptop(t);
        final requests = <Data>[];
        await t.pumpWidget(
          app(
            CatalogEntryPage(
              location: Uri.parse('/${kind}s'),
              userId: 'test',
              signOut: () {},
              info: const {
                'active': true,
                'manager': true,
                'details': true,
                'registers': true,
                'warehouse': 'WH',
                'name': 'User',
              },
              request: (a, p) async {
                expect(a, 'register');
                expect(p['limit'], 20);
                expect(p['kind'], kind);
                requests.add(p);
                final start = p['before'] ?? 44;
                final search = p['search'] != '';
                return {
                  'rows': [
                    for (
                      var id = (start as int) - 1;
                      id >= start - 20 && id > 0;
                      id--
                    )
                      if (!search || id == 1)
                        {
                          'id': id,
                          'status': 'active',
                          'editable': true,
                          'payload': {
                            'description': 'Unit-$id',
                            'number': 'ID-$id',
                            'code': 'ID-$id',
                            'name': 'Unit-$id',
                            'units': '1',
                            'uom': 'EA',
                            'location': 'Main',
                          },
                        },
                  ],
                  'more': !search && start > 21,
                  'count': 43,
                  'quantity': 43,
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(requests.length, 1);
        expect(requests.single.containsKey('before'), false);
        await move(t);
        expect(requests.last['before'], 24);
        await move(t);
        expect(requests.last['before'], 4);
        await move(t, back: true);
        expect(requests.last['before'], 24);
        expect(requests.length, 4);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Inventory debounces search, resets page and only requests the active view',
    (t) async {
      laptop(t);
      final calls = <Data>[];
      await t.pumpWidget(
        app(
          Scaffold(
            body: FinancePage(
              inventoryOnly: true,
              company: 'Demo',
              admin: false,
              request: (a, p) async {
                expect(a, 'inv_load');
                expect(p['limit'], 20);
                calls.add(p);
                final hasSearch = p['search'] != '';
                final first = p['cursor'] == null;
                final ids = p['view'] != 'stock'
                    ? <int>[]
                    : hasSearch
                    ? [43]
                    : first
                    ? [for (int i = 1; i <= 20; i++) i]
                    : [21];
                return {
                  'admin': true,
                  'paged': true,
                  'currency': 'EGP',
                  'scale': 2,
                  'employee': 'tester',
                  'stores': [
                    {
                      'id': 12,
                      'code': 'WH',
                      'name': 'Store',
                      'state': 'active',
                      'entity': '01',
                      'role': 'admin',
                      'bins': ['MAIN'],
                    },
                  ],
                  'items': [
                    for (final id in ids)
                      {
                        'id': id,
                        'code': 'SKU-$id',
                        'entity': '01',
                        'name': 'Name $id',
                        'uom': 'EA',
                        'pack': 1,
                        'state': 'active',
                        'kind': 'stock',
                      },
                  ],
                  'links': [
                    for (final id in ids) {'item': id, 'store': 12},
                  ],
                  if (first && !hasSearch && p['view'] == 'stock')
                    'next': {'code': 'SKU-20'},
                };
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(calls.single['view'], 'stock');
      await move(t);
      expect(calls.last['cursor'], {'code': 'SKU-20'});
      expect(find.text('SKU-21'), findsOneWidget);
      final search = find.byType(TextField).first;
      await t.enterText(search, 'SKU');
      await t.pump(const Duration(milliseconds: 110));
      await t.enterText(search, 'SKU-43');
      await t.pump(const Duration(milliseconds: 310));
      await t.pumpAndSettle();
      expect(calls.length, 3);
      expect(calls.last['search'], 'SKU-43');
      expect(calls.last.containsKey('cursor'), isFalse);
      expect(find.text('Name 43'), findsOneWidget);
      expect(find.byTooltip('الصفحة التالية'), findsNothing);
      await t.tap(find.text('المستندات'));
      await t.pumpAndSettle();
      expect(calls.length, 4);
      expect(calls.last['view'], 'docs');
      expect(calls.last['search'], '');
      expect(calls.last['store'], 12);
      expect(find.text('SKU-43'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
