import 'dart:convert';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'finance_test.dart' show fixture;

typedef _Request = Future<dynamic> Function(String, Data);

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _prefix(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key as ValueKey<String>).value.startsWith(prefix),
  description: 'key starting with $prefix',
);

Future<void> _settle(WidgetTester t) async {
  await t.pumpAndSettle();
  // Dismiss transient feedback before the next pointer interaction.
  if (find.byType(SnackBar).evaluate().isNotEmpty) {
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
  }
  expect(t.takeException(), isNull);
}

Future<void> _tap(WidgetTester t, Finder f) async {
  expect(f, findsOneWidget);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await _settle(t);
}

Future<void> _mount(
  WidgetTester t, {
  required _Request request,
  required Data workspace,
  required Data project,
  required String tab,
  String? lineId,
  String day = '2026-01-02',
  String language = 'en',
  double width = 1366,
  double scale = 1,
  bool admin = true,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 768);
  appLanguage.value = language;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    appLanguage.value = 'ar';
  });
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      locale: Locale(language),
      theme: agronovaTheme(reduceMotion: true),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      // Projects runs inside the shell's overlay, which is hidden while
      // reviewing a proposal. Confirmation must belong to the active sheet.
      home: WorkspaceDialogSurface(
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ProjectFinancePanel(
              key: ValueKey((tab, day)),
              tab: tab,
              workspace: workspace,
              project: project,
              admin: admin,
              request: request,
              lineId: lineId,
              asOf: day,
              refresh: () async {},
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(t);
}

/// Reusable widget driver. The injected transport owns the isolated fixture and
/// invokes the same pf_* actions as the project screen.
Future<void> runProjectFinanceFlow(
  WidgetTester t, {
  required Future<dynamic> Function(String, Data) request,
  required Data workspace,
  required Data project,
  required String lineId,
  required List<String> revenue,
  required List<String> deferred,
  String day = '2026-01-02',
  required Future<void> Function() acceptFour,
  Future<void> Function()? afterDraft,
  Future<void> Function(String name)? capture,
}) async {
  Future<void> open(String tab, String date) => _mount(
    t,
    request: request,
    workspace: workspace,
    project: project,
    tab: tab,
    lineId: lineId,
    day: date,
  );
  Future<void> tap(String key) => _tap(t, _key(key));
  Future<void> chooseAccount(String key, List<String> codes) async {
    await tap(key);
    await _tap(t, find.text('Enter full account'));
    await t.enterText(_key('full-account'), codes.join('-'));
    await _settle(t);
    await _tap(t, find.text('OK'));
    expect(find.text(codes.join('-')), findsOneWidget);
  }

  Future<void> execute(String number) async {
    await _tap(t, _prefix('pf-review-'));
    await t.enterText(_key('pf-number'), number);
    await _settle(t);
    await capture?.call(
      number.contains('INV') ? 'invoice-review' : 'recognition-review',
    );
    await _tap(t, _prefix('pf-execute-'));
    await tap('pf-confirm');
  }

  await open('rules', day);
  expect(find.textContaining('Tracking only'), findsOneWidget);
  await tap('pf-template');
  await tap('pf-section-2');
  await t.enterText(
    find.descendant(of: _key('pf-policy'), matching: find.byType(TextField)),
    'TEST-POLICY',
  );
  await tap('pf-section-3');
  final admins = (workspace['employees'] as List).where(
    (e) => e['role'] == 'admin',
  );
  if (admins.length > 1) {
    await tap('pf-reviewer_id');
    await _tap(t, find.text(admins.first['name']).last);
  }
  await chooseAccount('pf-revenueAccount', revenue);
  await chooseAccount('pf-deferredAccount', deferred);
  await capture?.call('rule');
  await tap('pf-preview');
  expect(find.text('Financial preview'), findsOneWidget);
  expect(find.text('100000.00'), findsWidgets);
  expect(_key('pf-evaluate'), findsNothing);
  await _tap(t, find.text('Close'));
  await tap('pf-save');
  await _tap(t, _prefix('pf-approve-'));
  await tap('pf-confirm');
  await open('proposals', day);
  if (_prefix('pf-review-').evaluate().isEmpty) {
    await tap('pf-preview');
    await tap('pf-evaluate');
  }
  await execute('PF-TEST-INV-01');
  await afterDraft?.call();
  await _tap(t, _prefix('pf-complete-'));
  await tap('pf-confirm');
  await capture?.call('invoice-complete');
  await _tap(t, _prefix('pf-post-'));
  await tap('pf-confirm');
  expect(find.text('Posted'), findsOneWidget);

  await acceptFour();
  await open('proposals', '2026-01-10');
  if (_prefix('pf-review-').evaluate().isEmpty) {
    await tap('pf-preview');
    await tap('pf-evaluate');
  }
  expect(find.text('40000.00 EGP'), findsOneWidget);
  await execute('PF-TEST-REC-01');
  await _tap(t, find.text('PF-TEST-REC-01'));
  await capture?.call('recognition-journal');
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await _settle(t);
  await _tap(t, _prefix('pf-post-'));
  await tap('pf-confirm');
  expect(find.text('Posted'), findsNWidgets(2));
  await open('reports', '2026-01-10');
  await capture?.call('reconciliation');
  expect(find.text('40000.00'), findsWidgets);
  expect(find.text('60000.00'), findsOneWidget);
  await tap('pf-metric-$lineId-recognized');
  expect(find.text('PF-TEST-REC-01'), findsWidgets);
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await _settle(t);
  expect(find.byType(Dialog), findsNothing);
}

final _receivable = ['01', '01', '100000', '010', '0000', '00', '00'];
final _revenue = ['01', '01', '400000', '010', '0007', '00', '00'];
final _deferred = ['01', '01', '230000', '010', '0007', '00', '00'];

class _Fixture {
  final Data project = {
    'id': 'project',
    'unit': 'BU1',
    'segment': '0007',
    'accountant_id': 'admin',
    'cutover': '2026-01-01',
  };
  final Data line = {
    'id': 'L',
    'project_id': 'project',
    'code': 'L01',
    'name': 'Installation',
    'contract_id': 'C',
    'customer_id': '1',
    'site': 'Cairo',
    'obligation_id': 'o',
    'price': '1000000',
    'amount': '10000000',
    'quantity': 10,
    'uom': 'devices',
  };
  late final Data workspace;
  final List<Data> proposals = [], rules = [], links = [], calls = [];
  late final Data invoice;
  late final Data recognition;
  final Data summary = {
    'line_id': 'L',
    'obligation_id': 'o',
    'amount': '10000000',
    'planned_pct': 50,
    'executed_pct': 60,
    'accepted_pct': 40,
    'billed': '10000000',
    'recognized': '4000000',
    'receivable': '10000000',
    'deferred': '6000000',
    'asset': '0',
    'posted_billing': '10000000',
    'posted_revenue': '4000000',
    'billing_due': '0',
    'revenue_due': '0',
  };

  _Fixture() {
    final Data setup = jsonDecode(jsonEncode(fixture));
    setup['values']['2']['230000'] = ['Contract liability', 'Liability'];
    setup['values']['4']['0007'] = ['Project'];
    workspace = {
      'setup': setup,
      'lines': [line],
      'customers': [
        {
          'id': '1',
          'profile': {'name': 'Test client', 'account': _receivable},
        },
      ],
      'contracts': [
        {'id': 'C', 'reference': 'INS-0003'},
      ],
      'obligations': [
        {'id': 'o', 'code': 'OB-1'},
      ],
      'employees': [
        {'id': 'admin', 'role': 'admin', 'name': 'Reviewer'},
      ],
    };
    Data proposal(bool billing) {
      final n = billing ? '10000000' : '4000000';
      return {
        'id': billing ? 'I' : 'R',
        'line_id': 'L',
        'amount': n,
        'target': n,
        'delta': n,
        'used': '0',
        'reserved': '0',
        'reason': 'due',
        'version': 1,
        'day': billing ? '2026-01-02' : '2026-01-10',
        'kind': billing ? 'invoice' : 'recognition',
        'state': 'reserved',
        'path': billing ? 'billing' : 'revenue',
        'event_ids': ['S'],
        'rule_id': 'v1',
        'lines': [
          {'codes': billing ? _receivable : _deferred, 'dr': n, 'cr': '0'},
          {'codes': billing ? _deferred : _revenue, 'dr': '0', 'cr': n},
        ],
        if (!billing)
          'allocations': [
            {'doc_id': 1, 'number': 'PF-TEST-INV-01', 'amount': n},
          ],
      };
    }

    invoice = proposal(true);
    recognition = proposal(false);
  }

  // Minimal action fixtures for UI contracts. The SQL tests own accounting.
  Future<dynamic> request(String action, Data payload) async {
    calls.add({'action': action, ...payload});
    switch (action) {
      case 'pf_load':
        return {
          'rules': rules,
          'proposals': proposals,
          'links': links,
          'summary': [summary],
          'events': [
            {
              'id': 'S',
              'day': '2026-01-02',
              'reference': 'SIG-01',
              'evidence': 'Signed contract',
            },
          ],
        };
      case 'pf_preview':
        return {
          'billing': invoice,
          'revenue': {
            ...recognition,
            'amount': '0',
            'reason': 'no_evidence',
            'lines': [],
          },
        };
      case 'pf_rule_save':
        rules.add({
          'id': 'v1',
          'line_id': 'L',
          'rule': payload['rule'],
          'state': 'draft',
          'version': 1,
        });
      case 'pf_rule_approve':
        if (payload['override_id'] != null) {
          rules.singleWhere((r) => r['id'] == payload['override_id']).addAll({
            'state': 'superseded',
            'override_reason': payload['override_reason'],
          });
        }
        rules.singleWhere((r) => r['id'] == payload['id'])['state'] =
            'approved';
      case 'pf_evaluate':
        proposals.add(invoice);
      case 'pf_review':
        return proposals.singleWhere((p) => p['id'] == payload['id']);
      case 'pf_execute':
        final p = proposals.singleWhere((p) => p['id'] == payload['id']);
        final billing = p['kind'] == 'invoice';
        p['state'] = billing ? 'draft' : 'complete';
        links.add({
          'proposal_id': p['id'],
          'line_id': 'L',
          'day': p['day'],
          'amount': p['amount'],
          'number': payload['number'],
          'journal_id': billing ? null : 2,
          'journal_status': billing ? null : 'draft',
          'lines': p['lines'],
        });
      case 'pf_complete':
        invoice['state'] = 'complete';
        links.single.addAll({'journal_id': 1, 'journal_status': 'draft'});
      case 'pf_post':
        links.singleWhere(
          (l) => l['journal_id'] == payload['journal_id'],
        )['journal_status'] = 'final';
      case 'pf_cancel':
        invoice['state'] = 'cancelled';
      case 'pf_correct':
        recognition['state'] = 'reviewed';
      default:
        throw StateError(action);
    }
    return {};
  }
}

void main() {
  testWidgets(
    'Preview, reserve, draft, complete, recognize four, post and trace the source',
    (t) async {
      final f = _Fixture();
      await runProjectFinanceFlow(
        t,
        request: f.request,
        workspace: f.workspace,
        project: f.project,
        lineId: 'L',
        revenue: _revenue,
        deferred: _deferred,
        acceptFour: () async => f.proposals.add(f.recognition),
      );
      final writes = f.calls.where(
        (r) => !['pf_load', 'pf_preview', 'pf_review'].contains(r['action']),
      );
      expect(writes.map((r) => r['action']), [
        'pf_rule_save',
        'pf_rule_approve',
        'pf_evaluate',
        'pf_execute',
        'pf_complete',
        'pf_post',
        'pf_execute',
        'pf_post',
      ]);
      expect(writes.map((r) => r['request_key']).toSet().length, writes.length);
      final Data rule = writes.first['rule'];
      expect(rule['revenueAccount'], _revenue);
      expect(rule['deferredAccount'], _deferred);
      expect(rule['billing'], 'signed');
      expect(rule['evidence'], 'accept');
      expect(rule['cap'], '10000000');
      expect(rule.containsKey('openingDocs'), isFalse);
      expect(writes.elementAt(2)['preview']['billing']['amount'], '10000000');
      expect(writes.elementAt(6)['allocations'], [
        {'doc_id': 1, 'amount': '4000000'},
      ]);
      expect(f.calls.every((r) => r['project_id'] == 'project'), isTrue);
    },
  );

  testWidgets(
    'Arabic phone with 200% text, blocked proposal and no financial write on preview or Escape',
    (t) async {
      final f = _Fixture();
      Future<dynamic> request(String action, Data payload) async {
        final data = await f.request(action, payload);
        if (action == 'pf_preview') {
          data['billing']['reason'] = 'awaiting_asset';
          data['billing']['amount'] = '0';
        }
        return data;
      }

      Future<void> open(String tab) => _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        request: request,
        tab: tab,
        language: 'ar',
        scale: 2,
        width: 360,
        admin: false,
      );
      await open('rules');
      await _tap(t, _key('pf-template'));
      await _tap(t, _key('pf-section-2'));
      await _tap(t, _key('pf-section-3'));
      expect(find.text(_receivable.join('-')), findsOneWidget);
      await open('proposals');
      await _tap(t, _key('pf-preview'));
      expect(find.text('بانتظار إعداد تسوية أصل العقد'), findsOneWidget);
      expect(_key('pf-evaluate'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(t);
      expect(find.byType(Dialog), findsNothing);
      await open('reports');
      await _tap(t, _key('pf-metric-L-asset'));
      expect(
        f.calls.every((r) => ['pf_preview', 'pf_load'].contains(r['action'])),
        isTrue,
      );
    },
  );

  testWidgets('Invoice confirmation belongs to the visible review sheet', (
    t,
  ) async {
    final f = _Fixture();
    f.proposals.add(f.invoice);
    await _mount(
      t,
      workspace: f.workspace,
      project: f.project,
      tab: 'proposals',
      request: f.request,
    );
    await _tap(t, _key('pf-review-I'));
    await t.enterText(_key('pf-number'), 'INV-01');
    await _tap(t, _key('pf-execute-I'));
    expect(_key('pf-confirm'), findsOneWidget);
    await _tap(t, find.text('Cancel'));
    expect(find.text('INV-01'), findsOneWidget);
    expect(f.calls.where((c) => c['action'] == 'pf_execute'), isEmpty);
    await _tap(t, _key('pf-execute-I'));
    await _tap(t, _key('pf-confirm'));
    final call = f.calls.singleWhere((c) => c['action'] == 'pf_execute');
    expect(call['number'], 'INV-01');
    expect(f.invoice['state'], 'draft');
    expect(f.links.single['journal_id'], isNull);
    expect(f.links.single['number'], 'INV-01');
  });

  testWidgets(
    'Replacing a same-date rule requires a reason and the reviewed reservations',
    (t) async {
      final f = _Fixture();
      f.proposals.add(f.invoice);
      for (final n in [2, 1]) {
        f.rules.add({
          'id': 'v$n',
          'line_id': 'L',
          'version': n,
          'state': n == 1 ? 'approved' : 'draft',
          'rule': {
            'effective': '2026-01-02',
            'billing': 'signed',
            'revenue': 'deferred',
            'policy': 'Policy $n',
            'accountant_id': 'admin',
            'reviewer_id': 'admin',
            'cap': '10000000',
            'deferredAccount': _deferred,
            'revenueAccount': _revenue,
          },
        });
      }
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        tab: 'rules',
        request: f.request,
      );
      await _tap(t, find.text('Override approved version'));
      expect(
        find.textContaining('Replace version 1 with version 2'),
        findsOneWidget,
      );
      expect(find.textContaining('Invoice · 2026-01-02'), findsOneWidget);
      await _tap(t, _key('pf-confirm'));
      expect(find.textContaining('Enter a reason'), findsOneWidget);
      expect(f.calls.where((r) => r['action'] == 'pf_rule_approve'), isEmpty);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Override reason *'),
        'Correct deferred account',
      );
      await _tap(t, _key('pf-confirm'));
      final call = f.calls.singleWhere((r) => r['action'] == 'pf_rule_approve');
      expect(call['id'], 'v2');
      expect(call['override_id'], 'v1');
      expect(call['override_reason'], 'Correct deferred account');
      expect(call['pending'], {'I': 1});
      expect(find.textContaining('Version 1 · Superseded'), findsOneWidget);
      expect(find.text('Correct deferred account'), findsOneWidget);
      expect(find.text('Override approved version'), findsNothing);
      expect(find.text('Approve version'), findsNothing);
    },
  );

  testWidgets(
    'Stale proposal is blocked before execution and can be refreshed',
    (t) async {
      final f = _Fixture();
      f.proposals.add(f.invoice);
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        tab: 'proposals',
        request: (action, body) async {
          if (action == 'pf_review') {
            throw const PostgrestException(message: 'pf_stale');
          }
          return f.request(action, body);
        },
      );
      await _tap(t, _key('pf-review-I'));
      expect(find.textContaining('Figures have changed'), findsOneWidget);
      expect(_key('pf-execute-I'), findsNothing);
      await _tap(t, find.text('Refresh'));
      expect(f.calls.every((r) => r['action'] == 'pf_load'), isTrue);
    },
  );

  testWidgets(
    'Release and correction require reasons and leave journals untouched',
    (t) async {
      final f = _Fixture();
      f.recognition.addAll({
        'state': 'review',
        'kind': 'correction',
        'delta': '-1000000',
      });
      f.proposals.addAll([f.invoice, f.recognition]);
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        tab: 'proposals',
        request: f.request,
      );
      for (final key in ['pf-cancel-I', 'pf-correct-R']) {
        await _tap(t, _key(key));
        expect(t.widget<FilledButton>(_key('pf-confirm')).onPressed, isNull);
        await t.enterText(_key('pf-reason'), 'Test review');
        await _settle(t);
        await _tap(t, _key('pf-confirm'));
      }
      expect(
        f.calls.where((r) => r['action'] != 'pf_load').map((r) => r['action']),
        ['pf_cancel', 'pf_correct'],
      );
    },
  );

  testWidgets(
    'A lost reply requires refresh and reuses the same key on retry',
    (t) async {
      final f = _Fixture();
      final ids = <String>[];
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        tab: 'rules',
        request: (action, body) async {
          if (action == 'pf_rule_save') {
            ids.add(body['request_key']);
            if (ids.length == 1) throw Exception('connection lost');
          }
          return f.request(action, body);
        },
      );
      await _tap(t, _key('pf-save'));
      expect(find.textContaining('Connection interrupted'), findsOneWidget);
      await _tap(t, find.text('Refresh'));
      await _tap(t, _key('pf-save'));
      expect(ids, hasLength(2));
      expect(ids.toSet(), hasLength(1));
      expect(f.rules, hasLength(1));
    },
  );

  testWidgets(
    'Accepted units use the contract price, while monthly charges require a separate revenue condition',
    (t) async {
      final f = _Fixture();
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        request: f.request,
        tab: 'rules',
      );
      Future<void> tap(String key) => _tap(t, _key(key));
      Future<void> select(String key, String option) async {
        await tap(key);
        await _tap(t, find.text(option).last);
      }

      Future<void> fill(String key, String value) async {
        await t.enterText(
          find.descendant(of: _key(key), matching: find.byType(TextField)),
          value,
        );
        await _settle(t);
      }

      await tap('pf-section-1');
      await select('pf-billing', 'Approved acceptance');
      expect(find.text('Units × price'), findsOneWidget);
      await tap('pf-section-2');
      await select('pf-revenue', 'With the invoice');
      await fill('pf-policy', 'POL-01');
      await tap('pf-section-3');
      expect(_key('pf-deferredAccount'), findsNothing);
      Future<void> account(String key, List<String> codes) async {
        await tap(key);
        await _tap(t, find.text('Enter full account'));
        await t.enterText(_key('full-account'), codes.join('-'));
        await _settle(t);
        await _tap(t, find.text('OK'));
      }

      await account('pf-revenueAccount', _revenue);
      await tap('pf-save');
      final Data first = f.rules.single['rule'];
      expect(first['billing'], 'accept');
      expect(first['evidence'], 'accept');
      expect(first['formula'], 'units');
      expect(first['repeat'], 'unit');
      expect(first['revenue'], 'immediate');
      await tap('pf-section-1');
      await select('pf-billing', 'Contractual date');
      await fill('pf-periods', '٣');
      await fill('pf-fixed', '٢٥٠٫٥٠');
      await tap('pf-section-2');
      await tap('pf-revenue');
      expect(find.text('With the invoice'), findsNothing);
      await _tap(t, find.text('Defer until evidence').last);
      await select('pf-evidence', 'Contractual date');
      expect(
        find.textContaining('capped at the approved work'),
        findsOneWidget,
      );
      await tap('pf-section-3');
      await account('pf-deferredAccount', _deferred);
      await tap('pf-save');
      final Data next = f.rules.last['rule'];
      expect(next['billing'], 'period');
      expect(next['repeat'], 'period');
      expect(next['periods'], '3');
      expect(next['formula'], 'fixed');
      expect(next['fixed'], '25050');
      expect(next['evidence'], 'period');
      expect(first['billing'], 'accept');
    },
  );

  testWidgets(
    'Keyboard opens preview and Escape returns to the triggering button',
    (t) async {
      final f = _Fixture();
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        request: f.request,
        tab: 'proposals',
      );
      final button = _key('pf-preview');
      await t.ensureVisible(button);
      final inner = Focus.of(
        t.element(find.text('Preview amounts')),
        createDependency: false,
      );
      inner.requestFocus();
      await _settle(t);
      expect(inner.hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(t);
      expect(find.byType(Dialog), findsOneWidget);
      expect(inner.hasFocus, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(t);
      expect(inner.hasFocus, isTrue);
      expect(f.calls.map((r) => r['action']), ['pf_load', 'pf_preview']);
    },
  );

  testWidgets(
    'A manager can review recognition without executing, completing or posting it',
    (t) async {
      final f = _Fixture();
      f.invoice['state'] = 'draft';
      f.proposals.addAll([f.invoice, f.recognition]);
      f.links.add({
        'proposal_id': 'I',
        'number': 'INV',
        'journal_id': 1,
        'journal_status': 'draft',
      });
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        request: f.request,
        tab: 'proposals',
        admin: false,
      );
      expect(_prefix('pf-complete-'), findsNothing);
      expect(_prefix('pf-post-'), findsNothing);
      await _tap(t, _key('pf-review-R'));
      expect(_prefix('pf-execute-'), findsNothing);
      expect(find.textContaining('do not have permission'), findsOneWidget);
    },
  );

  testWidgets(
    'Opening invoice reconciliation requires a reference and includes only explicit choices',
    (t) async {
      final f = _Fixture();
      final opening = {
        'line_id': 'L',
        'required': true,
        'invoices': [
          for (final id in [10, 11])
            {
              'doc_id': id,
              'day': '2025-12-10',
              'number': 'OLD-$id',
              'amount': '350000',
              'recognized': '120000',
              'deferred': '230000',
              'remaining': '300000',
            },
        ],
      };
      await _mount(
        t,
        workspace: f.workspace,
        project: f.project,
        tab: 'rules',
        request: (action, body) async {
          final data = await f.request(action, body);
          if (action == 'pf_load') data['opening'] = [opening];
          return data;
        },
      );
      expect(find.text('OLD-10'), findsOneWidget);
      expect(t.widget<CheckboxListTile>(_key('pf-opening-10')).value, isFalse);
      await _tap(t, _key('pf-save'));
      expect(f.rules, isEmpty);
      expect(
        find.textContaining('Recheck pre-cutover invoices'),
        findsOneWidget,
      );
      await t.enterText(
        find.descendant(
          of: _key('pf-openingReview'),
          matching: find.byType(TextField),
        ),
        'MATCH-01',
      );
      await _tap(t, _key('pf-save'));
      expect(f.rules.single['rule']['openingDocs'], isEmpty);
      await _tap(t, _key('pf-opening-11'));
      await _tap(t, _key('pf-save'));
      expect(f.rules.last['rule']['openingDocs'], [11]);
      expect(f.rules.last['rule']['openingReview'], 'MATCH-01');
      expect(f.rules.first['rule']['openingDocs'], isEmpty);
      await _tap(t, find.text('Copy to editor').first);
      await _tap(t, _key('pf-section-0'));
      expect(t.widget<CheckboxListTile>(_key('pf-opening-11')).value, isFalse);
      opening['required'] = false;
      await _tap(t, find.text('Refresh'));
      expect(_key('pf-openingReview'), findsNothing);
    },
  );
}
