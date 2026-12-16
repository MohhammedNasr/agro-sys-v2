import 'dart:async';
import 'dart:convert';

import 'package:agronova/core/design.dart';
import 'package:agronova/core/form_drafts.dart';
import 'package:agronova/features/installations.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

http.Response _json(http.Request request, Object? value, [int code = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(value)),
      code,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );

Map<String, dynamic> _body(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

Map<String, dynamic> _page(String code) => {
  'rows': [
    {..._pivot, 'code': code},
  ],
  'total': 1,
  'can_edit': true,
};

Widget _register(SupabaseClient client, {bool followups = false}) =>
    MaterialApp(
      theme: agronovaTheme(),
      locale: const Locale('ar', 'EG'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: InstallationRegister(
          contractId: 'contract',
          client: client,
          followups: followups,
          employeeId: 'operator-id',
        ),
      ),
    );

Finder _inputContaining(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      (widget.decoration?.labelText?.contains(label) ?? false),
);

class _MemoryDraftStorage implements FormDraftStorage {
  final _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> remove(String key) async => _values.remove(key);
}

void main() {
  setUp(
    () => FormDraftStore.testInstance = FormDraftStore(_MemoryDraftStorage()),
  );
  tearDown(() => FormDraftStore.testInstance = null);

  testWidgets(
    'compact register keeps search and add visible and preserves a collapsed zone filter',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final calls = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.test',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          calls.add(_body(request));
          return _json(request, _page('P01'));
        }),
      );
      addTearDown(() => unawaited(client.dispose()));
      await tester.pumpWidget(_register(client));
      await tester.pumpAndSettle();
      expect(find.text('إضافة بيفوت'), findsOneWidget);
      expect(_inputContaining('بحث بالكود'), findsOneWidget);
      expect(_inputContaining('الزون'), findsNothing);
      await tester.tap(find.byType(WorkspaceFilterToggle));
      await tester.pumpAndSettle();
      await tester.enterText(_inputContaining('الزون'), 'O2');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(calls.last['p_zone'], 'O2');
      await tester.tap(find.byType(WorkspaceFilterToggle));
      await tester.pumpAndSettle();
      expect(_inputContaining('الزون'), findsNothing);
      expect(
        tester
            .widget<WorkspaceFilterToggle>(find.byType(WorkspaceFilterToggle))
            .count,
        1,
      );
      await tester.enterText(_inputContaining('بحث بالكود'), '22');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(calls.last['p_zone'], 'O2');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('debounces queries and keeps the latest register results', (
    tester,
  ) async {
    final responses = <String, Completer<String>>{};
    final client = SupabaseClient(
      'https://example.test',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final query = _body(request)['p_search'] as String?;
        if (query == null) return _json(request, _page('INITIAL'));
        final response = Completer<String>();
        responses[query] = response;
        return _json(request, _page(await response.future));
      }),
    );
    addTearDown(() => unawaited(client.dispose()));
    await tester.pumpWidget(_register(client));
    await tester.pumpAndSettle();
    final search = _inputContaining('بحث بالكود');
    await tester.enterText(search, 'OLD');
    await tester.pump(const Duration(milliseconds: 100));
    expect(responses, isEmpty);
    await tester.pump(const Duration(milliseconds: 180));
    await tester.enterText(search, 'NEW');
    await tester.pump(const Duration(milliseconds: 280));
    expect(responses.keys, ['OLD', 'NEW']);
    responses['NEW']!.complete('NEW');
    await tester.pumpAndSettle();
    responses['OLD']!.complete('OLD');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'NEW'), findsOneWidget);
    expect(find.text('OLD'), findsNothing);
  });

  testWidgets('backfills an original installation date with Arabic digits', (
    tester,
  ) async {
    final saves = <Map<String, dynamic>>[];
    Object? date;
    final client = SupabaseClient(
      'https://example.test',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        switch (request.url.pathSegments.last) {
          case 'install_page':
            return _json(request, _page('A01'));
          case 'install_detail':
            return _json(request, {
              'pivot': {..._pivot, 'installed_on': date},
              'can_edit': true,
            });
          case 'install_save':
            saves.add(_body(request));
            date = (saves.single['p_patch'] as Map)['installed_on'];
            return _json(request, {..._pivot, 'installed_on': date});
          default:
            return _json(request, {}, 404);
        }
      }),
    );
    addTearDown(() => unawaited(client.dispose()));
    await tester.pumpWidget(_register(client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A01'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تسجيل تحديث الموقع'));
    await tester.pumpAndSettle();
    final dateInput = _inputContaining('تاريخ التركيب الفعلي');
    await tester.ensureVisible(dateInput);
    await tester.enterText(dateInput, '٢٠٢٦-١١-١٦');
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(saves.single['p_patch'], {'installed_on': '2026-11-16'});
    expect(saves.single['p_version'], 1);
    expect(saves.single['p_request'], isNotEmpty);
    expect(find.text('ملف نقطة التركيب'), findsOneWidget);
  });

  testWidgets(
    'non-operators open the full form directly and can type a local draft',
    (tester) async {
      final writes = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.test',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('install_page')) {
            return _json(request, {..._page('OLD'), 'can_edit': false});
          }
          if (request.url.path.endsWith('install_operator')) {
            return _json(request, null);
          }
          writes.add(_body(request));
          return _json(request, {});
        }),
      );
      addTearDown(() => unawaited(client.dispose()));
      await tester.pumpWidget(_register(client));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة بيفوت'));
      await tester.pumpAndSettle();
      expect(find.text('عرض فقط'), findsNothing);
      expect(find.text('ربط حساب مسؤولة التسجيل'), findsNothing);
      await tester.enterText(_inputContaining('الزون'), 'G');
      await tester.enterText(_inputContaining('رقم الجهاز'), '٢٥');
      expect(
        tester
            .widget<TextField>(_inputContaining('كود النقطة'))
            .controller!
            .text,
        'G25',
      );
      expect(find.text('حفظ مسودة على الجهاز'), findsOneWidget);
      expect(writes, isEmpty);
    },
  );

  for (final width in [390.0, 1200.0]) {
    testWidgets(
      'single scrolling intake has a sticky active step and a single submission at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        final writes = <Map<String, dynamic>>[];
        final client = SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('install_page')) {
              return _json(request, _page('OLD'));
            }
            if (request.url.path.endsWith('install_intake')) {
              writes.add(_body(request));
              return _json(request, {'id': 'new', 'code': 'H5'});
            }
            throw StateError(request.url.path);
          }),
        );
        addTearDown(() => unawaited(client.dispose()));
        await tester.pumpWidget(_register(client));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة بيفوت'));
        await tester.pumpAndSettle();
        final chips = find.byType(ChoiceChip);
        final top = tester.getTopLeft(chips.first).dy;
        await tester.enterText(_inputContaining('كود النقطة'), 'H5');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final body = tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('pivot-intake-scroll')),
        );
        body.controller!.jumpTo(body.controller!.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chips.last).selected, true);
        expect(tester.getTopLeft(chips.last).dy, top);
        expect(
          find.text('إرفاق شهادة COICO الموقّعة').hitTestable(),
          findsOneWidget,
        );
        final zimmatic = chips.at(5);
        await tester.ensureVisible(zimmatic);
        await tester.tap(zimmatic);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(zimmatic).selected, true);
        final inspector = _inputContaining('المسؤول عن الفحص');
        await tester.ensureVisible(inspector);
        await tester.enterText(inspector, 'أحمد');
        final save = find.widgetWithText(FilledButton, 'حفظ');
        await tester.tap(save);
        await tester.tap(save, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(writes, hasLength(1));
        expect(
          writes.single['p_fields'],
          containsPair('zim_inspector', 'أحمد'),
        );
        expect(writes.single['p_fields'], containsPair('code', 'H5'));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('opens missing-date queue from the compact follow-up worklist', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final calls = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.test',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls.add(_body(request));
        if (request.url.pathSegments.last == 'install_worklist') {
          return _json(request, {
            'rows': [],
            'total': 0,
            'can_edit': false,
            'missing_dates': 223,
            'date_review': 3,
          });
        }
        return _json(request, {..._page('A01'), 'can_edit': false});
      }),
    );
    addTearDown(() => unawaited(client.dispose()));
    await tester.pumpWidget(_register(client, followups: true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(
      find.text('لا توجد بنود متابعة مفتوحة.'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .join(' || '),
    );
    expect(find.text('تاريخ تركيب يحتاج مراجعة'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'مركّب بلا تاريخ'));
    await tester.pumpAndSettle();
    expect(calls.last['p_filter'], 'missing_date');
    await tester.scrollUntilVisible(
      find.text('A01'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('A01'), findsOneWidget);
    expect(find.text('إضافة بيفوت'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
