import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/features/projects.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'finance_test.dart' show fixture;

Data projectSample() {
  final dates = {'start_date': '2026-01-01', 'end_date': '2026-12-31'};
  final metrics = {
    'planned_pct': 50,
    'executed_pct': 60,
    'accepted_pct': 40,
    'executed_qty': 6,
    'accepted_qty': 4,
  };
  return {
    'setup': fixture,
    'employees': [
      {'id': 'e1', 'name': 'مدير المشروع الأول', 'role': 'manager'},
      {'id': 'e2', 'name': 'محاسب المشروعات', 'role': 'admin'},
    ],
    'projects': [
      {
        'id': 'p',
        'name': 'تجهيز مزارع الوادي',
        'code': 'PR-007',
        'unit': 'BU1',
        'segment': '0000',
        'manager_id': 'e1',
        'accountant_id': 'e2',
        ...dates,
        'cutover': '2026-01-01',
        'state': 'active',
        'version': 5,
      },
    ],
    'contracts': <Data>[
      for (final i in [1, 2])
        {
          'id': 'c$i',
          'reference': 'INS-0$i',
          'title': i == 1 ? 'تركيبات الري' : 'تجهيز الموقع',
          'client': 'مزارع الوادي',
          'project_id': 'p',
        },
    ],
    'links': [
      for (final i in [1, 2])
        {
          'id': 'c$i',
          'contract_id': 'c$i',
          'customer_id': '11',
          'site': 'Cairo',
          'total': '10000000',
        },
    ],
    'customers': [
      {
        'id': '11',
        'profile': {
          'code': 'C001',
          'name': 'مزارع الوادي',
          'unit': 'BU1',
          'active': true,
          'sites': [
            {'name': 'Cairo'},
          ],
        },
      },
    ],
    'lines': [
      for (final i in [1, 2])
        {
          'id': 'l$i',
          'contract_id': 'c$i',
          'code': 'LN-0$i',
          'name': i == 1 ? 'تركيب أجهزة' : 'تجهيز الموقع',
          'quantity': 10,
          'uom': 'جهاز',
          'price': '1000000',
          'amount': '10000000',
          'obligation_id': 'o$i',
          ...dates,
          ...metrics,
          'target': 10,
          'method': 'devices',
          'signed': true,
          'version': 1,
        },
    ],
    'obligations': [
      for (final i in [1, 2])
        {'id': 'o$i', 'code': 'OB-0$i', 'amount': '10000000'},
    ],
    'nodes': [
      {
        'id': 'phase',
        'name': 'أعمال الموقع',
        'kind': 'phase',
        'owner_id': 'e1',
        'weight': 100,
        ...dates,
        ...metrics,
      },
      for (final i in [1, 2, 3])
        {
          'id': 't$i',
          'kind': 'task',
          'name': ['تركيب الري', 'تجهيز خطوط المياه', 'متابعة داخلية'][i - 1],
          'parent_id': 'phase',
          'line_id': i == 3 ? null : 'l$i',
          'weight': i == 3 ? 20 : 40,
          'owner_id': 'e1',
          'method': i == 3 ? 'manual' : 'devices',
          'target': i == 3 ? 100 : 10,
          ...dates,
          ...metrics,
        },
    ],
    'progress': metrics,
    'units': [
      for (int i = 1; i <= 10; i++)
        {
          'id': 'u$i',
          'contract_id': 'c1',
          'code': 'G${i.toString().padLeft(2, '0')}',
          'installed': i <= 6,
          'installed_on': i <= 6 ? '2026-01-15' : null,
        },
    ],
    'events': [
      for (final count in [6, 4])
        {
          'id': 'ev$count',
          'kind': count == 6 ? 'execute' : 'accept',
          'node_id': 't1',
          'line_id': 'l1',
          'contract_id': 'c1',
          'reference': 'REC-0$count',
          'state': 'approved',
          'quantity': count,
          'version': 3,
          'unit_ids': [for (int i = 1; i <= count; i++) 'u$i'],
          'day': '2026-02-15',
          'evidence': 'شهادة موقع معتمدة',
          'approved_by': 'e1',
        },
    ],
    'documents': [
      {
        'id': 'doc',
        'filename': 'signed.pdf',
        'contract_id': 'c1',
        'unit_ids': ['u5', 'u6'],
      },
    ],
  };
}

Future<void> launch(
  WidgetTester t,
  Data sample, {
  bool admin = true,
  bool narrow = false,
  String language = 'en',
  Future<dynamic> Function(String, Data)? request,
  Future<Data> Function(String, Data)? save,
  Future<bool?> Function(Data, String)? createCustomer,
}) async {
  appLanguage.value = language;
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(narrow ? 360 : 1366, 900);
  addTearDown(() {
    appLanguage.value = 'ar';
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: agronovaTheme(reduceMotion: true, finance: true),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(
          ctx,
        ).copyWith(textScaler: TextScaler.linear(narrow ? 2 : 1)),
        child: child!,
      ),
      home: Scaffold(
        body: ProjectsPage(
          key: UniqueKey(),
          request:
              request ??
              (action, payload) async {
                if (action == 'load') return sample;
                return save!(action, payload);
              },
          company: 'AgroNova',
          admin: admin,
          onCreateCustomer: createCustomer,
          onClose: () {},
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String key, {bool label = false}) async {
  final target = label ? find.text(key).first : find.byKey(ValueKey(key));
  if (!label && target.evaluate().isEmpty) {
    if (key.startsWith('project-tab-') &&
        find.byKey(const ValueKey('project-switch')).evaluate().isNotEmpty) {
      await tap(t, 'project-switch');
    } else if (key.startsWith('ppm-tab-') &&
        !['ppm-tab-more', 'ppm-tab-reports'].contains(key)) {
      if (find.byKey(const ValueKey('ppm-switch')).evaluate().isNotEmpty) {
        await tap(t, 'ppm-switch');
      } else {
        await tap(
          t,
          [
                'portfolio',
                'monthly',
                'contracts_cost',
                'devices_cost',
                'exceptions',
              ].contains(key.substring(8))
              ? 'ppm-tab-reports'
              : 'ppm-tab-more',
        );
      }
    }
  }
  if (key.startsWith('project-option-') && target.evaluate().isEmpty) {
    await t.dragUntilVisible(
      target,
      find.byType(ListView).last,
      const Offset(0, -100),
    );
  }
  expect(target, findsOneWidget, reason: key);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
  if (find.byType(SnackBar).evaluate().isNotEmpty) {
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
  }
  expect(t.takeException(), isNull);
}

Future<void> enter(WidgetTester t, String key, String value) async {
  final field = find.byKey(ValueKey('project-field-$key'));
  await t.ensureVisible(field);
  await t.enterText(field, value);
  await t.pumpAndSettle();
}

/// Drives the public widget with either the isolated database transport or
/// the in-memory fake. Projects, lines, tasks and pivots come from the fixture.
Future<void> runProjectProgressFlow(
  WidgetTester t, {
  required Future<dynamic> Function(String, Data) request,
  required String projectId,
  required String lineId,
  required String nodeId,
  String language = 'en',
  bool sign = true,
  bool execute = true,
  bool accept = true,
  Future<void> Function(String name)? capture,
}) async {
  late Data workspace;
  String eventId = '';
  await launch(
    t,
    {},
    language: language,
    request: (action, input) async {
      final result = await request(action, input);
      if (action == 'load') workspace = result as Data;
      if (action == 'event_save') eventId = result['id'];
      return result;
    },
  );
  await tap(t, 'project-open-$projectId');
  final line = (workspace['lines'] as List).singleWhere(
    (l) => l['id'] == lineId,
  );
  final devices =
      (workspace['units'] as List)
          .where((u) => u['contract_id'] == line['contract_id'])
          .toList()
        ..sort((a, b) => a['code'].compareTo(b['code']));
  Future<void> record(String kind, String day, int count) async {
    eventId = '';
    if (kind == 'signed') {
      await tap(t, 'project-sign-$lineId');
    } else {
      await tap(t, 'project-tab-work');
      await tap(t, 'project-event-$kind-$nodeId');
    }
    await enter(t, 'day', day);
    await enter(t, 'reference', 'P1-${kind.toUpperCase()}-01');
    if (count > 0) {
      await tap(t, 'project-choose-units');
      for (final u in devices.take(count)) {
        await tap(t, 'project-option-${u["id"]}');
      }
      await tap(t, bi('Apply', 'تطبيق'), label: true);
    }
    await enter(t, 'evidence', 'Project test certificate $kind');
    await tap(t, 'project-save');
    expect(eventId, isNotEmpty);
    await tap(t, 'project-submit-$eventId');
    await tap(t, 'project-save');
    await tap(t, 'project-approve-$eventId');
    await tap(t, 'project-save');
    expect(
      (workspace['events'] as List).singleWhere(
        (e) => e['id'] == eventId,
      )['state'],
      'approved',
    );
    if (count > 0) {
      await tap(t, 'project-tab-work');
      final metric = find.text('${count * 10}%  ·  $count / 10');
      expect(metric, findsWidgets);
      await t.ensureVisible(
        find.byKey(ValueKey('project-event-accept-$nodeId')),
      );
      await t.pumpAndSettle();
      if (capture != null) {
        await capture(
          kind == 'accept' ? 'project-acceptance' : 'project-execution',
        );
      }
    }
  }

  if (sign) await record('signed', '2026-01-02', 0);
  if (execute) await record('execute', '2026-01-05', 6);
  if (accept) await record('accept', '2026-01-10', 4);
}

void main() {
  testWidgets(
    'Draft linking precedes AR setup and locks approval until billing is complete',
    (t) async {
      final sample = projectSample();
      final customers = sample['customers'];
      sample['projects'][0]['state'] = 'draft';
      sample['contracts'][0]['project_id'] = null;
      sample['contracts'].removeLast();
      sample['customers'] = <Data>[];
      sample['links'] = <Data>[];
      final writes = <String>[];
      await launch(
        t,
        sample,
        createCustomer: (setup, unit) async {
          sample['customers'] = customers;
          return true;
        },
        save: (action, payload) async {
          writes.add(action);
          expect(action, 'link_draft');
          expect(
            payload.keys,
            unorderedEquals(['request_key', 'contract_id', 'project_id']),
          );
          expect(payload['contract_id'], 'c1');
          expect(payload['project_id'], 'p');
          sample['contracts'][0]['project_id'] = 'p';
          sample['contracts'][0]['draft_link'] = true;
          return {'id': 'c1'};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-link-draft');
      await tap(t, 'project-field-contract_id');
      await tap(t, 'project-option-c1');
      expect(find.byKey(const ValueKey('project-field-total')), findsNothing);
      await tap(t, 'project-save');
      expect(find.text('Billing details pending'), findsOneWidget);
      expect(
        t
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('project-approve')),
            )
            .onPressed,
        isNull,
      );
      expect(find.byKey(const ValueKey('project-link-draft')), findsNothing);
      expect(find.byKey(const ValueKey('project-add-line-c1')), findsNothing);
      await tap(t, 'project-customer');
      await tap(t, 'project-billing-c1');
      expect(
        find.byKey(const ValueKey('project-field-contract_id')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('project-field-total')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('project-field-customer_id')),
        findsOneWidget,
      );
      expect(writes, ['link_draft']);
    },
  );

  testWidgets('Home search opens Projects directly without loading finance', (
    t,
  ) async {
    appLanguage.value = 'en';
    addTearDown(() => appLanguage.value = 'ar');
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: agronovaTheme(reduceMotion: true, finance: true),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: FinancePage(
            company: 'AgroNova',
            admin: true,
            request: (action, payload) async => fail(action),
            extraModules: {
              'المشروعات': [
                (
                  label: 'Manage projects',
                  icon: Icons.account_tree_outlined,
                  open: () {
                    opened++;
                  },
                ),
              ],
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.slash);
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('app-search-input')),
      'manage pro',
    );
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Manage projects'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Contract search starts a suggested draft without writing or linking',
    (t) async {
      final sample = projectSample();
      sample['projects'] = <Data>[];
      sample['customers'] = <Data>[];
      sample['contracts'][0]['project_id'] = null;
      final calls = <String>[];
      await launch(
        t,
        sample,
        narrow: true,
        language: 'ar',
        request: (action, payload) async {
          calls.add(action);
          return sample;
        },
        createCustomer: (setup, unit) async => false,
      );
      await t.enterText(find.byKey(const ValueKey('project-search')), 'INS-01');
      await t.pumpAndSettle();
      expect(find.textContaining('INS-02'), findsNothing);
      await tap(t, 'project-contract-c1');
      expect(find.text('تركيبات الري'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, 'project-customer');
      expect(calls, ['load']);
    },
  );

  testWidgets(
    'A contract suggestion survives AR setup and still requires Link contract',
    (t) async {
      final sample = projectSample();
      final customers = sample['customers'];
      sample['projects'][0]['state'] = 'draft';
      sample['contracts'][0]['project_id'] = null;
      sample['customers'] = <Data>[];
      sample['links'] = <Data>[];
      await launch(
        t,
        sample,
        createCustomer: (setup, unit) async {
          expect(unit, 'BU1');
          sample['customers'] = customers;
          return true;
        },
      );
      await tap(t, 'project-contract-c1');
      await tap(t, 'project-option-p');
      expect(
        t
            .widget<OutlinedButton>(find.byKey(const ValueKey('project-link')))
            .onPressed,
        isNull,
      );
      await tap(t, 'project-customer');
      await tap(t, 'project-link');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('project-field-contract_id')),
          matching: find.textContaining('INS-01'),
        ),
        findsOneWidget,
      );
      expect(find.text('مزارع الوادي'), findsOneWidget);
      expect(sample['links'], isEmpty);
    },
  );

  testWidgets(
    'Project AR entry reuses the customer form without fetching or saving on cancel',
    (t) async {
      appLanguage.value = 'en';
      addTearDown(() => appLanguage.value = 'ar');
      bool? saved;
      await t.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(reduceMotion: true, finance: true),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: FinancePage(
              company: 'AgroNova',
              admin: false,
              request: (action, payload) async => fail(action),
              customerEntry: (
                setup: fixture,
                unit: 'BU1',
                close: (value) => saved = value,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Save customer'), findsOneWidget);
      await tap(t, 'Cancel', label: true);
      expect(saved, isFalse);
    },
  );

  testWidgets(
    'Project setup links a legacy contract explicitly and calculates line amounts in minor units',
    (t) async {
      final sample = projectSample(), saves = <Data>[];
      sample['projects'][0]['state'] = 'draft';
      sample['contracts'][0]['project_id'] = null;
      sample['links'] = [sample['links'][1]];
      final linked = {
        'id': 'c1',
        'contract_id': 'c1',
        'customer_id': '11',
        'site': 'Cairo',
        'total': '10000000',
      };
      await launch(
        t,
        sample,
        admin: false,
        save: (action, input) async {
          saves.add({'action': action, ...input});
          if (action == 'link_contract') {
            sample['links'].add(linked);
            sample['contracts'][0]['project_id'] = 'p';
          }
          return {'id': 'p', 'version': 1};
        },
      );
      Future<void> pick(String field, String id) async {
        await tap(t, 'project-field-$field');
        await tap(t, 'project-option-$id');
      }

      await tap(t, 'project-create');
      await enter(t, 'code', 'PRO-007');
      await enter(t, 'name', 'Example');
      await pick('unit', 'BU1');
      await pick('segment', '0000');
      await pick('manager_id', 'e1');
      await pick('accountant_id', 'e2');
      await enter(t, 'start_date', '2026-01-01');
      await enter(t, 'end_date', '2026-12-31');
      await enter(t, 'cutover', '2025-01-01');
      await tap(t, 'project-save');
      expect(saves, isEmpty);
      await enter(t, 'cutover', '2026-01-02');
      await tap(t, 'project-save');
      expect(saves.single['action'], 'project_create');
      expect(saves.single['segment'], '0000');
      expect(find.byKey(const ValueKey('project-approve')), findsNothing);
      await tap(t, 'project-link');
      await pick('contract_id', 'c1');
      await pick('customer_id', '11');
      await pick('site', 'Cairo');
      await enter(t, 'total', '١٠٠٠٠٠');
      expect(find.text('100,000'), findsOneWidget);
      await tap(t, 'project-save');
      expect(saves.last['action'], 'link_contract');
      expect(saves.last['total'], '10000000');
      expect(saves.last['customer_id'], '11');
      expect(saves.last['site'], 'Cairo');
      await tap(t, 'project-add-line-c1');
      await enter(t, 'code', 'L-2');
      await enter(t, 'name', 'Service');
      await enter(t, 'uom', 'hour');
      await enter(t, 'quantity', '١٫٢٥');
      await enter(t, 'price', '١٠٫٠٢');
      await enter(t, 'obligation', 'OB-2');
      expect(find.text('12.53 EGP'), findsOneWidget);
      await tap(t, 'project-save');
      expect(saves.last['action'], 'line_create');
      expect(saves.last['price'], '1002');
      expect(saves.last['quantity'], '1.25');
      await tap(t, 'project-tab-work');
      await tap(t, 'project-add-node');
      await enter(t, 'name', 'First milestone');
      await pick('owner_id', 'e1');
      await enter(t, 'weight', '100');
      await pick('method', 'milestone');
      await enter(t, 'mark0', 'M1');
      await enter(t, 'weight0', '20');
      await tap(t, 'project-save');
      expect(saves, hasLength(3));
      await tap(t, 'Add milestone', label: true);
      await enter(t, 'mark1', 'M2');
      await enter(t, 'weight1', '80');
      await tap(t, 'project-save');
      expect(saves.last['action'], 'node_create');
      expect(saves.last['milestones'], [
        {'code': 'M1', 'weight': '20'},
        {'code': 'M2', 'weight': '80'},
      ]);
      expect(saves.last.containsKey('line_id'), false);
    },
  );

  testWidgets(
    'Correction subtracts only approved devices, preserves the original and keeps edits on Escape',
    (t) async {
      final sample = projectSample(), saves = <Data>[];
      await launch(
        t,
        sample,
        save: (action, input) async {
          saves.add({'action': action, ...input});
          return {'id': 'correction', 'version': 1};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-progress');
      await tap(t, 'project-correct-ev4');
      await enter(t, 'reference', 'COR-001');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, 'Keep editing', label: true);
      expect(find.text('COR-001'), findsOneWidget);
      await tap(t, 'project-choose-units');
      expect(find.byKey(const ValueKey('project-option-u5')), findsNothing);
      await tap(t, 'project-option-u4');
      await tap(t, 'Apply', label: true);
      await enter(t, 'evidence', 'Follow-up report');
      await enter(t, 'reason', 'Reversed acceptance');
      await tap(t, 'project-save');
      expect(saves.single['action'], 'event_save');
      expect(saves.single['correction_of'], 'ev4');
      expect(saves.single['unit_ids'], ['u4']);
      expect(saves.single['kind'], 'accept');
      expect(sample['events'][1]['quantity'], 4);
    },
  );

  testWidgets(
    'Project workflow signs, submits and approves execution and partial acceptance',
    (t) async {
      final sample = projectSample();
      final events = <Data>[];
      sample['events'] = events;
      sample['lines'][0]['signed'] = false;
      for (final u in sample['units']) {
        u['installed'] = true;
        u['installed_on'] = '2026-01-05';
      }
      for (final k in [
        'executed_qty',
        'executed_pct',
        'accepted_qty',
        'accepted_pct',
      ]) {
        sample['nodes'][1][k] = 0;
      }
      final screenshots = <String>[];
      await runProjectProgressFlow(
        t,
        projectId: 'p',
        lineId: 'l1',
        nodeId: 't1',
        capture: (s) async => screenshots.add(s),
        request: (action, data) async {
          if (action == 'load') return sample;
          if (action == 'event_save') {
            events.add({
              ...data,
              'id': 'new-${events.length}',
              'version': 1,
              'state': 'draft',
              'contract_id': 'c1',
              'line_id': 'l1',
              'quantity': (data['unit_ids'] as List?)?.length ?? 1,
            });
          } else {
            final e = events.last;
            expect(data['id'], e['id']);
            expect(data['version'], e['version']);
            e['version']++;
            if (action == 'event_submit') {
              e['state'] = 'review';
            } else {
              expect(action, 'event_approve');
              expect(e['state'], 'review');
              e['state'] = 'approved';
              if (e['kind'] != 'signed') {
                final metric = e['kind'] == 'execute' ? 'executed' : 'accepted';
                sample['nodes'][1]['${metric}_qty'] = e['quantity'];
                sample['nodes'][1]['${metric}_pct'] = e['quantity'] * 10;
              }
            }
          }
          return events.last;
        },
      );
      expect(events.map((e) => e['quantity']), [1, 6, 4]);
      expect(screenshots, ['project-execution', 'project-acceptance']);
    },
  );

  testWidgets(
    'Two contract branches and an internal task share one filtered WBS',
    (t) async {
      await launch(t, projectSample());
      await tap(t, 'project-open-p');
      expect(find.textContaining('INS-01'), findsWidgets);
      expect(find.textContaining('INS-02'), findsWidgets);
      await tap(t, 'project-tab-work');
      expect(find.text('60%  ·  6 / 10'), findsNWidgets(2));
      expect(find.text('40%  ·  4 / 10'), findsNWidgets(2));
      await tap(t, 'project-filter');
      await tap(t, 'project-option-c1');
      expect(find.text('تركيب الري'), findsOneWidget);
      expect(find.text('تجهيز خطوط المياه'), findsNothing);
      expect(find.text('متابعة داخلية'), findsNothing);
      expect(find.text('أعمال الموقع'), findsOneWidget);
      await tap(t, 'project-filter');
      await tap(t, 'project-option-internal');
      expect(find.text('متابعة داخلية'), findsOneWidget);
      expect(find.text('تركيب الري'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Partial acceptance uses approved devices only and retries with the same request key',
    (t) async {
      final saves = <Data>[];
      await launch(
        t,
        projectSample(),
        save: (action, data) async {
          saves.add({'action': action, ...data});
          if (saves.length == 1) throw Exception('connection lost');
          return {'id': 'new', 'version': 1};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-work');
      await tap(t, 'project-event-accept-t1');
      await enter(t, 'day', '٢٠٢٦-٠٣-١٧');
      await enter(t, 'reference', 'ACC-005');
      await tap(t, 'project-choose-units');
      expect(find.byKey(const ValueKey('project-option-u1')), findsNothing);
      expect(find.byKey(const ValueKey('project-option-u7')), findsNothing);
      await tap(t, 'project-option-u5');
      await tap(t, 'Apply', label: true);
      await tap(t, 'project-field-document_id');
      await tap(t, 'project-option-doc');
      await enter(t, 'evidence', 'Acceptance report');
      await tap(t, 'project-save');
      await tap(t, 'project-save');
      expect(saves, hasLength(2));
      expect(saves.first, saves.last);
      expect(saves.last['action'], 'event_save');
      expect(saves.last['kind'], 'accept');
      expect(saves.last['node_id'], 't1');
      expect(saves.last['day'], '2026-03-17');
      expect(saves.last['unit_ids'], ['u5']);
      expect(saves.last['document_id'], 'doc');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Arabic large text keeps the event review flow accessible on a narrow screen',
    (t) async {
      final sample = projectSample();
      sample['events'][0]['state'] = 'review';
      final saves = <Data>[];
      await launch(
        t,
        sample,
        narrow: true,
        language: 'ar',
        save: (action, data) async {
          saves.add({'action': action, ...data});
          return {'id': 'ev6', 'version': 4};
        },
      );
      await tap(t, 'project-open-p');
      await tap(t, 'project-tab-progress');
      await tap(t, 'project-reject-ev6');
      await enter(t, 'reason', 'المستند غير واضح');
      await tap(t, 'project-save');
      expect(saves.single['action'], 'event_reject');
      expect(saves.single['version'], 3);
      expect(saves.single['reason'], 'المستند غير واضح');
      expect(t.takeException(), isNull);
    },
  );
}
