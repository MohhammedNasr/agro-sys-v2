import 'package:agronova/core/design.dart';
import 'package:agronova/core/tutorials.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final videos = [
  Tutorial(
    'inventory',
    'إضافة صنف وتوليد الرمز والباركود',
    'المخزون',
    43,
    'باركود SKU توليد كود inventory',
    'abcdefghij0',
  ),
  Tutorial(
    'employees',
    'إضافة موظف وتحديد دوره',
    'البداية',
    40,
    'موظفين حساب صلاحيات employee',
    'abcdefghij1',
  ),
  Tutorial(
    'pivot',
    'إضافة بيفوت جديد',
    'التركيبات',
    34,
    'الزون زون نقطة بيفوت pivot',
    'abcdefghij2',
  ),
];
Future<List<Tutorial>> demo() async => videos;
void main() {
  test(
    'Arabic search normalizes spelling and rejects irrelevant questions',
    () {
      for (final q in [
        'أضَافة صِنف',
        'ازاي اضيف باركود',
        'SKU',
        'توليد الرمز',
      ]) {
        expect(findTutorials(videos, q).first.slug, 'inventory');
      }
      expect(findTutorials(videos, 'كيف اضيف بيفوت').first.slug, 'pivot');
      expect(findTutorials(videos, 'موظف').first.slug, 'employees');
      expect(findTutorials(videos, 'توقعات المطر'), isEmpty);
      expect(
        findTutorials(videos, '', category: 'البداية').single.slug,
        'employees',
      );
      expect(findTutorials(videos, 'كيف اضيف'), isEmpty);
    },
  );
  test('ignore invalid video URLs and duplicate ids', () {
    final row = {
      'slug': 'pivot',
      'video': 'abcdefghij2',
      'title': 'إضافة بيفوت',
      'seconds': 34,
      'keywords': 'pivot',
      'category': 'موقع',
    };
    expect(
      Tutorial.parse([
        row,
        row,
        {...row, 'slug': 'other', 'video': 'bad/unsafe?'},
        {...row, 'slug': 'extra', 'seconds': 1},
      ]).single.slug,
      'pivot',
    );
  });
  for (final (width, scale) in [(320.0, 2.0), (1366.0, 1.0)]) {
    testWidgets('RTL guide and chat video at $width / $scale', (t) async {
      appLanguage.value = 'ar';
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      Widget app(Widget child) => MaterialApp(
        theme: agronovaTheme(),
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: widget!,
        ),
        home: child,
      );
      await t.pumpWidget(app(const TutorialPage(load: demo)));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('video-search')), 'باركود');
      await t.pumpAndSettle();
      expect(find.text(videos[1].title), findsNothing);
      expect(find.text(videos[0].title), findsWidgets);
      await t.tap(find.text(videos.first.title).first);
      await t.pumpAndSettle();
      expect(find.byType(TutorialPlayer), findsOneWidget);
      expect(t.takeException(), isNull);
      if (width < 890) {
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('video-search')), findsOneWidget);
      }
      await t.pumpWidget(
        app(
          const Scaffold(
            body: SingleChildScrollView(
              child: ChatTutorials(query: 'pivot', load: demo),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text(videos.last.title));
      await t.pumpAndSettle();
      expect(find.byType(TutorialPlayer), findsOneWidget);
      expect(find.text('فتح على YouTube'), findsOneWidget);
      await t.tap(find.byTooltip('إغلاق الفيديو'));
      await t.pumpAndSettle();
      expect(find.byType(TutorialPlayer), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
