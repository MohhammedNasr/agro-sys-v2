import 'dart:typed_data';
import 'package:agronova/core/cash_management.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/finance_implementation.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'finance_test.dart' show fixture;

void main() {
  test('Asset years preserve every existing monthly schedule', () {
    for (var n = 1; n <= 999; n++) {
      expect(assetLifeMonths(assetLifeYears(n)), '$n');
    }
    expect(assetLifeYears(120), '10');
    expect(assetLifeMonths('٥٫٥'), '66');
    expect(assetLifeMonths('  '), '');
    for (final invalid in ['0', '2.1', '84', '-1', 'NaN', '1e2']) {
      expect(assetLifeMonths(invalid), isNull);
    }
  });
  final body = <String, dynamic>{
    'number': 'Asset-3',
    'category': 'Pump',
    'book': 'Main',
    'unit': 'BU1',
    'units': '2',
    'description': 'Center pivot',
    'day': '2028-03-10',
    'location': 'F1',
    'residual': '0',
    'life': '60',
    'accumulated': '0',
    'months': 0,
    'origin': 'PO',
    'po': 'PO-9',
    'cost': '30050',
  };
  Data category(String code, String life) => {
    'kind': 'category',
    'code': code,
    'state': 'active',
    'body': {'book': 'Main', 'life': life, 'unit': 'BU1'},
  };
  final records = <Data>[
    {
      'id': 1,
      'kind': 'book',
      'state': 'active',
      'code': 'Main',
      'body': {'unit': 'BU1', 'life': '99', 'description': 'Corporate'},
    },
    category('Pump', '60'),
    category('Pivot', '120'),
    {
      'id': 2,
      'kind': 'asset',
      'code': 'PO/R1',
      'body': body,
      'state': 'new',
      'version': 1,
    },
    {
      'id': 3,
      'kind': 'bank',
      'code': 'B1',
      'body': {
        'unit': 'BU1',
        'description': 'Main bank',
        'account': ['01', '01', '100000', '010', '0000', '00', '00'],
      },
    },
    {
      'id': 5,
      'kind': 'statement',
      'code': 'S1',
      'body': {'bank': 'B1', 'closing': '-125', 'opening': '0'},
    },
    {
      'id': 4,
      'parent_id': 5,
      'kind': 'statement_line',
      'code': 'S1/1',
      'version': 1,
      'state': 'open',
      'body': {
        'bank': 'B1',
        'day': '2028-03-10',
        'ref': 'T1',
        'amount': '-125',
        'statement': 'S1',
      },
    },
  ];
  dynamic pageResponse(Data p, List<Data> records) {
    if (!p.containsKey('assetView')) return records;
    final view = p['assetView'];
    final books = records
        .where((r) => r['kind'] == 'book' && r['state'] == 'active')
        .toList();
    final book =
        books.where((r) => r['code'] == p['book']).firstOrNull?['code'] ??
        books.firstOrNull?['code'] ??
        '';
    final rows = records.where((r) {
      final Data b = r['body'];
      if (view != 'book' && b['book'] != book) return false;
      final included = switch (view) {
        'asset' || 'source' =>
          r['kind'] == 'asset' && ['new', 'hold', 'ready'].contains(r['state']),
        'inquiry' =>
          r['kind'] == 'asset' && ['posted', 'retired'].contains(r['state']),
        'book' => r['kind'] == 'book' || r['kind'] == 'book_draft',
        'category' || 'event' => r['kind'] == view,
        _ => r['kind'] == 'asset' && r['state'] == 'posted',
      };
      return included &&
          '${r['code']} ${b.values.join(' ')}'.toLowerCase().contains(
            p['search'].toString().toLowerCase(),
          );
    }).toList();
    if (view == 'asset' || view == 'source')
      rows.sort(
        (a, b) => (int.tryParse(a['body']['number'] ?? '') ?? 0).compareTo(
          int.tryParse(b['body']['number'] ?? '') ?? 0,
        ),
      );
    return {'rows': rows, 'book': book, 'books': books, 'next': null};
  }

  Future<void> launch(
    WidgetTester t, {
    double width = 1390,
    double scale = 1,
    List<Data>? items,
    Data? setup,
    Future<dynamic> Function(Data)? onList,
    List<Data>? periods,
    Future<dynamic> Function(String, Data)? onSave,
    bool admin = true,
  }) async {
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      appLanguage.value = 'ar';
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 920);
    await t.pumpWidget(
      ValueListenableBuilder(
        valueListenable: appLanguage,
        builder: (context, lang, _) => MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: agronovaTheme(reduceMotion: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: FinancePage(
              company: 'Test',
              employeeName: 'Employee',
              admin: admin,
              taskCounts: () async => {'additions': 1},
              request: (a, p) async => switch (a) {
                'op_list' =>
                  onList != null
                      ? await onList(p)
                      : pageResponse(p, items ?? records),
                'op_ledger' => <Data>[],
                'period_list' => periods ?? <Data>[],
                'load' => {'setup': setup ?? fixture, 'version': 1},
                _ => onSave == null ? throw StateError(a) : await onSave(a, p),
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Finder editorText(String value) => find.descendant(
    of: find.byKey(const ValueKey('asset-operation-editor')),
    matching: find.text(value),
  );
  Future<void> tap(WidgetTester t, String s) async {
    final modal = find.byKey(const ValueKey('asset-operation-editor'));
    final match = find.descendant(of: modal, matching: find.text(s));
    final f = modal.evaluate().isNotEmpty && ['Back', 'رجوع'].contains(s)
        ? find
              .descendant(of: modal, matching: find.byType(PopupCloseButton))
              .first
        : match.evaluate().isNotEmpty
        ? match.first
        : find.text(s).first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> openAdditions(WidgetTester t) async {
    await tap(t, bi('Assets', 'الأصول'));
    await tap(t, bi('Pending additions', 'إضافات معلقة'));
  }

  for (final admin in [true, false]) {
    testWidgets(
      'The shared register works before ledger setup and keeps inventory permissions admin=$admin',
      (t) async {
        appLanguage.value = admin ? 'ar' : 'en';
        addTearDown(() => appLanguage.value = 'ar');
        await t.binding.setSurfaceSize(const Size(1366, 768));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final paths = <String>[];
        final requests = <String>[];
        await t.pumpWidget(
          MaterialApp(
            theme: agronovaTheme(reduceMotion: true),
            locale: Locale(appLanguage.value),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: FinancePage(
                company: 'Test',
                admin: admin,
                webPath: '/',
                onNavigate: (uri) => paths.add(uri.path),
                warehouseCatalog: (action, data) async => fail(action),
                request: (action, data) async {
                  requests.add(action);
                  return {'setup': null, 'version': 1};
                },
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final assets = bi('Assets', 'الأصول');
        final register = bi('Asset register', 'سجل الأصول');
        final home = t.state<FinanceHomeState>(find.byType(FinancePage));
        expect(home.guideDirectory.where((r) => r.$2 == register), [
          (assets, register),
        ]);
        expect(find.text('FA'), findsNothing);
        await tap(t, bi('Inventory', 'المخزون'));
        expect(
          find.text(bi('Item register', 'سجل الأصناف')),
          admin ? findsOneWidget : findsNothing,
        );
        expect(find.text(register), findsNothing);
        await tap(t, assets);
        expect(find.text(register), findsOneWidget);
        expect(
          t
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, opLabel('repairs')),
              )
              .onPressed,
          isNull,
        );
        await tap(t, register);
        expect(paths, ['/assets']);
        await t.sendKeyEvent(LogicalKeyboardKey.slash);
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const ValueKey('app-search-input')),
          admin ? 'كُرسي' : 'laptop',
        );
        await t.pumpAndSettle();
        expect(find.widgetWithText(WorkspaceOption, register), findsOneWidget);
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        expect(paths, ['/assets', '/assets']);
        expect(requests, ['load']);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Switch language and open a PO-backed addition with locked cost',
    (t) async {
      await launch(t);
      await tap(t, 'English');
      expect(find.text('Things to Finish'), findsOneWidget);
      expect(find.text('Create manual journal'), findsOneWidget);
      await openAdditions(t);
      expect(find.text('Pending additions'), findsOneWidget);
      await tap(t, 'Center pivot');
      expect(editorText('Edit source line'), findsOneWidget);
      final field = t.widget<TextField>(
        find.widgetWithText(TextField, '300.50'),
      );
      expect(field.readOnly, isTrue);
      await tap(t, 'Cancel');
      await tap(t, 'Add assets in Excel');
      expect(find.text('Download Excel template'), findsOneWidget);
      expect(
        t.state<FinanceHomeState>(find.byType(FinancePage)).guidance.step,
        'Load the completed Excel template.',
      );
      await tap(t, 'Cancel');
      await tap(t, 'Back');
      await tap(t, 'العربية');
      expect(find.text('سجل الأصول'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Procurement and bank work areas expose only the selected workflow',
    (t) async {
      await launch(t);
      await tap(t, 'المشتريات');
      await tap(t, 'طلبات الشراء');
      await tap(t, 'إنشاء · طلبات الشراء');
      expect(find.text('نوع السطر'), findsOneWidget);
      await tap(t, 'إلغاء');
      await tap(t, 'رجوع');
      await tap(t, 'CM');
      await tap(t, 'كشوف البنك والمطابقة البنكية');
      expect(find.text('متابعة العمليات'), findsOneWidget);
      await tap(t, 'B1 · S1');
      expect(find.text('-1.25'), findsOneWidget);
      await tap(t, 'مطابقة');
      expect(find.text('سطر قيد مرحّل'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final named in [false, true]) {
    testWidgets(
      'Requisition preserves an optional supplier and pre-fills the PO · $named',
      (t) async {
        final items = [...records];
        Data? saved;
        await launch(
          t,
          items: items,
          onSave: (a, p) async {
            if (a == 'op_asset_items') {
              expect(
                p['book'],
                items.firstWhere((i) => i['kind'] == 'book')['code'],
              );
              return {
                'items': [
                  {'id': 73, 'code': 'P-73', 'name': 'Pump', 'uom': 'EA'},
                ],
              };
            }
            if (a == 'ap_suppliers')
              return [
                {
                  'profile': {
                    'code': '001',
                    'name': 'Nile Pumps',
                    'active': true,
                  },
                },
                {
                  'profile': {
                    'code': '002',
                    'name': 'Old Pumps',
                    'active': false,
                  },
                },
              ];
            expect(a, 'op_pr');
            saved = p['body'];
            items.add({
              'version': 1,
              'id': 10,
              'body': saved,
              'code': 'PR-001',
              'kind': 'pr',
              'state': 'open',
            });
            return {'id': 10};
          },
        );
        await tap(t, 'English');
        await tap(t, 'Procurement');
        await tap(t, 'Purchase requisitions');
        await tap(t, 'Create · Purchase requisitions');
        Future<void> enter(String label, String value) async {
          final f = find.byKey(ValueKey(label));
          await t.ensureVisible(f);
          await t.enterText(f, value);
          await t.pumpAndSettle();
        }

        await enter('Reference *', 'PR-001');
        await tap(t, 'Save and close');
        expect(saved, isNull);
        expect(find.textContaining('Select an active item'), findsWidgets);
        await tap(t, 'Select item *');
        await tap(t, 'P-73 · Pump · EA');
        expect(find.text('Pump'), findsOneWidget);
        await enter('Units *', '2');
        await enter('Unit price *', '1500.50');
        expect(find.textContaining('3,001.00'), findsOneWidget);
        if (named) {
          await tap(t, 'Find supplier');
          expect(find.textContaining('Old Pumps'), findsNothing);
          await tap(t, '001   Nile Pumps');
          expect(find.text('Nile Pumps'), findsOneWidget);
        } else {
          await enter('Supplier (optional)', '  ');
        }
        await tap(t, 'Save and close');
        expect(saved?.containsKey('supplier'), named);
        expect(saved?['assetItem'], 73);
        expect(saved?['sku'], 'P-73');
        if (named) expect(saved!['supplier'], 'Nile Pumps');
        expect(saved!['price'], '150050');
        await tap(t, 'Create order');
        expect(find.text('P-73 · Pump · EA'), findsOneWidget);
        final supplier = find.descendant(
          of: find.byKey(const ValueKey('Supplier *')),
          matching: find.byType(EditableText),
        );
        expect(
          t.widget<EditableText>(supplier).controller.text,
          named ? 'Nile Pumps' : '',
        );
        await enter('Supplier *', 'New supplier');
        expect(find.text('New supplier'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Large Arabic text on narrow asset and cash pages', (t) async {
    await launch(t, width: 360, scale: 2);
    await openAdditions(t);
    await tap(t, 'إضافة أصل يدوياً');
    await tap(t, 'رجوع');
    await tap(t, 'رجوع');
    await tap(t, 'CM');
    await tap(t, 'إنشاء البنوك');
    await tap(t, 'إنشاء بنك');
    await tap(t, 'رجوع');
    await tap(t, 'رجوع');
    await tap(t, 'كشوف البنك والمطابقة البنكية');
    await tap(t, 'المهام');
    await tap(t, 'الأرصدة النقدية');
    await tap(t, 'إظهار المرشحات');
    await tap(t, 'رجوع');
    await tap(t, 'المهام');
    await tap(t, 'حركات النقدية');
    await tap(t, 'إنشاء · حركات النقدية');
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'English module groups center compact rows with and without quick actions',
    (t) async {
      await launch(t, width: 1640);
      await tap(t, 'English');
      for (final module in ['GL', 'AR', 'AP', 'FA', 'CM']) {
        await tap(t, module == 'FA' ? 'Assets' : module);
        final buttons = find.byWidgetPredicate(
          (w) =>
              w is OutlinedButton &&
              w.key is ValueKey<(String, String)> &&
              (w.key! as ValueKey<(String, String)>).value.$1 == module,
        );
        expect(buttons, findsWidgets);
        final first = t.getRect(buttons.first), last = t.getRect(buttons.last);
        expect(first.width, lessThanOrEqualTo(184));
        expect(
          (first.left + last.right) / 2,
          closeTo(t.getCenter(find.byType(TabBar)).dx, 1),
          reason: module,
        );
        expect(
          t.getCenter(find.text('APPS')).dx,
          closeTo((first.left + last.right) / 2, 1),
        );
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Two CM icons keep bank setup separate from all operations', (
    t,
  ) async {
    await launch(t);
    await tap(t, 'English');
    await tap(t, 'CM');
    expect(find.text('QUICK ACTIONS'), findsNothing);
    expect(find.text('Bank Creation'), findsOneWidget);
    expect(find.text('Bank Statement and Reconciliation'), findsOneWidget);
    expect(find.text('Cash Balances'), findsNothing);
    expect(
      t.getCenter(find.byIcon(Icons.account_balance_outlined)).dy,
      t.getCenter(find.byIcon(Icons.rule_outlined)).dy,
    );
    await tap(t, 'Bank Statement and Reconciliation');
    expect(find.text('Bank Creation'), findsNothing);
    expect(find.text('Create bank'), findsNothing);
    await tap(t, 'Tasks');
    await tap(t, 'Cash Balances');
    expect(find.text('-1.25'), findsWidgets);
    await tap(t, 'Make a payment');
    expect(find.text('Withdrawal'), findsWidgets);
    await tap(t, 'Cancel');
    await tap(t, 'Tasks');
    await tap(t, 'Bank Statement and Reconciliation');
    expect(find.text('Process Monitor'), findsOneWidget);
    expect(find.text('B1 · S1'), findsNWidgets(2));
    await tap(t, 'Complete');
    expect(find.text('B1 · S1'), findsOneWidget);
    await tap(t, 'Tasks');
    await tap(t, 'Import from Excel');
    expect(find.text('Download Excel template'), findsOneWidget);
    await tap(t, 'Cancel');
    await tap(t, 'Tasks');
    await tap(t, 'Create bank statement');
    expect(find.text('Add line'), findsOneWidget);
    await tap(t, 'Cancel');
    await tap(t, 'Back');
    await tap(t, 'Bank Creation');
    expect(find.text('Bank Statement and Reconciliation'), findsNothing);
    expect(find.text('Cash Balances'), findsNothing);
    expect(find.text('Create bank statement'), findsNothing);
    expect(find.text('Accounting periods'), findsNothing);
    expect(find.text('Assign branch'), findsOneWidget);
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Create bank account'),
          )
          .onPressed,
      isNull,
    );
    expect(t.takeException(), isNull);
  });
  Future<void> enter(WidgetTester t, String label, String value) async {
    final input = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await t.ensureVisible(input);
    await t.enterText(input, value);
    await t.pumpAndSettle();
  }

  Future<void> selectCategory(
    WidgetTester t,
    String code, {
    bool arabic = false,
  }) async {
    final picker = find.ancestor(
      of: find.text(arabic ? 'الفئة *' : 'Category *'),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await t.ensureVisible(picker);
    await t.pumpAndSettle();
    await t.tap(picker);
    await t.pumpAndSettle();
    await tap(t, code);
  }

  testWidgets(
    'Category life fills, resets, and overrides only this new asset',
    (t) async {
      final saves = <Data>[];
      await launch(
        t,
        onSave: (action, data) async {
          expect(action, 'op_add');
          saves.add(data['body']);
          return {};
        },
      );
      await tap(t, 'English');
      await openAdditions(t);
      await tap(t, 'Add asset');
      String life() => t
          .widget<TextField>(
            find.byWidgetPredicate(
              (w) =>
                  w is TextField &&
                  w.decoration?.labelText == 'Life in years *',
            ),
          )
          .controller!
          .text;
      expect(life(), isEmpty);
      await selectCategory(t, 'Pump');
      expect(life(), '5');
      await enter(t, 'Life in years *', '3.5');
      await tap(t, 'Use category life');
      expect(life(), '5');
      await selectCategory(t, 'Pivot');
      expect(life(), '10');
      expect(find.text('Assigned on save'), findsOneWidget);
      await enter(t, 'Serial number', 'P-12');
      await enter(t, 'Description *', 'Pivot system');
      await enter(t, 'Location *', 'Site A');
      await enter(t, 'Cost *', '120000');
      await enter(t, 'Life in years *', '1000');
      await tap(t, 'Save and close');
      expect(find.textContaining('Enter years'), findsOneWidget);
      expect(saves, isEmpty);
      await enter(t, 'Life in years *', '٦');
      await tap(t, 'Save and close');
      expect(saves.single['life'], '72');
      expect(saves.single['serial'], 'P-12');
      expect(saves.single['number'], isNull);
      expect(saves.single['category'], 'Pivot');
      await tap(t, 'Add asset');
      await selectCategory(t, 'Pivot');
      expect(life(), '10');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Arabic source line retains its own life on a narrow screen', (
    t,
  ) async {
    await launch(
      t,
      width: 360,
      scale: 2,
      items: [
        records.first,
        category('Pump', '36'),
        ...records.where((r) => r['kind'] == 'asset'),
      ],
    );
    await openAdditions(t);
    await tap(t, 'Center pivot');
    expect(editorText('5'), findsOneWidget);
    await tap(t, 'استعادة عمر الفئة');
    expect(find.text('5'), findsNothing);
    expect(find.text('3'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'An unmapped warehouse hold can be edited without reclassification',
    (t) async {
      Data? saved;
      await launch(
        t,
        items: [
          records.first,
          category('Pump', '60'),
          {
            'id': 83,
            'code': 'WH-83',
            'version': 1,
            'state': 'hold',
            'kind': 'asset',
            'body': <String, dynamic>{
              'book': 'Main',
              'origin': 'Warehouse',
              'day': '',
              'category': 'Office supplies',
              'units': '6',
              'description': 'Baskets',
              'number': 'FA-83',
              'cost': '',
              'life': '',
              'residual': '',
              'location': 'Office',
            },
          },
        ],
        onSave: (a, p) async {
          expect(a, 'op_prepare');
          saved = p['body'];
          return {'id': 83, 'version': 2};
        },
      );
      await tap(t, 'English');
      await openAdditions(t);
      expect(find.text('Migrate draft'), findsNothing);
      await tap(t, 'Edit draft');
      expect(find.textContaining('On hold.'), findsOneWidget);
      await enter(t, 'Location *', 'Dokki');
      await tap(t, 'Save draft');
      expect(saved?['category'], 'Office supplies');
      expect(saved?['queue'], 'hold');
      expect(saved?['location'], 'Dokki');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'A linked warehouse draft keeps physical fields read-only in accounting',
    (t) async {
      await launch(
        t,
        items: [
          ...records.take(3),
          {
            ...records[3],
            'catalogId': 10,
            'body': {...body, 'origin': 'Warehouse', 'serial': 'WH-10'}
              ..remove('po'),
          },
        ],
      );
      await tap(t, 'English');
      await openAdditions(t);
      await tap(t, 'Edit draft');
      bool locked(String label) => t
          .widget<TextField>(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.labelText == label,
            ),
          )
          .readOnly;
      for (final label in [
        'Description *',
        'Location *',
        'Employee',
        'Serial number',
      ]) {
        expect(locked(label), isTrue, reason: label);
      }
      for (final label in ['Cost *', 'Invoice number']) {
        expect(locked(label), isFalse, reason: label);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Assets sort numerically and remain searchable by serial', (
    t,
  ) async {
    await launch(
      t,
      items: [
        ...records.take(3),
        for (final n in [10, 2, 1])
          {
            ...records[3],
            'id': 100 + n,
            'code': 'WH-$n',
            'body': {...body, 'number': '$n', 'serial': 'FA-TEST-$n'},
          },
      ],
    );
    await tap(t, 'English');
    await openAdditions(t);
    double y(int n) => t.getTopLeft(find.text('FA-TEST-$n')).dy;
    expect(y(1), lessThan(y(2)));
    expect(y(2), lessThan(y(10)));
    await enter(t, 'Search all fields', 'fa-test-2');
    expect(find.text('FA-TEST-2'), findsOneWidget);
    expect(find.text('FA-TEST-10'), findsNothing);
  });

  testWidgets('Asset page cursors, search reset and editor preserve context', (
    t,
  ) async {
    appLanguage.value = 'en';
    final calls = <Data>[];
    final cursor = {
      'id': '20',
      'view': 'asset',
      'book': 'Main',
      'number': '20',
    };
    await launch(
      t,
      onList: (p) async {
        calls.add(p);
        if (p['assetMetadata'] != null) return [records[1]];
        expect(p['assetView'], 'asset');
        expect(p['limit'], 20);
        final filtered = p['search'] != '';
        final first = p['cursor'] == null && !filtered;
        return {
          'books': [records.first],
          'book': 'Main',
          'next': first ? cursor : null,
          'rows': [
            for (final i in first ? List.generate(20, (i) => i + 1) : [21])
              <String, dynamic>{
                ...records[3],
                'id': i,
                'body': {...body, 'number': '$i', 'description': 'Pump $i'},
              },
          ],
        };
      },
    );
    await openAdditions(t);
    expect(calls, hasLength(1));
    expect(find.text('Pump 21'), findsNothing);
    expect(find.byType(DataTable), findsNothing);
    await t.tap(find.byIcon(Icons.arrow_forward_rounded));
    await t.pumpAndSettle();
    expect(calls.last['cursor'], cursor);
    expect(find.text('Pump 21'), findsOneWidget);
    await tap(t, 'Pump 21');
    expect(calls.last, {'assetMetadata': 'Main'});
    expect(
      find.byKey(const ValueKey('asset-operation-editor')),
      findsOneWidget,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('asset-operation-editor')), findsNothing);
    expect(find.text('Pump 21'), findsOneWidget);
    expect(calls, hasLength(3));
    await enter(t, 'Search all fields', 'Pump 21');
    expect(calls.last.containsKey('cursor'), isFalse);
    expect(calls.last['search'], 'Pump 21');
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
    await t.tap(find.byKey(const ValueKey('open-asset-21')));
    await t.pumpAndSettle();
    await tap(t, 'Cancel');
    expect(find.widgetWithText(TextField, 'Pump 21'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Depreciation confirmation stays above the nested workspace', (
    t,
  ) async {
    appLanguage.value = 'ar';
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final writes = <Data>[];
    await t.pumpWidget(
      MaterialApp(
        theme: agronovaTheme(reduceMotion: true),
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        // The shell puts each workspace in its own Navigator.
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: FinancePage(
                company: 'Test',
                admin: true,
                webPath: '/finance/asset-depreciation',
                warehouseCatalog: (action, _) async => fail(action),
                onNavigate: (uri) => fail('Unexpected route: $uri'),
                request: (action, data) async {
                  switch (action) {
                    case 'load':
                      return {'setup': fixture, 'version': 1};
                    case 'period_list':
                      return <Data>[];
                    case 'op_list':
                      return pageResponse(data, [
                        records.first,
                        {...records[3], 'state': 'posted'},
                      ]);
                    case 'op_event':
                      writes.add(data);
                      return {};
                    default:
                      fail(action);
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final action = find.widgetWithText(OutlinedButton, opLabel('depreciation'));
    await t.ensureVisible(action);
    await t.tap(action);
    await t.pumpAndSettle();
    await tap(t, opLabel('final'));
    expect(find.text('تأكيد').hitTestable(), findsOneWidget);
    await t.tap(find.text('إلغاء').hitTestable());
    await t.pumpAndSettle();
    expect(writes, isEmpty);
    expect(editorText('2028-03-31'), findsOneWidget);
    await tap(t, opLabel('final'));
    await tap(t, 'تأكيد');
    expect(writes.single['body']['action'], 'depreciation');
    expect(find.byKey(const ValueKey('asset-operation-editor')), findsNothing);
    expect(find.text('Center pivot'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Posted asset journal loads just one journal in a popup', (
    t,
  ) async {
    appLanguage.value = 'en';
    final calls = <Data>[];
    await launch(
      t,
      onList: (p) async {
        calls.add(p);
        if (p.containsKey('assetJournal'))
          return <String, dynamic>{
            'id': 23,
            'status': 'final',
            'version': 1,
            'document': {'day': '2026-04-11', 'ref': 'GL-01', 'lines': []},
          };
        return {
          'books': [records.first],
          'book': 'Main',
          'next': null,
          'rows': p['assetView'] == 'inquiry'
              ? <Data>[
                  {
                    ...records[3],
                    'state': 'posted',
                    'journal_status': 'final',
                    'journal_id': 23,
                  },
                ]
              : <Data>[],
        };
      },
    );
    await openAdditions(t);
    await tap(t, 'Tasks');
    await tap(t, 'Capitalized assets');
    await tap(t, '#23 · Posted');
    expect(calls.last, {'assetJournal': 23});
    expect(find.text('GL-01'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('GL-01'), findsNothing);
    expect(find.text('Center pivot'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Warehouse drafts retain empty amounts and migrate in place', (
    t,
  ) async {
    final draft = <String, dynamic>{
      'id': 62,
      'version': 3,
      'code': 'WH-62',
      'kind': 'asset',
      'state': 'new',
      'body': {
        ...body,
        'number': '1',
        'serial': 'CH-001',
        'origin': 'Warehouse',
        'description': 'Office chairs',
        'cost': '',
        'residual': '',
        'life': '',
        'day': '',
      }..remove('po'),
    };
    final calls = <String>[];
    await launch(
      t,
      items: [
        {
          ...records.first,
          'body': <String, dynamic>{
            ...records.first['body'],
            'startDate': '2026-01-01',
          },
        },
        category('Pump', '60'),
        draft,
      ],
      onSave: (a, p) async {
        calls.add(a);
        if (a == 'op_prepare') {
          expect(p['body']['queue'], 'new');
          expect(p['body']['cost'], '');
          expect(p['body']['residual'], '');
          expect(p['body']['life'], '');
          expect(p['body']['location'], 'Office');
          expect(p['id'], 62);
          expect(p['version'], 3);
          return {'id': 62, 'version': 4};
        }
        expect(a, 'op_migration_preview');
        expect(p['body']['cutover'], '2026-01-01');
        expect(p['rows'][0]['draftId'], 62);
        expect(p['rows'][0]['number'], '1');
        expect(p['rows'][0]['serial'], 'CH-001');
        expect(p['rows'][0]['draftVersion'], 3);
        expect(p['rows'][0]['units'], '2');
        expect(p['rows'][0]['cost'], '1000000');
        throw const PostgrestException(message: 'fa_warehouse_changed');
      },
    );
    await tap(t, 'English');
    await openAdditions(t);
    expect(find.text('Serial number'), findsOneWidget);
    expect(find.text('CH-001'), findsOneWidget);
    await tap(t, 'Edit draft');
    expect(
      t.widget<TextField>(find.widgetWithText(TextField, '1')).readOnly,
      isTrue,
    );
    expect(
      t.widget<TextField>(find.widgetWithText(TextField, 'CH-001')).readOnly,
      isTrue,
    );
    await enter(t, 'Location *', 'Office');
    await tap(t, 'Save draft');
    expect(calls, ['op_prepare']);
    await tap(t, 'Migrate draft');
    await enter(t, 'Cost *', '10000');
    await enter(t, 'Residual value', '0');
    await enter(t, 'Life in years *', '5');
    await enter(t, 'In service · YYYY-MM-DD', '2024-01-01');
    await enter(t, 'Original Depreciation Start Date *', '2024-02-01');
    await tap(t, 'Preview depreciation');
    expect(calls, ['op_prepare', 'op_migration_preview']);
    expect(find.textContaining('Refresh the warehouse draft'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Migration previews the original month, requires review and never posts',
    (t) async {
      final calls = <String>[];
      final example = <String, dynamic>{
        ...body,
        'number': 'PV-001',
        'origin': 'Migration',
        'cost': '12000000',
        'migrationCost': '12000000',
        'day': '2023-12-10',
        'depreciationStart': '2024-01-15',
        'cutover': '2026-01-01',
        'accumulated': '4800000',
        'months': 24,
        'expense': ['01', '01', '500000', '010', '0000', '00', '00'],
        'reserve': ['01', '01', '100003', '010', '0000', '00', '00'],
      };
      final months = <Data>[
        for (var i = 0; i < 24; i++)
          {
            'day': DateTime.utc(
              2024,
              i + 2,
              0,
            ).toIso8601String().substring(0, 10),
            'amount': '200000',
            'accumulated': '${(i + 1) * 200000}',
            'nbv': '${12000000 - (i + 1) * 200000}',
            'ytd': '${(i % 12 + 1) * 200000}',
            'status': i == 0 ? 'eligible' : 'closed',
          },
      ];
      final items = [records.first, category('Pump', '60')];
      await launch(
        t,
        items: items,
        onSave: (action, p) async {
          calls.add(action);
          if (action == 'op_migration_history')
            return [
              {...months.first, 'status': 'draft', 'journal': 45},
              ...months.skip(1),
            ];
          expect(p['body'], {
            'book': 'Main',
            'cutover': '2026-01-01',
            'drafts': true,
          });
          final row = p['rows'][0];
          expect(row['day'], '2023-12-10');
          expect(row['depreciationStart'], '2024-01-15');
          expect(row['cost'], '12000000');
          expect(row['life'], '60');
          expect(row.containsKey('accumulated'), isFalse);
          if (action == 'op_migration_preview')
            return {
              'review': [
                {'asset': example, 'schedule': months},
              ],
              'months': 24,
              'drafts': 1,
              'token': 'checked',
            };
          expect(p['token'], 'checked');
          items.add({
            'id': 55,
            'kind': 'asset',
            'code': 'A',
            'body': example,
            'state': 'posted',
            'version': 1,
          });
          return {'count': 1, 'months': 24, 'drafts': 1};
        },
      );
      await tap(t, 'English');
      await openAdditions(t);
      await tap(t, 'Asset migration');
      await enter(t, 'First live month · YYYY-MM-01 *', '2026-01-01');
      await tap(t, 'Prepare monthly GL drafts for missing balances');
      await enter(t, 'Asset number *', 'PV-001');
      await enter(t, 'Description *', 'Center pivot');
      await enter(t, 'Cost *', '120000');
      await enter(t, 'In service · YYYY-MM-DD', '2023-12-10');
      await enter(t, 'Original Depreciation Start Date *', '2024-01-15');
      await selectCategory(t, 'Pump');
      await enter(t, 'Location *', 'F1');
      await tap(t, 'Preview depreciation');
      expect(find.text('2024-02-29'), findsOneWidget);
      expect(find.text('Draft on import'), findsOneWidget);
      await tap(t, 'Next');
      expect(find.text('2025-12-31'), findsOneWidget);
      await tap(t, 'Back');
      expect(find.text('PV-001'), findsOneWidget);
      await tap(t, 'Preview depreciation');
      expect(calls, ['op_migration_preview', 'op_migration_preview']);
      await tap(t, 'Review and import');
      expect(calls.length, 2);
      await tap(t, 'Approve and import');
      expect(calls.last, 'op_migrate');
      await tap(t, 'Historical depreciation');
      expect(find.text('#45 · Draft'), findsOneWidget);
      expect(calls.last, 'op_migration_history');
      await tap(t, 'Back');
      await tap(t, 'Tasks');
      await tap(t, 'Depreciation');
      final action = find.widgetWithText(OutlinedButton, 'Depreciation').last;
      await t.ensureVisible(action);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(find.text('2026-01-31'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Older database permits a forecast but never implies a draft is eligible',
    (t) async {
      await launch(
        t,
        onSave: (action, p) async {
          expect(action, 'op_migration_preview');
          throw const PostgrestException(message: 'unknown_action');
        },
      );
      await tap(t, 'English');
      await openAdditions(t);
      await tap(t, 'Asset migration');
      await enter(t, 'First live month · YYYY-MM-01 *', '2026-01-01');
      await enter(t, 'Cost *', '120000');
      await enter(t, 'In service · YYYY-MM-DD', '2023-12-10');
      await enter(t, 'Original Depreciation Start Date *', '2024-01-15');
      await selectCategory(t, 'Pump');
      await tap(t, 'Preview depreciation');
      expect(find.text('2024-02-29'), findsOneWidget);
      expect(find.text('Preview only'), findsNWidgets(12));
      expect(find.text('Review and import'), findsNothing);
      expect(find.text('Draft on import'), findsNothing);
      expect(find.text('48000.00'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Arabic migration on narrow screens', (t) async {
    await launch(t, width: 360, scale: 2);
    await openAdditions(t);
    await tap(t, 'ترحيل الأصول السابقة');
    expect(find.text('تاريخ بدء الإهلاك الأصلي *'), findsOneWidget);
    await tap(t, 'ترحيل الأصول السابقة بملف Excel');
    expect(find.text('تنزيل قالب Excel'), findsOneWidget);
    await tap(t, 'رجوع');
    expect(t.takeException(), isNull);
  });
  testWidgets('Managers cannot start a migration', (t) async {
    await launch(t, admin: false);
    await tap(t, 'English');
    await openAdditions(t);
    expect(find.text('Asset migration'), findsNothing);
  });
  testWidgets('FA draft saves without posting defaults and reopens in Arabic', (
    t,
  ) async {
    final saves = <Data>[], books = <Data>[];
    await launch(
      t,
      width: 360,
      scale: 2,
      items: books,
      periods: [
        {'module': 'FA', 'month': '2026-01'},
      ],
      onSave: (action, data) async {
        saves.add({'action': action, ...data});
        final Data body = data['body'];
        final row = <String, dynamic>{
          'id': 8,
          'version': saves.length,
          'kind': 'book_draft',
          'state': 'draft',
          'code': body['code'],
          'body': body,
        };
        books
          ..clear()
          ..add(row);
        return row;
      },
    );
    await tap(t, 'الأصول');
    await tap(t, 'عرض المزيد');
    await tap(t, 'الدفاتر المؤسسية');
    await tap(t, 'إنشاء · الدفاتر المؤسسية');
    expect(editorText('Test GL'), findsOneWidget);
    expect(editorText('2026-01'), findsOneWidget);
    final codeField = find.descendant(
      of: find.byKey(const ValueKey('book-code')),
      matching: find.byType(EditableText),
    );
    expect(t.widget<EditableText>(codeField).focusNode.hasFocus, true);
    await enter(t, 'رمز الدفتر *', 'AgroNova Book');
    await enter(t, 'تاريخ البدء *', '٢٠٢٦-٠٢-٢٩');
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'حفظ المسودة'),
          )
          .onPressed,
      isNull,
    );
    await enter(t, 'تاريخ البدء *', '٢٠٢٦-٠١-٠١');
    await enter(t, 'أقل تكلفة (EGP)', '١٢٫٣٤');
    await enter(t, 'أقل عدد وحدات', '٢');
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'تفعيل الدفتر'),
          )
          .onPressed,
      isNull,
    );
    await tap(t, 'حفظ المسودة');
    expect(saves.single['action'], 'op_book_draft');
    expect(saves.single['body'], {
      'code': 'AgroNova Book',
      'unit': 'BU1',
      'description': '',
      'bookType': 'corporate',
      'startDate': '2026-01-01',
      'minCost': '1234',
      'minUnits': '2',
      'ledger': fixture['ledger'],
    });
    expect(find.text('مسودة'), findsWidgets);
    await tap(t, 'تعديل المسودة');
    expect(t.widget<EditableText>(codeField).focusNode.hasFocus, false);
    expect(t.widget<EditableText>(codeField).controller.text, 'AgroNova Book');
    expect(find.text('12.34'), findsOneWidget);
    await enter(t, 'الوصف', 'دفتر الأصول');
    expect(
      find.textContaining('للتفعيل، أكمل تكلفة الأصل، تسوية الأصول'),
      findsOneWidget,
    );
    await tap(t, 'حفظ المسودة');
    expect(saves.last['id'], 8);
    expect(saves.last['version'], 1);
    expect(saves.last['body']['description'], 'دفتر الأصول');
    await tap(t, 'رجوع');
    await tap(t, 'إضافات معلقة');
    expect(find.text('عرض مسودات الدفاتر'), findsOneWidget);
    expect(find.text('إضافة أصل يدوياً'), findsNothing);
    expect(t.takeException(), isNull);
  });

  List<String> account(String code) => [
    '01',
    '01',
    code,
    '010',
    '0000',
    '00',
    '00',
  ];
  final enrichedSetup = <String, dynamic>{
    ...fixture,
    'values': {
      ...fixture['values'],
      '2': {
        ...fixture['values']['2'],
        '101000': ['Asset cost', 'Asset'],
        '102000': ['Clearing', 'Asset'],
        '103000': ['Reserve', 'Asset'],
        '501000': ['Depreciation', 'Expense'],
      },
    },
  };
  Data pumpCategory() => {
    'id': 22,
    'version': 3,
    'kind': 'category',
    'state': 'active',
    'code': 'P-01',
    'body': {
      'book': 'Main',
      'unit': 'BU1',
      'life': '60',
      'description': 'Pumps',
      'costAccount': account('101000'),
      'clearing': account('102000'),
      'reserve': account('103000'),
      'expense': account('501000'),
    },
  };

  testWidgets(
    'Asset category edit loads defaults and submits the selected version',
    (t) async {
      final saves = <Data>[], items = [records.first, pumpCategory()];
      await launch(
        t,
        items: items,
        setup: enrichedSetup,
        onSave: (action, data) async {
          saves.add({'action': action, ...data});
          if (saves.length == 1) {
            throw const PostgrestException(message: 'stale');
          }
          items[1] = {
            ...items[1],
            'version': 5,
            'body': <String, dynamic>{...items[1]['body'], ...data['body']},
          };
          return {'id': 22, 'version': 5};
        },
      );
      await tap(t, 'English');
      await openAdditions(t);
      await tap(t, 'Tasks');
      await tap(t, 'Asset categories');
      await enter(t, 'Search all fields', 'P-01');
      await tap(t, 'Edit');
      expect(find.text('Edit asset category'), findsOneWidget);
      expect(find.text('Category code *'), findsNothing);
      expect(editorText('P-01'), findsOneWidget);
      expect(editorText('5'), findsOneWidget);
      expect(
        t
            .widget<EditableText>(
              find.descendant(
                of: find.widgetWithText(TextField, 'Pumps'),
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      for (final code in ['101000', '102000', '103000', '501000']) {
        expect(find.text(account(code).join('-')), findsOneWidget);
      }
      await enter(t, 'Default life (years) *', '0');
      await tap(t, 'Save and close');
      expect(find.textContaining('Enter years'), findsOneWidget);
      await enter(t, 'Default life (years) *', '٤');
      await enter(t, 'Description *', '  ');
      await tap(t, 'Save and close');
      expect(
        find.textContaining('Enter a category description'),
        findsOneWidget,
      );
      expect(saves, isEmpty);
      await enter(t, 'Description *', 'Irrigation pumps');
      await tap(t, 'Save and close');
      expect(find.textContaining('This category has changed'), findsOneWidget);
      expect(saves.single['version'], 3);
      await tap(t, 'Cancel');
      expect(find.text('Pumps'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'P-01'), findsOneWidget);
      expect(
        t
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Edit'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      items[1]['version'] = 4;
      await tap(t, 'Refresh');
      await enter(t, 'Search all fields', 'Pumps');
      await tap(t, 'Edit');
      await enter(t, 'Description *', 'Irrigation equipment');
      await enter(t, 'Default life (years) *', '٤');
      await tap(t, 'Save and close');
      expect(saves.last, {
        'action': 'op_category',
        'id': 22,
        'version': 4,
        'body': {
          'code': 'P-01',
          'description': 'Irrigation equipment',
          'life': '48',
          'book': 'Main',
          'costAccount': account('101000'),
          'clearing': account('102000'),
          'reserve': account('103000'),
          'expense': account('501000'),
        },
      });
      expect(find.text('Irrigation equipment'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'P-01'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.textContaining('Category updated'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final admin in [true, false]) {
    testWidgets('Arabic asset category editing at phone width, admin=$admin', (
      t,
    ) async {
      final requests = <String>[];
      await launch(
        t,
        items: [records.first, pumpCategory()],
        admin: admin,
        setup: enrichedSetup,
        width: 380,
        scale: 2,
        onSave: (action, data) async {
          requests.add(action);
          return {};
        },
      );
      await openAdditions(t);
      await tap(t, 'المهام');
      await tap(t, 'فئات الأصول');
      expect(find.text('تعديل'), admin ? findsOneWidget : findsNothing);
      if (admin) {
        await tap(t, 'تعديل');
        expect(find.text('تعديل فئة الأصول'), findsOneWidget);
        await enter(t, 'الوصف *', 'مضخات');
        await tap(t, 'رجوع');
        expect(find.text('Pumps'), findsOneWidget);
      }
      expect(requests, isEmpty);
      expect(t.takeException(), isNull);
    });
  }

  final bookDraft = <String, dynamic>{
    'id': 18,
    'version': 4,
    'kind': 'book_draft',
    'state': 'draft',
    'code': 'Draft-A',
    'body': {
      'unit': 'BU1',
      'description': 'Book A',
      'ledger': fixture['ledger'],
      'startDate': '2026-01-01',
      'costAccount': account('101000'),
      'clearing': account('102000'),
      'expense': account('501000'),
      'minCost': '100000',
      'minUnits': '2',
    },
  };
  testWidgets(
    'FA activation requires valid distinct accounts and explicit confirmation',
    (t) async {
      final saves = <Data>[], items = [bookDraft, records.first];
      await launch(
        t,
        items: items,
        setup: enrichedSetup,
        onSave: (action, data) async {
          saves.add({'action': action, ...data});
          items[0] = {
            ...bookDraft,
            'kind': 'book',
            'state': 'active',
            'version': 5,
            'body': data['body'],
          };
          return items.first;
        },
      );
      await tap(t, 'English');
      await tap(t, 'Assets');
      await tap(t, 'Show more');
      await tap(t, 'Corporate books');
      await tap(t, 'Edit draft');
      await enter(t, 'Book code *', 'MAIN');
      expect(
        find.text('A book or draft already uses this code.'),
        findsOneWidget,
      );
      await enter(t, 'Book code *', 'Draft-A');
      expect(find.text('Life in years'), findsNothing);
      for (final code in ['102000', '103000']) {
        await tap(t, 'Accumulated depreciation');
        await tap(t, 'Enter full account');
        await enter(t, 'Full account code', account(code).join('-'));
        await tap(t, 'OK');
        if (code == '102000') {
          expect(find.text('Choose distinct accounts.'), findsOneWidget);
          expect(
            t
                .widget<OutlinedButton>(
                  find.widgetWithText(OutlinedButton, 'Activate book'),
                )
                .onPressed,
            isNull,
          );
        }
      }
      await tap(t, 'Activate book');
      expect(saves, isEmpty);
      await tap(t, 'Confirm');
      expect(saves.single['action'], 'op_book_activate');
      expect(saves.single['version'], 4);
      expect(saves.single['id'], 18);
      expect(saves.single['body'].containsKey('life'), isFalse);
      expect(saves.single['body']['reserve'], account('103000'));
      expect(find.text('Book activated'), findsOneWidget);
      expect(find.text('Edit draft'), findsNothing);
      await tap(t, 'Tasks');
      await tap(t, 'Pending additions');
      expect(find.text('Draft-A · Book A'), findsOneWidget);
      expect(find.text('Add asset'), findsWidgets);
      await tap(t, 'Add asset');
      await tap(t, 'Create asset category');
      expect(find.text('Default life (years) *'), findsOneWidget);
      expect(find.text('Draft-A'), findsWidgets);
      expect(find.text(account('103000').join('-')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'FA managers can see drafts but cannot edit or transact with them',
    (t) async {
      await launch(t, items: [bookDraft], admin: false);
      await tap(t, 'English');
      await tap(t, 'Assets');
      await tap(t, 'Show more');
      await tap(t, 'Corporate books');
      expect(find.text('Draft-A'), findsOneWidget);
      expect(find.text('Edit draft'), findsNothing);
      expect(find.text('Create · Corporate books'), findsNothing);
      await tap(t, 'Tasks');
      expect(find.text('What-if analysis'), findsOneWidget);
      await tap(t, 'Purchase requisitions');
      await tap(t, 'Create · Purchase requisitions');
      expect(find.text('Corporate book'), findsNothing);
      expect(find.text('Asset'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'GL monthly rates validate, preserve precision and show prior versions',
    (t) async {
      final saved = <Data>[];
      final calls = <Data>[];
      await launch(
        t,
        onSave: (action, p) async {
          calls.add({'action': action, ...p});
          if (action == 'fx_save') {
            saved.insert(0, {
              ...p,
              'created_at': '2026-12-17T09:00:00Z',
              'version': p['version'] + 1,
            });
          }
          return saved.where((r) => r['month'] == p['month']).toList();
        },
      );
      await tap(t, 'English');
      await tap(t, 'Show more');
      await tap(t, 'Exchange Rates');
      await enter(t, 'Year', '٢٠٣١');
      expect(calls.last['month'], startsWith('2031-'));
      final period = calls.last['month'];
      await tap(t, 'Add rate');
      await enter(t, 'Foreign currency', 'EGP');
      await enter(t, 'Exchange rate in EGP', '0');
      await tap(t, 'Save rate');
      expect(saved, isEmpty);
      await enter(t, 'Foreign currency', 'usd');
      await enter(t, 'Exchange rate in EGP', '٥٠٫١٢٣٤٥٦٧٨٩٠١٢');
      expect(find.text('1 USD = 50.123456789012 EGP'), findsOneWidget);
      await tap(t, 'Save rate');
      expect(saved.single['month'], period);
      expect(saved.single['base'], 'EGP');
      expect(saved.single['rate'], '50.123456789012');
      expect(saved.single['currency'], 'USD');
      await tap(t, 'Edit rate');
      await enter(t, 'Exchange rate in EGP', '52.75');
      await tap(t, 'Save rate');
      expect(calls.last['version'], 1);
      expect(find.text('50.123456789012'), findsNothing);
      await tap(t, 'Show revision history');
      expect(find.text('50.123456789012'), findsOneWidget);
      await enter(t, 'Year', '2032');
      expect(find.text('52.75'), findsNothing);
      expect(
        calls.every(
          (c) => c['action'] == 'fx_save' || c['action'] == 'fx_list',
        ),
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('CM managers can review rates in Arabic without edit controls', (
    t,
  ) async {
    await launch(t, admin: false, onSave: (action, data) async => <Data>[]);
    await tap(t, 'CM');
    await tap(t, 'كشوف البنك والمطابقة البنكية');
    await tap(t, 'المهام');
    await tap(t, 'أسعار الصرف');
    expect(find.text('للاطلاع فقط'), findsOneWidget);
    expect(find.text('إضافة سعر صرف'), findsNothing);
    await tap(t, 'رجوع');
    expect(find.text('متابعة العمليات'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Narrow Arabic rate entry supports large text, cancel and back', (
    t,
  ) async {
    await launch(
      t,
      width: 360,
      scale: 2,
      onSave: (action, data) async => <Data>[],
    );
    await tap(t, 'عرض المزيد');
    await tap(t, 'أسعار الصرف');
    await tap(t, 'إضافة سعر صرف');
    await tap(t, 'إلغاء');
    await tap(t, 'رجوع');
    expect(find.text('أسعار الصرف'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'An administrator can link an existing account and set a signed target',
    (t) async {
      final saves = <Data>[];
      await launch(
        t,
        items: [
          ...records,
          {
            'id': 6,
            'kind': 'institution',
            'code': 'I1',
            'body': {'description': 'First'},
          },
          {
            'id': 7,
            'parent_id': 6,
            'kind': 'branch',
            'code': 'HQ',
            'body': {'description': 'Downtown', 'institution': 'I1'},
          },
        ],
        onSave: (action, data) async {
          saves.add({'action': action, ...data});
          return {};
        },
      );
      await tap(t, 'English');
      await tap(t, 'CM');
      await tap(t, 'Bank Creation');
      await tap(t, 'Assign branch');
      final finance = t.state<FinanceHomeState>(find.byType(FinancePage));
      expect(finance.guidance.step, 'Select the bank branch.');
      await tap(t, 'Select');
      await tap(t, 'HQ · Downtown');
      expect(finance.guidance.step, contains('Review the details'));
      await enter(t, 'Target balance', '-30.01');
      await tap(t, 'Save and close');
      expect(saves.single['action'], 'op_bank_details');
      expect(saves.single['id'], 3);
      expect(saves.single['body']['balanceTarget'], '-3001');
      expect(saves.single['body']['branchCode'], 'HQ');
      expect(saves.single['body']['institution'], 'I1');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Manual statement captures the selected bank and signed amounts once',
    (t) async {
      final saves = <Data>[];
      await launch(
        t,
        onSave: (action, data) async {
          saves.add({'action': action, ...data});
          return {'count': 1};
        },
      );
      await tap(t, 'English');
      await tap(t, 'CM');
      await tap(t, 'Bank Statement and Reconciliation');
      await tap(t, 'Tasks');
      await tap(t, 'Create bank statement');
      await enter(t, 'Reference *', 'TEST');
      final finance = t.state<FinanceHomeState>(find.byType(FinancePage));
      expect(finance.guidance.step, contains('opening and closing balances'));
      await enter(t, 'Opening balance', '5.00');
      await enter(t, 'Closing balance', '3.75');
      expect(finance.guidance.step, 'Add a statement line.');
      await enter(t, 'Transaction reference', 'P-1');
      await enter(t, 'Signed amount', '-1.25');
      await tap(t, 'Add line');
      expect(find.text('P-1'), findsOneWidget);
      await tap(t, 'Save and close');
      await tap(t, 'Confirm');
      expect(saves.single['action'], 'op_statement');
      expect(saves.single['body']['bank'], 'B1');
      expect(saves.single['body']['closing'], '375');
      expect(saves.single['rows'].single['amount'], '-125');
      expect(t.takeException(), isNull);
    },
  );
  test(
    'Latest closing, missing statement, negative variance and ambiguous GL match',
    () {
      final overview = CashOverview(
        [
          ...records,
          {
            'kind': 'bank',
            'code': 'B2',
            'body': {'balanceTarget': '125'},
          },
          {
            'id': 10,
            'kind': 'statement',
            'code': 'Earlier',
            'body': {'bank': 'B1', 'endDay': '2028-01-31', 'closing': '1234'},
          },
          {
            'id': 11,
            'kind': 'statement_line',
            'parent_id': 10,
            'state': 'open',
            'body': {
              'bank': 'B1',
              'ref': 'T1',
              'amount': '-125',
              'day': '2028-01-10',
            },
          },
        ],
        [
          for (final k in ['1/1', '1/2'])
            {
              'key': k,
              'ref': 'T1',
              'bank': 'B1',
              'day': '2028-03-10',
              'amount': '-125',
            },
        ],
      );
      expect(overview.summaries.first.ambiguous, 1);
      expect(overview.summaries.last.noMatch, 1);
      expect(overview.balances.first.variance, BigInt.from(-125));
      expect(overview.balances.last.variance, isNull);
      expect(overview.balances.first.statement!.code, 'S1');
    },
  );
  test(
    'Operation templates preserve identifiers and handle signed amounts exactly',
    () {
      List<Data> read(Uint8List bytes, bool asset) =>
          parseOperationsExcel(bytes, assets: asset, scale: 2);
      final s = operationTemplate('Statement', [
        'Date',
        'Reference',
        'Signed Amount',
      ], []);
      expect(() => read(s, false), throwsFormatException);
      expect(ui('الرمز'), 'الرمز');
      final cols = [
        'Asset Number',
        'Description',
        'Category',
        'Cost',
        'Units',
        'In Service Date',
        'Life Months',
        'Residual Value',
        'Location',
        'Employee',
        'Tag',
        'Serial',
        'Manufacturer',
        'Model',
        'Project',
        'Invoice',
        'Supplier',
        'Comments',
      ];
      final row = [
        '0001',
        'محور',
        'Pump',
        '3500.12',
        '1',
        '2028-01-31',
        '60',
        '0',
        'Field 1',
      ];
      final rows = read(
        operationWorkbook({
          'Assets': [cols, row],
        }),
        true,
      );
      expect(rows.single['number'], '0001');
      expect(rows.single['life'], '60');
      final years = read(
        operationWorkbook({
          'Assets': [
            [...cols]..[6] = 'Life Years',
            [...row]..[6] = '٥٫٥',
          ],
        }),
        true,
      );
      expect(years.single['life'], '66');
      final autoColumns = [...cols]..[11] = 'Serial Number';
      final autoRow = ['', ...row.skip(1), '', '', 'FA-001'];
      final numbered = read(
        operationWorkbook({
          'Assets': [
            autoColumns,
            autoRow,
            [...autoRow]..[11] = 'FA-002',
          ],
        }),
        true,
      );
      expect(numbered.first['number'], isEmpty);
      expect(numbered.last['serial'], 'FA-002');
      expect(
        () => read(
          operationWorkbook({
            'Assets': [
              autoColumns,
              autoRow,
              [...autoRow]..[11] = 'fa-001',
            ],
          }),
          true,
        ),
        throwsFormatException,
      );
      expect(rows.single['cost'], '350012');
      Uint8List historical(String start) => operationWorkbook({
        'Asset Migration': [
          [...cols, 'Original Depreciation Start Date'],
          [...row, ...List.filled(cols.length - row.length, ''), start],
        ],
      });
      final migration = parseOperationsExcel(
        historical('2028-02-01'),
        assets: true,
        scale: 2,
        migration: true,
      );
      expect(migration.single['depreciationStart'], '2028-02-01');
      expect(migration.single['day'], '2028-01-31');
      expect(() => read(historical('2028-02-01'), true), throwsFormatException);
      expect(
        () => parseOperationsExcel(
          historical('2028-02-30'),
          assets: true,
          scale: 2,
          migration: true,
        ),
        throwsFormatException,
      );
      expect(
        () => read(
          operationWorkbook({
            'Assets': [cols, row, row],
          }),
          true,
        ),
        throwsFormatException,
      );
      expect(
        read(
          operationWorkbook({
            'Statement': [
              ['Date', 'Reference', 'Signed Amount'],
              ['2028-01-20', '00004', '-0.10'],
            ],
          }),
          false,
        ).single['amount'],
        '-10',
      );
    },
  );
}
