import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/core/workspace_route.dart';
import 'package:agronova/features/contracts.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

const _companyId = 'company';
const _createdAt = '2026-11-19T09:00:00Z';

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

class _UnusedRepository extends Fake implements WorkspaceRepository {
  @override
  String? get userId => 'test-user';
}

class _TestController extends WorkspaceController {
  _TestController({this.manager = true, this.manyEntries = false})
    : super(_UnusedRepository());

  final bool manyEntries;
  final goalRequests =
      <({String query, DateTime? from, DateTime? to, int page})>[];
  final historyRequests =
      <({String query, DateTime? from, DateTime? to, int page})>[];

  List<ContractRecord> get _contracts => [_firstContract, _secondContract];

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
  }) async {
    final matched =
        _contracts
            .where(
              (record) =>
                  (status == null ||
                      status == 'all' ||
                      status == record.status) &&
                  [record.reference, record.title, record.client].any(
                    (value) => contractSearchKey(
                      value,
                    ).contains(contractSearchKey(query)),
                  ),
            )
            .toList()
          ..sort(
            (a, b) => ascending
                ? a.reference.compareTo(b.reference)
                : b.reference.compareTo(a.reference),
          );
    return ContractRegisterPage(
      records: matched,
      total: matched.length,
      page: 0,
    );
  }

  @override
  Future<ContractRecord?> loadContractRecord(String id) async =>
      _contracts.where((record) => record.id == id).firstOrNull;

  @override
  Future<ContractRecord?> findContractReference(String reference) async =>
      _contracts.where((record) => record.reference == reference).firstOrNull;

  ContractRecord get _firstContract => ContractRecord.fromRow({
    'id': 'contract-1',
    'company_id': _companyId,
    'reference': '0007-A',
    'title': latest ? 'تعديل من زميل' : 'تركيبُ محور الشمال',
    'client': 'شركة الحقول',
    'kind': 'installation',
    'status': 'active',
    'scope': latest ? 'نطاق عمل جديد من الزميل' : 'تركيب محور ري',
    'version': latest ? 3 : 2,
    'created_at': _createdAt,
  });

  ContractRecord get _secondContract => ContractRecord.fromRow({
    'id': 'contract-2',
    'company_id': _companyId,
    'reference': '0008-A',
    'title': 'تركيب محور الجنوب',
    'client': 'شركة الحقول',
    'kind': 'installation',
    'status': 'active',
    'scope': 'تركيب محور ري',
    'version': 2,
    'created_at': _createdAt,
  });

  bool latest = false;

  final bool manager;
  final createIds = <String>[];
  final addedHistory = <HistoryEntry>[];
  final edits = <({String title, int version, String scope})>[];

  @override
  bool get canManage => manager;

  @override
  bool get hasCompany => true;

  @override
  Company get company => Company.fromRow({
    'id': _companyId,
    'name': 'Test company',
    'code': 'TEST',
    'version': 1,
    'created_at': _createdAt,
  });

  @override
  Future<RecordPage<ContractGoal>> loadContractGoalsPage(
    String contractId, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = 30,
  }) async {
    goalRequests.add((query: query, from: from, to: to, page: page));
    final goals = manyEntries
        ? List.generate(
            31,
            (index) => ContractGoal.fromRow({
              'id': 'goal-$index',
              'company_id': _companyId,
              'contract_id': contractId,
              'title': 'هدف $index',
              'notes': '',
              'due_date': '2026-11-19',
              'created_at': _createdAt,
            }),
          )
        : <ContractGoal>[];
    final records = goals
        .where(
          (goal) =>
              goal.title.contains(query) && _within(goal.dueDate, from, to),
        )
        .toList();
    return _page(records, page, pageSize);
  }

  @override
  Future<RecordPage<HistoryEntry>> loadContractHistoryPage(
    String contractId, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = 30,
  }) async {
    historyRequests.add((query: query, from: from, to: to, page: page));
    final history = [
      HistoryEntry.fromRow({
        'id': 'event-2',
        'company_id': _companyId,
        'contract_id': contractId,
        'title': 'Second meeting',
        'notes': '',
        'source': 'MIN-02',
        'event_date': '2026-11-18',
        'created_at': _createdAt,
      }),
      HistoryEntry.fromRow({
        'id': 'event-1',
        'company_id': _companyId,
        'contract_id': contractId,
        'title': 'First meeting',
        'notes': '',
        'source': 'MIN-01',
        'event_date': '2026-11-17',
        'created_at': _createdAt,
      }),
      if (manyEntries)
        for (var index = 0; index < 30; index++)
          HistoryEntry.fromRow({
            'id': 'extras-$index',
            'company_id': _companyId,
            'contract_id': contractId,
            'title': 'معاينة موقع $index',
            'notes': '',
            'source': 'EXTRAS-$index',
            'event_date': '2026-11-19',
            'created_at': _createdAt,
          }),
      ...addedHistory,
    ]..sort((a, b) => a.eventDate.compareTo(b.eventDate));
    final records = history
        .where(
          (entry) =>
              entry.title.toLowerCase().contains(query.toLowerCase()) &&
              _within(entry.eventDate, from, to),
        )
        .toList();
    return _page(records, page, pageSize);
  }

  bool _within(DateTime? date, DateTime? from, DateTime? to) =>
      (from == null || date != null && !date.isBefore(from)) &&
      (to == null || date != null && !date.isAfter(to));

  RecordPage<T> _page<T>(List<T> all, int page, int pageSize) {
    final actualPage = all.isEmpty
        ? 0
        : page.clamp(0, (all.length - 1) ~/ pageSize);
    return RecordPage(
      records: all.skip(actualPage * pageSize).take(pageSize).toList(),
      total: all.length,
      page: actualPage,
    );
  }

  @override
  Future<void> addContractHistory({
    required String id,
    required String contractId,
    required String title,
    required String notes,
    required DateTime eventDate,
    required String source,
  }) async {
    addedHistory.add(
      HistoryEntry.fromRow({
        'id': id,
        'company_id': _companyId,
        'contract_id': contractId,
        'title': title,
        'notes': notes,
        'source': source,
        'event_date': eventDate.toIso8601String().substring(0, 10),
        'created_at': _createdAt,
      }),
    );
  }

  @override
  Future<void> createContract({
    required String id,
    required String reference,
    required String title,
    required String client,
    required String status,
    required String scope,
    required DateTime? startDate,
    required DateTime? endDate,
  }) async {
    if (_contracts.any((record) => record.reference == reference)) {
      throw const PostgrestException(code: '23505', message: 'Duplicate');
    }
    createIds.add(id);
    if (createIds.length == 1) {
      throw StateError('Simulated network failure');
    }
  }

  @override
  Future<void> updateContract({
    required String id,
    required int version,
    required String reference,
    required String title,
    required String client,
    required String status,
    required String scope,
    required DateTime? startDate,
    required DateTime? endDate,
  }) async {
    edits.add((title: title, version: version, scope: scope));
    if (version == 2) {
      latest = true;
      throw const PostgrestException(code: 'P0001', message: 'Changed');
    }
  }
}

Future<void> _open(
  WidgetTester tester,
  _TestController controller,
  Size size,
) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: agronovaTheme(),
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [Locale('ar', 'EG')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: ContractsPage(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterField(
  WidgetTester tester,
  String label,
  String value,
) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _tapText(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => FormDraftStore.testInstance = FormDraftStore(_MemoryDraftStorage()),
  );
  tearDown(() => FormDraftStore.testInstance = null);

  test('contract URLs identify both the company and page', () {
    const company = '11111111-1111-4111-8111-111111111111';
    const contract = '22222222-2222-4222-8222-222222222222';
    for (final page in ContractPage.values) {
      final link = ContractAddress(company, contract, page);
      final parsed = ContractAddress.parse(link.uri)!;
      expect(
        (parsed.company, parsed.contract, parsed.page),
        (company, contract, page),
      );
    }
    expect(
      ContractAddress.parse(
        Uri.parse('/companies/$company/contracts/$contract/unknown'),
      ),
      isNull,
    );
    expect(
      ContractAddress.parse(
        Uri.parse('/companies/bad/contracts/$contract/goals'),
      ),
      isNull,
    );
  });

  testWidgets(
    'a scoped deep link waits for an accessible record before reading its goals',
    (tester) async {
      final controller = _TestController();
      addTearDown(controller.dispose);
      ContractPage? chosen;
      Future<void> open(String id) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: agronovaTheme(),
            locale: const Locale('ar', 'EG'),
            supportedLocales: const [Locale('ar', 'EG')],
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: ContractFilePage(
              key: ValueKey(id),
              controller: controller,
              companyId: _companyId,
              contractId: id,
              page: ContractPage.goals,
              onSelectPage: (page) => chosen = page,
              workspaceBuilder: (record, body, refresh) => Scaffold(body: body),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open('missing');
      expect(find.text('هذا العقد غير متاح.'), findsOneWidget);
      expect(controller.goalRequests, isEmpty);
      await open('contract-1');
      expect(controller.goalRequests, hasLength(1));
      expect(find.text('إضافة هدف'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('contract-pages')));
      await tester.pumpAndSettle();
      for (final page in ContractPage.values) {
        expect(find.byKey(ValueKey('contract-${page.name}')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('contract-matrix')));
      await tester.pumpAndSettle();
      expect(chosen, ContractPage.matrix);
      await open('missing');
      expect(find.text('إضافة هدف'), findsNothing);
      expect(controller.goalRequests, hasLength(1));
    },
  );

  testWidgets('a failed registration retains values and the create UUID', (
    tester,
  ) async {
    final controller = _TestController();
    await _open(tester, controller, const Size(1180, 780));
    await tester.tap(find.text('إضافة عقد'));
    await tester.pumpAndSettle();

    await _enterField(tester, 'رقم العقد *', 'INSTALL-2');
    await _enterField(tester, 'اسم العقد *', 'South field agreement');
    final save = find.widgetWithText(FilledButton, 'حفظ المسودة');
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(
      find.text('تعذّر الحفظ. تحقّق من الاتصال ثم أعد المحاولة.'),
      findsOneWidget,
    );
    expect(find.text('South field agreement'), findsOneWidget);
    await _tapText(tester, 'إعادة المحاولة');
    expect(controller.createIds, hasLength(2));
    expect(controller.createIds.first, controller.createIds.last);
    expect(find.text('تمت إضافة العقد.'), findsOneWidget);
  });

  testWidgets('a stale phone edit keeps the typed title and original version', (
    tester,
  ) async {
    final controller = _TestController();
    await _open(tester, controller, const Size(375, 640));
    await tester.tap(find.text('تركيبُ محور الشمال'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل العقد'));
    await tester.pumpAndSettle();

    await _enterField(tester, 'اسم العقد *', 'My pending change');
    await tester.tap(find.text('حفظ العقد'));
    await tester.pumpAndSettle();

    expect(controller.edits.single, (
      title: 'My pending change',
      version: 2,
      scope: 'تركيب محور ري',
    ));
    expect(find.text('عُدّل العقد أثناء عملك عليه.'), findsOneWidget);
    await _tapText(tester, 'مراجعة التغييرات');
    expect(find.text('My pending change'), findsWidgets);
    expect(find.text('تعديل من زميل'), findsWidgets);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byTooltip('إغلاق'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('متابعة بتعديلاتي'), findsNothing);
    expect(find.text('My pending change'), findsOneWidget);
    expect(controller.edits, hasLength(1));
    await _tapText(tester, 'مراجعة التغييرات');
    await _tapText(tester, 'متابعة بتعديلاتي');
    await _tapText(tester, 'حفظ العقد');
    expect(controller.edits.last, (
      title: 'My pending change',
      version: 3,
      scope: 'نطاق عمل جديد من الزميل',
    ));
  });

  testWidgets(
    'history requires an event date and source and reloads after saving',
    (tester) async {
      final controller = _TestController();
      await _open(tester, controller, const Size(1180, 780));
      await tester.tap(find.text('تركيبُ محور الشمال'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'سجل العقد');
      await _tapText(tester, 'إضافة حدث');
      await _enterField(tester, 'العنوان *', 'Site handover');
      await tester.tap(find.text('حفظ الحدث'));
      await tester.pumpAndSettle();
      expect(find.text('هذا الحقل مطلوب.'), findsNWidgets(2));
      expect(controller.addedHistory, isEmpty);

      await _enterField(tester, 'تاريخ الحدث *', '٢٠٢٦/١١/١٩');
      await _enterField(tester, 'المصدر *', 'HANDOVER-07');
      await tester.tap(find.text('حفظ الحدث'));
      await tester.pumpAndSettle();

      expect(controller.addedHistory.single.eventDate, DateTime(2026, 11, 19));
      expect(find.text('Site handover'), findsOneWidget);
      expect(find.text('HANDOVER-07'), findsOneWidget);
    },
  );

  testWidgets('viewer can search and read sourced history in event order', (
    tester,
  ) async {
    await _open(tester, _TestController(manager: false), const Size(1180, 780));
    expect(find.text('إضافة عقد'), findsNothing);
    final search = find.byType(TextField);
    await tester.enterText(search, 'does not exist');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    await tester.enterText(search, 'تركيب محور الشمال');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تركيبُ محور الشمال'));
    await tester.pumpAndSettle();
    expect(find.text('تعديل العقد'), findsNothing);
    expect(find.text('إضافة هدف'), findsNothing);
    expect(find.text('إضافة حدث'), findsNothing);
    await _tapText(tester, 'سجل العقد');
    expect(find.text('MIN-01'), findsOneWidget);
    expect(find.text('MIN-02'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('First meeting')).dy,
      lessThan(tester.getTopLeft(find.text('Second meeting')).dy),
    );
  });

  testWidgets('RTL register keeps the selected keyboard row on return', (
    tester,
  ) async {
    await _open(tester, _TestController(manager: false), const Size(390, 844));
    final search = find.byType(TextField);
    expect(Directionality.of(tester.element(search)), TextDirection.rtl);
    final reference = tester.widget<Text>(find.text('0007-A'));
    expect(reference.textDirection, TextDirection.ltr);

    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('ملف العقد'), findsOneWidget);
    expect(find.text('تركيبُ محور الشمال'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('ملف العقد'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('ملف العقد'), findsOneWidget);
    expect(find.text('تركيبُ محور الشمال'), findsOneWidget);
  });

  testWidgets('dirty phone form supports Escape and cancel', (tester) async {
    await _open(tester, _TestController(), const Size(390, 844));
    await _tapText(tester, 'إضافة عقد');
    await _enterField(tester, 'رقم العقد *', '0010-A');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.text(
        AppLocalizations.of(
          tester.element(find.byType(AlertDialog)),
        ).draftCloseQuestion,
      ),
      findsOneWidget,
    );
    await _tapText(tester, 'متابعة التعديل');
    expect(find.text('0010-A'), findsOneWidget);
    await _tapText(tester, 'إلغاء');
    await _tapText(tester, 'تجاهل التغييرات');
    expect(find.text('حفظ المسودة'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets(
    'phone popup close is a 48px RTL target and preserves dirty form',
    (tester) async {
      await _open(tester, _TestController(), const Size(360, 740));
      await _tapText(tester, 'إضافة عقد');
      final close = find.byTooltip('إغلاق');
      final heading = find.descendant(
        of: find.byType(Dialog),
        matching: find.text('إضافة عقد'),
      );
      expect(tester.getSize(close).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
      expect(
        tester.getCenter(close).dx,
        lessThan(tester.getCenter(heading).dx),
      );

      await _enterField(tester, 'رقم العقد *', '0010-A');
      await tester.tap(close);
      await tester.pumpAndSettle();
      final discardPopup = find.byType(AlertDialog);
      expect(discardPopup, findsOneWidget);
      await tester.tap(find.descendant(of: discardPopup, matching: close));
      await tester.pumpAndSettle();
      expect(discardPopup, findsNothing);
      expect(find.text('0010-A'), findsOneWidget);

      await tester.tap(close);
      await tester.pumpAndSettle();
      await _tapText(tester, 'تجاهل التغييرات');
      expect(close, findsNothing);
    },
  );

  testWidgets('phone save remains visible above the keyboard at 200% text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, _TestController(), const Size(360, 740));
    await _tapText(tester, 'إضافة عقد');
    final save = find.text('حفظ المسودة');
    final beforeKeyboard = tester.getBottomLeft(save).dy;
    tester.view.viewInsets = FakeViewPadding(
      bottom: tester.view.devicePixelRatio * 260,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final withKeyboard = tester.getBottomLeft(save).dy;
    expect(withKeyboard, lessThan(beforeKeyboard - 200));
    await _tapText(tester, 'حفظ المسودة');
    final reference = find.descendant(
      of: _field('رقم العقد *'),
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(reference).focusNode.hasPrimaryFocus,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the duplicate error opens the readable contract', (
    tester,
  ) async {
    await _open(tester, _TestController(), const Size(390, 844));
    await _tapText(tester, 'إضافة عقد');
    await _enterField(tester, 'رقم العقد *', '0007-A');
    await _enterField(tester, 'اسم العقد *', 'عقد جديد');
    await _tapText(tester, 'حفظ المسودة');
    expect(find.text('رقم العقد مستخدم بالفعل.'), findsOneWidget);
    await _tapText(tester, 'فتح العقد الموجود');
    await _tapText(tester, 'تجاهل التغييرات');
    expect(find.text('ملف العقد'), findsOneWidget);
    expect(find.text('تركيبُ محور الشمال'), findsOneWidget);
  });

  for (final input in ['2026/11/19', '٢٠٢٦/١١/١٩']) {
    testWidgets('Arabic calendar text mode accepts $input', (tester) async {
      await _open(tester, _TestController(), const Size(390, 844));
      await _tapText(tester, 'تركيبُ محور الشمال');
      await _tapText(tester, 'سجل العقد');
      await _tapText(tester, 'إضافة حدث');

      await tester.tap(find.byTooltip('اختيار تاريخ'));
      await tester.pumpAndSettle();
      final calendar = find.byType(CalendarDatePicker);
      final labels = MaterialLocalizations.of(tester.element(calendar));
      await tester.tap(find.byTooltip(labels.inputDateModeButtonLabel));
      await tester.pumpAndSettle();
      final dateField = find.descendant(
        of: find.byType(InputDatePickerFormField),
        matching: find.byType(TextField),
      );
      await tester.enterText(dateField, input);
      await _tapText(tester, labels.okButtonLabel);
      expect(find.byType(InputDatePickerFormField), findsNothing);
      final inline = find.descendant(
        of: _field('تاريخ الحدث *'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(inline).controller.text, '2026/11/19');
    });
  }

  testWidgets('date popup close discards picker changes in both modes', (
    tester,
  ) async {
    await _open(tester, _TestController(), const Size(390, 844));
    await _tapText(tester, 'تركيبُ محور الشمال');
    await _tapText(tester, 'سجل العقد');
    await _tapText(tester, 'إضافة حدث');
    await _enterField(tester, 'تاريخ الحدث *', '٢٠٢٦/١١/١٩');

    final inline = find.descendant(
      of: _field('تاريخ الحدث *'),
      matching: find.byType(EditableText),
    );
    final calendar = find.byType(CalendarDatePicker);
    final typing = find.byType(InputDatePickerFormField);
    Future<void> openCalendar() async {
      await tester.tap(find.byTooltip('اختيار تاريخ'));
      await tester.pumpAndSettle();
    }

    Future<void> closePicker(Finder mode) async {
      final popup = find
          .ancestor(of: mode, matching: find.byType(Dialog))
          .first;
      await tester.tap(
        find.descendant(of: popup, matching: find.byTooltip('إغلاق')),
      );
      await tester.pumpAndSettle();
      expect(mode, findsNothing);
      expect(tester.widget<EditableText>(inline).controller.text, '٢٠٢٦/١١/١٩');
    }

    await openCalendar();
    final labels = MaterialLocalizations.of(tester.element(calendar));
    await closePicker(calendar);

    await openCalendar();
    await tester.tap(find.byTooltip(labels.inputDateModeButtonLabel));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: typing, matching: find.byType(TextField)),
      '٢٠٢٦/١١/٢٠',
    );
    await closePicker(typing);
  });

  testWidgets('search Enter focuses fresh matching results before debounce', (
    tester,
  ) async {
    await _open(tester, _TestController(manager: false), const Size(1366, 768));
    final search = find.byType(TextField);
    await tester.enterText(search, 'غير موجود');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);

    await tester.enterText(search, '٠٠٠٧');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('0008-A'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('تركيبُ محور الشمال'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('٠٠٠٧'), findsOneWidget);
  });

  testWidgets('rapid add opens one form and outside clicks keep it open', (
    tester,
  ) async {
    await _open(tester, _TestController(), const Size(1180, 780));
    final open = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'إضافة عقد'))
        .onPressed!;
    open();
    open();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await _tapText(tester, 'إلغاء');
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('goals and history page and filter independently', (
    tester,
  ) async {
    final controller = _TestController(manager: false, manyEntries: true);
    await _open(tester, controller, const Size(1200, 800));
    await _tapText(tester, 'تركيبُ محور الشمال');
    await _tapText(tester, 'أهداف العقد');
    expect(controller.goalRequests.single.page, 0);
    expect(controller.historyRequests, isEmpty);
    final next = find.byTooltip('الصفحة التالية');
    await tester.ensureVisible(next);
    await tester.pump();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(controller.goalRequests.last.page, 1);
    expect(find.text('هدف 30'), findsOneWidget);

    await _tapText(tester, 'سجل العقد');
    expect(controller.historyRequests.single.page, 0);
    expect(find.text('First meeting'), findsOneWidget);
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(controller.historyRequests.last.page, 1);
    expect(find.text('First meeting'), findsNothing);
    await tester.ensureVisible(
      find.widgetWithText(TextField, 'بحث في سجل العقد'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'بحث في سجل العقد'),
      'second',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(controller.historyRequests.last.query, 'second');
    expect(find.text('First meeting'), findsNothing);
    expect(find.text('Second meeting'), findsOneWidget);
    await _tapText(tester, 'تصفية بتاريخ الحدث');
    await _enterField(tester, 'من تاريخ', '٢٠٢٦/١١/١٨');
    await _enterField(tester, 'إلى تاريخ', '2026/11/18');
    await _tapText(tester, 'تطبيق التصفية');
    expect(controller.historyRequests.last, (
      query: 'second',
      from: DateTime(2026, 11, 18),
      to: DateTime(2026, 11, 18),
      page: 0,
    ));
    expect(find.text('Second meeting'), findsOneWidget);

    await _tapText(tester, 'أهداف العقد');
    expect(controller.goalRequests.last.page, 1);
    expect(find.text('هدف 30'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'بحث في الأهداف'), findsOneWidget);
  });
}
