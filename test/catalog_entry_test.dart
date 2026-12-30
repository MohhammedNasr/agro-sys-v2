import 'dart:async';
import 'package:agronova/core/design.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/asset_inbox.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agronova/core/form_drafts.dart';

Widget app(Widget child) => MaterialApp(
  locale: const Locale('ar'),
  theme: agronovaTheme(),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: child,
);

class MemoryDraftStorage implements FormDraftStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

void main() {
  tearDown(() => FormDraftStore.testInstance = null);
  setUp(() {
    FormDraftStore.testInstance = FormDraftStore(MemoryDraftStorage());
    appLanguage.value = 'ar';
  });
  for (final size in [const Size(360, 740), const Size(1366, 768)]) {
    testWidgets('Limited inventory access and double submit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final response = Completer<Map<String, dynamic>>();
      final calls = <String>[];
      await tester.pumpWidget(
        app(
          CatalogGate(
            userId: 'test',
            signOut: () {},
            fallback: const Text('blocked'),
            request: (a, data) async {
              calls.add(a);
              if (a == 'context') {
                return {
                  'name': 'موظف',
                  'warehouse': 'المخزن الرئيسي',
                  'active': true,
                };
              }
              expect(data['code'], startsWith('SKU-'));
              expect(data['name'], 'حاسب');
              expect(data['uom'], 'EA');
              expect(data.keys, isNot(contains('serialOrigin')));
              expect(data.keys, isNot(contains('cost')));
              expect(data.keys, isNot(contains('store')));
              return response.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('إضافة صنف'), findsOneWidget);
      expect(find.text('إضافة أصل'), findsNothing);
      expect(find.text('سجل الأصناف'), findsNothing);
      for (final label in [
        'المالية',
        'الموظفون',
        'العقود',
        'الإعدادات',
        'تسجيل حركة',
        'إضافة مخزن',
        'أصول للمراجعة',
      ]) {
        expect(find.text(label), findsNothing);
      }
      await tester.tap(find.text('إضافة صنف'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('generate-code')));
      await tester.enterText(
        find.byKey(const ValueKey('entry-name')),
        'حاسب',
      );
      await tester.enterText(
        find.byKey(const ValueKey('entry-category')),
        'أجهزة',
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('entry-uom')), 'EA');
      final save = find.text('إرسال للمراجعة');
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();
      expect(calls, ['context', 'item']);
      response.complete({'saved': true});
      await tester.pumpAndSettle();
      expect(find.text('تم إرسال الصنف للاعتماد'), findsOneWidget);
      expect(find.textContaining('طباعة الباركود'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('No binding means no access', (tester) async {
    await tester.pumpWidget(
      app(
        CatalogGate(
          userId: 'test',
          signOut: () {},
          fallback: const Text('blocked'),
          request: (a, data) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('blocked'), findsOneWidget);
    expect(find.byType(CatalogEntryPage), findsNothing);
  });
  testWidgets('Unbooked assets can be read but not accepted without a book', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Scaffold(
          body: AssetInbox(
            book: '',
            request: (a, data) async {
              expect(a, 'inbox_list');
              return [
                {
                  'id': 1,
                  'payload': {
                    'number': 'PC-1',
                    'description': 'Laptop',
                    'units': '1',
                    'location': 'Office',
                  },
                  'warehouse': 'Main',
                },
              ];
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laptop'));
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.textContaining('فعّل دفتر'), findsOneWidget);
    expect(find.textContaining('إضافة إلى دفتر'), findsNothing);
  });
}
