// Run explicitly with AGR_PROJECT_SANDBOX pointing at the local cluster directory.
// No Supabase key, external network or user database is used.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import '../test/projects_test.dart'
    show runProjectProgressFlow, launch, tap, enter;
import '../test/project_finance_test.dart' show runProjectFinanceFlow;
import '../test/ppm_test.dart' show budgetEntry;

void main() {
  testWidgets('Projects to posted AR and revenue on isolated PostgreSQL', (
    t,
  ) async {
    final sandbox = Platform.environment['AGR_PROJECT_SANDBOX']!;
    final bridge = File('supabase/tests/projects_bridge.cjs').absolute.path;
    dynamic command(List<String> args) {
      final p = Process.runSync(
        'node',
        [bridge, ...args],
        workingDirectory: sandbox,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (p.exitCode != 0) fail('${args.take(3)} ${p.stderr}');
      return jsonDecode(p.stdout);
    }

    final Data meta = command(['new']);
    debugPrint('Dev database ${meta["database"]}');
    Future<dynamic> rpc(String a, Data b) async => command([
      meta['database'],
      meta['company'],
      a,
      base64Encode(utf8.encode(jsonEncode(b))),
    ]);
    final output = Directory(
      Platform.environment['AGR_PROJECT_CAPTURES'] ?? '$sandbox/captures',
    )..createSync();
    await t.runAsync(() async {
      for (final entry in {
        bundledArabicFont:
            'assets/fonts/noto-sans-arabic-ui/NotoSansArabicUI.ttf',
        bundledLatinFont: 'assets/fonts/DMSans.ttf',
        'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
      }.entries) {
        final font = FontLoader(entry.key)
          ..addFont(rootBundle.load(entry.value));
        await font.load();
      }
    });
    Future<void> capture(String name) async {
      await t.pumpAndSettle();
      final root = RendererBinding.instance.renderViews.single;
      final layer = root.debugLayer! as OffsetLayer;
      await t.runAsync(() async {
        final im = await layer.toImage(Offset.zero & root.size);
        final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${output.path}/$name.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
        im.dispose();
      });
    }

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      // Only the original installation contract, customer and GL setup exist.
      // Record every new project's identifier from the real RPC response.
      await launch(
        t,
        {},
        request: (action, input) async {
          final result = await rpc(action, input);
          final dest = const {
            'project_create': 'project',
            'line_create': 'line',
            'node_create': 'node',
          }[action];
          if (dest != null) meta[dest] = result['id'];
          return result;
        },
      );
      Future<void> pick(String key, String value) async {
        await tap(t, 'project-field-$key');
        await tap(t, 'project-option-$value');
      }

      await tap(t, 'project-create');
      await enter(t, 'code', 'P1');
      await enter(t, 'name', 'Irrigation');
      await pick('unit', 'BU1');
      await pick('segment', '0001');
      await pick('manager_id', meta['admin']);
      await pick('accountant_id', meta['admin']);
      await enter(t, 'start_date', '2026-01-01');
      await enter(t, 'end_date', '2026-12-31');
      await enter(t, 'cutover', '2026-01-01');
      await capture('project-create');
      await tap(t, 'project-save');
      await tap(t, 'project-link');
      await pick('contract_id', meta['contract']);
      await pick('customer_id', meta['customer']);
      await pick('site', 'HQ');
      await enter(t, 'total', '100000');
      await tap(t, 'project-save');
      await tap(t, 'project-add-line-${meta['contract']}');
      await enter(t, 'code', 'L1');
      await enter(t, 'name', 'Installation');
      await enter(t, 'uom', 'device');
      await enter(t, 'quantity', '10');
      await enter(t, 'price', '10000');
      await enter(t, 'obligation', 'OB1');
      await capture('project-line');
      await tap(t, 'project-save');
      await tap(t, 'project-tab-work');
      await tap(t, 'project-add-node');
      await enter(t, 'name', 'Install');
      await pick('owner_id', meta['admin']);
      await enter(t, 'weight', '100');
      await pick('line_id', meta['line']);
      await pick('method', 'devices');
      await enter(t, 'target', '10');
      await tap(t, 'project-save');
      await tap(t, 'project-approve');
      await tap(t, 'project-save');
      final id = meta['project'], line = meta['line'], node = meta['node'];
      await runProjectProgressFlow(
        t,
        request: rpc,
        projectId: id,
        lineId: line,
        nodeId: node,
        accept: false,
        capture: capture,
      );
      final Data workspace = await rpc('load', {'project_id': id});
      await runProjectFinanceFlow(
        t,
        request: rpc,
        afterDraft: () async {
          final List ar = await rpc('ar_documents', {});
          final Data draft = ar.single;
          expect(draft['body']['number'], 'PF-TEST-INV-01');
          expect(draft['journal_id'], isNull);
          expect(
            draft['project_origin']['line_code'],
            workspace['lines'].single['code'],
          );
        },
        workspace: workspace,
        project: workspace['projects'].single,
        lineId: line,
        revenue: ['01', '01', '400000', '010', '0001', '00', '00'],
        deferred: ['01', '01', '210101', '010', '0001', '00', '00'],
        capture: capture,
        acceptFour: () async {
          await runProjectProgressFlow(
            t,
            request: rpc,
            projectId: id,
            lineId: line,
            nodeId: node,
            sign: false,
            execute: false,
            language: 'ar',
            capture: capture,
          );
        },
      );
      final Data fin = await rpc('pf_load', {
        'project_id': id,
        'period': '2026-01',
      });
      final Data row = fin['summary'].single;
      expect(row['posted_billing'], '10000000');
      expect(row['posted_revenue'], '4000000');
      expect(row['receivable'], '10000000');
      expect(row['deferred'], '6000000');
      expect(row['accepted_pct'], 40);
      expect(row['executed_pct'], 60);
      await launch(t, workspace, request: rpc);
      await tap(t, 'project-open-$id');
      await budgetEntry(t);
      final Data controls = await rpc('ppm_load', {'day': '2026-01-31'});
      expect(controls['funds'].single['available'], 7500000);
      expect(controls['portfolio'].single['recognized'], 4000000);
      await capture('ppm-budget');
      final scope = <String, dynamic>{'day': '2026-01-10', 'task': node};
      final expenses = ['01', '01', '500000', '010', '0001', '00', '00'];
      final accrual = ['01', '01', '210102', '010', '0001', '00', '00'];
      final lines = <Data>[
        for (final type in ['labor', 'transport', 'material', 'subcontract'])
          {
            ...scope,
            'kind': 'type',
            'type': type,
            'ref': 'Rule-$type',
            'uom': type == 'labor' ? 'hour' : 'unit',
            'category': 'Direct',
            'end': '2026-12-31',
            'expense': expenses,
            'offset': accrual,
            'offset_type': 'Liability',
            'chargeable': true,
            'billable': true,
          },
        {
          ...scope,
          'kind': 'rate',
          'type': 'labor',
          'resource': 'Tech',
          'rate': '100000',
          'overtime': '1.5',
          'ref': 'RATE',
        },
        {
          ...scope,
          'kind': 'burden',
          'type': 'labor',
          'component': 'Indirect',
          'percent': 25,
          'expense': expenses,
          'offset': accrual,
          'ref': 'OH',
        },
        {
          ...scope,
          'kind': 'labor',
          'ref': 'Time-01',
          'quantity': '10',
          'overtime': '4',
          'resource': 'Tech',
        },
        {
          ...scope,
          'kind': 'transport',
          'ref': 'Truck-01',
          'quantity': '1',
          'rate': '500000',
        },
        {
          ...scope,
          'kind': 'material',
          'ref': 'Issue-01',
          'quantity': '8',
          'rate': '100000',
          'inventory': 'Stock-001',
          'valuation': 'FIFO',
        },
        {
          ...scope,
          'kind': 'subcontract',
          'ref': 'External-01',
          'quantity': '1',
          'rate': '400000',
        },
        {
          ...scope,
          'kind': 'forecast',
          'ref': 'Remaining',
          'amount': '3800000',
          'revision': 0,
        },
        {
          ...scope,
          'kind': 'forecast',
          'ref': 'Expected',
          'amount': '10000000',
          'basis': 'sales',
          'revision': 0,
        },
      ];
      final payload = {'request_key': 'example-costs', 'rows': lines};
      final Data preview = await rpc('ppm_preview', payload);
      expect(
        (preview['rows'] as List).where((x) => x['error'] != null),
        isEmpty,
      );
      final posted = await rpc('ppm_apply', payload);
      expect(await rpc('ppm_apply', payload), posted);
      final Data snapshot = await rpc('ppm_load', {'day': '2026-01-31'});
      final Data performance = snapshot['portfolio'].single;
      expect(performance['actual'], 3200000);
      expect(performance['margin'], 20);
      expect(performance['eac'], 7000000);
      expect(snapshot['monthly'].single['profit'], 800000);
      await tap(t, 'ppm-refresh');
      await tap(t, 'ppm-tab-portfolio');
      await capture('ppm-portfolio');
      await tap(t, 'ppm-tab-costs');
      await capture('ppm-costs');
      File('${output.path}/field-import.json').writeAsStringSync(
        jsonEncode([
          {
            ...scope,
            'kind': 'transport',
            'ref': 'Truck-02',
            'quantity': '1',
            'rate': '12500',
          },
        ]),
      );
      File('${output.path}/example.json').writeAsStringSync(jsonEncode(meta));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
