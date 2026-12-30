// Scripted training sessions only. The HTTP layer is fully in-memory.
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart';
import 'package:agronova/features/sign_in.dart';
import 'package:agronova/features/catalog_entry.dart';
import 'package:agronova/features/installations.dart';

import 'package:agronova/features/installation_reports.dart';
import 'package:agronova/core/workspace_route.dart';

import 'dart:async';
import 'dart:convert';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/features/caravan_plan.dart';
import 'package:agronova/features/shell.dart';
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
import '../finance_test.dart' show fixture;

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
      final data = request.body.isEmpty ? {} : jsonDecode(request.body);
      final action =
          data['p_action']?.toString() ?? request.url.pathSegments.last;
      debugPrint('RPC $action');
      if (action == 'install_intake') {
        savedPivot = {
          ..._pivot,
          'electrical': false,
          'installed': false,
          ...data['p_fields'] as Map,
        };
      }
      if (action == 'install_save') {
        savedPivot = {..._pivot, ...data['p_patch'] as Map};
      }
      if (action == 'worker') {
        savedWorker = {
          ...data['p_data'] as Map,
          'code': 'ST-0001',
          'classified': 'ST-W-0001',
          'work_days': 22,
          'rest_days': 8,
          'id': 'worker-1',
          'version': 1,
        };
      }
      if (action == 'create' && request.url.path.endsWith('wf_manage_home')) {
        savedCabin = {
          ...data['p_data'] as Map,
          'occupied': 0,
          'pending': 0,
          'id': 'unit-1',
          'version': 1,
        };
      }
      calls.add(action);
      final result = switch (action) {
        'load' => {'setup': fixture, 'version': 1},
        'period_overview' || 'period_list' => [],
        'complete' => {
          'saved': true,
          'id': 9,
          'version': 1,
          'assetNumber': '1001',
        },
        'register' when data['p_data']['unified'] == true => {
          'count': 1,
          'quantity': 2,
          'more': false,
          'rows': [
            {
              'id': 18,
              'store': 1,
              'version': 3,
              'status': 'active',
              'direct': true,
              'editable': true,
              'quantity': 2,
              if (calls.contains('complete')) ...{
                'financeId': 9,
                'financeVersion': 1,
                'financeState': 'new',
                'financeNumber': '1001',
              },
              'payload': {
                'number': 'PC-101',
                'description': 'كمبيوتر مكتبي',
                'units': '2',
                'location': 'مكتب الموقع',
                'type': 'كمبيوتر',
                'serviceDate': '2026-11-01',
                'category': 'أجهزة كمبيوتر',
                'assetTracking': 'quantity',
                'employee': 'قسم التشغيل',
              },
              'purchases': [
                {
                  'quantity': '2',
                  'currency': 'EGP',
                  'price': '12000',
                  'invoice': 'EG-101',
                  'supplier': 'مورد التدريب',
                  'purchaseDate': '2026-10-31',
                },
              ],
            },
          ],
        },
        'op_list' => [
          {
            'id': 1,
            'kind': 'book',
            'state': 'active',
            'code': 'Main',
            'body': {'unit': 'BU1', 'description': 'دفتر الشركة'},
          },
          {
            'id': 2,
            'kind': 'category',
            'state': 'active',
            'code': 'IT',
            'body': {
              'book': 'Main',
              'unit': 'BU1',
              'description': 'أجهزة حاسب',
              'life': '60',
            },
          },
        ],
        'inv_load' => {
          'scale': 2,
          'currency': 'EGP',
          'admin': true,
          'months': ['2026-01'],
          'employee': 'emp',
          'stores': [
            for (final id in [1, 2])
              {
                'code': 'WH$id',
                'name': 'مخزن التدريب',
                'state': 'active',
                'unit': 'BU1',
                'role': 'admin',
                'entity': '01',
                'id': id,
                'bins': ['MAIN', 'OUT'],
              },
          ],
          'destinations': [
            {
              'code': 'WH2',
              'id': 2,
              'entity': '01',
              'bins': ['MAIN'],
              'items': [22],
            },
          ],
          'links': [
            {'store': 1, 'item': 22, 'minimum': 2, 'maximum': 5},
          ],
          'items': [
            {
              'id': 22,
              'entity': '01',
              'kind': 'stock',
              'code': 'P1',
              'name': 'Coupling',
              'arabic': 'وصلة',
              'category': 'Water',
              'barcode': '5123456',
              'pack': 1,
              'uom': 'EA',
              'tracking': 'none',
              'state': 'active',
              'value': '25000',
              'owned': '1',
            },
            // An older spelling in the same entity is reused, even if this
            // item is stocked in a different warehouse.
            {
              'id': 23,
              'entity': '01',
              'category': 'WATER',
              'uom': 'Ea',
              'state': 'pending',
            },
            {
              'id': 24,
              'entity': '02',
              'category': 'New Group',
              'uom': 'Box',
              'state': 'pending',
            },
          ],
          'positions': [
            {
              'store': 1,
              'item': 22,
              'bin': 'MAIN',
              'lot': '',
              'qty': 1,
              'available': 1,
              'reserved': 0,
              'bucket': 'free',
            },
          ],
        },
        'draft_load' => {
          'version': 1,
          'revision': 0,
          'draft': null,
          'approved': null,
        },
        'op_tasks' => {'pending': 0},
        'list' ||
        'ar_documents' ||
        'ar_customers' ||
        'ap_suppliers' ||
        'ap_invoices' ||
        'ar_receipts' ||
        'ar_transactions' => [],
        'wf_sites' => [
          {'id': 'site', 'name': 'موقع التدريب'},
        ],
        'wf_sheet_page' => [],
        'wf_people' => [if (savedWorker != null) savedWorker],
        'wf_homes' => [if (savedCabin != null) savedCabin],
        'wf_days' || 'wf_devices' || 'wf_residents' || 'wf_unmatched' => [],
        'token' => {
          'access_token': 'demo',
          'token_type': 'bearer',
          'refresh_token': 'test',
          'expires_in': 3600,
          'user': {
            'id': 'operator-id',
            'aud': 'authenticated',
            'role': 'authenticated',
            'email': 'office@example.test',
            'app_metadata': {},
            'user_metadata': {},
            'created_at': _created,
          },
        },
        'install_page' =>
          savedPivot != null
              ? {
                  'rows': [savedPivot],
                  'total': 1,
                  'can_edit': true,
                }
              : ['pivot', 'foe', 'inspection', 'coico'].contains(id)
              ? {'rows': [], 'total': 0, 'can_edit': true}
              : _page('A01'),
        'installation_report' => {
          'progress': {'target': 1700, 'installed': 2, 'registered': 3},
          'totals': {
            'assigned': 3,
            'received': 3,
            'installed': 2,
            'remaining': 1,
            'dry': 1,
            'wet': 1,
            'handover': 1,
            'coico_signed': 0,
            'electricity_pending': 1,
            'held': 0,
            'undated_installation': 0,
          },
          'zones': ['H'],
          'contractors': ['مقاول التدريب'],
          'zone_totals': [
            {'zone': 'H', 'installed': 2, 'handover': 1},
          ],
          'contractor_totals': [
            {'contractor': 'مقاول التدريب', 'installed': 2, 'handover': 1},
          ],
          'cells': [
            {
              'zone': 'H',
              'contractor': 'مقاول التدريب',
              'installed': 2,
              'handover': 1,
            },
          ],
          'report_date': '2026-11-20',
        },
        'install_worklist' => {
          'rows': [],
          'total': 0,
          'can_edit': true,
          'missing_dates': 1,
          'date_review': 0,
        },
        'worker' || 'unit' => {'id': 'record', 'version': 1},

        'install_detail' => {'pivot': savedPivot ?? _pivot, 'can_edit': true},
        'install_save' => {..._pivot, ...(data['p_patch'] as Map)},
        'install_intake' => {'id': 'new', 'code': savedPivot?['code']},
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

class _Repository extends Fake implements WorkspaceRepository {
  @override
  Future<RecordPage<Employee>> loadEmployeePage(
    String companyId, {
    String query = '',
    String? role,
    bool? active,
    DateTime? createdFrom,
    DateTime? createdTo,
    int page = 0,
    int pageSize = 30,
  }) async => RecordPage(
    records: await listEmployees(companyId),
    total: 1 + people.length,
    page: 0,
  );
  final people = <Employee>[];
  final newContracts = <ContractRecord>[];
  String companyCode = 'AN';
  String trainingName = 'AgroNova';
  @override
  Future<ContractRecord?> findContractReference(
    String companyId,
    String reference,
  ) async => null;
  @override
  Future<ContractRecord?> loadContractRecord(
    String companyId,
    String code,
  ) async => _records(companyId).where((r) => r.id == code).firstOrNull;
  @override
  Future<void> write(String rpc, [RowData? values]) async {
    final v = values!;
    if (rpc == 'update_company') {
      trainingName = v['name'];
      companyCode = v['code'];
    }
    if (rpc == 'create_employee') {
      people.add(
        Employee.fromRow({
          ...v,
          'version': 1,
          'active': true,
          'created_at': _created,
        }),
      );
    }
    if (rpc == 'create_contract') {
      newContracts.add(
        ContractRecord.fromRow({...v, 'version': 1, 'created_at': _created}),
      );
    }
  }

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
        ('first', singleCompany ? trainingName : 'المزارع الحديثة'),
        if (!singleCompany) ('second', 'مزارع الوادي'),
      ])
        Company.fromRow({
          'id': id,
          'name': name,
          'code': companyCode,
          'version': 1,
          'created_at': _created,
        }),
    ];
  }

  Future<List<Employee>> listEmployees(String id) async => [
    ...people,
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
      (await listEmployees(company.id)).last,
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
    ...newContracts,
    if (thisScriptNeedsContract) ...[
      if (id == 'first') ...[
        _record(id, 'INS-0007-A', 'تركيب المحور الشرقي', 'active'),
        _record(id, 'INS-0006-B', 'تركيب المحور الغربي', 'draft'),
      ] else
        _record(id, 'INS-0005-C', 'تركيب مزارع الوادي', 'active'),
    ],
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

const _pivot = {
  'id': 'pivot',
  'code': 'A01',
  'contractor': 'شركة التركيب',
  'pad': '007',
  'zone': 'O2',
  'installed': true,
  'electrical': true,
  'held': false,
  'installed_on': null,
  'version': 1,
};

Map<String, dynamic> _page(String code) => {
  'rows': [
    {..._pivot, 'code': code},
  ],
  'total': 1,
  'can_edit': true,
};

const output = String.fromEnvironment(
  'OUT',
  defaultValue: '.local/tutorials/recordings',
);
const dry = bool.fromEnvironment('DRY');
final previewKey = GlobalKey();
late WidgetTester t;
late Directory dir;
late WorkspaceController ctrl;
late _WarehouseRepository _repo;
late List<dynamic> shots;
int frame = 0;
String id = '';
Map? savedWorker, savedCabin, savedPivot;
Future<String> grab() async {
  if (dry) return '';
  final path = 'f${frame++}.png';
  final boundary =
      previewKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
  // An async draft save or field overlay can invalidate the last frame.
  // Flush it before yielding to the real-time PNG encoder.
  for (var attempt = 0; boundary.debugNeedsPaint && attempt < 5; attempt++) {
    t.binding.scheduleFrame();
    await t.pump(const Duration(milliseconds: 16));
  }
  final image = boundary.toImage(pixelRatio: 1.25);
  await t.runAsync(() async {
    final shot = await image;
    try {
      final bytes = await shot.toByteData(format: ui.ImageByteFormat.png);
      await File('${dir.path}/$path').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      shot.dispose();
    }
  });
  return path;
}

void diagnose() {
  final texts = t
      .widgetList<Text>(find.byType(Text))
      .map((v) => v.data)
      .whereType<String>()
      .toSet();
  final fields = t
      .widgetList<TextField>(find.byType(TextField))
      .map((v) => v.decoration?.labelText)
      .toList();
  final keys = t.allWidgets
      .map((w) => w.key)
      .whereType<ValueKey<String>>()
      .map((k) => k.value)
      .toSet();
  debugPrint('UI $id: ${texts.join("|")} ; FIELDS $fields KEYS $keys');
}

Finder k(String key) => find.byKey(ValueKey(key));
Finder x(String s) => find.text(s);
Finder contains(String s) => find.textContaining(s, findRichText: true);
Finder field(String label) => find.byWidgetPredicate(
  (v) => v is TextField && (v.decoration?.labelText ?? '').contains(label),
);
Future<void> settle() async {
  for (final ms in [60, 200, 380, 360]) {
    await t.pump(Duration(milliseconds: ms));
  }
  if (t.takeException() case final Object e) {
    throw StateError(e.toString());
  }
}

Future<void> step(
  Finder f,
  String caption, {
  String? value,
  bool look = false,
  bool send = false,
}) async {
  if (f.evaluate().isEmpty) {
    diagnose();
    throw StateError('$id missing $f');
  }
  final item = f.first;
  var r = t.getRect(item);
  final initialRect = r;
  // The dialog keeps its header and Save button fixed over the scrolling form.
  if (id.startsWith('manager-') &&
      (value != null ||
          !look &&
              find.byType(Dialog).evaluate().isNotEmpty &&
              r.height < 150) &&
      (r.top < 150 || r.bottom > 630)) {
    await Scrollable.ensureVisible(item.evaluate().single, alignment: .45);
    await settle();
    r = t.getRect(item);
  } else if (r.top < 0 || r.bottom > 740 || r.left < 0 || r.right > 1366) {
    await t.ensureVisible(item);
    await settle();
    r = t.getRect(item);
  }
  if (!r.isFinite ||
      r.isEmpty ||
      !r.overlaps(const Rect.fromLTWH(0, 0, 1366, 744))) {
    diagnose();
    throw StateError('target $r');
  }
  final before = shots.isEmpty || r != initialRect
      ? await grab()
      : shots.last['after'] as String;
  final frames = <String>[];
  if (!look) {
    final g = await t.startGesture(r.center, kind: ui.PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 65));
    frames.add(await grab());
    await g.up();
    for (final ms in [35, 60, 85, 112, 140]) {
      await t.pump(Duration(milliseconds: ms));
      if (!dry) frames.add(await grab());
    }
    if (value != null) {
      for (int i = dry ? value.length : 1; i <= value.length; i++) {
        await t.enterText(item, value.substring(0, i));
        await t.pump(const Duration(milliseconds: 85));
        frames.add(await grab());
      }
      if (send) {
        await t.testTextInput.receiveAction(TextInputAction.send);
      }
    }
    await settle();
  }
  shots.add({
    'text': caption,
    'rect': [r.left, r.top, r.width, r.height],
    'before': before,
    'frames': frames,
    'after': look ? before : await grab(),
    'look': look,
    'typing': value != null,
  });
}

Future<void> click(String label, String caption) => step(x(label), caption);
Future<void> key(String label, String caption) => step(k(label), caption);
Future<void> see(String label, String caption) =>
    step(x(label), caption, look: true);
Future<void> type(String label, String value, String caption) =>
    step(field(label), caption, value: value);
Future<void> tab(String code, String name) =>
    key('finance-$code', 'من الرئيسية، افتح قسم $name');
Future<void> settings(String section, String label) async {
  await key('account-menu', 'اضغط على اسمك في أعلى الشاشة');
  await key('account-settings', 'اختر الإعدادات من قائمة الحساب');
  await key('settings-$section', 'افتح «$label»');
}

Widget home() => ListenableBuilder(
  listenable: ctrl,
  builder: (context, _) => WorkspaceShell(
    key: ValueKey(ctrl.company.id),
    controller: ctrl,
    onSignOut: () async {},
  ),
);
Future<void> show(Widget child) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: previewKey,
      child: MaterialApp(
        theme: agronovaTheme(),
        themeMode: ThemeMode.light,
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: child,
      ),
    ),
  );
  await settle();
}

void lesson(
  String slug,
  String title,
  String category,
  String keywords,
  Future<void> Function() run, {
  bool shell = true,
}) {
  testWidgets('film-$slug', (tester) async {
    t = tester;
    savedWorker = savedCabin = savedPivot = null;
    id = slug;
    shots = [];
    frame = 0;
    dir = Directory('$output/$slug');
    if (!dry) dir.createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
    FormDraftStore.testInstance = FormDraftStore(_MemoryDraftStorage());
    appLanguage.value = 'ar';
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1366, 744);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      if (!dry) {
        await t.runAsync(() async {
          for (final (name, asset) in [
            (
              bundledArabicFont,
              'assets/fonts/noto-sans-arabic-ui/NotoSansArabicUI.ttf',
            ),
            (bundledLatinFont, 'assets/fonts/DMSans.ttf'),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            final f = FontLoader(name)..addFont(rootBundle.load(asset));
            await f.load();
          }
        });
      }
      _repo = _WarehouseRepository()
        ..singleCompany = true
        ..firstRole = 'admin'
        ..employeeName = 'سلمى';
      ctrl = WorkspaceController(_repo);
      await ctrl.refresh();
      if (shell) await show(home());
      await run();
      if (shots.length < 4) diagnose();
      if (!dry) {
        expect(shots.length, greaterThanOrEqualTo(4));
        final meta = {
          'id': slug,
          'title': title,
          'category': category,
          'keywords': keywords,
          'steps': shots,
        };
        File('${dir.path}/scene.json').writeAsStringSync(jsonEncode(meta));
      }
      debugPrint('DONE $slug ${shots.length}');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 5));
    } finally {
      debugDefaultTargetPlatformOverride = null;
      FormDraftStore.testInstance = null;
      ctrl.dispose();
      unawaited(_repo.client.dispose());
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

bool get thisScriptNeedsContract => id != 'contracts';

Future<void> register({bool follow = false}) async {
  await _repo.client.auth.signInWithPassword(
    email: 'office@example.test',
    password: 'ExampleOnly',
  );
  await show(
    Scaffold(
      body: InstallationRegister(
        contractId: 'contract',
        client: _repo.client,
        followups: follow,
        employeeId: 'operator-id',
      ),
    ),
  );
}

Future<void> openInstallations() async {
  Uri location = Uri.parse('/');
  await show(
    StatefulBuilder(
      builder: (context, update) {
        final segments = location.pathSegments;
        // The in-memory repository uses short local identifiers instead of UUIDs.
        return WorkspaceShell(
          controller: ctrl,
          onSignOut: () async {},
          location: location,
          address: segments.length == 5
              ? ContractAddress(
                  segments[1],
                  segments[3],
                  ContractPage.values.byName(segments[4]),
                )
              : null,
          onNavigate: (target) => update(() => location = target),
        );
      },
    ),
  );
  await tab('المشروعات', 'المشروعات');
  await click(
    'العقود النشطة',
    'اختر «العقود النشطة» لعرض العقود الجاري تنفيذها',
  );
  await click('تركيب المحور الشرقي', 'اضغط على اسم عقد التركيبات المطلوب');
}

Future<void> showCatalogDemo({
  bool manager = false,
  bool assetRegister = false,
}) async {
  final items = <Map<String, dynamic>>[
    for (final (id, state, color) in [
      if (id == 'manager-pages')
        for (var n = 23; n > 3; n--) (n, 'active', 'أسود'),
      (3, 'pending', 'أزرق'),
      (2, 'rejected', 'أبيض'),
      (1, 'active', 'أخضر'),
    ])
      {
        'id': id,
        'version': 1,
        'status': manager ? 'active' : state,
        if (manager) 'editable': true,
        'payload': <String, String>{
          'code': 'PIPE-${100 + id}',
          'name': 'وصلة ري',
          'category': 'قطع غيار',
          'kind': 'stock',
          'pack': '1',
          'uom': 'قطعة',
          'tracking': 'none',
          'expires': 'false',
          'barcode': '200123456780$id',
          'color': color,
          'specification': '٢ بوصة',
        },
      },
  ];
  final assets = <Map<String, dynamic>>[
    if (manager)
      for (final n in [2, 1])
        {
          'id': n,
          'version': 1,
          'status': 'active',
          'editable': true,
          'payload': <String, String>{
            'number': 'PC-10$n',
            'description': n == 1 ? 'حاسب محمول' : 'حاسب مكتبي',
            'serial': 'SN-6430$n',
            'units': '1',
            'location': 'مكتب المخزن',
            'category': 'أجهزة كمبيوتر',
          },
        },
  ];
  await show(
    CatalogEntryPage(
      location: assetRegister ? Uri.parse('/assets') : null,
      info: {
        'manager': manager,
        'details': manager,
        'active': true,
        'registers': true,
        'warehouse': 'المخزن الرئيسي',
        'name': manager ? 'مدير المخزن' : 'موظف المخزن',
      },
      userId: 'training-demo',
      signOut: () {},
      request: (action, data) async {
        if (action == 'choices') return {'rows': []};
        if (action == 'option') return {'saved': true};
        if (action == 'history') return {'rows': []};
        if (action == 'delete' || action == 'restore') {
          expect(manager, isTrue);
          final rows = data['kind'] == 'asset' ? assets : items;
          final row = rows.singleWhere((r) => r['id'] == data['id']);
          expect(row['version'], data['version']);
          row['version']++;
          row['deleted'] = action == 'delete';
          return {'saved': true};
        }
        if (action == 'register') {
          final status = data['status'] ?? '';
          final search = data['search'] ?? '';
          final matches = (data['kind'] == 'asset' ? assets : items)
              .where(
                (r) =>
                    (r['deleted'] == true) == (data['trash'] == true) &&
                    (status == '' || status == r['status']) &&
                    r['payload'].toString().contains(search),
              )
              .toList();
          final before = data['before'] as int?;
          final limit = data['limit'] as int? ?? 20;
          final remaining = matches.where(
            (r) => before == null || r['id'] < before,
          );
          return {
            'count': matches.length,
            if (data['kind'] == 'asset')
              'quantity': matches.fold<int>(
                0,
                (sum, r) => sum + int.parse(r['payload']['units']),
              ),
            'rows': remaining.take(limit).toList(),
            'more': remaining.length > limit,
          };
        }
        if (action == 'asset_batch') {
          final labels = (data['labels'] as List).cast<Map<String, dynamic>>();
          expect(labels.length, int.parse(data['units']));
          expect(labels.map((l) => l['serial']).toSet().length, labels.length);
          final base = {...data}
            ..remove('labels')
            ..remove('purchases')
            ..remove('key')
            ..remove('id')
            ..remove('version');
          for (final (i, label) in labels.indexed) {
            final rowId = i == 0 && data['id'] != null
                ? data['id']
                : assets.length + 1;
            if (i == 0 && data['id'] != null) {
              final old = assets.singleWhere((r) => r['id'] == rowId);
              expect(label['serial'], old['payload']['serial']);
              assets.remove(old);
            }
            assets.insert(0, {
              'id': rowId,
              'version': 2,
              'status': 'active',
              'editable': true,
              'payload': {...base, ...label, 'units': '1'}..remove('key'),
              'purchases': [],
              'quantity': 1,
            });
          }
          return {'saved': true, 'count': labels.length};
        }
        final rows = action == 'asset' ? assets : items;
        final key = data['id'] ?? rows.length + 1;
        final p = {...data}
          ..remove('id')
          ..remove('version')
          ..remove('key');
        final purchases = p.remove('purchases');
        rows.removeWhere((r) => r['id'] == key);
        rows.insert(0, {
          'id': key,
          'version': 2,
          'status': manager ? 'active' : 'pending',
          if (manager) 'editable': true,
          'payload': p,
          'purchases': purchases ?? [],
          'quantity': action == 'asset' ? int.parse(p['units']) : 0,
        });
        return {'saved': true};
      },
    ),
  );
}

// Save the real exporter output alongside the demo recording, without
// launching a native save dialog or touching the employee's files.
class _TrainingFiles extends FilePicker {
  final files = <String, Uint8List>{};
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    files[fileName!] = bytes!;
    if (!dry) File('${dir.path}/$fileName').writeAsBytesSync(bytes);
    return fileName;
  }
}

Future<void> _managerDemo() async {
  FilePicker.platform = _TrainingFiles();
  await showCatalogDemo(manager: true);
}

// Keep the same file picker across exports.
Future<void> _openAssetRegister() async {
  await showCatalogDemo(manager: true, assetRegister: true);
  await see('سجل الأصول', 'افتح رابط سجل أصول الشركة لمراجعة العهد المسجّلة');
}

Future<void> _saveLabels(String caption) async {
  await click('تصدير PDF', caption);
  for (int i = 0; i < 40 && x('طباعة الباركود').evaluate().isNotEmpty; i++) {
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await t.pump(const Duration(milliseconds: 40));
  }
  await settle();
  final pdf = (FilePicker.platform as _TrainingFiles).files.values.single;
  expect(ascii.decode(pdf.take(4).toList()), '%PDF');
  expect(x('طباعة الباركود'), findsNothing);
  shots.last['after'] = await grab();
}

// A real page from the exported PDF and the Windows print sequence.
Future<void> _printPreview({required bool asset}) async {
  if (dry) return;
  final file = (FilePicker.platform as _TrainingFiles).files.keys.single;
  final preview = '${dir.path}/preview';
  final result = Process.runSync('pdftoppm', [
    '-f',
    '1',
    '-singlefile',
    '-scale-to',
    '1440',
    '-png',
    '${dir.path}/$file',
    preview,
  ]);
  if (result.exitCode != 0) throw StateError(result.stderr.toString());
  final page = (await t.runAsync(() async {
    final codec = await ui.instantiateImageCodec(
      File('$preview.png').readAsBytesSync(),
    );
    final decoded = await codec.getNextFrame();
    codec.dispose();
    return decoded.image;
  }))!;
  addTearDown(page.dispose);
  await t.pumpWidget(const SizedBox.shrink());
  await settle();
  final first = asset
      ? 'ملصق واحد لجهاز واحد'
      : id == 'manager-quantity'
      ? 'ملصقات بنفس الباركود'
      : '٢٤ ملصقًا في الورقة';
  const second = 'Ctrl + P';
  const last = 'الحجم الفعلي  100%';
  await show(
    Scaffold(
      backgroundColor: const Color(0xffeff3ee),
      body: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 510,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'طباعة ملف الباركود',
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    file,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontSize: 19,
                      color: Color(0xff4c6555),
                    ),
                  ),
                  const SizedBox(height: 32),
                  for (final (i, label) in [first, second, last].indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: const Color(0xff375330),
                            foregroundColor: Colors.white,
                            child: Text('${i + 1}'),
                          ),
                          const SizedBox(width: 20),
                          Text(
                            label,
                            textDirection: i == 1
                                ? TextDirection.ltr
                                : TextDirection.rtl,
                            style: const TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 36),
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(blurRadius: 16, color: Color(0x16000000)),
                ],
              ),
              child: RawImage(
                key: const ValueKey('preview-page'),
                image: page,
                width: asset ? 590 : 470,
                fit: BoxFit.contain,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  // The captured screen has changed from the register to the exported file.
  shots.last['after'] = await grab();
  await see(
    first,
    asset
        ? 'طابق المسلسل مع الجهاز، ثم الصق عليه ملصقه فقط'
        : id == 'manager-quantity'
        ? 'راجع عدد الملصقات واسم الأصل والباركود المشترك'
        : 'راجع أول ورقة وتأكد من اسم الصنف واللون قبل الطباعة',
  );
  await see(second, 'من ملف الباركود اضغط مفتاحي Ctrl و P معًا لفتح الطباعة');
  await see(last, 'اختر الطابعة والحجم الفعلي ١٠٠٪، ثم اضغط «طباعة»');
}

void managerLessons() {
  lesson(
    'manager-cleanup',
    'كتابة وصف وحذف صنف أو أصل واسترجاعه',
    'المخزون',
    'وصف حذف استرجاع المحذوفات صنف أصل إدارة المخزن description delete restore item asset',
    () async {
      await _managerDemo();
      await click('سجل الأصناف', 'افتح سجل الأصناف لإضافة وصف لصنف موجود');
      await key('edit-3', 'راجع كود الصنف ثم اضغط «تعديل»');
      await step(
        k('entry-notes'),
        'اكتب التفاصيل في خانة «وصف» أو سيبها فاضية',
        value: 'لخط الري الرئيسي',
      );
      await click('حفظ التعديلات', 'اضغط «حفظ التعديلات»');
      await type('ابحث بالاسم', 'الرئيسي', 'تقدر تبحث بأي كلمة من الوصف');
      await step(
        contains('لخط الري الرئيسي'),
        'الوصف بيظهر تحت اسم الصنف والكود',
        look: true,
      );
      await _openAssetRegister();
      await key('delete-2', 'لو سجّلت أصل بالخطأ، اضغط «حذف» في صفه');
      await step(
        x('عدد القطع في السجل'),
        'راجع الكود والعدد. لو هتقلل الكمية بس استخدم «تعديل»',
        look: true,
      );
      await key(
        'catalog-confirm',
        'اضغط «تأكيد الحذف» لنقل السجل إلى المحذوفات',
      );
      await key('catalog-trash', 'لاسترجاع السجل افتح «المحذوفات»');
      await key('restore-2', 'راجع اسم الأصل ثم اضغط «استرجاع»');
      await key('catalog-confirm', 'أكد الاسترجاع بنفس الكود والباركود');
      await key('catalog-trash', 'ارجع لسجل الأصول');
      await step(
        contains('SN-64302'),
        'الأصل رجع بنفس الباركود وبياناته',
        look: true,
      );
      expect(k('edit-2'), findsOneWidget);
    },
    shell: false,
  );
  lesson(
    'manager-pages',
    'البحث في السجل والتنقل بين الصفحات ومشاركة الرابط',
    'المخزون',
    'فين باقي الأصناف سجل الأصول صفحة تالية نسخ الرابط بحث مشاركة فلتر 20',
    () async {
      await _managerDemo();
      await click(
        'سجل الأصناف',
        'افتح «سجل الأصناف». نفس الخطوات تنفع في سجل الأصول',
      );
      await see(
        'سجل الأصناف',
        'لمشاركة السجل، انسخ رابط الصفحة من شريط العنوان في المتصفح',
      );
      await step(
        find.text('سجل الأصناف').first,
        'الرابط بيفتح نفس السجل بعد تسجيل الدخول، حسب صلاحيات زميلك',
        look: true,
      );
      final scroll = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      for (var i = 0; i < 4; i++) {
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await settle();
      }
      // Start a fresh shot at the scrolled position before tapping Next.
      shots.last['after'] = await grab();
      await step(
        find.byTooltip('الصفحة التالية'),
        'كل صفحة فيها لحد ٢٠ سجل. اضغط «التالي» لعرض الباقي',
      );
      await step(
        k('edit-1'),
        'آخر صفحة ممكن يكون فيها أقل من ٢٠ سجل',
        look: true,
      );
      await type(
        'ابحث بالاسم',
        'PIPE-101',
        'للوصول لصنف بسرعة، ابحث بالاسم أو الكود أو الباركود',
      );
      await step(
        k('edit-1'),
        'البحث يشمل كل الصفحات. لو النتائج في صفحة واحدة، الأسهم بتختفي',
        look: true,
      );
    },
    shell: false,
  );

  lesson(
    'manager-cost',
    'شراء صنف وتعديل سعر الوحدة',
    'المخزون',
    'تكلفة شراء سعر المورد الفاتورة سعر الوحدة سجل الأصناف تشغيلات',
    () async {
      await _managerDemo();
      await click('سجل الأصناف', 'افتح السجل لتسجيل شراء على صنف موجود');
      await key('edit-1', 'حدد الصنف واضغط تعديل');
      await key('section-purchases', 'افتح «السعر والفاتورة»');
      await key('add-purchase', 'أضف سطر شراء مستقل لكل دفعة');
      await type(
        'المورد',
        'النيل',
        'اكتب اسم المورد أو ابحث في الأسماء المحفوظة',
      );
      await type('رقم الفاتورة', 'INV-27', 'اكتب رقم الفاتورة للرجوع إليها');
      await type(
        'تاريخ الشراء',
        '2026-12-20',
        'سجل تاريخ الشراء بالسنة ثم الشهر ثم اليوم',
      );
      await type('الكمية المشتراة', '250', 'أدخل كمية الدفعة بوحدة الصنف');
      await type('سعر شراء الوحدة', '12.50', 'أدخل سعر القطعة وتأكد من العملة');
      await step(
        contains('3125.00'),
        'راجع الإجمالي قبل الحفظ. سجّل الاستلام الفعلي من حركات المخزن',
        look: true,
      );
      await click('حفظ التعديلات', 'احفظ بيانات الفاتورة');
      await key('edit-1', 'لتصحيح السعر افتح نفس الصنف');
      await key('section-purchases', 'استخدم السطر الموجود لنفس الفاتورة');
      await type(
        'سعر شراء الوحدة',
        '12.75',
        'صحح سعر الوحدة وراجع الإجمالي الجديد',
      );
      await click('حفظ التعديلات', 'احفظ التعديل من غير إضافة دفعة مكررة');
    },
    shell: false,
  );
  lesson(
    'manager-specs',
    'تسجيل مكتب وتحديد العمر بالسنوات والمواصفات والعهدة',
    'المخزون',
    'مكتب أثاث أصول قياسات خشب عهدة خصائص نوع تصنيف',
    () async {
      await _managerDemo();
      await click('سجل الأصول', 'من الصفحة الرئيسية افتح سجل الأصول');
      await click('إضافة أصل', 'من سجل أصول الشركة سجّل بيانات الأثاث الموجود');
      await key('generate-number', 'اضغط «إنشاء كود»');
      await type('اسم الأصل', 'مكتب خشب', 'اكتب اسمًا واضحًا للأصل');
      await type('التصنيف', 'أثاث مكتبي', 'حدد التصنيف الرئيسي');
      await type('النوع', 'مكتب', 'حدد النوع لتظهر خصائصه');
      await type('حالة الأصل', 'مستعمل', 'صف الحالة الفعلية');
      await type('مكان الأصل', 'المقر', 'حدد موقع المكتب');
      await type(
        'العمر المتوقع بالسنوات',
        '٥',
        'اكتب العمر المتوقع بالسنوات لو معروف. الإهلاك مسؤولية الحسابات',
      );
      await key('section-spec', 'افتح الخامة والمقاسات والمواصفات');
      await type('الخامة', 'خشب', 'اختر الخامة من القائمة أو اكتبها');
      await type('الشكل', 'مستطيل', 'حدد الشكل ثم راجع وحدة القياس');
      await type('الطول', '160', 'أدخل الطول بالسنتيمتر');
      await type('العرض', '80', 'أدخل العرض بنفس الوحدة');
      await key('section-custody', 'افتح الموقع والعهدة');
      await type('الغرفة', 'الإدارة 2', 'حدد الغرفة أو مكان الاستخدام');
      await type('صاحب العهدة', 'موظف التدريب', 'اختر مستلم العهدة');
      await click('حفظ', 'احفظ الأصل ويمكنك استكمال بيانات الشراء لاحقًا');
    },
    shell: false,
  );

  lesson(
    'manager-item',
    'إضافة صنف وإنشاء الكود والباركود',
    'المخزون',
    'صنف جديد رمز SKU باركود فئة وحدة حفظ',
    () async {
      await _managerDemo();
      await click('إضافة صنف', 'لقطع الغيار والمستهلكات، افتح «إضافة صنف»');
      await step(
        contains('راجع اسم الصنف'),
        'الشريط الأصفر يوضح البيانات المطلوبة للحفظ',
        look: true,
      );
      await key('generate-code', 'اكتب كود الصنف أو اضغط «إنشاء كود»');
      await type('اسم الصنف', 'محبس ري', 'اكتب اسمًا يسهل البحث عنه في السجل');
      await key(
        'generate-barcode',
        'لو الصنف من غير باركود، اضغط «إنشاء باركود»',
      );
      await type(
        'التصنيف',
        'مستلزمات الري',
        'ابحث عن التصنيف أو اكتب اسمًا جديدًا',
      );
      await key(
        'remember-category',
        'اضغط إضافة للقائمة لاستخدامها في المرات القادمة',
      );
      await type('النوع', 'محبس', 'اختر النوع أو اكتب نوعًا جديدًا');
      await type('وحدة الصرف', 'قطعة', 'حدّد وحدة العد، مثل قطعة أو متر');
      await type(
        'عدد الوحدات في العبوة',
        '10',
        'اكتب عدد القطع في العبوة، وليس رصيد المخزن',
      );
      await key(
        'section-tracking',
        'افتح «اللون والتتبع» لتسجيل المقاس واللون',
      );
      await type('اللون', 'أزرق', 'سجّل اللون لتمييزه عن باقي الأصناف');
      await type(
        'المقاس أو المواصفات',
        '٢ بوصة',
        'أضف المقاس أو المواصفات المميزة',
      );
      await click('حفظ', 'اضغط «حفظ» مرة واحدة لتسجيل الصنف مباشرة');
      await click('سجل الأصناف', 'افتح سجل الأصناف للتأكد من الإضافة');
      await step(
        contains('محبس ري'),
        'ستجد الصنف الجديد هنا، ويمكنك تعديله أو طباعة باركوده',
        look: true,
      );
    },
    shell: false,
  );
  lesson(
    'manager-asset',
    'تسجيل أجهزة بالرقم المسلسل وطباعة باركود كل جهاز',
    'المخزون',
    'أصل جهاز عهدة رقم مسلسل باركود طباعة رول',
    () async {
      await _managerDemo();
      await click('سجل الأصول', 'من الصفحة الرئيسية افتح سجل الأصول');
      await click('إضافة أصل', 'من سجل أصول الشركة سجّل عهدة جهاز موجود');
      await key('generate-number', 'لو الأصل من غير كود، اضغط «إنشاء كود»');
      await type('اسم الأصل', 'شاشة مكتب', 'اكتب اسم الأصل');
      await type('مكان الأصل', 'مكتب المشتريات', 'حدّد مكان الأصل الفعلي');
      await key(
        'track-individual',
        'اختار «بالرقم المسلسل» لو كل جهاز له ملصق مستقل',
      );
      await type('الكمية', '٢', 'اكتب عدد الأجهزة، هنا هنسجّل شاشتين');
      await step(
        k('entry-serial'),
        'أول رقم جاهز تلقائي، وممكن تكتب مسلسل الجهاز مكانه',
        look: true,
      );
      await step(
        k('entry-batch.sn1'),
        'راجع مسلسل الشاشة التانية، لازم يختلف عن الأولى',
        look: true,
      );
      await click('حفظ', 'اضغط حفظ مرة واحدة علشان تسجّل الشاشتين');
      await see('سجل الأصول', 'راجع الجهاز في سجل الأصول بعد الحفظ');
      await key(
        'print-3',
        'كل شاشة ليها صف مستقل. اختار الباركود من صف الشاشة المطلوبة',
      );
      await click(
        'A4 · 24 ملصقًا في الورقة',
        'اختر نوع الورق حسب الطابعة التي تستخدمها',
      );
      await step(
        x('رول · 64 × 34 مم').last,
        'لطابعة الملصقات، اختر مقاس الرول المطابق',
      );
      await _saveLabels('صدّر ملف الملصق وافتحه للطباعة بالحجم الفعلي');
      await _printPreview(asset: true);
    },
    shell: false,
  );
  lesson(
    'manager-quantity',
    'تسجيل الأثاث بالكمية وزيادة العدد بنفس الباركود',
    'المخزون',
    'تعديل عدد أصول أصل كمية كراسي أثاث مكتب دولاب باركود واحد مشترك طباعة ملصقات زيادة الكمية qty quantity asset shared barcode',
    () async {
      await _managerDemo();
      await click('سجل الأصول', 'من الصفحة الرئيسية افتح سجل الأصول');
      await click(
        'إضافة أصل',
        'سجّل العهد المتطابقة بالكمية في سجل أصول الشركة',
      );
      await type('اسم الأصل', 'كرسي مكتب', 'اكتب اسم واضح للقطع المتطابقة');
      await key('track-quantity', 'اختار «بالكمية» لسجل واحد وباركود واحد');
      await key(
        'generate-number',
        'اضغط «إنشاء كود» علشان يظهر الباركود المشترك',
      );
      await type('مكان الأصل', 'مقر الدقي', 'حدّد مكان الكراسي');
      await type('الكمية', '٣', 'اكتب عدد الكراسي الموجودة في المكان ده');
      await click('حفظ', 'احفظ الكراسي في سجل واحد');
      await see('سجل الأصول', 'راجع العدد في سجل الأصول بعد الحفظ');
      await key('edit-3', 'اضغط تعديل جنب كرسي المكتب');
      await type(
        'الكمية بعد التعديل',
        '٥',
        'لو زادوا كرسيين، اكتب الإجمالي الجديد ٥',
      );
      await step(
        contains('بنفس الباركود الحالي'),
        'الباركود القديم هيفضل زي ما هو',
        look: true,
      );
      await click('حفظ التعديلات', 'احفظ واتأكد إن الكمية بقت ٥');
      await key('print-3', 'اضغط الباركود لطباعة ملصقات الكراسي');
      await step(
        k('label-copies'),
        'العدد جاهز لكل الكراسي. لو محتاج الزيادة بس، اكتب ٢',
        value: '٢',
      );
      await _saveLabels('صدّر ملف الملصقات وراجع النسخ قبل الطباعة');
      await _printPreview(asset: false);
    },
    shell: false,
  );
  lesson(
    'manager-edit',
    'تعديل صنف وزيادة عدد الأجهزة مع الاحتفاظ بالباركود',
    'المخزون',
    'تعديل حفظ بحث سجل أصناف أصول تغيير موقع كمية زيادة العدد الرقم المسلسل أجهزة باركود منفصل serial qty asset edit',
    () async {
      await _managerDemo();
      await click('سجل الأصناف', 'لتصحيح صنف موجود، افتح «سجل الأصناف»');
      await type('ابحث بالاسم', 'PIPE-101', 'ابحث بالاسم أو الكود أو الباركود');
      await key('edit-1', 'طابق الرمز واللون، ثم اضغط «تعديل» في نفس الصف');
      await type(
        'اسم الصنف',
        'وصلة ري داخلية',
        'صحّح الاسم مع الاحتفاظ بالرمز والباركود',
      );
      await click('حفظ التعديلات', 'اضغط «حفظ التعديلات» لتطبيق التصحيح فورًا');
      await step(
        contains('وصلة ري داخلية'),
        'تأكد من الاسم الجديد في الصف نفسه',
        look: true,
      );
      await _openAssetRegister();
      await step(
        contains('SN-64301'),
        'حدد الجهاز من باركوده الحالي قبل التعديل',
        look: true,
      );
      await key('edit-1', 'اختر «تعديل» بجانب الجهاز المطلوب');
      await key(
        'track-individual',
        'اختار «بالرقم المسلسل» علشان كل جهاز يكون له باركود مستقل',
      );
      await type(
        'الكمية بعد التعديل',
        '٣',
        'لو هتزود جهازين على الجهاز ده اكتب الإجمالي ٣',
      );
      await step(
        k('entry-serial'),
        'باركود الجهاز الأول محفوظ ومش هيتغيّر',
        look: true,
      );
      await step(
        k('entry-batch.sn1'),
        'الجهازين الجداد ليهم أرقام مختلفة. راجعها قبل الحفظ',
        look: true,
      );
      await click('حفظ التعديلات', 'احفظ التعديلات مرة واحدة');
      await step(
        contains('SN-64301'),
        'الجهاز الأصلي موجود بنفس الباركود، وكل جهاز جديد له صف مستقل',
        look: true,
      );
      expect(k('print-4'), findsOneWidget);
    },
    shell: false,
  );
  lesson(
    'manager-print',
    'طباعة باركود الصنف وتسجيل لون جديد',
    'المخزون',
    'طباعة باركود ملصقات نسخ PDF لون مقاس مواصفات',
    () async {
      await _managerDemo();
      await click('سجل الأصناف', 'افتح السجل وحدّد الصنف بالمقاس واللون');
      await key('variant-1', 'لإضافة لون مختلف، اضغط زر النسخ في صف الصنف');
      await step(
        k('entry-code'),
        'النسخة لها رمز وباركود جديدان، والأصل يظل كما هو',
        look: true,
      );
      await key(
        'section-tracking',
        'افتح «اللون والتتبع» لتغيير مواصفات النسخة',
      );
      await type('اللون', 'أحمر', 'اكتب اللون الجديد، وغيّر المقاس إذا لزم');
      await click('حفظ', 'احفظ اللون الجديد كصنف مستقل');
      await key('print-4', 'اضغط «الباركود» بجوار اللون الأحمر');
      await type(
        'عدد الملصقات',
        '400',
        'لعدد ٤٠٠ قطعة متطابقة، اطبع ٤٠٠ نسخة بنفس الباركود',
      );
      await see(
        'A4 · 24 ملصقًا في الورقة',
        'ورقة واحدة تسع ٢٤ ملصقًا، والطباعة لا تغيّر الرصيد',
      );
      await _saveLabels('اضغط «تصدير PDF» ثم افتح الملف المحفوظ');
      await _printPreview(asset: false);
    },
    shell: false,
  );
  lesson(
    'manager-csv',
    'تصدير سجل الأصناف والأصول إلى CSV',
    'المخزون',
    'تنزيل CSV إكسل Excel تصدير الكل بحث سجلات',
    () async {
      await _managerDemo();
      await click('سجل الأصناف', 'لتنزيل قائمة الأصناف، افتح «سجل الأصناف»');
      await type(
        'ابحث بالاسم',
        'أزرق',
        'ابحث عن الأصناف الزرقاء لتصديرها لوحدها',
      );
      await key('catalog-export', 'اضغط «تصدير CSV» لاختيار السجلات المطلوبة');
      await click(
        'تصدير النتائج CSV',
        'اختار «تصدير النتائج CSV» لتنزيل كل الصفوف المطابقة للبحث',
      );
      await see('تم تصدير 1 سجل', 'راجع عدد السجلات قبل فتح الملف');
      await key(
        'catalog-export',
        'اضغط «تصدير CSV» مرة تانية لتنزيل كل الأصناف',
      );
      await key(
        'catalog-export-all',
        'اختار «تصدير الكل CSV» لتنزيل كل الأصناف حتى مع البحث',
      );
      await see('تم تصدير 3 سجل', 'تأكد من العدد، ثم افتح ملف الأصناف في إكسل');
      await _openAssetRegister();
      await key(
        'catalog-export',
        'من غير بحث، اضغط «تصدير CSV» لحفظ ملف الأصول كله',
      );
      await see(
        'تم تصدير 2 سجل',
        'افتح ملف الأصول في إكسل، وتأكد من عدد السجلات',
      );
      final files = (FilePicker.platform as _TrainingFiles).files;
      for (final entry in {'items': 3, 'assets': 2}.entries) {
        final csv = utf8.decode(files['AgroNova-${entry.key}.csv']!);
        expect(const LineSplitter().convert(csv).length, entry.value + 1);
      }
    },
    shell: false,
  );
}

void catalogLessons() {
  lesson(
    'entry-serial',
    'إنشاء رقم وطباعة ملصق الأصل',
    'المخزون',
    'أصل مسلسل باركود توليد ملصق طباعة جهاز',
    () async {
      await showCatalogDemo(assetRegister: true);
      await click('إضافة أصل', 'من رابط سجل أصول الشركة سجّل عهدة جهاز موجود');
      await key(
        'generate-number',
        'أنشئ رقم الأصل، ثم راجع الحقول المطلوبة أعلى النموذج',
      );
      await type('اسم الأصل', 'حاسب محمول', 'اكتب اسم الجهاز');
      await type(
        'الموقع',
        'مكتب المخزن',
        'حدّد مكانه واترك عدد الوحدات واحدًا',
      );
      await key(
        'generate-serial',
        'إن لم تجد المسلسل على الجهاز، أنشئ له رقمًا داخليًا',
      );
      await click('إرسال للمراجعة', 'احفظ الأصل مرة واحدة قبل طباعة الملصق');
      await see('سجل الأصول', 'تأكّد من ظهور الجهاز في سجل الأصول');
      await key('print-1', 'اضغط «الباركود» لمعاينة رقم الجهاز');
      await see(
        'تصدير PDF',
        'صدّر الملصق واطبعه بالحجم الفعلي لهذا الجهاز فقط',
      );
    },
    shell: false,
  );
  lesson(
    'entry-labels',
    'طباعة ٤٠٠ ملصق وإضافة لون جديد',
    'المخزون',
    'طباعة باركود أصناف نسخ مواصفات ألوان PDF',
    () async {
      await showCatalogDemo();
      await click('سجل الأصناف', 'افتح سجل الأصناف وحدّد الصنف ولونه ومقاسه');
      await key('print-1', 'للكمية المتطابقة، افتح الباركود مرة واحدة');
      await type(
        'عدد الملصقات',
        '400',
        'اكتب ٤٠٠ لطباعة نفس الباركود على كل قطعة',
      );
      await see(
        'تصدير PDF',
        'اختر الورق وصدّر الملف. الطباعة لا تغيّر رصيد المخزن',
      );
      await step(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.close),
        ),
        'أغلق المعاينة للعودة إلى السجل',
      );
      await key('variant-1', 'للون أو مقاس آخر اضغط زر النسخ بجوار الباركود');
      await step(
        k('entry-code'),
        'للصنف الجديد رمز وباركود مختلفان تلقائيًا',
        look: true,
      );
      await type('اللون', 'أحمر', 'حدّد اللون المختلف');
      await type(
        'المواصفات أو المقاس',
        '٣ بوصة',
        'أدخل المقاس الخاص بهذا الصنف',
      );
      await click('إرسال للمراجعة', 'أرسله للمراجعة ليظهر في سطر مستقل');
    },
    shell: false,
  );
  lesson(
    'entry-register',
    'متابعة السجلات والتعديل وتصدير CSV',
    'المخزون',
    'مراجعة حالة طلب تعديل بحث الأصول تصدير CSV إكسل',
    () async {
      await showCatalogDemo();
      await see('تسجيل الأصناف', 'تأكد من اسم المخزن قبل مراجعة الأصناف');
      await click('سجل الأصناف', 'لقطع الغيار والمستهلكات افتح سجل الأصناف');
      await see('تمت الإضافة', 'الأخضر يعني تمت الإضافة، والأصفر قيد المراجعة');
      await type('بحث بالاسم', 'أبيض', 'ابحث بالاسم أو اللون أو الرمز');
      await see('مطلوب تعديل', 'راجع السطر المطلوب تعديله قبل فتحه');
      await key('edit-2', 'اضغط تعديل لتصحيح نفس السجل دون تكراره');
      await type(
        'اسم الصنف',
        'وصلة ري داخلية',
        'صحّح الاسم وراجع الحقول المطلوبة',
      );
      await click('إرسال للمراجعة', 'أعد إرسال الصنف للمراجعة');
      await see('قيد المراجعة', 'تأكد من ظهور الحالة الجديدة');
      await step(
        k('catalog-export'),
        'من «تصدير CSV» تقدر تنزّل سجلاتك في ملف واحد',
        look: true,
      );
    },
    shell: false,
  );
}

void main() {
  managerLessons();
  catalogLessons();
  for (final asset in [false, true]) {
    lesson(
      asset ? 'entry-asset' : 'entry-item',
      asset ? 'تسجيل أصل وإرساله للمراجعة' : 'تسجيل صنف وإرساله للاعتماد',
      'المخزون',
      asset ? 'أصل ثابت تسجيل أصل عهدة' : 'صنف رمز مخزون باركود',
      () async {
        final calls = <String>[];
        await show(
          CatalogEntryPage(
            location: asset ? Uri.parse('/assets') : null,
            info: {
              'active': true,
              'registers': asset,
              'warehouse': 'المخزن الرئيسي',
              'name': 'موظف المخزن',
            },
            userId: 'demo-entry',
            signOut: () {},
            request: (action, data) async {
              if (action == 'register') return {'rows': [], 'more': false};
              calls.add(action);
              return {'saved': true};
            },
          ),
        );
        final title = asset ? 'سجل الأصول' : 'تسجيل الأصناف';
        await see(
          title,
          asset
              ? 'افتح رابط سجل أصول الشركة لتسجيل العهدة فقط'
              : 'بعد تسجيل الدخول، تأكّد من اسم المخزن أعلى الشاشة',
        );
        if (asset) {
          await click('إضافة أصل', 'للأجهزة والأثاث اختر «إضافة أصل»');
          await key(
            'generate-number',
            'أدخل رقم الأصل الموجود أو أنشئ رقمًا جديدًا إذا لم يكن له رقم',
          );
          await type('اسم الأصل', 'كمبيوتر مكتبي', 'اكتب اسمًا واضحًا للأصل');
          await type('الموقع', 'مكتب الحسابات', 'اكتب مكان وجود الأصل الفعلي');
          await type(
            'عدد الوحدات',
            '1',
            'سجّل كل جهاز له رقم مسلسل في طلب منفصل',
          );
          await type(
            'التصنيف',
            'أجهزة كمبيوتر',
            'حدّد التصنيف التي ينتمي إليها الأصل',
          );
          await type(
            'الرقم المسلسل',
            'PC-64028',
            'انقل الرقم المسلسل من ملصق الجهاز',
          );
          await type('الموديل', 'Office 15', 'أضف الموديل إن كان معروفًا');
          await type(
            'صاحب العهدة',
            'موظف الحسابات',
            'حدّد صاحب العهدة إن كان الأصل في عهدة شخص',
          );
        } else {
          await click('إضافة صنف', 'لقطع الغيار والمستهلكات اختر «إضافة صنف»');
          await key(
            'generate-code',
            'اكتب رمز الصنف الحالي أو اضغط «إنشاء كود» إذا لم يكن له رمز',
          );
          await type(
            'اسم الصنف',
            'وصلة ري ٢ بوصة',
            'اكتب اسم الصنف والمقاس لتمييزه',
          );
          await key(
            'generate-barcode',
            'استخدم الباركود الموجود، أو أنشئ باركود داخلي عند الحاجة',
          );
          await type(
            'التصنيف',
            'مستلزمات ري',
            'اكتب التصنيف مثل مستلزمات الري',
          );
          await see('مخزون', 'اختر نوع الصنف حسب استخدامه');
          await type('وحدة الصرف', 'قطعة', 'اكتب وحدة العد مثل قطعة أو متر');
          await type(
            'عدد الوحدات في العبوة',
            '10',
            'أدخل عدد الوحدات داخل العبوة الواحدة',
          );
          await see(
            'بدون تتبع',
            'اختر التتبع بالدفعة أو الرقم المسلسل عند الحاجة',
          );
        }
        await click(
          'إرسال للمراجعة',
          'راجع البيانات واضغط مرة واحدة على «إرسال للمراجعة»',
        );
        expect(calls, [asset ? 'asset' : 'item']);
        await see(
          title,
          asset
              ? 'تم إرسال بيانات العهدة للمراجعة دون إنشاء قيد محاسبي'
              : 'الصنف في انتظار الاعتماد. لا تسجّله مرة أخرى',
        );
      },
      shell: false,
    );
  }
  lesson(
    'login',
    'تسجيل الدخول وفتح مساحة العمل',
    'البداية',
    'دخول حساب بريد كلمة المرور login sign in',
    () async {
      bool inside = false;
      await show(
        StatefulBuilder(
          builder: (context, update) => inside
              ? home()
              : SignInPage(
                  authenticate: (email, password) async {
                    update(() => inside = true);
                  },
                ),
        ),
      );
      await step(
        k('login-email'),
        'اكتب بريد العمل المسجّل لحسابك',
        value: 'sara@example.test',
      );
      await step(
        k('login-password'),
        'أدخل كلمة المرور الخاصة بك',
        value: 'Sample.245!',
      );
      await key('login-submit', 'اضغط على «دخول» لفتح الصفحة الرئيسية');
      await step(
        k('finance-الشركة'),
        'تظهر لك الأقسام المتاحة حسب صلاحياتك',
        look: true,
      );
      await key(
        'account-menu',
        'افتح قائمة حسابك للوصول إلى الإعدادات والخروج',
      );
      await see(
        'تسجيل الخروج',
        'عند استخدام جهاز مشترك، سجّل الخروج بعد العمل',
      );
    },
    shell: false,
  );
  lesson(
    'company',
    'تعديل اسم الشركة ورمزها',
    'البداية',
    'شركة اعداد بيانات الشركة تعديل اسم رمز company setup',
    () async {
      await settings('company', 'بيانات الشركة');
      await click('تعديل بيانات الشركة', 'اضغط على «تعديل بيانات الشركة»');
      await type(
        'اسم الشركة',
        'شركة التدريب',
        'اكتب الاسم الذي سيظهر للموظفين',
      );
      await type('رمز الشركة', 'TRN', 'استخدم رمزًا قصيرًا يميّز الشركة');
      await click('حفظ التغييرات', 'احفظ التغييرات');
      await see('TRN', 'تأكد من ظهور الرمز الجديد في بيانات الشركة');
    },
  );
  lesson(
    'employees',
    'إضافة موظف وتحديد دوره',
    'البداية',
    'إضافة موظف حساب الموظفين بريد صلاحيات employee invite',
    () async {
      await settings('employees', 'الموظفون');
      await click('إضافة موظف', 'اختر «إضافة موظف»');
      await type('الاسم الكامل', 'أحمد سامي', 'اكتب اسم الموظف بالكامل');
      await type(
        'بريد العمل',
        'ali@example.test',
        'أدخل البريد الذي سيستخدمه لتسجيل الدخول',
      );
      await see('موظف', 'راجع الدور قبل الحفظ. اختر أقل صلاحية تكفي للعمل');
      await step(
        find.widgetWithText(FilledButton, 'إضافة موظف').last,
        'اضغط على «إضافة موظف» للحفظ',
      );
      expect(_repo.people, hasLength(1));
      await see('أحمد سامي', 'تأكد من ظهور الاسم في جدول الموظفين');
    },
  );
  lesson(
    'permissions',
    'معرفة صلاحيات كل دور',
    'البداية',
    'صلاحيات وصول موظف مدير مسؤول قراءة فقط permissions roles',
    () async {
      await settings('permissions', 'الصلاحيات');
      await see('دورك', 'هنا تجد دورك الحالي في الشركة');
      await see('مسؤول الشركة', 'مسؤول الشركة يدير البيانات وحسابات الموظفين');
      await see('مدير', 'راجع صلاحيات المدير للتأكد من نطاق إدارة العقود');
      await see('موظف', 'راجع ما يستطيع الموظف الاطلاع عليه');
      await see('للقراءة فقط', 'اختر هذا الدور عند الحاجة إلى الاطلاع فقط');
    },
  );
  lesson(
    'contracts',
    'إنشاء مسودة عقد تركيبات',
    'العقود',
    'إضافة عقد جديد إنشاء مسودة تركيبات عقود contract draft',
    () async {
      await settings('contracts', 'العقود');
      await click('إضافة عقد', 'ابدأ عقدًا جديدًا من «إضافة عقد»');
      await type('رقم العقد', 'INS-001', 'أدخل رقمًا فريدًا للعقد');
      await type(
        'اسم العقد',
        'تركيبات الأجهزة',
        'اختر اسمًا واضحًا لفريق العمل',
      );
      await see(
        'تفاصيل إضافية',
        'يمكنك فتح التفاصيل لإضافة بيانات العميل والتواريخ',
      );
      await click('حفظ المسودة', 'احفظ المسودة للمراجعة قبل تفعيل العقد');
      await see('INS-001', 'راجع رقم العقد في السجل');
    },
  );
  lesson(
    'inventory',
    'إضافة صنف وسعر الشراء من شاشة المخزن',
    'المخزون',
    'أصناف المخزن إضافة صنف إنشاء كود باركود sku barcode inventory',
    () async {
      await tab('INV', 'المخزون');
      await click('أصناف المخزن', 'افتح المخزن الذي تعمل عليه');
      await click('إضافة صنف', 'اضغط على «إضافة صنف»');
      await key(
        'generate-code',
        'اضغط على «إنشاء كود» إذا لم يكن للصنف رمز مسبق',
      );
      await type('اسم الصنف', 'وصلة ري', 'اكتب اسمًا يميّز الصنف في البحث');
      await key(
        'generate-barcode',
        'اضغط على «إنشاء باركود» لإنشاء باركود داخلي',
      );
      await type('التصنيف', 'مستلزمات ري', 'حدّد التصنيف لتسهيل تجميع الأصناف');
      await type('وحدة الصرف', 'قطعة', 'أدخل الوحدة التي سيُحسب بها الرصيد');
      await type(
        'سعر شراء الوحدة',
        '25',
        'اكتب سعر شراء القطعة، ثم راجع العملة',
      );
      await type('الكمية المشتراة', '40', 'سجّل عدد القطع المشتراة');
      await see(
        'حفظ',
        'اضغط «حفظ» لتسجيل الصنف. سجّل الاستلام من المخزن لإضافة الرصيد',
      );
    },
  );

  lesson(
    'workers',
    'تسجيل عامل بالموقع',
    'الموقع',
    'موقع عمال العاملين إضافة موظف موقع التصنيف أيام العمل والراحة site workers',
    () async {
      await tab('الموقع', 'الموقع');
      await click('العاملون بالموقع', 'افتح «العاملون بالموقع»');
      await see('موقع التدريب', 'تأكد أنك تسجّل العامل في الموقع الصحيح');
      await click('إضافة موظف', 'اضغط على «إضافة موظف»');
      await type('اسم العامل', 'عمر علي', 'أدخل اسم العامل كما يظهر في الكشف');
      await type('المسمى الوظيفي', 'فني تركيب', 'سجّل المسمى الوظيفي');
      await see('عمال', 'راجع تصنيف العامل');
      await type('أيام العمل', '22', 'اكتب عدد أيام العمل في دورة العامل');
      await type('أيام الراحة', '8', 'أضف عدد أيام الراحة حسب جدول الموقع');
      await click('حفظ', 'اضغط على «حفظ» لتسجيل العامل');
    },
  );
  lesson(
    'caravans',
    'تسجيل كرفان وتحديد سعته',
    'الموقع',
    'سكن تسكين كرفانات إضافة كرفان حمامات سراير موقع housing rooms',
    () async {
      await tab('الموقع', 'الموقع');
      await click('الكرفانات والسكن', 'افتح سجل الكرفانات والسكن');
      await click('إضافة كرفان', 'اختر «إضافة كرفان»');
      await type('اسم الوحدة', 'سكن الفنيين', 'اكتب اسمًا واضحًا لوحدة السكن');
      await type('كود الوحدة', 'C-01', 'أدخل كودًا فريدًا للكرفان');
      await see('سكن عاملين', 'راجع نوع الاستخدام والطول قبل تحديد السعة');
      await step(
        find.byType(DropdownButtonFormField<int>),
        'افتح قائمة الأطوال',
      );
      await step(
        x(caravanLength(9)).last,
        'اختر الطول الفعلي للكرفان، مثل ٩ أمتار',
      );
      await type('عدد السراير', '4', 'اكتب عدد السراير المتاحة داخل الوحدة');
      await type('عدد الحمامات', '1', 'اكتب عدد الحمامات');
      await type(
        'الموقع داخل المعسكر',
        'البوابة الشرقية',
        'حدّد مكان الكرفان داخل المعسكر',
      );
      await click('حفظ', 'احفظ الوحدة لبدء التسكين');
      expect(field('اسم الوحدة'), findsNothing);
    },
  );
  lesson(
    'devices',
    'تجهيز جهاز للحضور',
    'الموقع',
    'أجهزة الحضور ربط جهاز محطة بصمة حضور انصراف attendance device',
    () async {
      await tab('الموقع', 'الموقع');
      await click('أجهزة الحضور', 'افتح «أجهزة الحضور» من الجهاز المراد ربطه');
      await see('موقع التدريب', 'راجع اسم الموقع قبل الربط');
      await see(
        'فتح محطة الحضور',
        'يُستخدم هذا الزر لفتح المحطة بعد ربط الجهاز',
      );
      await click('ربط جهاز حضور', 'اختر «ربط جهاز حضور»');
      await type(
        'اسم الجهاز',
        'لابتوب البوابة',
        'اكتب اسمًا يميّز الجهاز ومكانه',
      );
      await see('حفظ', 'احفظ على جهاز الموقع، ثم افتح محطة الحضور');
    },
  );
  lesson(
    'pivot',
    'إضافة بيفوت جديد',
    'التركيبات',
    'إضافة بيفوت نقطة زون كود القاعدة جديد pivot installation',
    () async {
      await register();
      await click('إضافة بيفوت', 'من سجل نقاط التركيب، اختر «إضافة بيفوت»');
      await type('الزون', 'H', 'أدخل الزون الوارد من الموقع');
      await type('رقم الجهاز / القاعدة', '5', 'أدخل رقم الجهاز أو القاعدة');
      await type('كود النقطة', 'H5', 'تأكد من مطابقة كود النقطة للكشف');
      await type('القطاع', 'الشرقي', 'سجّل القطاع لتسهيل البحث لاحقًا');
      await type(
        'مقاول التركيب',
        'مقاول التدريب',
        'أضف مقاول التركيب إذا تم إسناد النقطة',
      );
      await step(
        find.widgetWithText(FilledButton, 'حفظ'),
        'احفظ النقطة. سجّل باقي المراحل عند تأكيدها',
      );
    },
    shell: false,
  );
  lesson(
    'date',
    'استكمال تاريخ تركيب بيفوت',
    'التركيبات',
    'تسجيل تحديث الموقع مركب بدون تاريخ تصحيح تاريخ التركيب الفعلي كهرباء installation date',
    () async {
      await register();
      await click('A01', 'افتح النقطة التي تأكد تركيبها من الموقع');
      await click('تسجيل تحديث الموقع', 'اختر «تسجيل تحديث الموقع»');
      await step(
        field('تاريخ التركيب الفعلي'),
        'استخدم التاريخ المؤكّد من الموقع فقط',
        look: true,
      );
      await type(
        'تاريخ التركيب الفعلي',
        '2026-11-16',
        'اكتب السنة ثم الشهر ثم اليوم',
      );
      await see('تأكيد الكهرباء', 'تأكيد الكهرباء مستقل عن تاريخ التركيب');
      await click('حفظ', 'احفظ التاريخ ليظهر التركيب في تقارير الفترة');
    },
    shell: false,
  );
  lesson(
    'foe',
    'تسجيل محضر مستقبل مصر والنواقص',
    'التركيبات',
    'تسليم استلام محضر موقع مستقبل مصر نواقص إصلاحات FOE commissioning handover',
    () async {
      await register();
      await click('إضافة بيفوت', 'في نموذج إضافة النقطة، ابدأ بكود البيفوت');
      await type('كود النقطة', 'H6', 'تأكد من مطابقة الكود للمحضر');
      await step(
        find.byType(ChoiceChip).at(6),
        'من شريط الخطوات، اختر «مستقبل مصر»',
      );
      await type(
        'تاريخ محضر الاستلام الموقّع',
        '2026-11-18',
        'أدخل تاريخ المحضر الموقّع لاحتساب التسليم',
      );
      await type('أقسام لجنة', 'التشغيل', 'أضف أقسام اللجنة المذكورة بالمحضر');
      await type(
        'النواقص أو المشاكل',
        'استبدال وصلة',
        'اكتب كل بند متابعة في سطر مستقل',
      );
      await step(
        find.widgetWithText(FilledButton, 'حفظ'),
        'احفظ التسليم. تظل النواقص مفتوحة حتى حلّها',
      );
    },
    shell: false,
  );
  lesson(
    'inspection',
    'الفحص والاختبارات المستقلة',
    'التركيبات',
    'فحص زيماتيك اختبار جاف مياه رطب تاريخ Zimmatic checklist wet dry',
    () async {
      await register();
      await click(
        'إضافة بيفوت',
        'افتح نموذج إضافة النقطة عند تسجيل بيانات الفحص',
      );
      await type('كود النقطة', 'H7', 'راجع الكود في تقرير الموقع');
      await step(find.byType(ChoiceChip).at(5), 'انتقل إلى خطوة فحص Zimmatic');
      await type(
        'تاريخ فحص وتسليم',
        '2026-11-15',
        'أدخل تاريخ التسليم الفعلي لشركة Zimmatic',
      );
      await type('المسؤول عن الفحص', 'هاني', 'أدخل اسم المسؤول عن الفحص');
      await type(
        'تاريخ الاختبار الجاف',
        '2026-11-13',
        'سجّل تاريخ الاختبار الجاف من تقريره',
      );
      await step(
        field('تاريخ اختبار المياه'),
        'اترك تاريخ اختبار المياه فارغًا حتى تأكيده',
        look: true,
      );
      await step(
        find.widgetWithText(FilledButton, 'حفظ'),
        'احفظ التواريخ المؤكدة فقط',
      );
    },
    shell: false,
  );

  lesson(
    'bank',
    'تعريف بنك جديد',
    'النقدية',
    'نقدية بنك حساب بنكي إضافة اسم رمز فرع بنوك CM cash bank',
    () async {
      await tab('CM', 'النقدية');
      await click('إنشاء البنوك', 'افتح «إنشاء البنوك»');
      await click('إنشاء بنك', 'اختر إنشاء بنك قبل تعريف فروعه');
      await type('رمز البنك', 'TRB', 'أدخل رمزًا مميزًا للبنك');
      await type(
        'اسم البنك',
        'بنك التدريب',
        'سجّل اسم البنك كما يظهر في مستنداته',
      );
      await type('الدولة', 'مصر', 'أدخل الدولة التي يعمل فيها البنك');
      await see(
        'حفظ وإغلاق',
        'راجع البيانات ثم احفظ. يمكنك إضافة الفرع بعد ذلك',
      );
    },
  );
  lesson(
    'customer',
    'فتح بطاقة عميل وإضافة موقع',
    'العملاء',
    'عملاء عميل جديد فوترة رمز عنوان موقع ائتمان AR customer',
    () async {
      await tab('AR', 'العملاء');
      await click('العملاء وأرصدتهم', 'ادخل إلى قائمة العملاء وأرصدتهم');
      await click('المهام', 'افتح قائمة المهام');
      await click('إنشاء عميل', 'اختر «إنشاء عميل»');
      await type('رمز العميل', 'C-101', 'أدخل رمزًا داخليًا مميزًا للعميل');
      await type(
        'اسم العميل',
        'مزرعة التدريب',
        'اكتب اسم العميل كما سيظهر في الفواتير',
      );
      await type('أجل السداد', '30', 'حدّد المهلة المتفق عليها بالأيام');
      await type('اسم الموقع', 'المقر الرئيسي', 'أضف اسم موقع العميل');
      await type(
        'العنوان',
        'مدينة التدريب',
        'سجّل عنوان الموقع المستخدم للفوترة',
      );
      await see('حفظ العميل', 'راجع وحدة الأعمال وحساب الذمم قبل حفظ العميل');
    },
  );
  lesson(
    'supplier',
    'بيانات المورد وموقع السداد',
    'الموردون',
    'مشتريات بيانات مورد جديد موقع موردين الموردون حساب التزام سداد AP supplier vendor',
    () async {
      await tab('AP', 'الموردين');
      await click('الموردون ومواقعهم', 'افتح «الموردون ومواقعهم»');
      await click('مورد جديد', 'اختر «مورد جديد»');
      await type('رمز المورد', 'V-101', 'استخدم رمزًا مميزًا للمورد');
      await type(
        'اسم المورد',
        'مستلزمات التدريب',
        'اكتب اسم المورد المطابق للفواتير',
      );
      await type('مهلة السداد', '30', 'اكتب مهلة السداد المتفق عليها بالأيام');
      await see(
        'حساب الالتزام',
        'إذا غاب الحساب، أضف حساب التزام تفصيليًا بالدليل أولًا',
      );
      await type(
        'اسم الموقع',
        'الفرع الرئيسي',
        'أضف موقعًا واحدًا على الأقل للمورد',
      );
      await type('العنوان', 'مدينة التدريب', 'اكتب عنوان الموقع');
      await see('حفظ المورد', 'أكمل بيانات السداد والحساب قبل الحفظ');
    },
  );
  lesson(
    'purchase',
    'تجهيز طلب شراء أصل',
    'المشتريات',
    'طلب شراء إضافة طلب احتياج تقديري توريد أصول PO procurement purchase requisition',
    () async {
      await tab('PO', 'المشتريات');
      await click('طلبات الشراء', 'ابدأ من سجل طلبات الشراء');
      await click('إنشاء · طلبات الشراء', 'اختر إنشاء طلب جديد');
      await type('المرجع', 'PR-001', 'أدخل مرجعًا للطلب');
      await type('الوصف', 'حاسب للمكتب', 'اكتب وصفًا محددًا للاحتياج');
      await see('أصل', 'راجع نوع السطر. في هذا المثال نطلب أصلًا');
      await type('الوحدات', '2', 'أدخل عدد الوحدات المطلوبة');
      await type('سعر الوحدة', '12000', 'أدخل السعر التقديري للوحدة الواحدة');
      await see(
        'الإجمالي التقديري',
        'راجع الإجمالي والدفتر ووحدة الأعمال قبل الحفظ',
      );
    },
  );
  lesson(
    'asset',
    'استكمال محاسبة الأصل من نفس السجل',
    'الأصول',
    'أصول الشركة حاسوب أثاث أجهزة إهلاك أصل ثابت محاسبة تكلفة عهدة دفتر FA assets laptop PC',
    () async {
      var path = Uri.parse('/');
      await show(
        StatefulBuilder(
          builder: (context, update) => WorkspaceLocation(
            location: path,
            child: WorkspaceShell(
              controller: ctrl,
              onSignOut: () async {},
              onNavigate: (uri) => update(() => path = uri),
            ),
          ),
        ),
      );
      await tab('FA', 'الأصول');
      await click('سجل الأصول', 'افتح سجل الأصول اللي بيستخدمه مسؤول المخزن');
      await see(
        'كمبيوتر مكتبي',
        'ده الأصل المسجل. اضغط على اسمه لعرض التفاصيل أو اختار المحاسبة',
      );
      await key(
        'accounting-18',
        'اضغط المحاسبة على نفس السطر لاستكمال البيانات المالية',
      );
      await step(
        field('التكلفة'),
        'راجع التكلفة. جهازين بسعر ١٢ ألف للجهاز، الإجمالي ٢٤ ألف',
        look: true,
      );
      await step(
        field('بدء الخدمة'),
        'راجع تاريخ التشغيل الفعلي قبل حساب الإهلاك',
        look: true,
      );
      await click('الفئة *', 'اختار فئة الأصل في دفتر المحاسبة');
      await click('IT · أجهزة حاسب', 'اختار أجهزة حاسب لتحميل العمر الافتراضي');
      await step(
        field('العمر بالسنوات'),
        'راجع العمر الإنتاجي بالسنوات. التغيير يخص الأصل ده فقط',
        look: true,
      );
      await type(
        'القيمة التخريدية',
        '0',
        'سجّل القيمة المتوقعة في نهاية العمر الإنتاجي',
      );
      await click(
        'حفظ المسودة',
        'احفظ المسودة. الترحيل خطوة منفصلة بعد المراجعة',
      );
      await see('مسودة', 'نفس الأصل ظهر كمسودة من غير إضافة سطر جديد');
      expect(_repo.calls.where((c) => c == 'complete'), hasLength(1));
    },
    shell: false,
  );
  lesson(
    'project',
    'بدء مشروع وتحديد تواريخه',
    'المشروعات',
    'مشروع جديد رمز مشاريع مشروعات تكلفة احتساب تواريخ بداية نهاية project ppm',
    () async {
      await tab('المشروعات', 'المشروعات');
      await click('إدارة المشاريع', 'افتح سجل إدارة المشاريع');
      await click('إنشاء مشروع', 'ابدأ مشروعًا جديدًا');
      await type('رمز المشروع', 'P-01', 'أدخل رمزًا يميّز المشروع');
      await type(
        'اسم المشروع',
        'تطوير موقع التدريب',
        'اكتب اسمًا يسهل البحث عنه',
      );
      await step(
        contains('مدير المشروع').last,
        'حدّد مدير المشروع والمحاسب من القوائم',
        look: true,
      );
      await type('تاريخ البدء', '2026-11-01', 'سجّل تاريخ بدء المشروع');
      await type('تاريخ الانتهاء', '2027-04-30', 'سجّل تاريخ الانتهاء المخطط');
      await type(
        'تاريخ بدء الاحتساب',
        '2026-11-01',
        'راجع الأرصدة الافتتاحية قبل اختيار بداية الاحتساب',
      );
      await see('حفظ', 'استكمل الحقول المطلوبة وراجع الربط قبل الحفظ');
    },
  );
  lesson(
    'journal',
    'تجهيز قيد يدوي ومراجعة التوازن',
    'الأستاذ العام',
    'قيود قيد يدوي دفعة دفتر مدين دائن محاسبة ترحيل GL journal manual balance',
    () async {
      await tab('GL', 'الأستاذ العام');
      await click('إنشاء قيد يدوي', 'ابدأ من «إنشاء قيد يدوي»');
      await step(
        k('اسم الدفعة'),
        'اكتب اسمًا يجمع القيود ذات الصلة',
        value: 'مصروفات الموقع',
      );
      await step(k('المرجع'), 'دوّن رقم المستند المرجعي', value: 'JV-001');
      await step(
        k('وصف القيد'),
        'أدخل وصفًا يوضح سبب القيد',
        value: 'نقل معدات',
      );
      await step(k('account-0'), 'اختر الحساب التفصيلي لكل سطر', look: true);
      await step(
        k('مدين').first,
        'أدخل المبلغ المدين في السطر الأول',
        value: '500',
      );
      await step(
        k('دائن').last,
        'أدخل المبلغ الدائن في السطر الثاني',
        value: '500',
      );
      await step(
        x('متوازن'),
        'تأكد من ظهور «متوازن» وراجع الحسابات',
        look: true,
      );
      await see('حفظ كمسودة', 'اختر الحفظ كمسودة إذا لم تكتمل المراجعة');
    },
  );
  lesson(
    'attendance',
    'مراجعة الحضور اليومي وسجل الأيام',
    'الموقع',
    'حضور يومي غياب انصراف كشف اليوم تصفية بحث سجل الحضور attendance clock in out',
    () async {
      await tab('الموقع', 'الموقع');
      await click('الحضور اليومي', 'افتح «الحضور اليومي» لمراجعة كشف الموقع');
      await see('موقع التدريب', 'تحقق من الموقع المحدّد قبل مراجعة الأسماء');
      await type('بحث في السجل', 'عمر', 'ابحث باسم العامل في كشف اليوم');
      await see(
        'حركة يدوية',
        'استخدم الحركة اليدوية فقط عند الحاجة إلى تسجيل استثنائي',
      );
      await click('سجل الحضور', 'افتح سجل الحضور لمراجعة الأيام السابقة');
      await step(
        field('بحث في السجل'),
        'استخدم البحث للوصول إلى سجل العامل المطلوب',
        look: true,
      );
    },
  );
  lesson(
    'followup',
    'العثور على التركيبات الناقصة',
    'التركيبات',
    'متابعة التركيبات مهام تاريخ ناقص مركب بلا تاريخ قاعدة كهرباء تقرير follow up missing dates',
    () async {
      await register(follow: true);
      await click(
        'مركّب بلا تاريخ',
        'ابدأ بالنقاط المركّبة التي ينقصها تاريخ فعلي',
      );
      await click(
        'تاريخ تركيب يحتاج مراجعة',
        'انتقل إلى التواريخ التي تحتاج مراجعة مع الموقع',
      );
      await click(
        'بانتظار تأكيد القاعدة',
        'اعرض النقاط التي لم تُؤكّد قواعدها بعد',
      );
      await click(
        'بانتظار الكهرباء',
        'راجع الأجهزة المركّبة التي تنتظر تأكيد الكهرباء',
      );
      await click(
        'بنود المتابعة المفتوحة',
        'ارجع إلى البنود المفتوحة لمتابعة النواقص والإصلاحات',
      );
    },
    shell: false,
  );

  lesson(
    'coico',
    'تسجيل إرسال دفعة COICO',
    'التركيبات',
    'تاريخ إرسال دفعة محضر شهادة موقعة كويكو كوايكو COICO batch sent signed off',
    () async {
      await register();
      await click(
        'إضافة بيفوت',
        'عند تسجيل نقطة لها محضر، ابدأ من «إضافة بيفوت»',
      );
      await type('كود النقطة', 'H8', 'أدخل كود النقطة الوارد بالمحضر');
      await step(find.byType(ChoiceChip).at(6), 'افتح «مستقبل مصر» أولًا');
      await type(
        'تاريخ محضر الاستلام الموقّع',
        '2026-11-17',
        'أدخل تاريخ المحضر الموقّع قبل بيانات الدفعة',
      );
      await step(find.byType(ChoiceChip).at(7), 'انتقل إلى COICO');
      await type(
        'رقم دفعة COICO',
        'Batch 1',
        'حدّد الدفعة التي تضم هذه النقطة',
      );
      await click('حالة دفعة COICO', 'افتح قائمة حالة الدفعة');
      await click(
        'تم الإرسال',
        'اختر «تم الإرسال» فقط بعد إرسال الدفعة فعليًا',
      );
      await type('تاريخ إرسال COICO', '2026-11-20', 'سجّل تاريخ الإرسال');
      await see(
        'إرفاق شهادة COICO الموقّعة',
        'الإرسال لا يعني التوقيع. أرفق الشهادة عند استلامها',
      );
      await step(
        find.widgetWithText(FilledButton, 'حفظ'),
        'احفظ بيانات الدفعة',
      );
    },
    shell: false,
  );
  lesson(
    'reports',
    'قراءة ملخص التركيب والتسليم',
    'التركيبات',
    'إجمالي تقارير ملخص تركيب هدف عقد حالة تقدم محاضر استلام توقيع summary reports performance',
    () async {
      await show(
        Scaffold(
          body: InstallationReports(
            contractId: 'contract',
            client: _repo.client,
            report: 'summary',
          ),
        ),
      );
      await step(
        contains('من مستهدف العقد'),
        'اقرأ عدد المركّب مقابل هدف العقد بالكامل',
        look: true,
      );
      await step(
        contains('من النقاط المسجلة'),
        'قارنه بعدد النقاط المسجّلة حتى الآن',
        look: true,
      );
      await step(
        contains('المتبقي من النقاط المسجلة'),
        'راجع النقاط المسجّلة التي لم تُركّب بعد',
        look: true,
      );
      await step(
        contains('محاضر مستقبل مصر الموقّعة'),
        'يُحتسب التسليم بتاريخ المحضر الموقّع',
        look: true,
      );
      await step(
        contains('توقيع COICO'),
        'يظهر توقيع COICO بشكل مستقل عن الإرسال',
        look: true,
      );
      await step(
        contains('بانتظار الكهرباء'),
        'حدّد الأجهزة التي ما زالت تنتظر الكهرباء',
        look: true,
      );
    },
    shell: false,
  );
  lesson(
    'finance',
    'بدء إعداد الهيكل المالي من Excel',
    'الأستاذ العام',
    'دليل حسابات اعداد مالي هيكل مالي استيراد قالب اكسل Excel setup import chart of accounts',
    () async {
      await tab('GL', 'الأستاذ العام');
      await click(
        'الهيكل المالي واستيراد Excel',
        'افتح «الهيكل المالي واستيراد Excel»',
      );
      await see(
        'تنزيل قالب Excel',
        'نزّل القالب واملأ بيانات الشركة والحسابات بالترتيب المطلوب',
      );
      await see(
        'اختيار ملف للمعاينة',
        'اختر الملف بعد تعبئته لمراجعة البيانات قبل التفعيل',
      );
      await see(
        'بناء التسلسل الهرمي',
        'راجع ربط الحسابات الرئيسية والفرعية في الشجرة',
      );
      await see('الهيكل المؤسسي', 'تأكد من الكيانات القانونية ووحدات الأعمال');
      await see(
        'إعداد دفتر الأستاذ',
        'راجع العملة وبداية السنة قبل الاعتماد والتفعيل',
      );
    },
  );
  lesson(
    'periods',
    'تحديد أول فترة محاسبية',
    'الأستاذ العام',
    'سنة شهر الفترات المحاسبية فتح فترة أرصدة افتتاحية period ledger calendar',
    () async {
      await tab('GL', 'الأستاذ العام');
      await click('الفترات المحاسبية', 'افتح الفترات المحاسبية');
      await type('السنة', '2026', 'أدخل السنة المالية المطلوبة');
      await see('الشهر', 'اختر الشهر المطلوب فتحه');
      await see('الدفتر المحدد', 'راجع اسم الدفتر. الفتح يخص هذا الدفتر فقط');
      await see('أول فترة مفتوحة', 'تحقق من حالة الدفتر قبل الفتح');
      await see(
        'فتح أول فترة',
        'بعد مراجعة التاريخ، أكّد الفتح للوصول إلى قالب الأرصدة',
      );
    },
  );
  lesson(
    'warehouse',
    'إنشاء مخزن وتحديد وحدة الأعمال',
    'المخزون',
    'المخازن اضافة مخزن جديد مستودع وحدة الأعمال موقع تخزين warehouse inventory',
    () async {
      await tab('INV', 'المخزون');
      await click('إدارة المخازن', 'افتح «إدارة المخازن»');
      await click('إنشاء مخزن', 'اختر «إنشاء مخزن»');
      await type('الرمز *', 'WH-03', 'أدخل رمزًا جديدًا لا يتكرر في الشركة');
      await type('الاسم *', 'مخزن المعدات', 'اكتب اسمًا واضحًا للمخزن');
      await type(
        'الموقع أو العنوان',
        'موقع التدريب',
        'حدّد العنوان الذي يستلم فيه المخزن البضاعة',
      );
      await click('اختر', 'اختر وحدة الأعمال المسؤولة عن المخزن');
      await step(
        contains('BU1').last,
        'راجع الوحدة والكيان التابع لها قبل الاختيار',
      );
      await see('حفظ', 'احفظ المسودة ثم راجع الصلاحيات قبل تنشيط المخزن');
    },
  );
  lesson(
    'finder',
    'الوصول السريع لأي شاشة',
    'البداية',
    'بحث تطبيقات شاشة إجراء اختصارات وصول سريع search home shortcut',
    () async {
      await key(
        'app-search',
        'اضغط على البحث في أعلى الرئيسية أو استخدم مفتاح الشرطة المائلة',
      );
      await step(
        k('app-search-input'),
        'اكتب اسم المهمة التي تريدها، مثل الحضور',
        value: 'الحضور',
      );
      await click('الحضور اليومي', 'اختر «الحضور اليومي» من نتائج البحث');
      await see('حركة يدوية', 'تفتح الشاشة المطلوبة مباشرة بصلاحيات حسابك');
    },
  );
  lesson(
    'open-contract',
    'فتح سجل التركيبات من الرئيسية',
    'العقود',
    'العقود النشطة فتح عقد اختيار سجل التركيبات بيفوت projects contracts active',
    () async {
      await openInstallations();
      await see('إضافة بيفوت', 'تظهر إضافة بيفوت لمن لديه صلاحية التسجيل');
      await key('contract-pages', 'اضغط على اسم الشاشة لعرض صفحات العقد');
      await key(
        'contract-followups',
        'افتح «متابعات فاطمة» لمراجعة الأعمال المعلّقة',
      );
      await see(
        'مركّب بلا تاريخ',
        'راجع عدد النقاط التي تحتاج إلى تأكيد تاريخ تركيبها',
      );
    },
    shell: false,
  );
  lesson(
    'bulk',
    'بدء تسجيل تحديثات الموقع',
    'التركيبات',
    'تحديثات الموقع بلاغ واتساب تركيب تحديث جماعي bulk updates office',
    () async {
      await register();
      await click('تسجيل تحديثات الموقع', 'ابدأ من «تسجيل تحديثات الموقع»');
      await type(
        'مصدر التحديث',
        'رسالة موقع التدريب',
        'اكتب مرجع الرسالة حتى يسهل الرجوع إليها',
      );
      await type(
        'تاريخ الواقعة',
        '2026-11-18',
        'سجّل تاريخ الواقعة الفعلي في الموقع',
      );
      await type('كود النقطة', 'A01', 'أدخل كود النقطة الوارد في الرسالة');
      await click(
        'فتح النقطة للتحديث',
        'افتح النقطة وراجع بياناتها قبل التعديل',
      );
      await type(
        'تاريخ التركيب الفعلي',
        '2026-11-18',
        'في هذا المثال أكّد الموقع تاريخ التركيب الفعلي',
      );
      await click('حفظ', 'احفظ تحديث هذه النقطة للعودة إلى نفس البلاغ');
      await step(
        field('كود النقطة (مطلوب)'),
        'أدخل كود النقطة التالية من نفس الرسالة والتاريخ',
        look: true,
      );
      await click('إنهاء', 'اضغط «إنهاء» بعد آخر نقطة لتحديث السجل');
    },
    shell: false,
  );
  lesson(
    'matrix',
    'مقارنة التركيب والتسليم حسب المقاول',
    'التركيبات',
    'الزون المنطقة المقاول مقارنة تقارير عقود تسليم تركيب handover zone contractor matrix',
    () async {
      await openInstallations();
      await key('contract-pages', 'افتح قائمة صفحات العقد');
      await key('contract-handover', 'اختر «التركيب والتسليم»');
      await step(
        contains('المسلّم').first,
        'قارن عدد التركيبات بمحاضر الاستلام الموقّعة لكل مقاول',
        look: true,
      );
      await key('contract-pages', 'ارجع إلى قائمة صفحات العقد');
      await key('contract-matrix', 'اختر «الزون والمقاول» لمقارنة المناطق');
      await see(
        'مقاول التدريب',
        'اقرأ صف الزون تحت اسم المقاول لمعرفة عدد التركيبات',
      );
    },
    shell: false,
  );
  lesson(
    'ask',
    'استخدام المساعد داخل النماذج',
    'البداية',
    'اسأل أجرونوفا مساعد مساعدة دليل حقول بحث شرح ask guide help',
    () async {
      await tab('INV', 'المخزون');
      await click('أصناف المخزن', 'افتح «أصناف المخزن»');
      await click('إضافة صنف', 'ابدأ إضافة صنف جديد');
      await step(
        find.byIcon(Icons.auto_awesome_outlined).last,
        'اضغط على رمز المساعد داخل النموذج',
      );
      await step(
        k('guide-question'),
        'اسأل عن الخطوة التي توقّفت عندها',
        value: 'ازاي اضيف صنف وباركود',
        send: true,
      );
      // Longer answers can put a suggestion underneath the fixed composer.
      final barcode = x('كيف أعمل باركود؟');
      await Scrollable.ensureVisible(barcode.evaluate().single, alignment: .5);
      await settle();
      await step(barcode, 'جرّب أيضًا الأسئلة المقترحة أسفل المحادثة');
      await step(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.data ?? '').contains('الباركود اختياري'),
        ),
        'اتّبع الإجابة وأكمل عملك في نفس النموذج',
        look: true,
      );
    },
  );
}
