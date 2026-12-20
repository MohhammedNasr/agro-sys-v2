import 'dart:async';

import 'package:agronova/core/design.dart';
import 'package:agronova/features/sign_in.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _email = find.byKey(const Key('login-email'));
final _password = find.byKey(const Key('login-password'));
final _eye = find.byKey(const Key('password-visibility'));
final _submit = find.byKey(const Key('login-submit'));

EditableText _editable(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );

Future<void> _showSignIn(
  WidgetTester t, {
  String language = 'ar',
  Size size = const Size(1366, 768),
  double scale = 1,
  Future<void> Function(String, String)? authenticate,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  appLanguage.value = language;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(() => appLanguage.value = 'ar');
  await t.pumpWidget(
    ValueListenableBuilder(
      valueListenable: appLanguage,
      builder: (_, lang, _) => MaterialApp(
        theme: agronovaTheme(),
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: SignInPage(authenticate: authenticate ?? (_, _) async {}),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  for (final lang in ['ar', 'en']) {
    testWidgets(
      'Password control stays inside its field and preserves input in $lang',
      (t) async {
        await _showSignIn(t, language: lang);
        final rtl = lang == 'ar';
        final text = t.element(_password).l10n;
        expect(find.byTooltip(text.showPassword), findsOneWidget);
        final field = t.getRect(_password);
        final hit = t.getRect(_eye);
        expect(hit.width, greaterThanOrEqualTo(48));
        expect(hit.height, greaterThanOrEqualTo(48));
        expect(hit.center.dy, closeTo(field.center.dy, 1));
        expect(
          hit.center.dx,
          rtl ? lessThan(field.center.dx) : greaterThan(field.center.dx),
        );
        expect(hit.left, greaterThan(field.left));
        expect(hit.right, lessThan(field.right));
        final button = t.widget<IconButton>(_eye);
        expect(button.style?.backgroundColor?.resolve({}), Colors.transparent);
        expect(_editable(t, _password).obscureText, isTrue);
        await t.enterText(_email, 'staff@example.com');
        await t.testTextInput.receiveAction(TextInputAction.next);
        await t.pumpAndSettle();
        expect(_editable(t, _password).focusNode.hasFocus, isTrue);
        await t.enterText(_password, 'Test-438');
        final input = _editable(t, _password).controller;
        input.selection = const TextSelection.collapsed(offset: 4);
        await t.pump();
        await t.tap(_eye);
        await t.pumpAndSettle();
        expect(_editable(t, _password).obscureText, isFalse);
        expect(find.byTooltip(text.hidePassword), findsOneWidget);
        expect(input.text, 'Test-438');
        expect(input.selection.baseOffset, 4);
        expect(t.getRect(_password), field);
        await t.tap(_eye);
        await t.pumpAndSettle();
        expect(_editable(t, _password).obscureText, isTrue);
        expect(input.text, 'Test-438');
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('Keyboard navigation reaches the eye in $lang', (t) async {
      await _showSignIn(t, language: lang);
      expect(_editable(t, _email).focusNode.hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(_editable(t, _password).focusNode.hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(_editable(t, _password).obscureText, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(_editable(t, _password).obscureText, isTrue);
    });

    testWidgets(
      'Labels, errors and submit stay reachable with large $lang text and keyboard',
      (t) async {
        await _showSignIn(
          t,
          language: lang,
          size: const Size(320, 640),
          scale: 2,
        );
        final text = t.element(_email).l10n;
        expect(find.text(text.workEmail), findsOneWidget);
        expect(find.text(text.password), findsOneWidget);
        expect(find.byType(Image), findsNothing);
        await t.ensureVisible(_email);
        await t.pumpAndSettle();
        expect(_email.hitTestable(), findsOneWidget);
        await t.tap(_email);
        t.view.viewInsets = const FakeViewPadding(bottom: 240);
        addTearDown(t.view.resetViewInsets);
        await t.pumpAndSettle();
        await t.ensureVisible(_submit);
        await t.pumpAndSettle();
        expect(_submit.hitTestable(), findsOneWidget);
        await t.tap(_submit);
        await t.pumpAndSettle();
        expect(find.text(text.invalidEmail), findsOneWidget);
        expect(find.text(text.passwordRequired), findsOneWidget);
        await t.ensureVisible(_eye);
        await t.pumpAndSettle();
        expect(_eye.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Resizing, changing language and returning to the app preserve the form',
    (t) async {
      await _showSignIn(t);
      await t.enterText(_email, 'staff@example.com');
      await t.enterText(_password, 'Case-sensitive 8');
      await t.tap(_eye);
      await t.pumpAndSettle();
      expect(_editable(t, _password).obscureText, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(_editable(t, _password).obscureText, isTrue);
      t.view.physicalSize = const Size(390, 844);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('switch-language')));
      await t.pumpAndSettle();
      expect(find.text('Work email'), findsOneWidget);
      expect(_editable(t, _email).controller.text, 'staff@example.com');
      expect(_editable(t, _password).controller.text, 'Case-sensitive 8');
      expect(find.byTooltip('Show password'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Enter submits once and masks the password while signing in', (
    t,
  ) async {
    final wait = Completer<void>();
    final calls = <(String, String)>[];
    await _showSignIn(
      t,
      authenticate: (email, password) {
        calls.add((email, password));
        return wait.future;
      },
    );
    await t.enterText(_email, '  user@example.com ');
    await t.enterText(_password, '  input!');
    await t.tap(_eye);
    await t.pumpAndSettle();
    await t.showKeyboard(_password);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.tap(_submit);
    await t.pump();
    expect(_editable(t, _password).obscureText, isTrue);
    expect(t.widget<IconButton>(_eye).onPressed, isNull);
    expect(t.widget<FilledButton>(_submit).onPressed, isNull);
    expect(calls, [('user@example.com', '  input!')]);
    wait.complete();
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(_submit).onPressed, isNotNull);
  });
}
