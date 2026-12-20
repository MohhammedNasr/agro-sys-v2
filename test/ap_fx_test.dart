import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agronova/l10n/app_localizations.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/core/ap_fx.dart';

void main() {
  ApFxQuote quote(String rate, {int applied = 0, int paid = 5000000}) =>
      ApFxQuote(
        usd: BigInt.from(5000000),
        invoiceRate: '55',
        gross: BigInt.from(275000000),
        previous: BigInt.from(applied),
        paid: BigInt.from(paid),
        paymentRate: rate,
        scale: 2,
      );
  test('EGP supplier loss, gain and exact settlement', () {
    expect(quote('٦٠').account, '540001');
    expect(quote('60').loss, BigInt.from(25000000));
    expect(quote('52').account, '430001');
    expect(quote('52').loss, BigInt.from(-15000000));
    expect(quote('55').account, isNull);
    expect(quote('58', paid: 2000000).loss, BigInt.from(6000000));
    expect(
      quote('60', applied: 2000000, paid: 3000000).loss,
      BigInt.from(15000000),
    );
    expect(() => quote('0'), throwsFormatException);
    expect(() => quote('60', applied: 1), throwsFormatException);
    expect(apFxAmount(BigInt.from(100), '55.005', 2), BigInt.from(5501));
  });
  test('fractional rate rounding clears all AP cents', () {
    final usd = BigInt.from(3);
    final gross = apFxAmount(usd, '50.33333333', 2);
    final releases = [
      for (int i = 0; i < 3; i++)
        ApFxQuote(
          usd: usd,
          invoiceRate: '50.33333333',
          gross: gross,
          previous: BigInt.from(i),
          paid: BigInt.one,
          paymentRate: '50',
          scale: 2,
        ).released,
    ];
    expect(releases.reduce((a, b) => a + b), gross);
  });
  testWidgets(
    'USD payment previews both signs, selects bank and opens the draft',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1350);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map? body;
      int? reviewed;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ApFxSettlement(
                invoice: {
                  'id': 5,
                  'body': {
                    'number': 'INV5',
                    'usd': '5000000',
                    'invoiceRate': '55',
                    'total': '275000000',
                  },
                },
                setup: {
                  'ledger': {'scale': 2},
                  'values': {
                    '2': {
                      '100001': ['EGPBank', 'Asset'],
                      '430001': ['FX gain', 'Revenue'],
                      '540001': ['FX loss', 'Expense'],
                    },
                  },
                },
                request: (action, data) async {
                  if (action == 'ap_fx_history') return [];
                  expect(action, 'ap_fx_save');
                  body = data;
                  return {'id': 7};
                },
                review: (id) => reviewed = id,
                confirm: (title, message, ok) async => true,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('fx-open')));
      await tester.pumpAndSettle();
      final rate = find.byType(TextFormField).last;
      await tester.enterText(rate, '60');
      await tester.pumpAndSettle();
      expect(find.textContaining('540001'), findsOneWidget);
      await tester.enterText(rate, '55');
      await tester.pumpAndSettle();
      expect(find.textContaining('540001'), findsNothing);
      expect(find.textContaining('430001'), findsNothing);
      await tester.enterText(rate, '52');
      await tester.pumpAndSettle();
      expect(find.textContaining('430001'), findsOneWidget);
      await tester.tap(
        find.textContaining('bank account').evaluate().isNotEmpty
            ? find.textContaining('bank account')
            : find.textContaining('حساب البنك'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('EGPBank').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fx-save')));
      await tester.pumpAndSettle();
      expect(reviewed, 7);
      expect(body?['input']['bank'], '100001');
      expect(body?['expectedCash'], '260000000');
      expect(body?['expectedReleased'], '275000000');
      tester.view.physicalSize = const Size(380, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
