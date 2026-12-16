import 'package:agronova/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const email = String.fromEnvironment('AGR_SMOKE_EMAIL');
  const password = String.fromEnvironment('AGR_SMOKE_PASSWORD');
  const apiUrl = String.fromEnvironment('SUPABASE_URL');
  final host = Uri.tryParse(apiUrl)?.host;

  testWidgets(
    'administrator signs in, opens Contracts, and signs out',
    skip: email.isEmpty || password.isEmpty,
    (tester) async {
      expect(host, anyOf('127.0.0.1', 'localhost', '::1'));
      await app.main();
      await tester.pumpAndSettle();

      final emailField = find.byKey(const Key('login-email'));
      final passwordField = find.byKey(const Key('login-password'));
      final login = find.byKey(const Key('login-submit'));

      await tester.enterText(emailField, email);
      await tester.enterText(passwordField, password);
      await tester.ensureVisible(login);
      await tester.tap(login);
      await _waitFor(tester, find.byTooltip('القائمة'));

      final menu = find.byTooltip('القائمة');
      expect(menu, findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      await tester.tap(
        find.descendant(
          of: drawer,
          matching: find.byKey(const ValueKey('nav-settings')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-contracts')));
      await tester.pumpAndSettle();
      final register = find.text('العقود');
      expect(register, findsOneWidget);
      expect(Directionality.of(tester.element(register)), TextDirection.rtl);
      expect(find.text('تعذّر تحميل العقود.'), findsNothing);
      expect(find.text('إضافة عقد'), findsOneWidget);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('تسجيل الخروج'));
      await _waitFor(tester, login);
      expect(find.text('العقود'), findsNothing);
      expect(find.text('الملخص التنفيذي'), findsNothing);
    },
  );
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
  await tester.pumpAndSettle();
}
