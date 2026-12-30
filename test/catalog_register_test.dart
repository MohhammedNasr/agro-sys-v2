import 'dart:convert';
import 'dart:io';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/catalog_labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_entry_test.dart' show app, MemoryDraftStorage;

void main() {
  tearDown(() => FormDraftStore.testInstance = null);
  setUp(() {
    appLanguage.value = 'ar';
    SharedPreferences.setMockInitialValues({});
    FormDraftStore.testInstance = FormDraftStore(MemoryDraftStorage());
  });
  test(
    'CSV fetches each page only once and escapes spreadsheet formulas',
    () async {
      final rows = await fetchCatalogExport((a, p) async {
        expect(a, 'register');
        expect(p['kind'], 'item');
        expect(p['limit'], 20);
        expect(p.containsKey('search'), false);
        final i = p['before'] == null ? 3 : p['before'] - 1;
        return {
          'rows': [
            {
              'id': i,
              'status': 'pending',
              'payload': {'code': '000$i', 'name': '=A1', 'color': 'أخضر, "ب"'},
            },
          ],
          'more': i > 1,
        };
      }, false);
      expect(rows.length, 3);
      final csv = utf8.decode(catalogCsv(rows, false));
      expect(csv, contains("'=A1"));
      expect(csv, contains('أخضر, ""ب""'));
      expect(csv.split('\r\n').length, 5);
      await expectLater(
        fetchCatalogExport(
          (a, p) async => {
            'more': true,
            'rows': [
              {'id': 1},
            ],
          },
          true,
        ),
        throwsStateError,
      );
    },
  );
  for (final width in [360.0, 1366.0]) {
    testWidgets('Form guidance, registers, variant and label preview $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 740);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final sent = <Map<String, dynamic>>[];
      Widget register(String path) => app(
        CatalogEntryPage(
          location: Uri.parse(path),
          userId: 'test-register',
          info: const {
            'warehouse': 'مخزن',
            'name': 'موظف',
            'active': true,
            'registers': true,
          },
          signOut: () {},
          request: (a, p) async {
            if (a == 'register') {
              if (p['kind'] == 'asset') return {'more': false, 'rows': []};
              return {
                'more': false,
                'rows': [
                  for (final i in [1, 2])
                    {
                      'id': i,
                      'version': 3,
                      'status': i == 1 ? 'pending' : 'active',
                      'payload': {
                        'code': 'SKU-OLD$i',
                        'barcode': '00120000$i',
                        'name': 'صمام',
                        'category': 'قطع غيار',
                        'color': 'أزرق',
                        'uom': 'قطعة',
                      },
                    },
                ],
              };
            }
            sent.add(p);
            return {'saved': true};
          },
        ),
      );
      await t.pumpWidget(register('/assets'));
      await t.pumpAndSettle();
      Finder k(String s) => find.byKey(ValueKey(s));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.text('إضافة أصل'));
      expect(find.textContaining('راجع رقم الأصل'), findsOneWidget);
      await tap(find.text('إرسال للمراجعة'));
      expect(find.text('مطلوب'), findsWidgets);
      expect(sent, isEmpty);
      await tap(k('generate-number'));
      await t.enterText(k('entry-description'), 'حاسب');
      await t.enterText(k('entry-location'), 'مكتب');
      await tap(k('generate-serial'));
      expect(
        t.widget<BarcodePreview>(find.byType(BarcodePreview)).value,
        startsWith('SN-'),
      );
      expect(find.text('اكتملت الحقول المطلوبة'), findsOneWidget);
      await tap(find.text('إرسال للمراجعة'));
      expect(sent.single['serialOrigin'], 'internal');
      await t.pumpWidget(register('/items'));
      await t.pumpAndSettle();
      expect(k('delete-1'), findsNothing);
      expect(k('catalog-trash'), findsNothing);
      expect(k('edit-2'), findsNothing);
      expect(find.byTooltip('التالي'), findsNothing);
      await tap(k('edit-1'));
      await t.enterText(k('entry-name'), 'صمام جديد');
      await tap(find.text('إرسال للمراجعة'));
      expect(sent.last['id'], 1);
      expect(sent.last['version'], 3);
      expect(sent.last['name'], 'صمام جديد');
      await tap(k('variant-1'));
      await t.enterText(k('entry-color'), 'أحمر');
      await tap(find.text('إرسال للمراجعة'));
      expect(sent.last['code'], isNot('SKU-OLD1'));
      expect(sent.last['barcode'], isNot('001200001'));
      expect(sent.last['color'], 'أحمر');
      expect(sent.last.containsKey('id'), false);
      await tap(k('print-1'));
      expect(find.text('تصدير PDF'), findsOneWidget);
      await t.enterText(k('label-copies'), '1001');
      await tap(find.text('تصدير PDF'));
      expect(find.textContaining('1000'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
  for (final width in [390.0, 1220.0]) {
    testWidgets(
      'Manager edits a saved asset and opens only warehouse tasks $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 810);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final sent = <Map<String, dynamic>>[];
        final actions = <String>[];
        Widget page({Uri? location}) => app(
          CatalogEntryPage(
            location: location,
            userId: 'warehouse-manager',
            signOut: () {},
            info: const {
              'active': true,
              'registers': true,
              'manager': true,
              'name': 'مدير المخزن',
              'warehouse': 'المخزن الرئيسي',
            },
            request: (a, p) async {
              actions.add(a);
              if (a == 'inv_load')
                return {
                  'admin': true,
                  'scale': 2,
                  'currency': 'EGP',
                  'employee': 'who',
                  'months': ['2026-01'],
                  'stockSetup': <String, dynamic>{
                    'units': {
                      'BU01': ['Main', '01'],
                    },
                  },
                  'stores': [
                    {
                      'id': 1,
                      'unit': 'BU01',
                      'entity': '01',
                      'code': 'W1',
                      'name': 'Main',
                      'role': 'admin',
                      'state': 'active',
                      'bins': ['MAIN'],
                    },
                  ],
                };
              if (a == 'register')
                return {
                  'rows': [
                    {
                      'id': 18,
                      'version': 2,
                      'status': 'active',
                      'editable': true,
                      'payload': {
                        'number': 'D-12',
                        'description': 'مكتب',
                        'location': 'المخزن',
                        'units': '1',
                      },
                    },
                  ],
                };
              if (a != 'asset') throw StateError('out of scope: $a');
              sent.add(p);
              return {'saved': true};
            },
          ),
        );
        await t.pumpWidget(page());
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap(find.text('المخازن وحركات المخزون'));
        expect(actions, ['inv_load']);
        expect(find.text('الفترات المحاسبية'), findsNothing);
        await tap(find.text('رجوع'));
        expect(find.text('سجل الأصول'), findsNothing);
        expect(find.text('إضافة أصل'), findsNothing);
        await t.pumpWidget(page(location: Uri.parse('/assets')));
        await t.pumpAndSettle();
        expect(find.text('تمت الإضافة'), findsOneWidget);
        expect(find.text('قيد المراجعة'), findsNothing);
        expect(find.text('مطلوب تعديل'), findsNothing);
        await tap(find.byKey(const ValueKey('edit-18')));
        expect(find.text('إرسال للمراجعة'), findsNothing);
        await t.enterText(
          find.byKey(const ValueKey('entry-location')),
          'المكتب',
        );
        await tap(find.text('حفظ التعديلات'));
        expect(sent.single['id'], 18);
        expect(sent.single['version'], 2);
        expect(sent.single['location'], 'المكتب');
        await tap(find.text('إضافة أصل'));
        expect(find.text('حفظ'), findsOneWidget);
        expect(find.text('إرسال للمراجعة'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('Printable labels for 400 copies and one serialized device', (
    t,
  ) async {
    final ok = await t.runAsync(() async {
      for (final roll in [false, true]) {
        final bytes = await buildLabelPdf(
          value: roll ? 'SN-2PQ7KA8X5R' : '0012345678905',
          title: roll ? 'جهاز حاسب' : 'وصلة ري · أزرق · 2 بوصة',
          copies: roll ? 1 : 400,
          roll: roll,
        );
        expect(ascii.decode(bytes.take(4).toList()), '%PDF');
        if (const bool.fromEnvironment('LABEL_QA')) {
          await Directory('.local').create(recursive: true);
          await File(
            roll ? '.local/v2-serial.pdf' : '.local/v2-sheet.pdf',
          ).writeAsBytes(bytes);
        }
      }
      return true;
    });
    expect(ok, true);
  });
}
