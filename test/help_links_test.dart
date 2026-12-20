import 'package:agronova/core/design.dart';
import 'package:agronova/core/help_links.dart';
import 'package:agronova/core/tutorials.dart';
import 'package:agronova/core/workspace_route.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _library = [
  Tutorial(
    'finance',
    'تهيئة الحسابات',
    'الأستاذ العام',
    35,
    'حسابات',
    'abcdefghij0',
  ),
  Tutorial('pivot', 'إضافة بيفوت', 'التركيبات', 45, 'بيفوت', 'abcdefghij1'),
];

void main() {
  test('all 12 category links are stable and round trip', () async {
    final parser = WorkspaceRouteParser();
    expect(
      HelpLinks.share(null).toString(),
      'https://agro-sys-v2.vercel.app/help',
    );
    expect(HelpLinks.categories.values.toSet().length, 12);
    for (final entry in HelpLinks.categories.entries) {
      final link = HelpLinks.share(entry.value);
      expect(
        link.toString(),
        'https://agro-sys-v2.vercel.app/help/${entry.key}',
      );
      final uri = await parser.parseRouteInformation(
        RouteInformation(uri: link),
      );
      expect(HelpLinks.category(uri), entry.value);
      expect(parser.restoreRouteInformation(uri).uri.path, link.path);
    }
    for (final (raw, result) in [
      ('/help/', '/help'),
      ('/help/FINANCE/?private=secret', '/help/finance'),
      ('/help/unknown', '/help'),
      ('/help/finance/invalid', '/help'),
      ('/settings/site-workers?site=one', '/settings/site-workers?site=one'),
    ]) {
      expect(
        (await parser.parseRouteInformation(
          RouteInformation(uri: Uri.parse(raw)),
        )).toString(),
        result,
      );
    }
  });

  for (final width in [360.0, 1350.0]) {
    testWidgets(
      'shared category waits for access and copies a clean URL at $width',
      (t) async {
        appLanguage.value = 'ar';
        await t.binding.setSurfaceSize(Size(width, 840));
        addTearDown(() => t.binding.setSurfaceSize(null));
        String? copied;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = call.arguments['text'];
            }
            return null;
          },
        );
        addTearDown(
          () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        var loads = 0;
        late final WorkspaceRouter router;
        router = WorkspaceRouter(
          (uri, go) => Scaffold(body: Text('workspace ${uri.path}')),
          helpBuilder: (uri, query) => TutorialPage(
            initialQuery: query,
            initialCategory: HelpLinks.category(uri),
            onCategoryChanged: (name) => router.go(HelpLinks.route(name)),
            load: () async {
              loads++;
              return _library;
            },
          ),
        );
        addTearDown(router.dispose);
        final provider = PlatformRouteInformationProvider(
          initialRouteInformation: RouteInformation(
            uri: Uri.parse('/help/finance'),
          ),
        );
        addTearDown(provider.dispose);
        await t.pumpWidget(
          MaterialApp.router(
            theme: agronovaTheme(),
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            routeInformationParser: WorkspaceRouteParser(),
            routeInformationProvider: provider,
            routerDelegate: router,
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(TutorialPage), findsNothing);
        expect(loads, 0);
        router.setWorkspaceReady(true);
        await t.pumpAndSettle();
        expect(find.text('تهيئة الحسابات'), findsWidgets);
        expect(find.text('إضافة بيفوت'), findsNothing);
        final copy = find.byKey(const Key('copy-help-link'));
        await t.enterText(
          find.byKey(const Key('video-search')),
          'private search',
        );
        await t.tap(copy);
        await t.pumpAndSettle();
        expect(copied, 'https://agro-sys-v2.vercel.app/help/finance');
        expect(find.text('تم نسخ رابط القسم'), findsOneWidget);
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.text('التركيبات').last);
        await t.pumpAndSettle();
        expect(router.currentConfiguration.path, '/help/installations');
        expect(provider.value.uri.path, '/help/installations');
        expect(find.text('إضافة بيفوت'), findsWidgets);
        expect(find.text('تهيئة الحسابات'), findsNothing);
        expect(loads, 1);
        await router.setNewRoutePath(Uri.parse('/help/finance'));
        await t.pumpAndSettle();
        expect(find.text('تهيئة الحسابات'), findsWidgets);
        expect(find.text('إضافة بيفوت'), findsNothing);
        await router.setNewRoutePath(Uri.parse('/help'));
        await t.pumpAndSettle();
        await t.tap(copy);
        await t.pumpAndSettle();
        expect(copied, 'https://agro-sys-v2.vercel.app/help');
        expect(find.text('إضافة بيفوت'), findsWidgets);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(router.currentConfiguration.path, '/');
        expect(find.byType(TutorialPage), findsNothing);
        router.go(Uri.parse('/settings/housing?site=one'));
        await t.pumpAndSettle();
        final ctx = t.element(find.text('workspace /settings/housing'));
        showDialog<void>(
          context: ctx,
          builder: (context) => AlertDialog(
            content: TextButton(
              onPressed: () => openTutorials(context, query: 'بيفوت'),
              child: const Text('open help'),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('open help'));
        await t.pumpAndSettle();
        expect(router.currentConfiguration.toString(), '/help');
        expect(find.text('إضافة بيفوت'), findsWidgets);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(find.text('open help'), findsOneWidget);
        expect(
          router.currentConfiguration.toString(),
          '/settings/housing?site=one',
        );
        expect(t.takeException(), isNull);
      },
    );
  }
}
