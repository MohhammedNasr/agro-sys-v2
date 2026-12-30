import 'package:agronova/core/assistant_panel.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'finance_test.dart' show fixture;
import 'projects_test.dart' as project;

void main() {
  final model = WorkflowAssistant();
  test(
    'Inventory guidance recognizes the Add item question in both languages',
    () {
      for (final q in [
        'how to use the inventory add item',
        'إزاي أضيف صنف للمخزون؟',
      ]) {
        expect(model.classify(q), GuideTopic.inventoryItem);
      }
      expect(
        model.classify('how do I add a category?'),
        GuideTopic.inventoryChoices,
      );
      expect(model.classify('Did my inventory item get approved?'), isNull);
    },
  );
  test(
    'Finder answers follow menu additions and removals without retaining routes',
    () {
      appLanguage.value = 'en';
      final actions = <(String, String)>[('Procurement', 'Purchase orders')];
      expect(
        model.locate('Where is Purchase orders?', actions),
        contains('Procurement → Purchase orders'),
      );
      actions.clear();
      expect(model.locate('Where is Purchase orders?', actions), isNull);
      actions.add(('النقدية', 'إنشاء البنوك'));
      appLanguage.value = 'ar';
      expect(
        model.locate('فين إنشاء البنوك؟', actions),
        contains('النقدية ← إنشاء البنوك'),
      );
      expect(model.classify('Is my contract signed?'), isNull);
    },
  );
  tearDown(() => appLanguage.value = 'ar');
  test(
    'Asset questions use the shared register and respect the current menu',
    () {
      for (final lang in ['ar', 'en']) {
        appLanguage.value = lang;
        final ar = lang == 'ar';
        final path = ar ? 'الأصول ← سجل الأصول' : 'Assets → Asset register';
        final menu = ar
            ? [('الأصول', 'سجل الأصول'), ('المخزون', 'سجل الأصناف')]
            : [('Assets', 'Asset register'), ('Inventory', 'Item register')];
        final screen = guide(menu.first.$2, topic: GuideTopic.companyAssets);
        for (final (query, topic) in [
          ('فين أسجل أصل ثابت؟', GuideTopic.companyAssets),
          ('How do I add a fixed asset?', GuideTopic.companyAssets),
          ('الأصول الثابتة', GuideTopic.companyAssets),
          ('How do I link an asset to the book?', GuideTopic.assetAccounting),
          ('How do I link an asset?', GuideTopic.assetAccounting),
          ('هل لازم أسجل الأصل مرتين؟', GuideTopic.assetAccounting),
          ('Who can see asset accounting?', GuideTopic.assetAccounting),
          ('إزاي أربط الأصل بالدفتر؟', GuideTopic.assetAccounting),
          ('مين مسؤول عن الإهلاك؟', GuideTopic.assetAccounting),
          ('Where are the asset reports?', GuideTopic.assetAccounting),
          ('كيف تستكمل الحسابات بيانات الأصل؟', GuideTopic.assetAccounting),
          ('How do I post an asset?', GuideTopic.assetPosting),
          ('الأصل مش ظاهر بعد الحفظ', GuideTopic.assetPosting),
          ('Copy asset register link', GuideTopic.registerSearch),
          ('فين سعر شراء الأصل؟', GuideTopic.purchasePrice),
          ('Where do I enter the asset unit price?', GuideTopic.purchasePrice),
        ]) {
          final result = model.reply(query, screen, directory: menu);
          expect(result.topic, topic, reason: query);
          expect(model.paths(query, menu, topic: topic), [path], reason: query);
          expect(model.paths(query, menu.skip(1), topic: topic), isEmpty);
        }
        final instructions = GuideTopic.assetAccounting.instructions!;
        expect(instructions, contains(ar ? '«المحاسبة»' : 'choose Accounting'));
        expect(
          instructions,
          contains(ar ? 'مدير المخزن' : 'Warehouse managers'),
        );
        expect(instructions, contains(ar ? 'ربطه يدويًا' : 'manual link'));
        expect(
          model
              .reply(
                'where is it',
                screen,
                directory: menu,
                previous: GuideTopic.assetAccounting,
              )
              .text,
          path,
        );
        expect(model.reply('هل تم ترحيل الأصل؟', screen).topic, isNull);
        expect(model.paths('edit item', menu, topic: GuideTopic.registerEdit), [
          ar ? 'المخزون ← سجل الأصناف' : 'Inventory → Item register',
        ]);
      }
    },
  );
  for (final lang in ['ar', 'en']) {
    test('Assistant recognizes its reviewed questions in $lang', () {
      appLanguage.value = lang;
      for (final topic in GuideTopic.values) {
        expect(model.classify(topic.question), topic, reason: topic.question);
      }
    });
  }
  test(
    'Unknown, unsafe, ambiguous and record-specific questions get no inferred reply',
    () {
      appLanguage.value = 'en';
      final snapshot = guide('AR', step: 'Known step');
      for (final q in [
        'Is INV-01 overdue?',
        'approve',
        'invoice',
        'what is my account balance',
        'What was posted yesterday?',
        'delete my invoice',
        'invoice or journal',
        'open period and create bank account',
        'ما هي ضريبة المشروع؟',
        'هل تم اعتماد فاتورتي',
        'how do i post a fraudulent journal',
        'what are the balances of customer ١٠١؟',
      ]) {
        expect(model.classify(q), isNull, reason: q);
        expect(
          model.answer(model.classify(q), snapshot),
          contains('can’t verify'),
        );
      }
      expect(
        model.answer(GuideTopic.next, guide('unsupported')),
        contains('can’t verify'),
      );
      expect(model.classify('what step is missing?'), GuideTopic.next);
      expect(model.classify('إزاي أسجل توقيع العقد؟'), GuideTopic.signature);
    },
  );

  test(
    'Guide understands everyday terms and keeps the thread across questions',
    () {
      final screen = guide(
        'أصناف المخزن',
        topic: GuideTopic.inventoryItem,
        step: 'أكمل الاسم',
      );
      for (final entry in {
        'فين أسجل كراسي الشركة والكمبيوتر؟': GuideTopic.companyAssets,
        'where can I enter our new office chairs?': GuideTopic.companyAssets,
        'Where do I register a laptop?': GuideTopic.companyAssets,
        'How do I move a laptop to another employee?': GuideTopic.assetMove,
        'الأصول ولا المخزون؟': GuideTopic.assetOrStock,
        'Do PCs go in inventory or assets?': GuideTopic.assetOrStock,
        'how can i make a barocde': GuideTopic.barcode,
        'ازاي اعمل باركود للصنف': GuideTopic.barcode,
        'عايز أضيف بيفوت جديد': GuideTopic.pivot,
        'فين الحضور اليومي': GuideTopic.attendance,
        'ازاي اسكن عامل في كرفان': GuideTopic.housing,
        'how do I record a signed FOE report': GuideTopic.handover,
        'شهادة COICO': GuideTopic.certificate,
        'How can I generate a unique SKU?': GuideTopic.sku,
      }.entries) {
        final result = model.reply(entry.key, screen);
        expect(
          result.topic,
          entry.value,
          reason: '${entry.key} → ${result.text}',
        );
        expect(result.text, entry.value.instructions);
      }
      expect(model.reply('ليه مش بيحفظ؟', screen).text, 'أكمل الاسم');
      expect(model.reply('مش عارفة احفظ الصنف ده', screen).text, 'أكمل الاسم');
      expect(
        model.reply('How do I send COICO batch 1?', screen).topic,
        GuideTopic.certificate,
      );
      expect(
        model.reply('ازاي ارسل الدفعة ٣ كويكو؟', screen).topic,
        GuideTopic.certificate,
      );
      expect(model.reply('هل تم إرسال الدفعة ٣ كويكو؟', screen).topic, isNull);
      expect(
        model
            .reply(
              'حفظته ومش لاقيه',
              screen,
              previous: GuideTopic.companyAssets,
            )
            .topic,
        GuideTopic.assetPosting,
      );
      const menu = [('المخزون', 'أصناف المخزن')];
      expect(
        model
            .reply(
              'ألاقيه فين؟',
              screen,
              previous: GuideTopic.sku,
              directory: menu,
            )
            .text,
        'المخزون ← أصناف المخزن',
      );
      expect(model.paths('barcode', menu, topic: GuideTopic.barcode), [
        'المخزون ← أصناف المخزن',
      ]);
      expect(
        model.paths('barcode', const [], topic: GuideTopic.barcode),
        isEmpty,
      );
      expect(
        model.reply('وبعدين؟', screen, previous: GuideTopic.barcode).topic,
        GuideTopic.itemApproval,
      );
      expect(model.reply('invoice', screen).choices, [
        GuideTopic.apInvoice,
        GuideTopic.arInvoice,
      ]);
      expect(
        model.reply('هل تم اعتماد فاتورتي', screen).text,
        contains('لا أستطيع'),
      );
      expect(
        model.paths('purchase ord', [('Procurement', 'Purchase orders')]),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'Live PR checks follow edits without transmitting questions or saving a form',
    (t) async {
      appLanguage.value = 'en';
      await t.binding.setSurfaceSize(const Size(1536, 920));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final finance = GlobalKey<FinanceHomeState>();
      final calls = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(reduceMotion: true),
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: GuideWorkspace(
              read: () => finance.currentState!.guidance,
              child: Column(
                children: [
                  const GuideButton(),
                  Expanded(
                    child: FinancePage(
                      key: finance,
                      company: 'Test',
                      admin: true,
                      request: (a, p) async {
                        calls.add(a);
                        if (a == 'load')
                          return {'setup': fixture, 'version': 1};
                        if (a == 'op_asset_items') {
                          return {
                            'items': [
                              {
                                'id': 1,
                                'code': 'P-1',
                                'name': 'Pump',
                                'uom': 'EA',
                              },
                            ],
                          };
                        }
                        if (a == 'op_list')
                          return <Map<String, dynamic>>[
                            {
                              'id': 1,
                              'kind': 'book',
                              'code': 'MAIN',
                              'state': 'active',
                              'body': {
                                'unit': 'BU1',
                                'description': 'Main corporate book',
                              },
                            },
                          ];
                        return <Map<String, dynamic>>[];
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      await tap(find.text('Procurement'));
      await tap(find.text('Purchase requisitions'));
      await tap(find.text('Create · Purchase requisitions'));
      await tap(find.byKey(const ValueKey('asset-pr-item')));
      await tap(find.text('P-1 · Pump · EA'));
      await t.enterText(find.byKey(const ValueKey('Description *')), '');
      await t.pumpAndSettle();
      final before = calls.toList();
      await tap(find.byTooltip('Ask AgroNova'));
      expect(find.text('Enter a reference.'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        "I'm stuck on this form",
      );
      await tap(find.byTooltip('Send question'));
      expect(
        find.textContaining('Enter a reference.', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const ValueKey('Reference *')), 'TEST-PR');
      await t.pumpAndSettle();
      expect(
        find.textContaining('Enter a reference.', findRichText: true),
        findsNothing,
      );
      expect(find.text("I'm stuck on this form"), findsOneWidget);
      expect(
        find.textContaining('Describe the requested', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const ValueKey('Description *')), 'Pump');
      await t.pumpAndSettle();
      expect(
        find.textContaining('positive unit price', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const ValueKey('Unit price *')), '37.99');
      await t.pumpAndSettle();
      expect(
        find.textContaining('Local checks passed', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'Can I suggest a supplier?',
      );
      await tap(find.byTooltip('Send question'));
      expect(
        find.textContaining('You may leave it blank.', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'Is this purchase authorized?',
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(
        find.textContaining('can’t verify', findRichText: true),
        findsOneWidget,
      );
      await tap(find.byTooltip('Close assistant'));
      expect(calls, before);
      expect(find.text('TEST-PR'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Project guide follows tabs and clears old answers', (t) async {
    await project.launch(t, project.projectSample());
    await project.tap(t, 'project-open-p');
    await t.tap(find.byTooltip('Ask AgroNova'));
    await t.pumpAndSettle();
    expect(find.text('Projects · Contracts'), findsOneWidget);
    await project.tap(t, 'project-tab-work');
    expect(find.text('Projects · Work breakdown'), findsOneWidget);
    expect(find.textContaining('Verifying an internal stage'), findsOneWidget);
    expect(find.text('Projects · Contracts'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Large Arabic questions can be sent and closed on a narrow screen',
    (t) async {
      await project.launch(
        t,
        project.projectSample(),
        language: 'ar',
        narrow: true,
      );
      await t.tap(find.byTooltip('اسأل أجرونوفا'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'توقيع العقد',
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(
        find.textContaining('تسجيل التوقيع', findRichText: true),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('إغلاق المساعد'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-question')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
