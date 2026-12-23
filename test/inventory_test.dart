import 'package:agronova/core/design.dart';
import 'package:agronova/core/assistant_panel.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'finance_test.dart' show fixture;

void main() {
  for (final lang in ['en', 'ar']) {
    testWidgets('Inventory launch, search, item form and transfer $lang', (
      t,
    ) async {
      final ar = lang == 'ar';
      appLanguage.value = lang;
      SharedPreferences.setMockInitialValues({});
      final finance = GlobalKey<FinanceHomeState>();
      final created = <Data>[];
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(ar ? 390 : 1480, 950);
      addTearDown(() {
        appLanguage.value = 'ar';
        t.view.resetDevicePixelRatio();
        t.view.resetPhysicalSize();
      });
      final calls = <Data>[];
      final data = <String, dynamic>{
        'scale': 2,
        'currency': 'EGP',
        'admin': true,
        'months': ['2026-01'],
        'employee': 'emp',
        'stores': [
          for (final id in [1, 2])
            {
              'code': 'WH$id',
              'name': 'Depot',
              'state': 'active',
              'unit': 'BU1',
              'role': 'admin',
              'entity': '01',
              'id': id,
              'bins': ['MAIN', 'OUT'],
            },
        ],
        'destinations': [
          {
            'code': 'WH2',
            'id': 2,
            'entity': '01',
            'bins': ['MAIN'],
            'items': [22],
          },
        ],
        'links': [
          {'store': 1, 'item': 22, 'minimum': 2, 'maximum': 5},
        ],
        'items': [
          {
            'id': 22,
            'entity': '01',
            'kind': 'stock',
            'code': 'P1',
            'name': 'Coupling',
            'arabic': 'وصلة',
            'category': 'Water',
            'barcode': '5123456',
            'pack': 1,
            'uom': 'EA',
            'tracking': 'none',
            'state': 'active',
            'value': '25000',
            'owned': '1',
          },
          // An older spelling in the same entity is reused, even if this
          // item is stocked in a different warehouse.
          {
            'id': 23,
            'entity': '01',
            'category': 'WATER',
            'uom': 'Ea',
            'state': 'pending',
          },
          {
            'id': 24,
            'entity': '02',
            'category': 'New Group',
            'uom': 'Box',
            'state': 'pending',
          },
        ],
        'positions': [
          {
            'store': 1,
            'item': 22,
            'bin': 'MAIN',
            'lot': '',
            'qty': 1,
            'available': 1,
            'reserved': 0,
            'bucket': 'free',
          },
        ],
      };
      await t.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(reduceMotion: true),
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: FinancePage(
              key: finance,
              company: 'Demo',
              admin: true,
              request: (a, b) async {
                if (a == 'load') return {'setup': fixture, 'version': 1};
                if (a == 'inv_load') return data;
                if (a == 'inv_item') {
                  created.add(b);
                  return {'item': 25};
                }
                if (a == 'inv_new') {
                  calls.add(b);
                  return {'state': 'review', 'ref': b['ref']};
                }
                throw StateError(a);
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        expect(f, findsWidgets);
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('finance-INV')));
      final warehouse = ar ? 'إدارة المخازن' : 'Warehouses',
          mine = ar ? 'أصناف المخزن' : 'My warehouse',
          transfers = ar ? 'التحويلات بين المخازن' : 'Warehouse transfers';
      for (final title in [warehouse, mine, transfers]) {
        expect(find.text(title), findsOneWidget);
      }
      await tap(find.text(warehouse));
      await tap(find.text(ar ? 'إنشاء مخزن' : 'Create warehouse'));
      expect(find.byType(Dialog), findsOneWidget);
      await tap(find.text(ar ? 'إلغاء' : 'Cancel'));
      await tap(find.text(ar ? 'فتح المخزن' : 'Open warehouse'));
      expect(find.text('P1'), findsOneWidget);
      expect(find.text(ar ? 'بدء الجرد' : 'Start count'), findsNothing);
      await tap(find.text(ar ? 'إضافة صنف' : 'Add item'));
      expect(find.byType(Dialog), findsOneWidget);
      GuideSnapshot snapshot() => finance.currentState!.dialogGuidance!;
      expect(snapshot().topic, GuideTopic.inventoryItem);
      expect(snapshot().step, contains(ar ? 'كود الصنف' : 'SKU'));
      expect(snapshot().step, contains(ar ? 'التصنيف' : 'Category'));
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '$label *',
      );
      Future<void> type(String label, String text) async {
        final f = field(label);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.enterText(f, text);
        await t.pumpAndSettle();
      }

      final category = ar ? 'التصنيف' : 'Category';
      final unit = ar ? 'وحدة الصرف' : 'Base unit';
      final plus = find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.add),
      );
      await tap(find.byKey(const ValueKey('generate-code')));
      final code = field(ar ? 'كود الصنف (SKU)' : 'SKU');
      final first = t.widget<TextField>(code).controller!.text;
      expect(first, matches(r'^SKU-[A-Z2-9]{10}$'));
      await tap(find.byKey(const ValueKey('generate-code')));
      expect(t.widget<TextField>(code).controller!.text, isNot(first));
      await tap(find.byKey(const ValueKey('generate-barcode')));
      final barcode = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == (ar ? 'الباركود' : 'Barcode'),
      );
      final number = t.widget<TextField>(barcode).controller!.text;
      expect(number, matches(r'^20[0-9]{11}$'));
      var checksum = 0;
      for (var i = 0; i < number.length; i++) {
        checksum += int.parse(number[i]) * (i.isEven ? 1 : 3);
      }
      expect(checksum % 10, 0);
      await type(ar ? 'كود الصنف (SKU)' : 'SKU', '5123456');
      expect(snapshot().step, contains('SKU'));
      await type(category, 'wat');
      expect(find.text('Water'), findsOneWidget);
      expect(find.text('WATER'), findsNothing);
      expect(plus, findsOneWidget);
      if (ar) {
        await tap(find.text('Water'));
      } else {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
      }
      expect(plus, findsNothing);
      await type(category, '  wAtEr  ');
      expect(plus, findsNothing);
      expect(snapshot().step, isNot(contains(category)));
      await type(category, 'New   Group');
      expect(plus, findsOneWidget);
      expect(snapshot().step, contains(category));
      await tap(plus);
      await type(unit, 'Box');
      expect(plus, findsOneWidget);
      await tap(plus);
      expect(plus, findsNothing);
      await tap(find.text(ar ? 'إلغاء' : 'Cancel'));
      expect(finance.currentState!.dialogGuidance, isNull);
      expect(created, isEmpty);
      await tap(find.text(ar ? 'إضافة صنف' : 'Add item'));
      await type(ar ? 'كود الصنف (SKU)' : 'SKU', 'P-123');
      await type(ar ? 'الاسم' : 'Name', 'private entry');
      await tap(find.byKey(const ValueKey('generate-barcode')));
      final savedBarcode = t.widget<TextField>(barcode).controller!.text;
      await type(category, 'new GROUP');
      expect(plus, findsNothing);
      if (ar) {
        await type(category, 'قطع   غيار');
        await tap(plus);
        await type(category, 'قطع غيار');
        expect(plus, findsNothing);
      }
      await type(unit, 'bOx');
      expect(plus, findsNothing);
      final pack = ar ? 'عدد الوحدات في العبوة' : 'Units per pack';
      await type(pack, '1.5');
      expect(snapshot().step, contains(pack));
      await type(pack, '10');
      expect(
        snapshot().step,
        contains(ar ? 'لاعتماد المسؤول' : 'administrator approval'),
      );
      expect(snapshot().step, isNot(contains('private entry')));
      await tap(find.text(ar ? 'حفظ' : 'Save'));
      expect(created.single['category'], ar ? 'قطع غيار' : 'New Group');
      expect(created.single['uom'], 'Box');
      expect(created.single['pack'], '10');
      expect(created.single['barcode'], savedBarcode);
      expect(created.single['code'], 'P-123');
      await t.enterText(find.byType(TextField).first, '5123456');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text(ar ? 'P1 · وصلة' : 'P1 · Coupling'), findsOneWidget);
      await tap(find.text(ar ? 'طلب تحويل' : 'Request transfer'));
      expect(find.byType(Dialog), findsOneWidget);
      if (!ar) {
        await tap(
          find.ancestor(
            of: find.text('Destination warehouse *'),
            matching: find.byType(DropdownButtonFormField<dynamic>),
          ),
        );
        await tap(find.text('WH2').last);
        final quantity = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Quantity *',
        );
        await t.enterText(quantity, '1');
        await t.pumpAndSettle();
        expect(find.text('Available now'), findsOneWidget);
        expect(find.text('After reservation'), findsOneWidget);
        await tap(find.text('Submit for review'));
        expect(calls.single, containsPair('kind', 'transfer'));
        expect(calls.single['dest'], 2);
        expect(calls.single['qty'], '1');
        expect(find.text(transfers), findsOneWidget);
      } else {
        await tap(find.text('إلغاء'));
        expect(calls, isEmpty);
      }
      expect(t.takeException(), isNull);
    });
  }
}
