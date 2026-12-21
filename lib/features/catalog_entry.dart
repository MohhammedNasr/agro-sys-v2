import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../core/catalog_codes.dart';
import '../core/design.dart';
import '../core/finance.dart' show Data, western;
import '../core/form_drafts.dart';
import '../core/tutorials.dart';
import '../l10n/l10n.dart';

typedef CatalogRequest = Future<Data?> Function(String action, Data input);

/// Only mounted after the normal company snapshot returned no membership.
/// Deep links cannot place the full workspace underneath this screen.
class CatalogGate extends StatefulWidget {
  const CatalogGate({
    super.key,
    required this.request,
    required this.fallback,
    required this.signOut,
    required this.userId,
  });
  final CatalogRequest request;
  final Widget fallback;
  final VoidCallback signOut;
  final String userId;
  @override
  State<CatalogGate> createState() => _CatalogGateState();
}

class _CatalogGateState extends State<CatalogGate> {
  late final access = widget.request('context', {});
  @override
  Widget build(BuildContext context) => FutureBuilder<Data?>(
    future: access,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final info = snapshot.data;
      if (info == null) return widget.fallback;
      return CatalogEntryPage(
        info: info,
        request: widget.request,
        signOut: widget.signOut,
        userId: widget.userId,
      );
    },
  );
}

String _title(bool asset) =>
    asset ? bi('Add asset', 'إضافة أصل') : bi('Add item', 'إضافة صنف');

class CatalogEntryPage extends StatelessWidget {
  const CatalogEntryPage({
    super.key,
    required this.info,
    required this.request,
    required this.signOut,
    required this.userId,
  });
  final Data info;
  final CatalogRequest request;
  final VoidCallback signOut;
  final String userId;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    Future<void> open(bool asset) async {
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => _EntryForm(
          asset: asset,
          request: request,
          draftKey: FormDraftKey(
            userId: userId,
            companyId: info['warehouse'],
            entity: asset ? 'catalog-asset' : 'catalog-item',
          ),
        ),
      );
      if (saved == true && context.mounted) {
        showFeedback(
          context,
          asset
              ? bi('Asset submitted for review', 'تم إرسال الأصل للمراجعة')
              : bi('Item submitted for approval', 'تم إرسال الصنف للاعتماد'),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text(
          'AgroNova',
          textDirection: TextDirection.ltr,
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: OutlinedButton.icon(
              onPressed: signOut,
              icon: const Icon(Icons.logout),
              label: Text(context.l10n.signOut),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    bi('Inventory entry', 'تسجيل الأصناف والأصول'),
                    style: theme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      for (final pair in [
                        (Icons.person_outline, info['name'] as String),
                        (Icons.warehouse_outlined, info['warehouse'] as String),
                      ])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(pair.$1, size: 20, color: financeOlive),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(pair.$2, style: theme.titleMedium),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  if (info['active'] != true)
                    Text(
                      bi(
                        'Warehouse unavailable. Contact your administrator.',
                        'المخزن غير متاح. راجع مسؤول النظام.',
                      ),
                    )
                  else
                    for (final asset in [false, true])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: WorkspaceOption(
                          label: _title(asset),
                          translateLabel: false,
                          icon: asset
                              ? Icons.computer_outlined
                              : Icons.inventory_2_outlined,
                          detail: Text(
                            asset
                                ? bi(
                                    'Computers, desks and chairs',
                                    'مثل أجهزة الكمبيوتر والمكاتب والكراسي',
                                  )
                                : bi(
                                    'Spare parts and consumables',
                                    'مثل قطع الغيار والمستهلكات',
                                  ),
                          ),
                          onPressed: () => open(asset),
                        ),
                      ),
                  if (info['active'] == true)
                    ChatTutorials(
                      query: '',
                      load: () async {
                        final films = await TutorialLibrary.load();
                        return films
                            .where(
                              (film) => const {
                                'entry-item',
                                'entry-asset',
                              }.contains(film.slug),
                            )
                            .toList();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryForm extends StatefulWidget {
  const _EntryForm({
    required this.asset,
    required this.request,
    required this.draftKey,
  });
  final bool asset;
  final CatalogRequest request;
  final FormDraftKey draftKey;
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{};
  late final draft = FormDraftAutosave(widget.draftKey);
  late final Map<String, String> values = widget.asset
      ? {'units': '1'}
      : {'pack': '1', 'kind': 'stock', 'tracking': 'none', 'expires': 'false'};
  String token = const Uuid().v4(), error = '';
  bool ready = false, busy = false, restored = false;
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    final previous = await draft.restore();
    if (!mounted) return;
    if (previous != null) {
      values.addAll(previous.values.cast<String, String>());
      token = previous.id;
      restored = true;
    }
    setState(() => ready = true);
  }

  void stage() {
    draft.stage(FormDraft(id: token, values: {...values}));
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    draft.dispose();
    super.dispose();
  }

  String normalize(String key, String value) =>
      const {'units', 'pack', 'code', 'barcode', 'number'}.contains(key)
      ? western(value)
      : value.trim();

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await widget.request(widget.asset ? 'asset' : 'item', {
        'key': token,
        for (final e in values.entries) e.key: normalize(e.key, e.value),
      });
      if (result?['saved'] != true) throw StateError('Save unconfirmed');
      await draft.clear();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e is PostgrestException && e.code == '23505'
            ? (widget.asset
                  ? bi('Asset number already exists', 'رقم الأصل مسجل بالفعل')
                  : bi(
                      'SKU or barcode already exists',
                      'رمز الصنف أو الباركود مسجل بالفعل',
                    ))
            : context.errorText(e);
      });
    }
  }

  Widget field(
    String key,
    String name, {
    int max = 140,
    bool required = false,
    bool generate = false,
    bool focus = false,
  }) {
    final ctrl = fields.putIfAbsent(
      key,
      () => TextEditingController(text: values[key] ?? ''),
    );
    final quantity = key == 'pack' || key == 'units';
    final input = TextFormField(
      key: ValueKey('entry-$key'),
      autofocus: focus,
      controller: ctrl,
      textDirection: quantity || generate || key == 'serial'
          ? TextDirection.ltr
          : null,
      keyboardType: quantity ? TextInputType.number : null,
      textInputAction: TextInputAction.next,
      maxLength: max,
      decoration: InputDecoration(
        labelText: required ? '$name *' : name,
        counterText: '',
      ),
      validator: (v) {
        final text = normalize(key, v ?? '');
        if (required && text.isEmpty) return bi('Required', 'مطلوب');
        if (quantity && !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(text)) {
          return bi('Enter 1 to 999999', 'أدخل عددًا من 1 إلى 999999');
        }
        if (key == 'code' && !RegExp(r'^[A-Za-z0-9._/-]+$').hasMatch(text)) {
          return bi(
            'Use Latin letters, numbers or . _ / -',
            'استخدم حروفًا إنجليزية أو أرقامًا أو . _ / -',
          );
        }
        if (key == 'barcode' &&
            text.isNotEmpty &&
            text.toUpperCase() == western(values['code'] ?? '').toUpperCase()) {
          return bi(
            'Choose a different barcode',
            'الباركود يجب أن يختلف عن رمز الصنف',
          );
        }
        return null;
      },
      onChanged: (s) {
        values[key] = s;
        stage();
      },
    );
    if (!generate) return input;
    final caption = switch (key) {
      'number' => bi('Generate number', 'توليد رقم'),
      'barcode' => bi('Generate barcode', 'توليد باركود'),
      _ => bi('Generate SKU', 'توليد رمز'),
    };
    final generateButton = OutlinedButton.icon(
      key: ValueKey('generate-$key'),
      onPressed: () {
        ctrl.text = catalogCode(key, math.Random.secure());
        values[key] = ctrl.text;
        stage();
      },
      icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
      label: Text(caption),
    );
    return LayoutBuilder(
      builder: (_, c) =>
          c.maxWidth < 400 || MediaQuery.textScalerOf(context).scale(16) > 22
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [input, const SizedBox(height: 8), generateButton],
            )
          : Row(
              children: [
                Expanded(child: input),
                const SizedBox(width: 12),
                generateButton,
              ],
            ),
    );
  }

  Widget choice(String key, String name, Map<String, String> options) =>
      DropdownButtonFormField<String>(
        initialValue: values[key],
        isExpanded: true,
        decoration: InputDecoration(labelText: name),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (v) {
          if (v == null) return;
          setState(() {
            values[key] = v;
            if (key == 'tracking' && v == 'none') values['expires'] = 'false';
          });
          stage();
        },
      );
  List<Widget> inputs() => widget.asset
      ? [
          field(
            'number',
            bi('Asset number', 'رقم الأصل'),
            generate: true,
            required: true,
            focus: true,
            max: 50,
          ),
          field('description', bi('Asset name', 'اسم الأصل'), required: true),
          field('location', bi('Location', 'الموقع'), required: true, max: 120),
          field('units', bi('Units', 'عدد الوحدات'), required: true, max: 6),
          field('category', bi('Category', 'الفئة')),
          field('serial', bi('Serial number', 'الرقم المسلسل')),
          field('tag', bi('Asset tag', 'ملصق الأصل')),
          field('manufacturer', bi('Manufacturer', 'الشركة المصنعة')),
          field('model', bi('Model', 'الموديل')),
          field('employee', bi('Custodian', 'صاحب العهدة')),
          field('comments', bi('Notes', 'ملاحظات'), max: 160),
        ]
      : [
          field(
            'code',
            bi('SKU', 'رمز الصنف (SKU)'),
            generate: true,
            required: true,
            focus: true,
            max: 48,
          ),
          field('name', bi('Item name', 'اسم الصنف'), required: true),
          field('arabic', bi('Arabic name', 'الاسم بالعربية')),
          field('barcode', bi('Barcode', 'الباركود'), generate: true, max: 80),
          field('category', bi('Category', 'الفئة'), required: true, max: 70),
          choice('kind', bi('Ownership and use', 'الملكية والاستخدام'), {
            'stock': bi('Stock', 'مخزون'),
            'consumable': bi('Consumable', 'مستهلكات'),
            'tool': bi('Tool', 'أداة'),
            'customer': bi('Customer property', 'ملك العميل'),
          }),
          field(
            'uom',
            bi('Base unit', 'الوحدة الأساسية'),
            required: true,
            max: 16,
          ),
          field(
            'pack',
            bi('Units per pack', 'الوحدات بالعبوة'),
            required: true,
            max: 6,
          ),
          choice('tracking', bi('Tracking', 'التتبع'), {
            'none': bi('None', 'بدون تتبع'),
            'lot': bi('Lot', 'دفعة'),
            'serial': bi('Serial', 'رقم مسلسل'),
          }),
          if (values['tracking'] != 'none')
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(bi('Require expiry dates', 'إلزام تاريخ الصلاحية')),
              value: values['expires'] == 'true',
              onChanged: (v) {
                setState(() => values['expires'] = '$v');
                stage();
              },
            ),
        ];
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PopupHeading(
                title: _title(widget.asset),
                translateTitle: false,
                onClose: busy ? null : () => Navigator.pop(context),
              ),
              if (!ready)
                const LinearProgressIndicator()
              else ...[
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      vertical: 16,
                      horizontal: 3,
                    ),
                    child: AbsorbPointer(
                      absorbing: busy,
                      child: Form(
                        key: form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (restored)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  bi('Draft restored', 'تم استرجاع المسودة'),
                                ),
                              ),
                            for (final input in inputs())
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: input,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const Divider(),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : save,
                      icon: busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: Text(bi('Submit for review', 'إرسال للمراجعة')),
                    ),
                    ValueListenableBuilder(
                      valueListenable: draft,
                      builder: (_, status, _) => Text(switch (status) {
                        FormDraftStatus.saved => bi(
                          'Draft saved',
                          'تم حفظ المسودة',
                        ),
                        FormDraftStatus.unavailable => bi(
                          'Draft unavailable',
                          'تعذّر حفظ المسودة',
                        ),
                        _ => '',
                      }, style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
