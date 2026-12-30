import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/finance.dart';
import 'catalog_entry_test.dart' show app, MemoryDraftStorage;
import 'finance_test.dart' show fixture;

void main() {
  for (final admin in [true, false]) {
    testWidgets(
      'Arabic warehouse shared editor and both registers, admin=$admin',
      (t) async {
        appLanguage.value = 'ar';
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1366, 768);
        addTearDown(() {
          t.view.resetDevicePixelRatio();
          t.view.resetPhysicalSize();
          FormDraftStore.testInstance = null;
        });
        SharedPreferences.setMockInitialValues({});
        FormDraftStore.testInstance = FormDraftStore(MemoryDraftStorage());
        final stock = <String, dynamic>{
          'admin': true,
          'months': ['2026-12'],
          'employee': 'actor',
          'catalogCounts': {'asset': 8, 'item': 0},
          'stores': [
            {
              'code': '1',
              'name': 'main warehouse',
              'state': 'active',
              'role': 'admin',
              'id': 12,
              'entity': '01',
            },
          ],
          if (!admin) 'stockSetup': fixture,
        };
        final saved = <Data>[];
        Future<Data?> catalog(String action, Data input) async {
          if (action == 'inv_load') return stock;
          if (admin) expect(input['_store'], 12);
          if (action == 'choices') return {'rows': []};
          if (action == 'register') {
            return {'rows': [], 'count': 0, 'more': false};
          }
          if (action == 'item') {
            if (!admin) expect(input['store'], 12);
            saved.add(input);
            return {'saved': true};
          }
          fail('Unexpected catalog request $action');
        }

        final page = admin
            ? Scaffold(
                body: FinancePage(
                  company: 'Demo',
                  admin: true,
                  warehouseCatalog: catalog,
                  request: (a, b) async {
                    if (a == 'load') return {'setup': fixture, 'version': 1};
                    if (a == 'inv_load') return stock;
                    fail('Unexpected workspace call $a');
                  },
                ),
              )
            : CatalogEntryPage(
                userId: 'manager',
                info: const {
                  'active': true,
                  'details': true,
                  'registers': true,
                  'manager': true,
                  'name': 'المخازن',
                  'warehouse': 'main warehouse',
                },
                signOut: () {},
                request: catalog,
              );
        await t.pumpWidget(app(page));
        await t.pumpAndSettle();
        Finder key(String s) => find.byKey(ValueKey(s));
        Future<void> tap(Finder f) async {
          expect(f, findsWidgets);
          await t.ensureVisible(f.first);
          await t.pumpAndSettle();
          await t.tap(f.first);
          await t.pumpAndSettle();
        }

        Future<void> type(String s, String text) async {
          await t.enterText(key('entry-$s'), text);
          await t.pumpAndSettle();
        }

        if (admin) {
          await tap(key('finance-INV'));
          await tap(find.text('أصناف المخزن'));
        } else {
          await tap(find.text('المخازن وحركات المخزون'));
        }
        expect(find.text('سجل الأصول (8)'), findsNothing);
        expect(key('warehouse-assets'), findsNothing);
        expect(find.text('سجل الأصناف (0)'), findsOneWidget);
        await tap(key('warehouse-items'));
        expect(find.text('سجل الأصناف'), findsOneWidget);
        expect(find.text('إضافة أصل'), findsNothing);
        await tap(find.byType(BackButton));
        await tap(find.text('إضافة صنف'));
        final body = key('editor-scroll-base');
        expect(
          t
              .state<ScrollableState>(
                find
                    .descendant(of: body, matching: find.byType(Scrollable))
                    .first,
              )
              .position
              .maxScrollExtent,
          0,
        );
        expect(key('entry-buy.quick.price').hitTestable(), findsOneWidget);
        expect(find.textContaining('توليد'), findsNothing);
        await type('name', 'فلتر');
        expect(find.text('وصف'), findsOneWidget);
        await type('notes', 'مقاس ٣ بوصة');
        final before = t.getRect(key('entry-buy.quick.price'));
        await tap(key('entry-category'));
        expect(find.text('ميكانيكا'), findsWidgets);
        expect(t.getRect(key('entry-buy.quick.price')), before);
        await type('category', 'هيدر');
        expect(find.text('هيدروليك'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(
          t.widget<TextFormField>(key('entry-category')).controller!.text,
          'هيدروليك',
        );
        await tap(key('entry-type'));
        await tap(find.text('مضخة'));
        await tap(key('generate-code'));
        await type('buy.quick.price', '١٢٫٥٠');
        await type('buy.quick.quantity', '٤');
        expect(find.textContaining('50.00'), findsOneWidget);
        await tap(find.text('حفظ'));
        expect(saved, isEmpty);
        expect(key('entry-buy.quick.supplier'), findsOneWidget);
        await type('buy.quick.supplier', 'المورد');
        await type('buy.quick.invoice', 'INV-1');
        await type('buy.quick.purchaseDate', '2026-12-22');
        await tap(find.text('حفظ'));
        expect(saved.single['notes'], 'مقاس ٣ بوصة');
        expect(saved.single['category'], 'هيدروليك');
        expect(saved.single['type'], 'مضخة');
        expect(saved.single['purchases'].single['price'], '12.50');
        expect(saved.single['purchases'].single['quantity'], '4');
        expect(saved.single['barcode'], isNotEmpty);
        expect(t.takeException(), isNull);
      },
    );
  }
}
