import 'package:agronova/core/design.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/core/workspace_route.dart';
import 'package:agronova/features/site_workforce.dart';
import 'package:agronova/features/contracts.dart';
import 'package:agronova/features/shell.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _created = '2026-11-19T09:00:00Z';

class _Repository extends Fake implements WorkspaceRepository {
  bool failRefresh = false;
  String employeeName = 'منى حسن';

  @override
  String get userId => 'staff';

  Future<List<Company>> listCompanies() async {
    if (failRefresh) throw Exception('network unavailable');
    return [
      for (final (id, name) in [
        ('first', 'المزارع الحديثة'),
        ('second', 'مزارع الوادي'),
      ])
        Company.fromRow({
          'id': id,
          'name': name,
          'code': id,
          'version': 1,
          'created_at': _created,
        }),
    ];
  }

  Future<List<Employee>> listEmployees(String id) async => [
    Employee.fromRow({
      'id': 'member-$id',
      'company_id': id,
      'user_id': userId,
      'name': employeeName,
      'email': 'staff@example.test',
      'role': id == 'first' ? 'manager' : 'viewer',
      'active': true,
      'version': 1,
      'created_at': _created,
    }),
  ];

  @override
  Future<WorkspaceSnapshot?> snapshot(
    String? preferred, {
    bool claim = false,
  }) async {
    final companies = await listCompanies();
    final company = companies.firstWhere(
      (c) => c.id == preferred,
      orElse: () => companies.first,
    );
    return WorkspaceSnapshot(
      company,
      (await listEmployees(company.id)).first,
      true,
      await contractCounts(company.id),
    );
  }

  @override
  Future<RecordPage<Company>> loadCompaniesPage({
    String query = '',
    int page = 0,
    int pageSize = 20,
  }) async {
    final records = (await listCompanies())
        .where((c) => c.name.contains(query))
        .toList();
    return RecordPage(records: records, total: records.length, page: 0);
  }

  List<ContractRecord> _records(String id) => [
    if (id == 'first') ...[
      _record(id, 'INS-0007-A', 'تركيب المحور الشرقي', 'active'),
      _record(id, 'INS-0006-B', 'تركيب المحور الغربي', 'draft'),
    ] else
      _record(id, 'INS-0005-C', 'تركيب مزارع الوادي', 'active'),
  ];

  Future<Map<String, int>> contractCounts(String companyId) async => {
    for (final status in ['active', 'draft'])
      status: _records(
        companyId,
      ).where((record) => record.status == status).length,
  };

  @override
  Future<ContractRegisterPage> loadContractPage(
    String companyId, {
    String query = '',
    String? status,
    DateTime? startFrom,
    DateTime? startTo,
    ContractSort sort = ContractSort.reference,
    bool ascending = false,
    int page = 0,
    int pageSize = 30,
  }) async {
    final search = contractSearchKey(query);
    final records = _records(companyId).where((record) {
      return (status == null || status == 'all' || record.status == status) &&
          [
            record.reference,
            record.title,
            record.client,
          ].any((value) => contractSearchKey(value).contains(search));
    }).toList();
    return ContractRegisterPage(
      records: records,
      total: records.length,
      page: 0,
    );
  }
}

ContractRecord _record(
  String companyId,
  String reference,
  String title,
  String status,
) => ContractRecord.fromRow({
  'id': reference,
  'company_id': companyId,
  'reference': reference,
  'title': title,
  'client': 'العميل',
  'kind': 'installation',
  'status': status,
  'scope': '',
  'version': 1,
  'created_at': _created,
});

Future<void> _pumpShell(
  WidgetTester tester,
  WorkspaceController controller, {
  double textScale = 1,
  bool reduceMotion = false,
  Future<void> Function()? onSignOut,
}) async {
  await controller.refresh();
  await tester.pumpWidget(
    MaterialApp(
      theme: agronovaTheme(),
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [Locale('ar', 'EG')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          if (!controller.hasCompany) return const SizedBox.shrink();
          return WorkspaceShell(
            key: ValueKey(controller.company.id),
            controller: controller,
            onSignOut: onSignOut ?? () async {},
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _goToSettings(WidgetTester tester) async {
  final settings = find.byKey(const Key('nav-settings'));
  if (settings.evaluate().isEmpty) {
    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
  }
  await tester.tap(settings);
  await tester.pumpAndSettle();
}

Future<void> _openSetting(WidgetTester tester, String section) async {
  final link = find.byKey(ValueKey('settings-$section'));
  await tester.ensureVisible(link);
  await tester.tap(link);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Account identity and sign-out stay distinct in the sidebar and the enlarged drawer',
    (tester) async {
      const name = 'نصر عبد الرحمن أحمد';
      final repository = _Repository()..employeeName = name;
      final controller = WorkspaceController(repository);
      addTearDown(controller.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      try {
        var signOuts = 0;
        Future<void> signOut() async {
          signOuts++;
        }

        await tester.binding.setSurfaceSize(const Size(1366, 768));
        await _pumpShell(tester, controller, onSignOut: signOut);
        final identity = find.bySemanticsLabel('$name، مدير');
        final exit = find.widgetWithText(TextButton, 'تسجيل الخروج');
        expect(identity, findsOneWidget);
        expect(
          tester.getRect(exit).top - tester.getRect(identity).bottom,
          greaterThanOrEqualTo(8),
        );
        expect(tester.getSize(exit).height, greaterThanOrEqualTo(48));

        await tester.binding.setSurfaceSize(const Size(320, 640));
        await _pumpShell(tester, controller, textScale: 2, onSignOut: signOut);
        await tester.tap(find.byTooltip('القائمة'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(exit);
        await tester.pumpAndSettle();
        expect(identity, findsOneWidget);
        expect(
          tester.getRect(exit).top - tester.getRect(identity).bottom,
          greaterThanOrEqualTo(8),
        );
        await tester.tap(exit);
        await tester.pumpAndSettle();
        expect(signOuts, 1);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Long account names use the sidebar width and expose their full text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const name = 'Local administrator';
      final controller = WorkspaceController(
        _Repository()..employeeName = name,
      );
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      final nameText = find.text(name);
      final label = tester.widget<Text>(nameText);
      expect(label.maxLines, 1);
      expect(label.softWrap, false);
      expect(label.overflow, TextOverflow.ellipsis);
      expect(find.byTooltip(name), findsOneWidget);
      expect(
        tester.renderObject<RenderBox>(nameText).constraints.maxWidth,
        greaterThan(175),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Daily attendance opens directly and site workers have their own register',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1366, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      await tester.tap(find.byKey(const Key('nav-attendance')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SiteWorkforcePage>(find.byType(SiteWorkforcePage))
            .section,
        WorkspaceSection.attendance,
      );
      expect(find.byKey(const Key('settings-back')), findsNothing);
      await _goToSettings(tester);
      await _openSetting(tester, 'workforce');
      expect(
        tester
            .widget<SiteWorkforcePage>(find.byType(SiteWorkforcePage))
            .section,
        WorkspaceSection.workforce,
      );
      expect(find.byType(ChoiceChip), findsNothing);
      await _goToSettings(tester);
      await _openSetting(tester, 'devices');
      expect(
        tester
            .widget<SiteWorkforcePage>(find.byType(SiteWorkforcePage))
            .section,
        WorkspaceSection.devices,
      );
    },
  );

  testWidgets('Executive counts open their scoped registers', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = WorkspaceController(_Repository());
    addTearDown(controller.dispose);
    await _pumpShell(tester, controller);

    expect(find.byKey(const Key('nav-contracts')), findsNothing);
    expect(find.byKey(const Key('nav-company')), findsNothing);
    expect(find.text('آخر تحديث'), findsOneWidget);
    await _goToSettings(tester);
    for (final section in [
      'contracts',
      'company',
      'employees',
      'permissions',
    ]) {
      expect(find.byKey(ValueKey('settings-$section')), findsOneWidget);
    }
    await _openSetting(tester, 'contracts');
    expect(find.byType(ContractsPage), findsOneWidget);
    expect(find.text('INS-0007-A'), findsOneWidget);
    expect(find.text('INS-0006-B'), findsOneWidget);
    final back = find.byKey(const Key('settings-back'));
    final pane = find.byKey(const Key('feature-content'));
    expect(
      tester.getRect(back).top - tester.getRect(pane).top,
      greaterThanOrEqualTo(16),
    );
    expect(
      tester.getRect(pane).right - tester.getRect(back).right,
      greaterThanOrEqualTo(18),
    );

    final search = find.byType(TextField);
    await tester.enterText(search, 'INS-0007');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-back')));
    await tester.pumpAndSettle();
    await _openSetting(tester, 'company');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final companyLink = tester.widget<ListTile>(
      find.byKey(const Key('settings-company')),
    );
    expect(companyLink.focusNode!.hasFocus, isTrue);
    await _openSetting(tester, 'contracts');
    expect(find.text('INS-0007'), findsOneWidget);
    expect(find.text('INS-0006-B'), findsNothing);

    final overviewNav = find.byKey(const Key('nav-overview'));
    await tester.tap(overviewNav);
    await tester.pumpAndSettle();
    expect(find.textContaining('آخر تحديث'), findsOneWidget);
    await tester.tap(find.text('العقود النشطة'));
    await tester.pumpAndSettle();
    expect(find.text('INS-0007-A'), findsOneWidget);
    expect(find.text('INS-0006-B'), findsNothing);

    await tester.tap(overviewNav);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مسودات العقود'));
    await tester.pumpAndSettle();
    expect(find.text('INS-0006-B'), findsOneWidget);
    expect(find.text('INS-0007-A'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Overview separates report context and counts on a narrow phone with large type',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller, textScale: 2);
      await tester.tap(find.byTooltip('القائمة'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-overview')));
      await tester.pumpAndSettle();

      final title = tester.getRect(find.text('الملخص التنفيذي'));
      final period = tester.getRect(find.text('الفترة'));
      final periodValue = tester.getRect(find.text('كل التواريخ'));
      final updated = tester.getRect(find.text('آخر تحديث'));
      expect(period.top, greaterThan(title.bottom));
      expect(periodValue.top, greaterThanOrEqualTo(period.bottom));
      expect(updated.top, greaterThan(periodValue.bottom));
      final active = tester.getRect(find.text('العقود النشطة'));
      final draft = tester.getRect(find.text('مسودات العقود'));
      expect(draft.top, greaterThan(active.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Drawer and company switcher close without changing the workspace',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller, textScale: 2, reduceMotion: true);

      Future<void> reveal(String reference) async {
        if (find.text(reference).evaluate().isEmpty) {
          await tester.dragUntilVisible(
            find.text(reference),
            find.byType(CustomScrollView).first,
            const Offset(0, -160),
          );
          await tester.pumpAndSettle();
        }
      }

      await _goToSettings(tester);
      await _openSetting(tester, 'contracts');
      final menu = find.byTooltip('القائمة');
      final close = find.byTooltip('إغلاق');
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(close, findsOneWidget);
      final drawerRoute = ModalRoute.of(tester.element(find.byType(Drawer)))!;
      expect(drawerRoute.transitionDuration, Duration.zero);
      expect(drawerRoute.reverseTransitionDuration, Duration.zero);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-overview')), findsNothing);
      await reveal('INS-0007-A');
      expect(find.text('INS-0007-A'), findsOneWidget);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-overview')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final menuButton = tester.widget<IconButton>(
        find.ancestor(of: menu, matching: find.byType(IconButton)).first,
      );
      expect(menuButton.focusNode!.hasFocus, isTrue);

      final switchCompany = find.byTooltip('تبديل الشركة');
      await tester.tap(switchCompany);
      await tester.pumpAndSettle();
      expect(close, findsOneWidget);
      expect(find.text('رمز الشركة'), findsWidgets);
      final pickerRoute = ModalRoute.of(tester.element(find.byType(Dialog)))!;
      expect(pickerRoute.transitionDuration, Duration.zero);
      expect(pickerRoute.reverseTransitionDuration, Duration.zero);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('مزارع الوادي'), findsNothing);
      await reveal('INS-0007-A');
      expect(find.text('INS-0007-A'), findsOneWidget);

      await tester.tap(switchCompany);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        'الوادي',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final valley = find.widgetWithText(WorkspaceOption, 'مزارع الوادي');
      expect(
        find.descendant(of: valley, matching: find.text('رمز الشركة')),
        findsOneWidget,
      );
      final code = find.descendant(of: valley, matching: find.text('second'));
      expect(tester.widget<Text>(code).textDirection, TextDirection.ltr);
      await tester.tap(valley);
      await tester.pumpAndSettle();
      expect(find.text('عضويتي'), findsOneWidget);
      await _openSetting(tester, 'contracts');
      await reveal('INS-0005-C');
      expect(find.text('INS-0005-C'), findsOneWidget);
      expect(find.text('INS-0007-A'), findsNothing);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-overview')), findsNothing);
      expect(find.byKey(const Key('nav-attendance')), findsNothing);
      expect(find.byKey(const Key('nav-settings')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('A refresh error leaves the contract register available', (
    tester,
  ) async {
    final repository = _Repository();
    final controller = WorkspaceController(repository);
    addTearDown(controller.dispose);
    await _pumpShell(tester, controller);
    await _goToSettings(tester);
    await _openSetting(tester, 'contracts');
    repository.failRefresh = true;
    await tester.tap(find.byTooltip('تحديث البيانات'));
    await tester.pumpAndSettle();
    expect(find.text('تعذّر تحديث البيانات'), findsOneWidget);
    expect(find.text('INS-0007-A'), findsOneWidget);

    repository.failRefresh = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.text('تعذّر تحديث البيانات'), findsNothing);
    expect(find.text('INS-0007-A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
