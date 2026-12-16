import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/features/contracts.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStorage implements FormDraftStorage {
  final values = <String, String>{};
  bool failWrites = false;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('Storage unavailable');
    values[key] = value;
  }
}

const _scope = FormDraftKey(
  userId: 'user',
  companyId: 'company',
  entity: 'contract',
  recordId: 'record',
);

FormDraft _draft(String title) =>
    FormDraft(id: 'operation-id', version: 4, values: {'title': title});

class _Repository extends Fake implements WorkspaceRepository {
  @override
  String? get userId => 'test-user';
}

class _Controller extends WorkspaceController {
  _Controller() : super(_Repository());

  @override
  bool get hasCompany => true;

  @override
  bool get canManage => true;

  @override
  Company get company => Company.fromRow({
    'id': 'company',
    'name': 'شركة تجريبية',
    'code': 'DEMO',
    'version': 1,
    'created_at': '2026-11-19T10:00:00Z',
  });

  final attemptedIds = <String>[];
  final serverRecords = <String, String>{};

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
  }) async => const ContractRegisterPage(records: [], total: 0, page: 0);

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
    attemptedIds.add(id);
    serverRecords.putIfAbsent(id, () => reference);
    if (attemptedIds.length == 1) throw StateError('Lost server response');
  }
}

Widget _testApp(_Controller controller) => MaterialApp(
  theme: agronovaTheme(),
  locale: const Locale('ar', 'EG'),
  supportedLocales: const [Locale('ar', 'EG')],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: ContractsPage(controller: controller)),
);

Future<void> _openForm(WidgetTester tester) async {
  await tester.tap(find.text('إضافة عقد').first);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _simulateReload(
  WidgetTester tester,
  _Controller controller,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await tester.pumpWidget(_testApp(controller));
  await tester.pumpAndSettle();
  await _openForm(tester);
}

void main() {
  test(
    'Drafts persist, expire, and remain scoped to the original form',
    () async {
      var now = DateTime.utc(2026, 11, 19);
      final storage = _MemoryStorage();
      final store = FormDraftStore(storage, now: () => now);
      final editor = FormDraftAutosave(_scope, store: store);
      addTearDown(editor.dispose);
      expect(await editor.restore(), isNull);
      editor.stage(_draft('مسودة'));
      expect(await editor.flush(), isTrue);

      final reopened = FormDraftStore(storage, now: () => now);
      final draft = await reopened.read(_scope);
      expect(draft?.id, 'operation-id');
      expect(draft?.version, 4);
      expect(draft?.values['title'], 'مسودة');
      for (final wrongScope in [
        const FormDraftKey(
          userId: 'other',
          companyId: 'company',
          entity: 'contract',
          recordId: 'record',
        ),
        const FormDraftKey(
          userId: 'user',
          companyId: 'other',
          entity: 'contract',
          recordId: 'record',
        ),
        const FormDraftKey(
          userId: 'user',
          companyId: 'company',
          entity: 'goal',
          recordId: 'record',
        ),
        const FormDraftKey(
          userId: 'user',
          companyId: 'company',
          entity: 'contract',
          recordId: 'different',
        ),
      ]) {
        expect(await reopened.read(wrongScope), isNull);
      }
      now = now.add(const Duration(days: 7));
      expect(await reopened.read(_scope), isNull);
      expect(storage.values, isEmpty);
    },
  );

  test(
    'Queued changes survive disposal and stale editors preserve newer drafts',
    () async {
      final storage = _MemoryStorage();
      final store = FormDraftStore(storage);
      final writer = FormDraftAutosave(_scope, store: store);
      final stale = FormDraftAutosave(_scope, store: FormDraftStore(storage));
      addTearDown(stale.dispose);
      await writer.restore();
      await stale.restore();
      writer.stage(_draft('مس'));
      writer.stage(_draft('مسودة أحدث'));
      writer.dispose();
      expect((await store.read(_scope))?.values['title'], 'مسودة أحدث');

      stale.stage(_draft('تعديل متأخر'));
      expect(await stale.flush(), isFalse);
      expect(stale.value, FormDraftStatus.unavailable);
      expect(await stale.clear(), isFalse);
      expect((await store.read(_scope))?.values['title'], 'مسودة أحدث');
    },
  );

  test('Failed writes never report a saved draft and can be retried', () async {
    final storage = _MemoryStorage()..failWrites = true;
    final editor = FormDraftAutosave(_scope, store: FormDraftStore(storage));
    addTearDown(editor.dispose);
    await editor.restore();
    editor.stage(_draft('مسودة'));
    expect(await editor.flush(), isFalse);
    expect(editor.value, FormDraftStatus.unavailable);
    storage.failWrites = false;
    editor.stage(_draft('مسودة'));
    expect(await editor.flush(), isTrue);
    expect(await editor.clear(), isTrue);
    expect(storage.values, isEmpty);
  });

  testWidgets(
    'Contract restores after reload and retries a lost response with the same ID',
    (tester) async {
      final storage = _MemoryStorage();
      FormDraftStore.testInstance = FormDraftStore(storage);
      addTearDown(() => FormDraftStore.testInstance = null);
      final controller = _Controller();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_testApp(controller));
      await tester.pumpAndSettle();
      await _openForm(tester);
      await _enter(tester, 'رقم العقد *', '0007-A');
      await _enter(tester, 'اسم العقد *', 'مسودة التعاقد');
      expect(find.text('حُفظت المسودة على هذا الجهاز'), findsOneWidget);

      await _simulateReload(tester, controller);
      expect(find.text('استُعيدت مسودة من هذا الجهاز'), findsOneWidget);
      expect(find.text('0007-A'), findsOneWidget);
      expect(find.text('مسودة التعاقد'), findsOneWidget);
      await tester.tap(find.text('حفظ المسودة'));
      await tester.pumpAndSettle();
      expect(controller.attemptedIds, hasLength(1));
      expect(storage.values, isNotEmpty);

      await _simulateReload(tester, controller);
      await tester.tap(find.text('حفظ المسودة'));
      await tester.pumpAndSettle();
      expect(controller.attemptedIds, hasLength(2));
      expect(controller.attemptedIds.toSet(), hasLength(1));
      expect(controller.serverRecords.values, ['0007-A']);
      expect(storage.values, isEmpty);
    },
  );
  testWidgets(
    'The form and discard confirmation resist outside taps and rapid close actions',
    (tester) async {
      final storage = _MemoryStorage();
      FormDraftStore.testInstance = FormDraftStore(storage);
      addTearDown(() => FormDraftStore.testInstance = null);
      final controller = _Controller();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_testApp(controller));
      await tester.pumpAndSettle();
      await _openForm(tester);
      await _enter(tester, 'اسم العقد *', 'بيانات العمل');
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      final close = find.byTooltip('إغلاق');
      final closePosition = tester.getCenter(close);
      await tester.tapAt(closePosition);
      await tester.tapAt(closePosition);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('الاحتفاظ بالمسودة على هذا الجهاز'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(storage.values, isNotEmpty);

      await _openForm(tester);
      expect(find.text('بيانات العمل'), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      final discard = find.widgetWithText(OutlinedButton, 'تجاهل التغييرات');
      final discardPosition = tester.getCenter(discard);
      await tester.tapAt(discardPosition);
      await tester.tapAt(discardPosition);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(ContractsPage), findsOneWidget);
      expect(storage.values, isEmpty);
      expect(controller.attemptedIds, isEmpty);
    },
  );
}
