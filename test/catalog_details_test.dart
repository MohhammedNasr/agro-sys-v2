import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_entry_test.dart' show app, MemoryDraftStorage;

void main() {
  setUp(() {
    appLanguage.value = 'ar';
    SharedPreferences.setMockInitialValues({});
    FormDraftStore.testInstance = FormDraftStore(MemoryDraftStorage());
  });
  tearDown(() => FormDraftStore.testInstance = null);
  for (final width in [360.0, 1366.0]) {
    testWidgets(
      'RTL reusable categories, typed fields, two serialized units, Arabic purchase and no depreciation $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 800);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final saved = <Map<String, dynamic>>[],
            options = <Map<String, dynamic>>[];
        await t.pumpWidget(
          app(
            CatalogEntryPage(
              location: Uri.parse('/assets'),
              userId: 'test-manager',
              signOut: () {},
              info: const {
                'active': true,
                'registers': true,
                'manager': true,
                'details': true,
                'name': 'المخازن',
                'warehouse': 'المخزن',
              },
              request: (a, p) async {
                if (a == 'register') return {'rows': [], 'more': false};
                if (a == 'choices') return {'rows': options.toList()};
                if (a == 'option') {
                  options.add(p);
                  return {'saved': true};
                }
                if (a == 'asset_batch') {
                  saved.add(p);
                  return {'saved': true};
                }
                fail('Unexpected action $a');
              },
            ),
          ),
        );
        Finder k(String s) => find.byKey(ValueKey(s));
        Future<void> tap(Finder f) async {
          await Scrollable.ensureVisible(f.evaluate().first, alignment: .4);
          await t.pumpAndSettle();
          await t.tap(f.first);
          await t.pumpAndSettle();
        }

        Future<void> type(Finder f, String v) async {
          await t.enterText(f.first, v);
          await t.pumpAndSettle();
        }

        Finder label(String name) => find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText ?? '').startsWith(name),
        );
        await t.pumpAndSettle();
        await tap(find.text('إضافة أصل'));
        if (width == 360) {
          t.view.viewInsets = const FakeViewPadding(bottom: 380);
          addTearDown(t.view.resetViewInsets);
          await t.pumpAndSettle();
          expect(k('compact-editor-section').hitTestable(), findsOneWidget);
          expect(find.text('حفظ').hitTestable(), findsOneWidget);
          await type(k('entry-description'), 'شاشة');
          expect(t.takeException(), isNull);
          t.view.resetViewInsets();
          await t.pumpAndSettle();
          expect(find.text('شاشة'), findsOneWidget);
        }
        await tap(k('generate-number'));
        await type(k('entry-description'), 'شاشة فرعية');
        await type(k('entry-category'), 'معدات حقلية');
        await tap(k('remember-category'));
        expect(options.single['label'], 'معدات حقلية');
        await type(k('entry-type'), 'كمبيوتر');
        await type(k('entry-units'), '٢');
        await type(k('entry-location'), 'مكتب');
        await type(k('entry-extra:العمر المتوقع|number|سنة'), '٤٫٥');
        expect(find.text('وصف'), findsOneWidget);
        await type(k('entry-notes'), 'شاشة مكتب\nHDMI ٢');
        await tap(k('track-individual'));
        await tap(k('section-spec'));
        expect(k('entry-ram'), findsOneWidget);
        await type(k('entry-width'), '١٠٠');
        await tap(find.textContaining('إضافة خاصية لنوع'));
        await type(label('اسم الخاصية'), 'نوع الشاشة');
        await tap(find.text('حفظ الخاصية'));
        expect(options.last['scope'], 'كمبيوتر');
        final key = options.last['label'];
        await type(k('entry-$key'), 'OLED');
        await tap(k('remember-$key'));
        await tap(k('section-purchases'));
        await tap(k('add-purchase'));
        await type(label('المورد'), 'مورد تجريبي');
        await type(label('رقم الفاتورة'), 'F1');
        await type(label('تاريخ الشراء'), '٢٠٢٦-١٢-٠٣');
        await type(label('سعر شراء الوحدة'), '١٢٫٥٠');
        expect(find.textContaining('25.00'), findsOneWidget);
        expect(find.textContaining('إهلاك'), findsNothing);
        await tap(find.text('حفظ'));
        final write = saved.single;
        expect(write['notes'], 'شاشة مكتب\nHDMI ٢');
        expect(write['width'], '100');
        expect(write['extra:العمر المتوقع|number|سنة'], '4.5');
        expect(write.containsKey('life'), isFalse);
        expect(write[key], 'OLED');
        expect((write['purchases'] as List).single['price'], '12.50');
        expect(
          (write['labels'] as List).map((v) => v['serial']).toSet().length,
          2,
        );
        expect(write.keys.where((k) => k.startsWith('batch.')), isEmpty);
        await tap(find.text('إضافة أصل'));
        await type(k('entry-category'), 'حقلية');
        expect(find.text('معدات حقلية'), findsOneWidget);
        await tap(find.text('معدات حقلية'));
        await type(k('entry-type'), 'كمبيوتر');
        await tap(k('section-spec'));
        await type(k('entry-$key'), 'ol');
        expect(find.text('OLED'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
  test('purchase filters stay on the same invoice', () {
    const line = {
      'purchaseDate': '2026-01-01',
      'invoice': 'X1',
      'supplier': 'أحمد',
      'lot': 'N1',
    };
    expect(
      matchesPurchase(line, {
        'supplier': 'احمد',
        'lot': 'n1',
        'from': '2026-01-01',
      }),
      isTrue,
    );
    expect(matchesPurchase(line, {'invoice': 'X2'}), isFalse);
    expect(matchesPurchase(line, {'to': '2025-12-31'}), isFalse);
  });
}
