import 'package:agronova/main.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('An unconfigured installation offers connection instructions', (
    tester,
  ) async {
    await tester.pumpWidget(const AgronovaApp());
    expect(find.text('إعداد الاتصال'), findsOneWidget);
    expect(find.text('الملخص'), findsNothing);
  });

  testWidgets('The app theme responds to the system motion setting', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pumpWidget(const AgronovaApp());
    final title = tester.element(find.text('إعداد الاتصال'));
    expect(
      Theme.of(title).filledButtonTheme.style?.animationDuration,
      Duration.zero,
    );

    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpAndSettle();
    expect(
      Theme.of(title).filledButtonTheme.style?.animationDuration,
      greaterThan(Duration.zero),
    );
  });

  testWidgets(
    'Sign-in failure retains the account and allows another attempt',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar', 'EG'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('ar', 'EG')],
          home: SignInPage(
            authenticate: (email, password) async {
              expect(email, 'person@example.com');
              if (++calls == 1) throw StateError('temporarily unavailable');
            },
          ),
        ),
      );
      for (final key in ['login-email', 'login-password']) {
        final field = find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(TextField),
        );
        expect(
          tester.widget<TextField>(field).decoration?.floatingLabelBehavior,
          FloatingLabelBehavior.always,
        );
      }
      await tester.enterText(
        find.byKey(const Key('login-email')),
        'person@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'local-test',
      );
      await tester.ensureVisible(find.byKey(const Key('login-submit')));
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('تحقّق من الاتصال'), findsOneWidget);
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.textContaining('تحقّق من الاتصال'), findsNothing);
    },
  );
}
