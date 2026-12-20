import 'package:agronova/core/design.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    bool arabic = false,
    int elapsed = 0,
    bool empty = false,
  }) async {
    appLanguage.value = arabic ? 'ar' : 'en';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(arabic ? 340 : 1200, 900);
    addTearDown(() {
      appLanguage.value = 'ar';
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(appLanguage.value),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: agronovaTheme(reduceMotion: true, finance: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(arabic ? 2 : 1)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => OutlinedButton(
              onPressed: () => showAssetForecast(
                context,
                body: empty
                    ? {}
                    : {
                        'cost': '1200000',
                        'residual': '0',
                        'day': '2026-01-01',
                        'life': '60',
                        'months': elapsed,
                        'accumulated': '${elapsed * 20000}',
                        'number': 'PUMP-1',
                      },
                scale: 2,
                currency: 'EGP',
              ),
              child: const Text('Test'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Test'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    final target = find.text(name);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Preview uses the live reserve and can model a new schedule', (
    t,
  ) async {
    await open(t, elapsed: 2);
    expect(find.text('11600.00'), findsOneWidget);
    expect(find.text('2026-03'), findsWidgets);
    await tap(t, 'Recalculate from service date');
    expect(find.text('11600.00'), findsNothing);
    await tap(t, 'Mid-month');
    await tap(t, 'Calculate');
    expect(find.text('2031-01'), findsOneWidget);
    expect(find.text('1–12 / 61'), findsOneWidget);
    await tap(t, 'Next');
    expect(find.text('13–24 / 61'), findsOneWidget);
    await tap(t, 'Close');
    expect(find.text('Depreciation preview'), findsNothing);
  });
  testWidgets('Standalone Arabic preview accepts eastern digits at 200% text', (
    t,
  ) async {
    await open(t, arabic: true, empty: true);
    await tap(t, 'احسب');
    expect(find.textContaining('أدخل عمراً'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).at(0), '١٢٠٠٠');
    await t.enterText(find.byType(TextFormField).at(2), '٦٠');
    await t.enterText(find.byType(TextFormField).at(3), '٢٠٢٦-٠١-٠١');
    await tap(t, 'منتصف الشهر');
    await tap(t, 'احسب');
    expect(find.text('1–12 / 61'), findsOneWidget);
    expect(find.text('2031-01'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
