import 'dart:async';
import 'dart:convert';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/core/workspace_route.dart';
import 'package:agronova/features/site_workforce.dart';
import 'package:agronova/features/caravan_plan.dart';
import 'package:agronova/features/contracts.dart';
import 'package:agronova/features/shell.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'finance_test.dart' show fixture;

const _created = '2026-11-19T09:00:00Z';

class _MemoryDraftStorage implements FormDraftStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

class _WarehouseRepository extends _Repository {
  final calls = <String>[];
  @override
  SupabaseClient get client => _client;
  late final _client = SupabaseClient(
    'https://example.test',
    'test',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      const book = {
        'id': 1,
        'kind': 'book',
        'state': 'active',
        'code': 'Main',
        'body': {'unit': 'BU1', 'description': 'Corporate'},
      };
      final payload = jsonDecode(request.body);
      final action = payload['p_action'] as String;
      calls.add(action);
      final result = switch (action) {
        'load' => {'setup': fixture, 'version': 1},
        'period_overview' || 'period_list' => [],
        'op_list' when payload['p_data']?['assetView'] != null => {
          'rows': [],
          'books': [book],
          'book': 'Main',
          'next': null,
        },
        'op_list' => [
          book,
          {
            'id': 2,
            'kind': 'category',
            'state': 'active',
            'code': 'Equipment',
            'body': {'book': 'Main', 'unit': 'BU1', 'life': '60'},
          },
        ],
        'choices' => {'rows': []},
        'register' => {'rows': [], 'more': false, 'count': 0},
        'inv_load' => {
          if (firstRole == 'admin') 'admin': true,
          'employee': 'member-first',
          'currency': 'EGP',
          'scale': 2,
          'stores': [
            {
              'id': 1,
              'name': 'Main',
              'code': 'WH',
              'state': 'active',
              'role': 'operator',
              'entity': '01',
              'bins': ['MAIN'],
            },
          ],
        },
        _ => <String, dynamic>{},
      };
      return http.Response.bytes(
        utf8.encode(jsonEncode(result)),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }),
  );
}

class _HousingRepository extends _Repository {
  final requests = <Uri>[];
  static const cabin = {
    'id': 'cabin',
    'name': 'خارج البحرين · 6 م',
    'location': 'خارج البحرين',
    'use_kind': 'residential',
    'length_m': 6,
    'occupied': 0,
    'pending': 3,
  };

  @override
  SupabaseClient get client => _client;
  late final _client = SupabaseClient(
    'https://example.test',
    'test',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      final url = request.url;
      requests.add(url);
      final result = switch (url.pathSegments.last) {
        'wf_sites' => [
          if (url.queryParameters['id'] != 'eq.second')
            {'id': 'first', 'name': 'الموقع الرئيسي'},
          if (url.queryParameters['limit'] != '1' ||
              url.queryParameters['id'] == 'eq.second')
            {'id': 'second', 'name': 'الموقع الثاني'},
        ],
        'wf_homes' => [cabin],
        'wf_home_plan' => {'unit': cabin, 'residents': []},
        _ => [],
      };
      return http.Response.bytes(
        utf8.encode(jsonEncode(result)),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }),
  );
}

class _Repository extends Fake implements WorkspaceRepository {
  bool failRefresh = false;
  String employeeName = 'منى حسن';
  String firstRole = 'manager';
  bool singleCompany = false;

  @override
  String get userId => 'staff';

  Future<List<Company>> listCompanies() async {
    if (failRefresh) throw Exception('network unavailable');
    return [
      for (final (id, name) in [
        ('first', singleCompany ? 'AgroNova' : 'المزارع الحديثة'),
        if (!singleCompany) ('second', 'مزارع الوادي'),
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
      'role': id == 'first' ? firstRole : 'viewer',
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
      companies.length > 1,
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
  Uri? location,
  ValueChanged<Uri>? onNavigate,
  Future<void> Function()? onSignOut,
}) async {
  await controller.refresh();
  await tester.pumpWidget(
    MaterialApp(
      theme: agronovaTheme(),
      locale: Locale(appLanguage.value),
      supportedLocales: AppLocalizations.supportedLocales,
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
            location: location,
            onNavigate: onNavigate,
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
  await tester.tap(find.byKey(const Key('account-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('account-settings')));
  await tester.pumpAndSettle();
}

Future<void> _openSetting(WidgetTester tester, String section) async {
  final link = find.byKey(ValueKey('settings-$section'));
  await tester.ensureVisible(link);
  await tester.tap(link);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Shared paths retain only the page, with help and static assets separate',
    () async {
      final parser = WorkspaceRouteParser();
      for (final path in [
        '/assets',
        '/items',
        '/inventory',
        '/inventory/documents',
        '/finance/fixed-assets',
        '/finance/assets',
        '/finance/asset-depreciation',
        '/purchasing/orders',
        '/warehouses',
      ]) {
        final uri = await parser.parseRouteInformation(
          RouteInformation(
            uri: Uri.parse('$path/?search=private&token=example'),
          ),
        );
        expect(uri.toString(), path);
        expect(WorkspaceSection.parse(uri), WorkspaceSection.overview);
      }
      expect(
        WorkspaceSection.parse(Uri.parse('/assets/FontManifest.json')),
        isNull,
      );
      expect(
        WorkspaceSection.parse(Uri.parse('/settings/housing?site=one')),
        WorkspaceSection.housing,
      );
      expect(WorkspaceSection.parse(Uri.parse('/help/assets')), isNull);
    },
  );

  for (final role in ['admin', 'manager', 'warehouse']) {
    testWidgets(
      'Direct asset link and browser navigation respect $role permissions',
      (t) async {
        appLanguage.value = 'ar';
        SharedPreferences.setMockInitialValues({});
        FormDraftStore.testInstance = FormDraftStore(_MemoryDraftStorage());
        addTearDown(() => FormDraftStore.testInstance = null);
        await t.binding.setSurfaceSize(const Size(1366, 768));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final repo = _WarehouseRepository()
          ..firstRole = role == 'manager' ? 'manager' : 'admin'
          ..singleCompany = true;
        addTearDown(() => unawaited(repo.client.dispose()));
        final controller = WorkspaceController(repo);
        addTearDown(controller.dispose);
        await controller.refresh();
        final router = WorkspaceRouter(
          (uri, go) => role != 'warehouse'
              ? WorkspaceShell(
                  controller: controller,
                  location: uri,
                  onNavigate: go,
                  onSignOut: () async {},
                )
              : CatalogEntryPage(
                  userId: 'employee',
                  location: uri,
                  onNavigate: go,
                  signOut: () {},
                  info: const {
                    'active': true,
                    'manager': true,
                    'details': true,
                    'registers': true,
                    'warehouse': 'Main',
                    'name': 'مخازن',
                  },
                  request: (action, data) async {
                    if (action == 'register') {
                      return {'rows': [], 'more': false, 'count': 0};
                    }
                    if (action == 'choices') return {'rows': []};
                    if (action == 'inv_load') {
                      return {
                        'employee': 'manager',
                        'admin': true,
                        'months': ['2026-12'],
                        'stores': [
                          {
                            'id': 1,
                            'role': 'admin',
                            'code': 'WH',
                            'state': 'active',
                            'name': 'Main',
                            'entity': '01',
                            'bins': ['MAIN'],
                          },
                        ],
                      };
                    }
                    fail(action);
                  },
                ),
          helpBuilder: (_, _) => const SizedBox.shrink(),
        );
        addTearDown(router.dispose);
        final provider = PlatformRouteInformationProvider(
          initialRouteInformation: RouteInformation(
            uri: Uri.parse(
              role == 'manager' ? '/finance/asset-depreciation' : '/assets',
            ),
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
        Future<void> tap(Finder f) async {
          expect(f, findsWidgets);
          await t.ensureVisible(f.first);
          await t.pumpAndSettle();
          await t.tap(f.first);
          await t.pumpAndSettle();
        }

        Future<void> browse(String path) async {
          await router.setNewRoutePath(Uri.parse(path));
          await t.pumpAndSettle();
          expect(router.currentConfiguration.path, path);
        }

        if (role == 'manager') {
          // Launch directly on a tool without the register in navigation history.
          expect(find.text('الإهلاك'), findsWidgets);
          await tap(find.text('رجوع'));
          expect(router.currentConfiguration.path, '/assets');
        }
        expect(find.text('سجل الأصول'), findsOneWidget);
        expect(find.byKey(const ValueKey('copy-register-link')), findsNothing);
        expect(
          find.byKey(const ValueKey('asset-accounting-tools')),
          role == 'warehouse' ? findsNothing : findsOneWidget,
        );
        if (role == 'manager') {
          expect(find.text('إضافة أصل'), findsNothing);
          expect(repo.calls, isNot(contains('inv_load')));
          await tap(find.byType(BackButton));
          expect(router.currentConfiguration.path, '/');
          expect(find.text('سجل الأصول'), findsOneWidget);
          await tap(find.text('المخزون'));
          expect(find.text('سجل الأصناف'), findsNothing);
          await tap(find.text('الأصول'));
          await tap(find.text('سجل الأصول'));
          expect(router.currentConfiguration.path, '/assets');
          expect(find.text('إضافة أصل'), findsNothing);
          await browse('/items');
          expect(find.text('سجل الأصناف'), findsNothing);
          expect(t.takeException(), isNull);
          return;
        }
        await tap(find.text('إضافة أصل'));
        expect(
          t
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byKey(const ValueKey('editor-scroll-base')),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .position
              .maxScrollExtent,
          0,
        );
        expect(
          find.byKey(const ValueKey('entry-buy.quick.price')).hitTestable(),
          findsOneWidget,
        );
        expect(find.text('إهلاك'), findsNothing);
        await tap(find.byKey(const ValueKey('entry-category')));
        expect(find.text('أثاث مكتبي'), findsWidgets);
        await browse('/items');
        expect(find.text('سجل الأصناف'), findsOneWidget);
        expect(find.text('إضافة أصل'), findsNothing);
        await browse('/inventory');
        expect(find.byKey(const ValueKey('warehouse-assets')), findsNothing);
        await tap(find.byKey(const ValueKey('warehouse-items')));
        expect(router.currentConfiguration.path, '/items');
        expect(find.text('سجل الأصناف'), findsOneWidget);
        await tap(find.byType(BackButton));
        expect(router.currentConfiguration.path, '/inventory');
        await browse('/inventory/documents');
        expect(find.text('المستندات'), findsWidgets);
        await tap(find.text('الأرصدة'));
        expect(router.currentConfiguration.path, '/inventory');
        await tap(find.byKey(const ValueKey('warehouse-items')));
        expect(router.currentConfiguration.path, '/items');
        expect(find.text('سجل الأصناف'), findsOneWidget);
        expect(find.byKey(const ValueKey('copy-register-link')), findsNothing);
        await browse('/');
        if (role == 'admin') {
          await tap(find.byKey(const ValueKey('finance-INV')));
          expect(find.text('سجل الأصول'), findsNothing);
          await tap(find.text('سجل الأصناف'));
          expect(router.currentConfiguration.path, '/items');
          expect(find.text('إضافة أصل'), findsNothing);
          await browse('/');
          await tap(find.byKey(const ValueKey('finance-الشركة')));
          expect(find.text('أصول الشركة'), findsNothing);
          expect(find.text('سجل الأصول'), findsNothing);
          expect(find.text('FA'), findsNothing);
          expect(find.text('الأصول الثابتة'), findsNothing);
          await tap(find.text('الأصول'));
          expect(find.text('سجل الأصول'), findsOneWidget);
          expect(find.text('إضافة أصل يدوياً'), findsNothing);
          await tap(find.text('سجل الأصول'));
          expect(router.currentConfiguration.path, '/assets');
          expect(find.text('إضافة أصل'), findsOneWidget);
          await tap(find.byKey(const ValueKey('asset-accounting-tools')));
          await tap(find.text('الإهلاك'));
          expect(
            router.currentConfiguration.path,
            '/finance/asset-depreciation',
          );
          await tap(find.text('رجوع'));
          expect(router.currentConfiguration.path, '/assets');
          expect(find.text('إضافة أصل'), findsOneWidget);
          await browse('/finance/fixed-assets');
          expect(find.text('أصول تم تسجيلها محاسبيًا'), findsWidgets);
          expect(find.text('إضافة أصل يدوياً'), findsNothing);
          await browse('/finance/assets');
          expect(find.text('إضافات معلقة'), findsWidgets);
          expect(find.text('إضافة أصل يدوياً'), findsNothing);
          await tap(find.byKey(const ValueKey('finance-tasks')));
          await tap(find.text('الإهلاك'));
          expect(provider.value.uri.toString(), '/finance/asset-depreciation');
          expect(find.text('الإهلاك'), findsWidgets);
          await tap(find.text('رجوع'));
          expect(provider.value.uri.toString(), '/assets');
          expect(find.text('سجل الأصول'), findsOneWidget);
          await browse('/finance/assets');
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(router.currentConfiguration.path, '/assets');
          expect(find.text('سجل الأصول'), findsOneWidget);
          await browse('/finance/asset-depreciation');
          expect(find.text('الإهلاك'), findsWidgets);
          await router.popRoute();
          await t.pumpAndSettle();
          expect(router.currentConfiguration.path, '/assets');
          await browse('/purchasing/orders');
          await tap(find.text('رجوع'));
          expect(router.currentConfiguration.path, '/');
          await browse('/finance');
          await tap(find.text('الأصول'));
          await tap(find.text('سجل الأصول'));
          expect(router.currentConfiguration.path, '/assets');
          expect(find.text('إضافة أصل'), findsOneWidget);
          await browse('/inventory');
          expect(find.byKey(const ValueKey('warehouse-assets')), findsNothing);
        } else {
          expect(find.text('إضافة أصل'), findsNothing);
          await tap(find.text('سجل الأصول'));
          expect(router.currentConfiguration.path, '/assets');
          await browse('/');
          await tap(find.text('سجل الأصناف'));
          expect(router.currentConfiguration.path, '/items');
          await browse('/finance/fixed-assets');
          expect(find.text('أصول تم تسجيلها محاسبيًا'), findsNothing);
        }
        expect(t.takeException(), isNull);
      },
    );
  }

  test(
    'Cabin labels isolate mixed scripts without changing occupancy rules',
    () {
      addTearDown(() => appLanguage.value = 'ar');
      appLanguage.value = 'en';
      expect(
        caravanName('السكن A-03 · 12 م'),
        '\u2068السكن A-03\u2069 · \u206812\u00a0m\u2069',
      );
      expect(
        caravanName('مطبخ · ١٠ م'),
        '\u2068مطبخ\u2069 · \u2068١٠\u00a0m\u2069',
      );
      expect(caravanName('مخزن 6'), '\u2068مخزن 6\u2069');
      final unit = {..._HousingRepository.cabin, 'capacity': 6, 'occupied': 2};
      expect(caravanVacancies(unit), 'Unconfirmed');
      expect(caravanVacancies({...unit, 'pending': 0}), '4');
      expect(
        caravanVacancies({...unit, 'use_kind': 'kitchen'}),
        'Nonresidential',
      );
      appLanguage.value = 'ar';
      expect(
        caravanName('Site A · 9 m'),
        '\u2068Site A\u2069 · \u20689\u00a0م\u2069',
      );
      expect(caravanVacancies(unit), 'غير مؤكد');
    },
  );

  for (final lang in ['en', 'ar']) {
    for (final width in [1440, 390]) {
      testWidgets('Cabin layout and register in $lang at $width', (t) async {
        appLanguage.value = lang;
        addTearDown(() => appLanguage.value = 'ar');
        await t.binding.setSurfaceSize(Size(width.toDouble(), 850));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final repo = _HousingRepository();
        addTearDown(() => unawaited(repo.client.dispose()));
        final controller = WorkspaceController(repo);
        addTearDown(controller.dispose);
        await _pumpShell(
          t,
          controller,
          location: Uri.parse('/settings/housing'),
        );
        final register = find.byType(SiteWorkforcePage);
        expect(register, findsOneWidget);
        expect(find.text(ui('إضافة كرفان')), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        for (final icon in [
          Icons.add_location_alt_outlined,
          Icons.location_on_outlined,
          Icons.bed_outlined,
          Icons.fact_check_outlined,
          Icons.refresh,
        ]) {
          expect(
            find.descendant(of: register, matching: find.byIcon(icon)),
            findsNothing,
          );
        }
        final title = caravanName('خارج البحرين · 6 م');
        expect(find.text(title), findsOneWidget);
        if (width == 1440) {
          final before = repo.requests
              .where((r) => r.path.endsWith('wf_homes'))
              .length;
          await t.tap(find.byIcon(Icons.refresh).first);
          await t.pumpAndSettle();
          expect(
            repo.requests.where((r) => r.path.endsWith('wf_homes')).length,
            before + 1,
          );
          await t.pump(const Duration(seconds: 6));
          await t.pumpAndSettle();
        }
        await t.tap(find.byIcon(Icons.map_outlined));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byType(CaravanInterior), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PopupHeading),
            matching: find.text(title),
          ),
          findsOneWidget,
        );
        expect(find.text(caravanLength(6)), findsWidgets);
        for (final label in [
          'تعديل الكرفان',
          'تسكين عامل هنا',
          'حذف الكرفان',
          'غير مؤكد',
          'سكن عاملين',
        ]) {
          expect(find.text(ui(label)), findsWidgets);
        }
        for (final old in [
          'Illustration with approximate',
          'رسم توضيحي',
          'أسماء قيد المطابقة',
          'Pending matches',
          'Match sheet',
          'مطابقة الكشف',
        ]) {
          expect(find.textContaining(old), findsNothing);
        }
        expect(
          repo.requests.any((r) => r.path.endsWith('wf_housing_source')),
          isFalse,
        );
        SharedPreferences.setMockInitialValues({});
        await t.ensureVisible(find.text(ui('تعديل الكرفان')));
        await t.pumpAndSettle();
        await t.tap(find.text(ui('تعديل الكرفان')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final input = t.widgetList<TextField>(find.byType(TextField));
        expect(
          input.map((field) => field.controller?.text),
          contains(_HousingRepository.cabin['name']),
        );
        await t.tap(find.byType(PopupCloseButton).last);
        await t.pumpAndSettle();
        expect(find.byType(CaravanInterior), findsOneWidget);
        await t.tap(find.byType(PopupCloseButton));
        await t.pumpAndSettle();
        expect(find.byType(CaravanInterior), findsNothing);
        expect(find.text(title), findsOneWidget);
        await t.tap(find.text(ui('إضافة كرفان')));
        await t.pumpAndSettle();
        expect(find.byType(TextFormField), findsWidgets);
        final fields = t.widgetList<TextField>(find.byType(TextField));
        expect(
          fields.map((field) => field.controller?.text),
          isNot(contains(_HousingRepository.cabin['name'])),
        );
        await t.tap(find.byType(PopupCloseButton));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('Cabin register uses the site selected in Site workforce', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1366, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final repo = _HousingRepository();
    addTearDown(() => unawaited(repo.client.dispose()));
    final controller = WorkspaceController(repo);
    addTearDown(controller.dispose);
    await _pumpShell(t, controller);
    await _goToSettings(t);
    await _openSetting(t, 'workforce');
    expect(find.text('إضافة موقع'), findsOneWidget);
    await t.tap(find.byIcon(Icons.location_on_outlined));
    await t.pumpAndSettle();
    await t.tap(find.text('الموقع الثاني'));
    await t.pumpAndSettle();
    await _goToSettings(t);
    await _openSetting(t, 'housing');
    final homes = repo.requests.lastWhere((r) => r.path.endsWith('wf_homes'));
    expect(homes.queryParameters['site_id'], 'eq.second');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Ask AgroNova sees the current Add item dialog and the header switches its language',
    (t) async {
      appLanguage.value = 'en';
      addTearDown(() => appLanguage.value = 'ar');
      await t.binding.setSurfaceSize(const Size(1024, 820));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final repo = _WarehouseRepository();
      addTearDown(() => unawaited(repo.client.dispose()));
      final controller = WorkspaceController(repo);
      addTearDown(controller.dispose);
      await controller.refresh();
      await t.pumpWidget(
        ValueListenableBuilder<String>(
          valueListenable: appLanguage,
          builder: (_, language, _) => MaterialApp(
            theme: agronovaTheme(),
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WorkspaceShell(
              controller: controller,
              onSignOut: () async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder.first);
        await t.pumpAndSettle();
        await t.tap(finder.first);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('finance-INV')));
      await tap(find.text('My warehouse'));
      await tap(find.text('Add item'));
      final before = repo.calls.toList();
      await tap(find.byTooltip('Ask AgroNova'));
      expect(
        find.textContaining('SKU, Name, Category', findRichText: true),
        findsOneWidget,
      );
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'how to use the inventory add item',
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(
        find.textContaining('Enter a unique SKU', findRichText: true),
        findsOneWidget,
      );
      await tap(find.text('What is missing?'));
      expect(
        find.textContaining('can’t verify', findRichText: true),
        findsNothing,
      );
      await tap(find.byTooltip('Close assistant'));
      final sku = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'SKU *',
      );
      await t.enterText(sku, 'ITEM-01');
      await t.pumpAndSettle();
      await tap(find.byKey(const ValueKey('switch-language')));
      expect(appLanguage.value, 'ar');
      expect(find.text('ITEM-01'), findsOneWidget);
      expect(find.text('كود الصنف (SKU) *'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      await tap(find.byTooltip('اسأل أجرونوفا'));
      expect(
        find.textContaining('الاسم، التصنيف', findRichText: true),
        findsOneWidget,
      );
      await tap(find.byTooltip('إغلاق المساعد'));
      await tap(find.text('إلغاء'));
      expect(repo.calls, before);
      expect(t.takeException(), isNull);
    },
  );
  final account = find.byKey(const Key('account-menu'));
  final settingsOption = find.byKey(const Key('account-settings'));
  final directory = find.byKey(const Key('settings-title'));
  testWidgets(
    'Home exposes a read-only assistant that survives module changes',
    (t) async {
      appLanguage.value = 'en';
      addTearDown(() => appLanguage.value = 'ar');
      await t.binding.setSurfaceSize(const Size(1480, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(t, controller);
      await t.tap(find.text('Ask AgroNova'));
      await t.pumpAndSettle();
      expect(find.text('Home · General Accounting'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('guide-question')),
        'Where is Purchase orders?',
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(
        find.textContaining(
          'Procurement → Purchase orders',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await t.tap(find.text('AP'));
      await t.pumpAndSettle();
      expect(find.text('Home · Payables'), findsOneWidget);
      await t.tap(find.text('Assets'));
      await t.pumpAndSettle();
      expect(find.text('Home · Assets'), findsOneWidget);
      await t.tap(find.byTooltip('Close assistant'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Top-right account menu opens admin setup and returns to Home ($language)',
      (tester) async {
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = 'ar');
        await tester.binding.setSurfaceSize(const Size(1366, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repo = _Repository()..firstRole = 'admin';
        final controller = WorkspaceController(repo);
        addTearDown(controller.dispose);
        await _pumpShell(tester, controller);
        expect(tester.getRect(account).right, greaterThan(1330));
        expect(tester.getRect(account).top, lessThan(24));
        expect(
          find.descendant(of: account, matching: find.text(repo.employeeName)),
          findsOneWidget,
        );
        await tester.tap(account);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: settingsOption,
            matching: find.text(bi('Settings', 'الإعدادات')),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<WorkspaceOption>(settingsOption).focusNode!.hasFocus,
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(settingsOption, findsNothing);
        expect(
          tester.widget<OutlinedButton>(account).focusNode!.hasFocus,
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.tap(settingsOption);
        await tester.pumpAndSettle();
        expect(directory, findsOneWidget);
        expect(
          find.text(bi('Accounting periods', 'الفترات المحاسبية')),
          findsOneWidget,
        );
        await _openSetting(tester, 'company');
        await tester.pumpAndSettle();
        expect(directory, findsNothing);
        await tester.tap(find.byKey(const Key('settings-back')));
        await tester.pumpAndSettle();
        expect(directory, findsOneWidget);
        await tester.tap(find.byType(BrandHomeButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('finance-CM')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Deep links, company changes and role revocation enforce admin access',
    (tester) async {
      final repo = _Repository();
      final controller = WorkspaceController(repo);
      addTearDown(controller.dispose);
      final url = Uri.parse('/setup-and-maintenance');
      expect(
        await WorkspaceRouteParser().parseRouteInformation(
          RouteInformation(uri: url),
        ),
        Uri.parse('/settings'),
      );
      await _pumpShell(tester, controller, location: url);
      final finance = find.text('الفترات المحاسبية');
      expect(directory, findsOneWidget);
      expect(finance, findsNothing);
      repo.firstRole = 'admin';
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(finance, findsOneWidget);
      repo.firstRole = 'manager';
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(finance, findsNothing);
      expect(directory, findsOneWidget);
      repo.firstRole = 'admin';
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(finance, findsOneWidget);
      await controller.selectCompany('second');
      await tester.pumpAndSettle();
      expect(controller.role, 'viewer');
      expect(finance, findsNothing);
      expect(directory, findsOneWidget);
      expect(find.byKey(const Key('settings-housing')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A Home guide search opens the live asset register by an everyday name',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1470, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _WarehouseRepository()..firstRole = 'admin';
      addTearDown(() => unawaited(repo.client.dispose()));
      final controller = WorkspaceController(repo);
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      await tester.tap(find.text('اسأل أجرونوفا'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('guide-question')), 'كرسي');
      await tester.pumpAndSettle();
      expect(repo.calls, isNot(contains('op_list')));
      await tester.tap(find.text('فتح الأصول ← سجل الأصول'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((call) => call == 'op_list'), hasLength(1));
      expect(find.text('أصول تم تسجيلها محاسبيًا'), findsWidgets);
      expect(find.byKey(const Key('guide-question')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Popup help names the missing contract field and preserves the draft',
    (tester) async {
      FormDraftStore.testInstance = FormDraftStore(_MemoryDraftStorage());
      addTearDown(() => FormDraftStore.testInstance = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      await _goToSettings(tester);
      await _openSetting(tester, 'contracts');
      await tester.tap(find.text('إضافة عقد'));
      await tester.pumpAndSettle();
      final popup = find.byType(Dialog);
      final assistant = find.descendant(
        of: popup,
        matching: find.byTooltip('اسأل أجرونوفا'),
      );
      await tester.tap(assistant);
      await tester.pumpAndSettle();
      expect(find.text('أكمل رقم العقد.'), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق المساعد'));
      await tester.pumpAndSettle();
      final input = find
          .descendant(of: popup, matching: find.byType(TextField))
          .first;
      await tester.enterText(input, 'TEST-KEEP');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(assistant);
      await tester.pumpAndSettle();
      expect(find.text('أكمل رقم العقد.'), findsNothing);
      await tester.tap(find.byTooltip('إغلاق المساعد'));
      await tester.pumpAndSettle();
      expect(find.text('TEST-KEEP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Assets without a shared register falls back to a guided manual addition',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1470, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _WarehouseRepository()..firstRole = 'admin';
      addTearDown(() => unawaited(repo.client.dispose()));
      final controller = WorkspaceController(repo);
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.pumpAndSettle();
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tap(find.text('الأصول'));
      await tap(find.text('سجل الأصول'));
      expect(repo.calls, contains('op_list'));
      expect(find.text('أصول تم تسجيلها محاسبيًا'), findsWidgets);
      await tap(find.text('إضافة أصل يدوياً'));
      expect(find.text('يُخصّص عند الحفظ'), findsOneWidget);
      expect(find.text('الرقم المسلسل'), findsOneWidget);
      await tap(
        find.descendant(
          of: find.byKey(const ValueKey('asset-operation-editor')),
          matching: find.byTooltip('اسأل أجرونوفا'),
        ),
      );
      expect(find.text('أدخل الوصف.'), findsOneWidget);
      expect(find.text('أدخل رقم الأصل.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Opening financial settings loads periods on demand and Back restores Settings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1366, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _WarehouseRepository()..firstRole = 'admin';
      final controller = WorkspaceController(repo);
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);
      await _goToSettings(tester);
      expect(repo.calls, isNot(contains('period_overview')));
      await tester.tap(find.widgetWithText(ListTile, 'الفترات المحاسبية'));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('period_overview'));
      expect(directory, findsNothing);
      expect(find.text('السنة'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'رجوع'));
      await tester.pumpAndSettle();
      expect(directory, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Account and setup remain usable at 320px with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Repository()
      ..firstRole = 'admin'
      ..employeeName = 'نصر عبد الرحمن أحمد';
    final controller = WorkspaceController(repo);
    addTearDown(controller.dispose);
    await _pumpShell(tester, controller, textScale: 2, reduceMotion: true);
    await tester.tap(account);
    await tester.pumpAndSettle();
    await tester.ensureVisible(settingsOption);
    await tester.tap(settingsOption);
    await tester.pumpAndSettle();
    expect(directory, findsOneWidget);
    await tester.tap(account);
    await tester.pumpAndSettle();
    final settings = find.byKey(const Key('account-settings'));
    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-company')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar']) {
    testWidgets(
      'AgroNova opens Home from a register or the narrow header ($language)',
      (tester) async {
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = 'ar');
        await tester.binding.setSurfaceSize(const Size(1366, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final controller = WorkspaceController(_Repository());
        addTearDown(controller.dispose);
        await _pumpShell(tester, controller);
        await tester.tap(find.byKey(const ValueKey('finance-AP')));
        await tester.pumpAndSettle();
        await _goToSettings(tester);
        await _openSetting(tester, 'contracts');
        await tester.tap(find.text('AgroNova'));
        await tester.pumpAndSettle();
        expect(find.byType(ContractsPage), findsNothing);
        expect(find.text(ui('الموردون ومواقعهم')), findsOneWidget);
        await _goToSettings(tester);
        await _openSetting(tester, 'company');
        await tester.tap(
          find.descendant(
            of: find.byType(BrandHomeButton),
            matching: find.byIcon(Icons.eco_rounded),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('finance-AR')), findsOneWidget);
        await _goToSettings(tester);
        await tester.binding.setSurfaceSize(const Size(320, 760));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BrandHomeButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('finance-AP')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'The register opens the contract directly without a global picker',
    (tester) async {
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Uri? target;
      for (final width in [1366.0, 390.0]) {
        await tester.binding.setSurfaceSize(Size(width, 840));
        await _pumpShell(
          tester,
          controller,
          location: Uri.parse('/settings/contracts'),
          onNavigate: (uri) => target = uri,
        );
        expect(find.byType(Drawer), findsNothing);
        expect(find.byKey(const Key('sidebar-toggle')), findsNothing);
        expect(find.byKey(const Key('contract-picker')), findsNothing);
        final row = find.text('INS-0007-A');
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          target?.path,
          '/companies/first/contracts/INS-0007-A/installation',
        );
        target = null;
        expect(tester.takeException(), isNull);
      }
    },
  );

  for (final lang in ['ar', 'en']) {
    testWidgets(
      'Header adapts without losing controls or duplicating language ($lang)',
      (tester) async {
        appLanguage.value = lang;
        addTearDown(() => appLanguage.value = 'ar');
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final controller = WorkspaceController(
          _Repository()
            ..employeeName =
                'Local administrator with a very long account name',
        );
        addTearDown(controller.dispose);
        final header = find.byKey(const Key('workspace-header'));
        final language = find.byKey(const Key('switch-language'));
        for (final (width, scale) in [
          (1366, 1.0),
          (790, 1.0),
          (580, 1.0),
          (390, 1.0),
          (320, 2.0),
        ]) {
          await tester.binding.setSurfaceSize(Size(width.toDouble(), 810));
          await _pumpShell(
            tester,
            controller,
            location: Uri.parse('/settings'),
            textScale: scale,
            onNavigate: (_) {},
          );
          expect(find.byKey(const Key('contract-picker')), findsNothing);
          expect(find.byIcon(Icons.language), findsNothing);
          expect(
            find.byTooltip(bi('Switch company', 'تبديل الشركة')),
            findsOneWidget,
          );
          final controls = [
            find.byKey(const Key('workspace-back')),
            find.byType(BrandHomeButton),
            find.descendant(
              of: header,
              matching: find.byIcon(Icons.auto_awesome_outlined),
            ),
            find.descendant(of: header, matching: find.byIcon(Icons.refresh)),
            account,
          ];
          for (final control in controls) {
            expect(control.hitTestable(), findsOneWidget);
            expect(
              tester.getCenter(control).dy,
              closeTo(tester.getCenter(account).dy, 1),
            );
          }
          final narrow = width < 580;
          expect(language, narrow ? findsNothing : findsOneWidget);
          await tester.tap(account);
          await tester.pumpAndSettle();
          expect(language, findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(
            tester.widget<OutlinedButton>(account).focusNode!.hasFocus,
            isTrue,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets(
    'A single company has one header row and a working mobile language choice',
    (tester) async {
      addTearDown(() => appLanguage.value = 'ar');
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(
        _Repository()..singleCompany = true,
      );
      addTearDown(controller.dispose);
      final header = find.byKey(const Key('workspace-header'));
      final language = find.byKey(const Key('switch-language'));
      await tester.binding.setSurfaceSize(const Size(1366, 768));
      await _pumpShell(tester, controller, onNavigate: (_) {});
      expect(find.byKey(const Key('workspace-title')), findsOneWidget);
      expect(tester.getSize(header).height, lessThanOrEqualTo(68));
      expect(find.byTooltip('تبديل الشركة'), findsNothing);
      expect(language, findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, lessThanOrEqualTo(68));
      expect(language, findsNothing);
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(language);
      await tester.pumpAndSettle();
      expect(appLanguage.value, 'en');
      expect(settingsOption, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Account menu exposes the full name, role and sign-out on a phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const name = 'نصر عبد الرحمن أحمد';
      final controller = WorkspaceController(
        _Repository()..employeeName = name,
      );
      addTearDown(controller.dispose);
      var signOuts = 0;
      await _pumpShell(
        tester,
        controller,
        textScale: 2,
        onSignOut: () async {
          signOuts++;
        },
      );
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text(name), findsWidgets);
      expect(find.text('مدير'), findsOneWidget);
      final exit = find.byKey(const Key('account-sign-out'));
      await tester.ensureVisible(exit);
      await tester.tap(exit);
      await tester.pumpAndSettle();
      expect(signOuts, 1);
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
      await tester.tap(find.byKey(const Key('finance-الموقع')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الحضور اليومي'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SiteWorkforcePage>(find.byType(SiteWorkforcePage))
            .section,
        WorkspaceSection.attendance,
      );
      final account = find.byKey(const Key('account-menu'));
      expect(account, findsOneWidget);
      expect(find.byKey(const Key('switch-language')), findsOneWidget);
      expect(find.byIcon(Icons.language), findsNothing);
      expect(
        Theme.of(tester.element(account)).colorScheme.primary,
        financeOlive,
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

  testWidgets(
    'Home tabs switch tasks and Projects opens scoped contract registers',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1366, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller);

      expect(find.byKey(const Key('nav-contracts')), findsNothing);
      expect(find.byKey(const Key('nav-company')), findsNothing);
      expect(find.text('آخر تحديث'), findsNothing);
      expect(find.text('الملخص التنفيذي'), findsNothing);
      expect(find.text('إنشاء قيد يدوي'), findsOneWidget);
      expect(
        Theme.of(
          tester.element(find.text('إنشاء قيد يدوي')),
        ).colorScheme.primary,
        financeOlive,
      );
      await tester.tap(find.text('AP'));
      await tester.pumpAndSettle();
      expect(find.text('الترحيل إلى دفتر الأستاذ العام'), findsOneWidget);
      expect(find.text('إنشاء قيد يدوي'), findsNothing);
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
      expect(
        Theme.of(
          tester.element(find.byType(ContractsPage)),
        ).colorScheme.primary,
        financeOlive,
      );
      expect(find.byKey(const Key('account-menu')), findsOneWidget);
      expect(find.byType(LanguageButton), findsOneWidget);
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

      await tester.tap(find.byType(BrandHomeButton));
      await tester.pumpAndSettle();
      expect(find.text('الفواتير'), findsOneWidget);
      await tester.tap(find.text('المشروعات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العقود النشطة'));
      await tester.pumpAndSettle();
      expect(find.text('INS-0007-A'), findsOneWidget);
      expect(find.text('INS-0006-B'), findsNothing);

      await tester.tap(find.text('العودة إلى الرئيسية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مسودات العقود'));
      await tester.pumpAndSettle();
      expect(find.text('INS-0006-B'), findsOneWidget);
      expect(find.text('INS-0007-A'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home tabs and actions remain accessible on a narrow phone with large type',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = WorkspaceController(_Repository());
      addTearDown(controller.dispose);
      await _pumpShell(tester, controller, textScale: 2);
      await tester.tap(find.byType(BrandHomeButton));
      await tester.pumpAndSettle();

      expect(find.text('الملخص التنفيذي'), findsNothing);
      expect(find.text('إنشاء قيد يدوي'), findsOneWidget);
      for (final module in ['AR', 'AP', 'FA', 'CM', 'المشروعات']) {
        await tester.tap(find.byTooltip('الوحدة التالية'));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('finance-$module')), findsOneWidget);
      }
      final active = tester.getRect(find.text('العقود النشطة'));
      final draft = tester.getRect(find.text('مسودات العقود'));
      expect(draft.top, greaterThan(active.bottom));
      await tester.tap(find.byTooltip('الوحدة السابقة'));
      await tester.pumpAndSettle();
      expect(find.text('إنشاء البنوك'), findsOneWidget);
      expect(find.text('كشوف البنك والمطابقة البنكية'), findsOneWidget);
      expect(find.text('الأرصدة النقدية'), findsNothing);
      expect(find.text('حركات النقدية'), findsNothing);
      expect(find.text('إنشاء قيد إيداع'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Company picker closes without changing the workspace and switches accessible records',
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
      final close = find.byTooltip('إغلاق');
      await reveal('INS-0007-A');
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
