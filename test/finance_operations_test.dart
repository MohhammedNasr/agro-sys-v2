import 'dart:typed_data';
import 'package:agronova/core/cash_management.dart';
import 'package:agronova/core/design.dart';
import 'package:agronova/core/finance.dart';
import 'package:agronova/core/finance_implementation.dart';
import 'package:agronova/features/finance.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'finance_test.dart' show fixture;

void main() {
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
  final records = <Data>[
    {
      'id': 1,
      'kind': 'book',
      'state': 'active',
      'code': 'Main',
      'body': {'unit': 'BU1', 'life': '60', 'description': 'Corporate'},
    },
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
  Future<void> launch(
    WidgetTester t, {
    double width = 1390,
    double scale = 1,
    List<Data>? items,
    Data? setup,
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
          theme: agronovaTheme(reduceMotion: true, finance: true),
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
                'op_list' => items ?? records,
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

  Future<void> tap(WidgetTester t, String s) async {
    final f = find.text(s).first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Switch language and open a PO-backed addition with locked cost',
    (t) async {
      await launch(t);
      await tap(t, 'English');
      expect(find.text('Things to Finish'), findsOneWidget);
      expect(find.text('Create manual journal'), findsOneWidget);
      await tap(t, 'FA');
      await tap(t, 'Assets');
      expect(find.text('Additions'), findsOneWidget);
      await tap(t, 'Center pivot');
      expect(find.text('Edit source line'), findsOneWidget);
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
      expect(find.text('استعلام الأصول'), findsOneWidget);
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
        await enter('Description *', 'Pump');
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
        if (named) expect(saved!['supplier'], 'Nile Pumps');
        expect(saved!['price'], '150050');
        await tap(t, 'Create order');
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
    await tap(t, 'FA');
    await tap(t, 'الأصول');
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
        await tap(t, module);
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
    await tap(t, 'FA');
    await tap(t, 'عرض المزيد');
    await tap(t, 'الدفاتر المؤسسية');
    await tap(t, 'إنشاء · الدفاتر المؤسسية');
    expect(find.text('Test GL'), findsOneWidget);
    expect(find.text('2026-01'), findsOneWidget);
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
      find.textContaining(
        'للتفعيل، أكمل العمر بالشهور، تكلفة الأصل، تسوية الأصول',
      ),
      findsOneWidget,
    );
    await tap(t, 'حفظ المسودة');
    expect(saves.last['id'], 8);
    expect(saves.last['version'], 1);
    expect(saves.last['body']['description'], 'دفتر الأصول');
    await tap(t, 'رجوع');
    await tap(t, 'الأصول');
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
      await tap(t, 'FA');
      await tap(t, 'Show more');
      await tap(t, 'Corporate books');
      await tap(t, 'Edit draft');
      await enter(t, 'Book code *', 'MAIN');
      expect(
        find.text('A book or draft already uses this code.'),
        findsOneWidget,
      );
      await enter(t, 'Book code *', 'Draft-A');
      await enter(t, 'Life in months', '٦٠');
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
      expect(saves.single['body']['life'], '60');
      expect(saves.single['body']['reserve'], account('103000'));
      expect(find.text('Book activated'), findsOneWidget);
      expect(find.text('Edit draft'), findsNothing);
      await tap(t, 'Tasks');
      await tap(t, 'Assets');
      expect(find.text('Draft-A · Book A'), findsOneWidget);
      expect(find.text('Add asset'), findsWidgets);
      await tap(t, 'Add asset');
      expect(find.text('Book rules'), findsOneWidget);
      expect(find.text('2026-01-01'), findsWidgets);
      expect(find.text('1000.00 EGP'), findsOneWidget);
      expect(find.text('Minimum units'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'FA managers can see drafts but cannot edit or transact with them',
    (t) async {
      await launch(t, items: [bookDraft], admin: false);
      await tap(t, 'English');
      await tap(t, 'FA');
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
      expect(rows.single['cost'], '350012');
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
