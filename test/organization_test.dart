import 'dart:async';

import 'package:agronova/core/design.dart';
import 'package:agronova/core/workspace.dart';
import 'package:agronova/features/organization.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Exercise actual async preference serialization with an in-memory platform.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _createdAt = '2026-01-01T00:00:00Z';

class _Repository extends WorkspaceRepository {
  _Repository() : super(SupabaseClient('https://test.example.org', 'test'));
  String? draftUser;

  @override
  String? get userId => draftUser;
}

class _Controller extends WorkspaceController {
  _Controller() : super(_Repository()) {
    directory = [currentEmployee, _colleague];
  }

  late List<Employee> directory;
  final requests =
      <
        ({
          String query,
          String? role,
          bool? active,
          DateTime? createdFrom,
          DateTime? createdTo,
          int page,
        })
      >[];
  final pending = <String, Completer<RecordPage<Employee>>>{};
  bool failDirectory = false;
  String membershipRole = 'admin';
  final submittedIds = <String>[];
  bool? savedAccess;
  int latestVersion = 1;
  bool rejectStaleWrite = false;

  @override
  _Repository get repository => super.repository as _Repository;

  @override
  bool get hasCompany => true;

  @override
  Company get company => Company.fromRow({
    'id': 'company',
    'name': latestVersion == 1 ? 'North Farms' : 'North Farms Limited',
    'code': 'NORTH',
    'version': latestVersion,
    'created_at': _createdAt,
  });

  @override
  Employee get currentEmployee =>
      _employee('own', 'Amina Hassan', membershipRole);

  @override
  String get role => membershipRole;

  @override
  String newId() => 'employee-${submittedIds.length}';

  @override
  Future<RecordPage<Employee>> loadEmployeePage({
    String query = '',
    String? role,
    bool? active,
    DateTime? createdFrom,
    DateTime? createdTo,
    int page = 0,
    int pageSize = 30,
  }) async {
    requests.add((
      query: query,
      role: role,
      active: active,
      createdFrom: createdFrom,
      createdTo: createdTo,
      page: page,
    ));
    if (pending[query] case final response?) return response.future;
    if (failDirectory) throw Exception('test disconnect');
    final search = contractSearchKey(query);
    final records = directory
        .where(
          (employee) =>
              (role == null || employee.role == role) &&
              (active == null || employee.active == active) &&
              (createdFrom == null ||
                  !employee.createdAt.isBefore(createdFrom)) &&
              (createdTo == null ||
                  employee.createdAt.isBefore(
                    createdTo.add(const Duration(days: 1)),
                  )) &&
              (contractSearchKey(employee.name).contains(search) ||
                  employee.email.contains(search)),
        )
        .toList();
    return RecordPage(
      records: records.skip(page * pageSize).take(pageSize).toList(),
      total: records.length,
      page: page,
    );
  }

  @override
  Future<Employee?> loadEmployeeRecord(String id) async =>
      directory.where((employee) => employee.id == id).firstOrNull;

  void simulatePoll() {
    quietUpdate = true;
    lastUpdatedAt = DateTime.now();
    notifyListeners();
  }

  @override
  Future<void> createEmployee({
    required String id,
    required String name,
    required String email,
    required String role,
  }) async {
    submittedIds.add(id);
    if (submittedIds.length == 1) throw Exception('تعذّر');
  }

  @override
  Future<void> updateEmployee({
    required String id,
    required int version,
    required String name,
    required String role,
    required bool active,
  }) async {
    savedAccess = active;
  }

  @override
  Future<void> updateCompany({
    required String id,
    required int version,
    required String name,
    required String code,
  }) async {
    if (rejectStaleWrite && version == 1) {
      throw const PostgrestException(
        message: 'Version conflict',
        code: 'P0001',
      );
    }
    expect(version, latestVersion);
    expect(name, 'Draft company name');
  }

  @override
  Future<void> refresh() async {
    latestVersion = 2;
  }

  @override
  void dispose() {
    repository.client.dispose();
    super.dispose();
  }
}

final _colleague = _employee('colleague', 'Omar Ali', 'manager');

Employee _employee(String id, String name, String role) => Employee.fromRow({
  'id': id,
  'company_id': 'company',
  'name': name,
  'email': '$id@example.org',
  'role': role,
  'active': true,
  'version': 1,
  'created_at': _createdAt,
});

Widget _screen(Widget body, {double scale = 1}) => MaterialApp(
  theme: agronovaTheme(),
  locale: const Locale('ar'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: body),
);

void main() {
  late _Controller controller;

  setUp(() => controller = _Controller());
  tearDown(() => controller.dispose());

  testWidgets('scopes membership and stacks the page on a narrow window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    controller.membershipRole = 'employee';
    await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
    expect(find.text('Amina Hassan'), findsOneWidget);
    expect(find.text('Omar Ali'), findsNothing);
    expect(find.text('إضافة موظف'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('company identity, record values and edit action are distinct', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(CompanyPage(controller: controller)));
    expect(find.text('بيانات الشركة'), findsOneWidget);
    expect(find.text('North Farms'), findsOneWidget);
    expect(find.text('Amina Hassan'), findsOneWidget);

    final codeField = find.widgetWithText(RecordValue, 'رمز الشركة');
    expect(
      find.descendant(of: codeField, matching: find.byType(SelectionArea)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(of: codeField, matching: find.text('NORTH')),
          )
          .textDirection,
      TextDirection.ltr,
    );

    final edit = find.descendant(
      of: find.byType(ActionFooter),
      matching: find.text('تعديل بيانات الشركة'),
    );
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(ActionFooter),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'permissions starts with the signed-in identity before role list',
    (tester) async {
      controller.membershipRole = 'manager';
      await tester.pumpWidget(_screen(PermissionsPage(controller: controller)));
      final identity = find.text('Amina Hassan');
      final role = find.text('مدير');
      expect(identity, findsOneWidget);
      expect(role, findsWidgets);
      expect(
        tester.getTopLeft(identity).dy,
        lessThan(tester.getTopLeft(role.last).dy),
      );
      expect(find.text('إضافة موظف'), findsNothing);
    },
  );

  testWidgets('create retry keeps both the draft and the submission ID', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
    await tester.tap(find.text('إضافة موظف'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'الاسم الكامل'),
      'Samir Ali',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'بريد العمل'),
      'samir@example.org',
    );
    final submit = find.widgetWithText(FilledButton, 'إضافة موظف').last;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizations.of(tester.element(submit)).networkFailure),
      findsOneWidget,
    );
    expect(find.text('Samir Ali'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(controller.submittedIds, ['employee-0', 'employee-0']);
    expect(find.text('أُضيف الموظف.'), findsOneWidget);
  });

  testWidgets('deactivation sends no write until it is confirmed', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تعديل بيانات Omar Ali'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(controller.savedAccess, isNull);
    expect(find.textContaining('سيتوقف وصول الموظف'), findsOneWidget);
    final confirmation = find.byType(AlertDialog).last;
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('سيتوقف وصول الموظف'), findsOneWidget);
    expect(
      find.descendant(of: confirmation, matching: find.text('Omar Ali')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: confirmation, matching: find.text('North Farms')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: confirmation,
        matching: find.byType(PopupCloseButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.savedAccess, isNull);
    expect(find.byType(SwitchListTile), findsOneWidget);

    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد التغييرات'));
    await tester.pumpAndSettle();
    expect(controller.savedAccess, isFalse);
  });

  testWidgets(
    'company conflict recovery reviews new version beside the draft',
    (tester) async {
      controller.rejectStaleWrite = true;
      await tester.pumpWidget(_screen(CompanyPage(controller: controller)));
      await tester.tap(find.text('تعديل بيانات الشركة'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'اسم الشركة'),
        'Draft company name',
      );
      await tester.tap(find.text('حفظ التغييرات'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          AppLocalizations.of(
            tester.element(find.byType(AlertDialog)),
          ).conflict,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('مراجعة التغييرات'));
      await tester.pumpAndSettle();
      expect(find.textContaining('North Farms Limited'), findsOneWidget);
      expect(find.text('Draft company name'), findsOneWidget);
      await tester.tap(find.text('حفظ التغييرات'));
      await tester.pumpAndSettle();
      expect(find.text('تم حفظ بيانات الشركة.'), findsOneWidget);
    },
  );
  testWidgets(
    'company editor keeps the raw code and protects the draft at 200%',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _screen(CompanyPage(controller: controller), scale: 2),
      );
      final opener = find.text('تعديل بيانات الشركة');
      await tester.ensureVisible(opener);
      await tester.tap(opener);
      await tester.pumpAndSettle();

      final codeField = find.widgetWithText(TextFormField, 'رمز الشركة');
      await tester.enterText(codeField, '0007-A');
      final code = tester.widget<EditableText>(
        find.descendant(of: codeField, matching: find.byType(EditableText)),
      );
      expect(code.textDirection, TextDirection.ltr);
      expect(code.controller.text, '0007-A');

      final close = find.byType(PopupCloseButton);
      expect(close, findsOneWidget);
      final heading = find.descendant(
        of: find.byType(PopupHeading),
        matching: find.text('تعديل بيانات الشركة'),
      );
      expect(
        tester.getCenter(close).dx,
        lessThan(tester.getCenter(heading).dx),
      );
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('تجاهل التغييرات غير المحفوظة؟'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(PopupCloseButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0007-A'), findsOneWidget);
    },
  );
  testWidgets(
    'employee search matches Arabic names while preserving spelling',
    (tester) async {
      controller.directory = [
        controller.currentEmployee,
        _employee('arabic', 'أَحْمَد مصطفى', 'employee'),
      ];
      await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
      await tester.enterText(find.byType(TextField), 'احمد مصطفي');
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(find.text('أَحْمَد مصطفى'), findsOneWidget);
      expect(find.text('Amina Hassan'), findsNothing);

      await tester.enterText(find.byType(TextField), 'زائر');
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);
      await tester.tap(find.byTooltip('مسح البحث'));
      await tester.pumpAndSettle();
      expect(find.text('Amina Hassan'), findsOneWidget);
      expect(find.text('أَحْمَد مصطفى'), findsOneWidget);
    },
  );

  testWidgets('keyboard returns to the edit button after closing the dialog', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(CompanyPage(controller: controller)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final name = find.widgetWithText(TextFormField, 'اسم الشركة');
    expect(name, findsOneWidget);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: name, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(name, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(name, findsOneWidget);
    expect(find.text('North Farms'), findsWidgets);

    await tester.tap(find.byType(PopupCloseButton));
    await tester.pumpAndSettle();
    expect(name, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(name, findsOneWidget);
  });
  testWidgets('directory passes filters and ignores an old search response', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
    await tester.pumpAndSettle();
    expect(find.text('كل الأدوار'), findsNothing);
    await tester.tap(find.text('تصفية'));
    await tester.pumpAndSettle();
    final role = find.widgetWithText(
      DropdownButtonFormField<String>,
      'كل الأدوار',
    );
    await tester.tap(role);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مدير').last);
    await tester.pumpAndSettle();
    expect(controller.requests.last.role, 'manager');
    expect(find.text('Omar Ali'), findsOneWidget);
    expect(find.text('Amina Hassan'), findsNothing);

    final search = find.byType(TextField);
    final older = controller.pending['Om'] = Completer();
    await tester.enterText(search, 'Om');
    await tester.pump(const Duration(milliseconds: 280));
    expect(controller.requests.last.query, 'Om');
    await tester.enterText(search, 'missing');
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);
    older.complete(RecordPage(records: [_colleague], total: 1, page: 0));
    await tester.pumpAndSettle();
    expect(find.text('Omar Ali'), findsNothing);
  });

  testWidgets('a quiet refresh failure keeps rows and search focus', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    controller.failDirectory = true;
    controller.simulatePoll();
    await tester.pumpAndSettle();

    expect(find.text('Omar Ali'), findsOneWidget);
    expect(find.text('تعذّر تحميل الموظفين.'), findsNothing);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  });
  testWidgets(
    'employee creation date and page parameters reach the directory',
    (tester) async {
      controller.directory = List.generate(
        31,
        (i) => _employee('employee-$i', 'Worker $i', 'employee'),
      );
      await tester.pumpWidget(_screen(EmployeesPage(controller: controller)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('تصفية'));
      await tester.pumpAndSettle();
      final from = find.text('أُضيف من تاريخ');
      await tester.tap(from);
      await tester.pumpAndSettle();
      final picker = find.byType(InputDatePickerFormField);
      final date = DateTime(2026, 1, 1);
      final formatted = MaterialLocalizations.of(
        tester.element(picker),
      ).formatCompactDate(date);
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(EditableText)),
        formatted,
      );
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(controller.requests.last.createdFrom, date);

      final next = find.byTooltip('الصفحة التالية');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(controller.requests.last.page, 1);
      expect(find.text('Worker 20'), findsOneWidget);
      expect(find.text('Worker 19'), findsNothing);
      expect(find.text('Worker 0'), findsNothing);
    },
  );

  testWidgets('company draft can be kept, restored and discarded locally', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    controller.repository.draftUser = 'organization-draft-user';
    await tester.pumpWidget(_screen(CompanyPage(controller: controller)));
    final editor = find.text('تعديل بيانات الشركة');
    await tester.tap(editor);
    await tester.pumpAndSettle();

    final name = find.widgetWithText(TextFormField, 'اسم الشركة');
    await tester.enterText(name, 'Draft company name');
    await tester.tap(find.byType(PopupCloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاحتفاظ بالمسودة والإغلاق'));
    await tester.pumpAndSettle();
    expect(name, findsNothing);

    await tester.tap(editor);
    await tester.pumpAndSettle();
    expect(find.text('Draft company name'), findsOneWidget);
    expect(find.text('استُعيدت المسودة من هذا الجهاز.'), findsOneWidget);

    await tester.tap(find.byType(PopupCloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تجاهل التغييرات'));
    await tester.pumpAndSettle();
    await tester.tap(editor);
    await tester.pumpAndSettle();
    expect(find.text('Draft company name'), findsNothing);
  });
}
