import 'dart:async';
import 'dart:convert';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/catalog_labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_entry_test.dart' show MemoryDraftStorage, app;

void main() {
  setUp(() {
    appLanguage.value = 'ar';
    SharedPreferences.setMockInitialValues({});
    FormDraftStore.testInstance = FormDraftStore(MemoryDraftStorage());
  });
  tearDown(() => FormDraftStore.testInstance = null);
  const original = {
    'number': 'FA-BOOK',
    'serial': 'SN-KEEP',
    'serialOrigin': 'internal',
    'description': 'مكتبة',
    'location': 'الدقي',
    'units': '1',
  };
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> tap(WidgetTester t, Finder f) async {
    await Scrollable.ensureVisible(f.evaluate().first, alignment: .45);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  Future<void> setup(
    WidgetTester t,
    CatalogRequest write, {
    Map<String, String> payload = original,
    bool linked = false,
    double width = 1366,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      app(
        CatalogEntryPage(
          userId: 'test-manager',
          location: Uri.parse('/assets'),
          signOut: () {},
          info: const {
            'active': true,
            'registers': true,
            'manager': true,
            'details': true,
            'name': 'مدير المخازن',
            'warehouse': 'main',
          },
          request: (a, p) async {
            if (a == 'choices') return {'rows': []};
            if (a == 'register') {
              expect(p['limit'], 20);
              return {
                'rows': [
                  {
                    'id': 9,
                    'version': 5,
                    'status': 'active',
                    'editable': true,
                    'linked': linked,
                    'payload': payload,
                    'quantity': int.parse(payload['units']!),
                  },
                ],
                'count': 1,
                'more': false,
              };
            }
            return write(a, p);
          },
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final width in [360.0, 1366.0]) {
    testWidgets(
      'Keep the first label across mode, Arabic count, draft, and duplicate submit at $width',
      (t) async {
        final writes = <Map<String, dynamic>>[];
        final pending = Completer<Map<String, dynamic>>();
        await setup(t, (a, p) async {
          expect(a, 'asset_batch');
          writes.add(p);
          return pending.future;
        }, width: width);
        await tap(t, key('edit-9'));
        await t.enterText(key('entry-units'), '٣');
        await t.pumpAndSettle();
        expect(key('generate-number'), findsNothing);
        expect(key('generate-serial'), findsNothing);
        expect(find.textContaining('راجع الرقم المسلسل'), findsNothing);
        await t.enterText(key('entry-batch.sn1'), 'sn-keep');
        await t.pumpAndSettle();
        await tap(t, find.text('حفظ التعديلات'));
        expect(writes, isEmpty);
        expect(
          find.textContaining('مسلسل القطعة 2 — مستخدم للقطعة 1'),
          findsOneWidget,
        );
        await t.enterText(key('entry-batch.sn1'), 'MY-002');
        await t.pumpAndSettle();
        await tap(t, key('track-quantity'));
        expect(key('entry-batch.sn1'), findsNothing);
        expect(
          t.widget<BarcodePreview>(find.byType(BarcodePreview)).value,
          'SN-KEEP',
        );
        await tap(t, key('track-individual'));
        await t.enterText(key('entry-units'), '٤');
        await t.pumpAndSettle();
        await t.enterText(key('entry-units'), '3');
        await t.pumpAndSettle();
        await tap(t, find.byIcon(Icons.close).last);
        await tap(t, key('edit-9'));
        expect(find.text('تم استرجاع المسودة'), findsOneWidget);
        expect(find.text('MY-002'), findsOneWidget);
        await t.tap(find.text('حفظ التعديلات'));
        await t.tap(find.text('حفظ التعديلات'));
        await t.pump();
        expect(writes.length, 1);
        final p = writes.single, labels = p['labels'] as List;
        expect(p['version'], 5);
        expect(p['id'], 9);
        expect(labels, hasLength(3));
        expect(labels.first['number'], 'FA-BOOK');
        expect(labels.first['serial'], 'SN-KEEP');
        expect(labels.first['key'], p['key']);
        expect(labels[1]['serial'], 'MY-002');
        for (final id in ['key', 'number', 'serial']) {
          expect(labels.map((e) => e[id]).toSet(), hasLength(3));
        }
        pending.complete({'saved': true, 'count': 3});
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Switch the existing serialized furniture to one shared label, then print the group',
    (t) async {
      final writes = <Map<String, dynamic>>[];
      await setup(t, (a, p) async {
        expect(a, 'asset');
        writes.add(p);
        return {'saved': true};
      });
      await tap(t, key('edit-9'));
      await tap(t, key('track-quantity'));
      await t.enterText(key('entry-units'), '٣');
      await t.pumpAndSettle();
      await tap(t, find.text('حفظ التعديلات'));
      final p = writes.single;
      expect(p['units'], '3');
      expect(p['assetTracking'], 'quantity');
      expect(labelValue(p, true), 'SN-KEEP');
      expect(p.containsKey('serial'), isFalse);
      expect(p.containsKey('labels'), isFalse);
      expect(
        utf8.decode(
          catalogCsv([
            {'payload': p},
          ], true),
        ),
        contains('SN-KEEP'),
      );
      final dialog = showCatalogLabel(
        t.element(find.byType(CatalogEntryPage)),
        p,
        true,
      );
      await t.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      await t.enterText(key('label-copies'), '٢');
      await tap(t, find.byIcon(Icons.close).last);
      await dialog;
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Restored legacy three-unit add never requires deleting the generated serial',
    (t) async {
      final writes = <Map<String, dynamic>>[];
      await FormDraftStore.instance.write(
        const FormDraftKey(
          userId: 'test-manager',
          companyId: 'main',
          entity: 'catalog-asset',
        ),
        FormDraft(
          id: 'd15883af-aa6c-4733-a20e-51a83ee4e810',
          values: {...original, 'units': '٣'},
        ),
      );
      await setup(t, (a, p) async {
        expect(a, 'asset');
        writes.add(p);
        return {'saved': true};
      });
      await tap(t, find.text('إضافة أصل'));
      expect(find.text('تم استرجاع المسودة'), findsOneWidget);
      await tap(t, find.text('حفظ'));
      expect(writes.single['sharedBarcode'], 'SN-KEEP');
      expect(writes.single['units'], '3');
    },
  );
  testWidgets(
    'The per-save limit is actionable and switching to shared keeps a large quantity',
    (t) async {
      final writes = <Map<String, dynamic>>[];
      await setup(t, (a, p) async {
        expect(a, 'asset');
        writes.add(p);
        return {'saved': true};
      });
      await tap(t, find.text('إضافة أصل'));
      await tap(t, key('generate-number'));
      await t.enterText(key('entry-description'), 'كرسي');
      await t.enterText(key('entry-location'), 'الدقي');
      await tap(t, key('track-individual'));
      await t.enterText(key('entry-units'), '٤٠٠');
      await t.pumpAndSettle();
      await tap(t, find.text('حفظ'));
      expect(find.textContaining('٥٠ قطعة'), findsWidgets);
      expect(writes, isEmpty);
      await tap(t, key('track-quantity'));
      await tap(t, find.text('حفظ'));
      expect(writes.single['units'], '400');
      expect(labelValue(writes.single, true), writes.single['number']);
    },
  );
  testWidgets('An accounting lock explains how to add the difference', (
    t,
  ) async {
    await setup(t, (a, p) async => fail('No writes'), linked: true);
    await tap(t, key('edit-9'));
    expect(key('track-individual'), findsNothing);
    expect(find.textContaining('سجّل القطع الزيادة'), findsOneWidget);
    expect(
      t
          .widget<TextField>(
            find.descendant(
              of: key('entry-units'),
              matching: find.byType(TextField),
            ),
          )
          .readOnly,
      isTrue,
    );
  });
}
