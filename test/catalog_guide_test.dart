import 'package:agronova/core/assistant_panel.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/help_links.dart';
import 'package:agronova/core/tutorials.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_entry_test.dart' show app;

void main() {
  final model = WorkflowAssistant();
  final films = [
    for (final task in [
      'asset',
      'quantity',
      'item',
      'edit',
      'cost',
      'specs',
      'print',
      'csv',
      'pages',
    ])
      Tutorial('manager-$task', 'درس $task', 'المخزون', 45, '', 'abcdefghijk'),
  ];
  setUp(() => appLanguage.value = 'ar');

  test('Accounting life is separate from a warehouse life estimate', () {
    final page = guide('فئات الأصول', topic: GuideTopic.assetBook);
    for (final query in ['العمر الافتراضي للفئة', 'useful life in years']) {
      final reply = model.reply(query, page);
      expect(reply.topic, GuideTopic.assetBook);
      expect(reply.text, contains('بالسنوات'));
      expect(reply.text, contains('جدول الإهلاك'));
      expect(findTutorials(films, query), isEmpty);
      expect(
        findTutorials([
          ...films,
          Tutorial('asset', 'محاسبة الأصل', 'الأصول', 45, '', 'abcdefghijk'),
        ], query).first.slug,
        'asset',
      );
    }
  });

  test('Description and deletion guidance in the two registers', () {
    final page = guide('سجل الأصول', topic: GuideTopic.companyAssets);
    for (final q in ['وصف الصنف', 'فين أكتب وصف الأصل؟', 'add description']) {
      expect(model.reply(q, page).text, contains('«وصف»'));
    }
    for (final q in [
      'إزاي احذف صنف؟',
      'استرجاع أصل',
      'how do I delete an item?',
    ]) {
      expect(model.reply(q, page).text, contains('«المحذوفات»'));
    }
    expect(model.reply('delete my invoice', page).topic, isNull);
  });

  test('Arabic and English task searches match the answer and the video', () {
    final screen = guide('سجل الأصناف', topic: GuideTopic.inventoryItem);
    for (final e in {
      'ليه ظاهر ٢٠ صنف بس؟': (GuideTopic.registerSearch, 'pages', '٢٠ سجل'),
      'إزاي أطبع ٤٠٠ ملصق باركود؟': (
        GuideTopic.labelPrint,
        'print',
        'تصدير PDF',
      ),
      'فين باقي الأصناف؟': (GuideTopic.registerSearch, 'pages', '٢٠ سجل'),
      'نسخ رابط السجل': (GuideTopic.registerSearch, 'pages', 'شريط العنوان'),
      'تصدير CSV': (GuideTopic.registerExport, 'csv', '«تصدير CSV»'),
      'Export CSV': (GuideTopic.registerExport, 'csv', '«تصدير CSV»'),
      'تصدير النتائج CSV': (GuideTopic.registerExport, 'csv', 'تصدير الكل CSV'),
      'Export filtered items': (
        GuideTopic.registerExport,
        'csv',
        'تصدير النتائج CSV',
      ),
      'إزاي أعدل صنف؟': (GuideTopic.registerEdit, 'edit', 'حفظ التعديلات'),
      'فين سعر الشراء؟': (GuideTopic.purchasePrice, 'cost', 'سعر شراء الوحدة'),
      'طباعة باركود الصنف': (GuideTopic.labelPrint, 'print', 'تصدير PDF'),
      'طباعة باركود الأصل': (GuideTopic.labelPrint, 'asset', 'تصدير PDF'),
      'إزاي أزود كمية الأصل من ١ لـ ٣؟': (
        GuideTopic.assetQuantity,
        'quantity',
        'بالكمية',
      ),
      'راجع الرقم المسلسل': (
        GuideTopic.assetQuantity,
        'edit',
        'بالرقم المسلسل',
      ),
      'How do I increase asset qty?': (
        GuideTopic.assetQuantity,
        'quantity',
        'الباركود',
      ),
      'العمر المتوقع بالسنوات': (GuideTopic.assetSpecs, 'specs', 'بالسنوات'),
      'Estimated life in years': (GuideTopic.assetSpecs, 'specs', 'بالسنوات'),
      'فين مقاسات الأصل؟': (GuideTopic.assetSpecs, 'specs', 'المواصفات'),
      'اضيف تصنيف جديد': (GuideTopic.inventoryChoices, 'item', 'إضافة للقائمة'),
    }.entries) {
      final (answer, slug, text) = e.value;
      final reply = model.reply(e.key, screen);
      expect(reply.topic, answer, reason: e.key);
      expect(reply.text, contains(text));
      expect(
        findTutorials(films, e.key).first.slug,
        'manager-$slug',
        reason: e.key,
      );
      expect(
        findTutorials(films, e.key, topic: reply.topic).first.slug,
        'manager-$slug',
        reason: e.key,
      );
    }
    expect(
      findTutorials(
        films,
        'وبعدين؟',
        topic: GuideTopic.registerExport,
      ).first.slug,
      'manager-csv',
    );
    expect(model.reply('هل تم تعديل سعر الشراء؟', screen).topic, isNull);
  });

  test(
    'shared asset link includes relevant register films once and respects the server scope',
    () {
      final assets = HelpLinks.category(Uri.parse('/help/assets'));
      expect(assets, 'الأصول');
      expect(
        findTutorials(films, '', category: assets).map((f) => f.slug),
        unorderedEquals([
          'manager-asset',
          'manager-quantity',
          'manager-specs',
          'manager-edit',
          'manager-csv',
          'manager-pages',
        ]),
      );
      expect(findTutorials(films, '').length, films.length);
      final limited = [
        Tutorial('entry-register', 'سجل', 'المخزون', 40, '', 'abcdefghijl'),
      ];
      expect(
        findTutorials(limited, 'تصدير الكل CSV').single.slug,
        'entry-register',
      );
      expect(findTutorials(limited, 'سعر الشراء'), isEmpty);
    },
  );

  testWidgets(
    'standalone warehouse manager can open contextual help and preserve their register',
    (t) async {
      var ready = false;
      await t.pumpWidget(
        app(
          CatalogGate(
            location: Uri(path: '/assets'),
            fallback: const Text('no access'),
            userId: 'demo',
            signOut: () {},
            onAccess: (active) => ready = active,
            request: (action, input) async => action == 'context'
                ? {
                    'manager': true,
                    'registers': true,
                    'active': true,
                    'details': true,
                    'warehouse': 'demo',
                    'name': 'employee',
                  }
                : {'rows': [], 'more': false},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(ready, isTrue);
      expect(find.text('سجل الأصول'), findsWidgets);
      await t.tap(find.byIcon(Icons.auto_awesome_outlined));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-videos')), findsOneWidget);
      expect(find.text(GuideTopic.companyAssets.question), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'فين سعر الشراء؟',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.textContaining('سعر شراء الوحدة'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );
}
