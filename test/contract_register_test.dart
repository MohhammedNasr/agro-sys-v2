import 'dart:async';

import 'package:agronova/core/design.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/features/contracts.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnusedRepository extends Fake implements WorkspaceRepository {}

class _RegisterController extends WorkspaceController {
  _RegisterController() : super(_UnusedRepository());

  final requests =
      <
        ({String query, int page, String? status, DateTime? from, DateTime? to})
      >[];

  void backgroundUpdate() {
    quietUpdate = true;
    lastUpdatedAt = DateTime(2026, 11, 19, 12, requests.length);
    notifyListeners();
  }

  final responses = <Completer<ContractRegisterPage>>[];

  @override
  bool get hasCompany => true;

  @override
  Company get company => Company.fromRow({
    'id': 'company',
    'name': 'شركة الاختبار',
    'code': 'TEST',
    'version': 1,
    'created_at': '2026-11-19T09:00:00Z',
  });

  @override
  Future<ContractRegisterPage> loadContractPage({
    String query = '',
    String? status,
    DateTime? startFrom,
    DateTime? startTo,
    ContractSort sort = ContractSort.reference,
    bool ascending = false,
    int page = 0,
    int pageSize = 30,
  }) {
    requests.add((
      query: query,
      page: page,
      status: status,
      from: startFrom,
      to: startTo,
    ));
    final response = Completer<ContractRegisterPage>();
    responses.add(response);
    return response.future;
  }

  void respond(int index, String reference, {int total = 1, int page = 0}) {
    responses[index].complete(
      ContractRegisterPage(
        records: [
          ContractRecord.fromRow({
            'id': reference,
            'company_id': 'company',
            'reference': reference,
            'title': 'تركيب جهاز ري',
            'client': 'شركة الاختبار',
            'kind': 'installation',
            'status': 'active',
            'scope': 'تركيب',
            'version': 1,
            'created_at': '2026-11-19T09:00:00Z',
          }),
        ],
        total: total,
        page: page,
      ),
    );
  }
}

Widget _screen(WorkspaceController controller) => MaterialApp(
  theme: agronovaTheme(),
  locale: const Locale('ar', 'EG'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: ContractsPage(controller: controller)),
);

void main() {
  late _RegisterController controller;

  setUp(() => controller = _RegisterController());
  tearDown(() => controller.dispose());

  testWidgets('search debounces input and ignores late network responses', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(controller));
    controller.respond(0, 'INITIAL');
    await tester.pumpAndSettle();
    final search = find.byType(TextField);

    await tester.enterText(search, 'ا');
    await tester.pump(const Duration(milliseconds: 120));
    await tester.enterText(search, 'احمد');
    await tester.pump(const Duration(milliseconds: 280));
    expect(controller.requests.map((r) => r.query), ['', 'احمد']);

    await tester.enterText(search, 'شركة');
    await tester.pump(const Duration(milliseconds: 280));
    expect(controller.requests.map((r) => r.query), ['', 'احمد', 'شركة']);
    controller.respond(2, 'NEW');
    await tester.pumpAndSettle();
    controller.respond(1, 'OLD');
    await tester.pumpAndSettle();
    expect(find.text('NEW'), findsOneWidget);
    expect(find.text('OLD'), findsNothing);
  });

  testWidgets(
    'page changes send the page index and display the returned rows',
    (tester) async {
      await tester.pumpWidget(_screen(controller));
      controller.respond(0, '0007-A', total: 32);
      await tester.pumpAndSettle();

      final next = find.byTooltip('الصفحة التالية');
      await tester.ensureVisible(next);
      await tester.tap(next);
      expect(controller.requests.last.page, 1);
      controller.respond(1, '0008-A', total: 32, page: 1);
      await tester.pumpAndSettle();
      expect(find.text('0008-A'), findsOneWidget);
      expect(find.text('0007-A'), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_forward_rounded),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets('start dates preserve status, query and inclusive equal bounds', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(controller));
    controller.respond(0, 'INITIAL');
    await tester.pumpAndSettle();

    final search = find.byType(TextField);
    await tester.enterText(search, 'تركيب');
    await tester.pump(const Duration(milliseconds: 280));
    controller.respond(1, 'QUERY');
    await tester.pumpAndSettle();
    await tester.tap(find.text('كل الحالات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نشط').last);
    await tester.pump(const Duration(milliseconds: 300));
    controller.respond(2, 'ACTIVE');
    await tester.pumpAndSettle();

    await tester.tap(find.text('تصفية بتاريخ البدء'));
    await tester.pumpAndSettle();
    final dates = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(dates.at(0), '٢٠٢٦/١١/١٩');
    await tester.enterText(dates.at(1), '2026/11/18');
    await tester.tap(find.text('تطبيق التصفية'));
    await tester.pumpAndSettle();
    expect(find.text('تاريخ نهاية النطاق يسبق بدايته.'), findsOneWidget);
    expect(controller.requests, hasLength(3));

    await tester.enterText(dates.at(1), '2026/11/19');
    await tester.tap(find.text('تطبيق التصفية'));
    await tester.pump();
    expect(controller.requests.last, (
      query: 'تركيب',
      page: 0,
      status: 'active',
      from: DateTime(2026, 11, 19),
      to: DateTime(2026, 11, 19),
    ));
    controller.respond(3, 'DATE');
    await tester.pumpAndSettle();
    expect(find.text('DATE'), findsOneWidget);

    await tester.tap(find.byTooltip('مسح تصفية التاريخ'));
    expect(controller.requests.last.from, isNull);
    expect(controller.requests.last.to, isNull);
    controller.respond(4, 'CLEARED');
    await tester.pumpAndSettle();
    expect(find.text('CLEARED'), findsOneWidget);
  });

  testWidgets('hidden register defers polling until it is visible', (
    tester,
  ) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar', 'EG'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: visible,
            child: ContractsPage(controller: controller),
            builder: (_, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
          ),
        ),
      ),
    );
    controller.respond(0, 'INITIAL');
    await tester.pumpAndSettle();
    visible.value = false;
    await tester.pumpAndSettle();
    controller.backgroundUpdate();
    await tester.pump();
    expect(controller.requests.length, 1);

    visible.value = true;
    await tester.pump();
    expect(controller.requests.length, 2);
    expect(find.text('INITIAL'), findsOneWidget);
    controller.respond(1, 'UPDATED');
    await tester.pumpAndSettle();
    expect(find.text('UPDATED'), findsOneWidget);
  });

  testWidgets(
    'workspace refresh retains register rows and hides background errors',
    (tester) async {
      await tester.pumpWidget(_screen(controller));
      controller.respond(0, 'INITIAL');
      await tester.pumpAndSettle();

      controller.backgroundUpdate();
      await tester.pump();
      expect(find.text('INITIAL'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      controller.responses.last.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('INITIAL'), findsOneWidget);
      expect(
        find.text(
          AppLocalizations.of(
            tester.element(find.byType(ContractsPage)),
          ).ctrRegisterLoadError,
        ),
        findsNothing,
      );

      controller.backgroundUpdate();
      controller.respond(2, 'UPDATED');
      await tester.pumpAndSettle();
      expect(find.text('UPDATED'), findsOneWidget);
    },
  );
}
