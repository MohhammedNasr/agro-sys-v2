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
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester t, Finder f) async {
    await Scrollable.ensureVisible(f.evaluate().first, alignment: .4);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  for (final asset in [true, false]) {
    for (final width in [360.0, 1366.0]) {
      testWidgets(
        'Description, cancel, delete once and restore ($asset, $width)',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = Size(width, 780);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final kind = asset ? 'asset' : 'item';
          final payload = <String, String>{
            'category': 'معدات',
            if (asset) ...{
              'description': 'كرسي',
              'number': 'FA-1',
              'units': '3',
              'location': 'مكتب',
              'assetTracking': 'quantity',
            } else ...{
              'name': 'صمام',
              'code': 'SKU-001',
              'barcode': 'BAR-1',
              'uom': 'قطعة',
            },
          };
          final name = catalogName(payload, asset);
          final pending = Completer<Map<String, dynamic>>();
          var version = 1, deletes = 0;
          bool deleted = false;
          await t.pumpWidget(
            app(
              CatalogEntryPage(
                userId: 'manager',
                location: Uri.parse(asset ? '/assets' : '/items'),
                signOut: () {},
                info: const {
                  'manager': true,
                  'name': 'مدير',
                  'warehouse': 'مخزن',
                  'active': true,
                  'details': true,
                  'registers': true,
                },
                request: (a, p) async {
                  if (a == 'choices') return {'rows': []};
                  if (a == 'register') {
                    expect(p['limit'], 20);
                    expect(p['kind'], kind);
                    return {
                      'rows': [
                        if ((p['trash'] == true) == deleted)
                          {
                            'id': 45,
                            'version': version,
                            'payload': {...payload},
                            'status': 'active',
                            'editable': !deleted,
                          },
                      ],
                      'more': false,
                    };
                  }
                  expect(p['version'], version);
                  expect(p['id'], 45);
                  if (a == kind) {
                    payload['notes'] = p['notes'];
                    expect(p[asset ? 'description' : 'name'], name);
                  } else {
                    expect(p['kind'], kind);
                    if (a == 'delete') {
                      deletes++;
                      await pending.future;
                      deleted = true;
                    } else {
                      expect(a, 'restore');
                      deleted = false;
                    }
                  }
                  version++;
                  return {'saved': true};
                },
              ),
            ),
          );
          await t.pumpAndSettle();
          await tap(t, key('edit-45'));
          final field = key('entry-notes');
          expect(find.text('وصف'), findsOneWidget);
          const text = 'وصف عربي ١٢، أبيض\nCode: 5 "A"';
          await t.enterText(field, text);
          await t.pumpAndSettle();
          await tap(t, find.text('حفظ التعديلات'));
          expect(payload['notes'], text);
          expect(find.text(text), findsOneWidget);
          final csv = utf8.decode(
            catalogCsv([
              {'payload': payload},
            ], asset),
          );
          expect(csv, contains('"وصف"'));
          expect(csv, contains(text.replaceAll('"', '""')));
          await tap(t, key('delete-45'));
          expect(find.text(name), findsNWidgets(2));
          if (asset) expect(find.textContaining('كل القطع'), findsOneWidget);
          await tap(t, find.text('إلغاء'));
          expect(deletes, 0);
          await tap(t, key('delete-45'));
          final confirm = key('catalog-confirm');
          await t.tap(confirm);
          await t.tap(confirm);
          await t.pump();
          expect(deletes, 1);
          pending.complete({});
          await t.pumpAndSettle();
          expect(key('edit-45'), findsNothing);
          await tap(t, key('catalog-trash'));
          expect(key('delete-45'), findsNothing);
          expect(key('print-45'), findsNothing);
          await tap(t, key('restore-45'));
          await tap(t, key('catalog-confirm'));
          expect(deleted, isFalse);
          await tap(t, key('catalog-trash'));
          await tap(t, key('edit-45'));
          expect(find.text(text), findsWidgets);
          await t.enterText(field, '');
          await t.pumpAndSettle();
          await tap(t, find.text('حفظ التعديلات'));
          expect(payload['notes'], '');
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
