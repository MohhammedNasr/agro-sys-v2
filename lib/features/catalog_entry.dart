import '../core/paging.dart';
import '../core/assistant_panel.dart';
import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'catalog_labels.dart';
import 'finance.dart' show FinancePage;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../core/catalog_codes.dart';
import '../core/design.dart';
import '../core/finance.dart' show Data, western, money;
import '../core/form_drafts.dart';
import '../core/tutorials.dart';
import '../core/page_links.dart';
import '../core/help_links.dart';
import '../l10n/l10n.dart';

part 'catalog_register.dart';
part 'catalog_details.dart';
part 'catalog_editor.dart';
part 'catalog_filters.dart';

typedef CatalogRequest = Future<Data?> Function(String action, Data input);

Future<void> copyPageLink(BuildContext context, String path) async {
  final url = Uri.https(HelpLinks.host, path).toString();
  try {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      showFeedback(context, bi('Link copied', 'تم نسخ الرابط'));
    }
  } catch (_) {
    if (!context.mounted) return;
    await showWorkspaceDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: PopupHeading(
          title: bi('Copy link', 'نسخ الرابط'),
          onClose: () => Navigator.pop(ctx),
        ),
        content: SelectableText(url, textDirection: TextDirection.ltr),
      ),
    );
  }
}

/// Only mounted after the normal company snapshot returned no membership.
/// Deep links cannot place the full workspace underneath this screen.
class CatalogGate extends StatefulWidget {
  final Uri? location;
  final ValueChanged<Uri>? onNavigate;
  const CatalogGate({
    super.key,
    this.location,
    this.onNavigate,
    required this.request,
    this.onAccess,
    required this.fallback,
    required this.signOut,
    required this.userId,
  });
  final CatalogRequest request;
  final ValueChanged<bool>? onAccess;
  final Widget fallback;
  final VoidCallback signOut;
  final String userId;
  @override
  State<CatalogGate> createState() => _CatalogGateState();
}

class _CatalogGateState extends State<CatalogGate> {
  late final access = widget.request('context', {}).then((info) {
    if (mounted) widget.onAccess?.call(info?['active'] == true);
    return info;
  });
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
        location: widget.location,
        onNavigate: widget.onNavigate,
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

class CatalogEntryPage extends StatefulWidget {
  final Uri? location;
  final ValueChanged<Uri>? onNavigate;
  const CatalogEntryPage({
    super.key,
    this.location,
    this.onNavigate,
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
  State<CatalogEntryPage> createState() => _CatalogEntryPageState();
}

class _CatalogEntryPageState extends State<CatalogEntryPage> {
  String localPath = '/';
  String registerReturn = '/';

  @override
  void didUpdateWidget(CatalogEntryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (PageLinks.catalog(path) &&
        !PageLinks.catalog(oldWidget.location?.path)) {
      final previous = oldWidget.location?.path;
      registerReturn = PageLinks.warehouse(previous) ? previous! : '/';
    }
  }

  String get path => widget.location?.path ?? localPath;
  void visit(String target) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(Uri(path: target));
    } else {
      setState(() => localPath = target);
    }
  }

  Data? lastLabel;
  bool lastAsset = false;
  bool? editingAsset;
  @override
  Widget build(BuildContext context) => GuideWorkspace(
    read: () {
      final asset = editingAsset ?? (path == PageLinks.assets);
      final manager = widget.info['manager'] == true;
      return guide(
        editingAsset != null
            ? _title(asset)
            : PageLinks.catalog(path)
            ? _registerTitle(asset)
            : bi('Inventory and assets', 'المخازن والأصول'),
        topic: !manager
            ? GuideTopic.itemApproval
            : asset
            ? GuideTopic.companyAssets
            : GuideTopic.inventoryItem,
        scope: (widget.userId, path, manager),
      );
    },
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final info = widget.info,
        request = widget.request,
        userId = widget.userId,
        signOut = widget.signOut;
    final theme = Theme.of(context).textTheme;
    final registers = info['registers'] == true;
    final manager = info['manager'] == true;
    final canRegister = registers && (manager || info['active'] == true);
    final register = canRegister && PageLinks.catalog(path)
        ? path == PageLinks.assets
        : null;
    if (path != '/' &&
        register == null &&
        !(manager && PageLinks.warehouse(path))) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    bi(
                      'This account cannot open this page.',
                      'الحساب الحالي ليس له صلاحية لفتح هذه الصفحة.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => visit('/'),
                    icon: const Icon(Icons.home_outlined),
                    label: Text(bi('Home', 'الرئيسية')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (PageLinks.warehouse(path) && manager) {
      return FinancePage(
        inventoryOnly: true,
        webPath: widget.location?.path,
        onNavigate: widget.onNavigate,
        warehouseCatalog: info['details'] == true
            ? (action, data) {
                final clean = {...data}..remove('_store');
                if ((action == 'item' ||
                        action == 'asset' ||
                        action == 'asset_batch') &&
                    !clean.containsKey('id')) {
                  clean['store'] = data['_store'];
                }
                return request(action, clean);
              }
            : null,
        company: info['warehouse'],
        employeeName: info['name'],
        admin: false,
        request: (action, data) {
          if (!action.startsWith('inv_')) throw StateError('access_denied');
          return request(action, data);
        },
        exitWorkspace: () => visit('/'),
      );
    }
    Future<bool> open(bool asset, {Data? row, Data? variant}) async {
      editingAsset = asset;
      final saved = await showWorkspaceDialog<Data>(
        context: context,
        builder: (_) => _EntryForm(
          asset: asset,
          registers: registers,
          manager: manager,
          details: info['details'] == true,
          row: row,
          variant: variant,
          request: request,
          draftKey: FormDraftKey(
            userId: userId,
            companyId: info['warehouse'],
            recordId: row != null
                ? 'edit-${row['id']}-${row['version']}'
                : variant != null
                ? 'variant-${variant['id']}'
                : null,
            entity: asset ? 'catalog-asset' : 'catalog-item',
          ),
        ),
      ).whenComplete(() => editingAsset = null);
      if (saved != null && context.mounted) {
        setState(() {
          lastAsset = asset;
          lastLabel = saved;
        });
        showFeedback(
          context,
          manager
              ? row != null
                    ? bi('Changes saved', 'تم حفظ التعديلات')
                    : asset
                    ? bi('Asset saved', 'تم حفظ الأصل')
                    : bi('Item saved', 'تم حفظ الصنف')
              : asset
              ? bi('Asset submitted for review', 'تم إرسال الأصل للمراجعة')
              : bi('Item submitted for approval', 'تم إرسال الصنف للاعتماد'),
        );
      }
      return saved != null;
    }

    if (register != null) {
      return _CatalogRegister(
        key: ValueKey(register),
        standalone: true,
        asset: register,
        manager: manager,
        details: info['details'] == true,
        request: request,
        open: open,
        back: () => visit(registerReturn),
      );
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
          GuideButton(showLabel: MediaQuery.sizeOf(context).width > 720),
          IconButton(
            tooltip: bi('Video help', 'دليل الفيديو'),
            onPressed: () => openTutorials(context),
            icon: const Icon(Icons.video_library_outlined),
          ),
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
                    manager
                        ? bi(
                            'Warehouse and inventory management',
                            'المخازن والأصول',
                          )
                        : bi('Inventory entry', 'تسجيل الأصناف والأصول'),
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
                  if (manager)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: WorkspaceOption(
                        icon: Icons.warehouse_outlined,
                        label: bi(
                          'Warehouses and stock movements',
                          'المخازن وحركات المخزون',
                        ),
                        translateLabel: false,
                        onPressed: () => visit(PageLinks.inventory),
                      ),
                    ),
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
                  if (canRegister) ...[
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        for (final asset in [false, true])
                          OutlinedButton.icon(
                            icon: const Icon(Icons.table_rows_outlined),
                            label: Text(_registerTitle(asset)),
                            onPressed: () => visit(
                              asset ? PageLinks.assets : PageLinks.items,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (info['active'] == true &&
                      !registers &&
                      lastLabel != null) ...[
                    OutlinedButton.icon(
                      onPressed: () =>
                          showCatalogLabel(context, lastLabel!, lastAsset),
                      icon: const Icon(Icons.print_outlined),
                      label: Text(
                        '${bi("Print label", "طباعة الباركود")} · ${catalogName(lastLabel!, lastAsset)}',
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (info['active'] == true)
                    ChatTutorials(
                      limit: registers ? (manager ? 10 : 5) : 2,
                      query: '',
                      load: () async {
                        final films = await TutorialLibrary.load();
                        return films
                            .where(
                              (film) => manager
                                  ? const {
                                      'manager-item',
                                      'manager-asset',
                                      'manager-quantity',
                                      'manager-edit',
                                      'manager-print',
                                      'manager-csv',
                                      'manager-cost',
                                      'manager-specs',
                                      'manager-pages',
                                      'manager-cleanup',
                                    }.contains(film.slug)
                                  : const {
                                      'entry-item',
                                      'entry-asset',
                                      'entry-labels',
                                      'entry-register',
                                      'entry-serial',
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
    required this.registers,
    required this.manager,
    required this.details,
    this.row,
    this.variant,
  });
  final bool asset;
  final CatalogRequest request;
  final FormDraftKey draftKey;
  final bool registers, manager, details;
  final Data? row, variant;
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  List<Data> suggestions = [];
  Timer? propertyTimer;
  String propertyScope = '';
  int propertyOffset = 0;
  bool moreProperties = false, fetchingProperties = false;
  String pane = 'base';
  final paneFields = <String, String>{};
  String building = 'base';
  final panes = <String, (String, List<Widget>)>{};
  void refresh([VoidCallback? action]) => setState(action ?? () {});
  final savingChoices = <String>{};
  final lots = <String>[];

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
    final source = widget.row ?? widget.variant;
    if (source != null) {
      values.addAll((source['payload'] as Map).cast<String, String>());
    }
    if (widget.variant != null) {
      for (final key in ['code', 'barcode']) {
        values[key] = catalogCode(key, math.Random.secure());
      }
      values.remove('color');
      values.remove('specification');
      values.remove('notes');
    }
    if (widget.details) {
      if (!widget.asset && source == null) values['uom'] = 'قطعة';
      if (widget.manager && widget.row != null) {
        for (final l in (widget.row!['purchases'] as List? ?? const [])) {
          final id = lots.length.toString();
          lots.add(id);
          for (final e in (l as Map).entries) {
            values['buy.$id.${e.key}'] = e.value;
          }
        }
      }
    }
    restore();
  }

  Future<void> restore() async {
    final previous = await draft.restore();
    if (!mounted) return;
    if (previous != null) {
      values.addAll(previous.values.cast<String, String>());
      if (widget.details) {
        if (widget.manager && previous.values.containsKey('_lots')) {
          lots
            ..clear()
            ..addAll(
              values.remove('_lots')!.split(',').where((s) => s.isNotEmpty),
            );
        } else if (!widget.manager) {
          values.removeWhere(
            (key, _) => key.startsWith('buy.') || key == '_lots',
          );
        }
      }
      token = previous.id;
      restored = true;
    }
    restoreTracking();
    setState(() => ready = true);
    if (widget.details) updateProperties();
  }

  final focusNodes = <String, FocusNode>{};
  final rules = <String, String? Function(String?)>{};
  final labels = <String, String>{};
  List<String> get issues => [
    for (final k in labels.keys)
      if (rules[k]!(values[k]) != null) k,
  ];
  void jump() {
    if (issues.isEmpty) return;
    final key = issues.first;
    final hidden = paneFields[key];
    if (widget.details && hidden != null && hidden != pane) {
      setState(() => pane = hidden);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jump();
      });
      return;
    }
    final node = focusNodes[issues.first]!;
    node.requestFocus();
    if (node.context != null) {
      Scrollable.ensureVisible(
        node.context!,
        alignment: .35,
        duration: const Duration(milliseconds: 180),
      );
    }
  }

  String issueSummary(List<String> missing) {
    final first = missing.first;
    final input = values[first];
    if (input != null && input.trim().isNotEmpty) {
      final reason = rules[first]!(input);
      if (reason != null) return '${labels[first]} — $reason';
    }
    return '${bi("Check", "راجع")} ${missing.map((k) => labels[k]).join(bi(", ", "، "))}';
  }

  Widget progress() {
    final missing = issues;
    final done = missing.isEmpty;
    final summary = done
        ? bi('Required fields complete', 'اكتملت الحقول المطلوبة')
        : issueSummary(missing);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: done ? financeSoft : const Color(0xfffff5e3),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: done ? null : jump,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Icon(
                  done ? Icons.check_circle_outline : Icons.error_outline,
                  size: 20,
                  color: done ? financeOlive : const Color(0xff855100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: done ? financeOliveDark : const Color(0xff704300),
                    ),
                  ),
                ),
                if (!done) const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void stage() {
    if (widget.details) updateProperties();
    if (error.isNotEmpty) {
      token = const Uuid().v4();
      values.removeWhere((k, v) => k.startsWith('batch.token'));
      error = '';
    }
    prepareLabels();
    setState(() {});
    draft.stage(
      FormDraft(
        id: token,
        values: {
          ...values,
          if (widget.manager && widget.details) '_lots': lots.join(','),
        },
      ),
    );
  }

  @override
  void dispose() {
    propertyTimer?.cancel();
    for (final c in fields.values) {
      c.dispose();
    }
    for (final node in focusNodes.values) {
      node.dispose();
    }
    draft.dispose();
    super.dispose();
  }

  String normalize(String key, String value) =>
      _numericField(key) ||
          _dateField(key) ||
          const {
            'units',
            'pack',
            'code',
            'barcode',
            'number',
            'serial',
          }.contains(key)
      ? western(value)
      : value.trim();

  Future<void> save() async {
    if (busy) return;
    if (!form.currentState!.validate() || issues.isNotEmpty) {
      jump();
      return;
    }
    if (!widget.asset &&
        (values['barcode'] ?? '').trim().isEmpty &&
        widget.row == null) {
      values['barcode'] = catalogCode('barcode', math.Random.secure());
      fields['barcode']!.text = values['barcode']!;
      stage();
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final payload = <String, String>{
        for (final e in values.entries)
          if (!e.key.startsWith("buy.") &&
              !e.key.startsWith("batch.") &&
              (widget.registers ||
                  !const {
                    'serialOrigin',
                    'color',
                    'specification',
                  }.contains(e.key)))
            e.key: normalize(e.key, e.value),
      };
      applyTracking(payload);
      final result = await widget.request(
        batch
            ? 'asset_batch'
            : widget.asset
            ? 'asset'
            : 'item',
        {
          if (batch) 'labels': batchLabels(),
          'key': token,
          if (widget.row != null) ...{
            'id': widget.row!['id'],
            'version': widget.row!['version'],
          },
          ...payload,
          if (widget.details && widget.manager) 'purchases': purchaseData(),
        },
      );
      if (result?['saved'] != true) throw StateError('Save unconfirmed');
      await draft.clear();
      if (mounted) Navigator.pop(context, payload);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e is PostgrestException && e.message == 'stale'
            ? bi(
                'Record changed. Reopen the register.',
                'تغيّر السجل. حدّث القائمة ثم افتحه من جديد.',
              )
            : e is PostgrestException && e.message == 'stock_definition_locked'
            ? bi(
                'Keep the original unit, pack, type and tracking for an item in use. Create a variant for a different specification.',
                'لا يمكن تغيير الوحدة أو العبوة أو النوع أو التتبع لصنف مستخدم. أضف صنفاً بمواصفات جديدة.',
              )
            : e is PostgrestException && e.message == 'barcode_locked'
            ? bi(
                'Reopen the asset to keep its existing barcode.',
                'افتح الأصل من السجل تاني علشان تحتفظ بالباركود الحالي.',
              )
            : e is PostgrestException && e.message == 'op_locked'
            ? bi(
                'Accounting has linked this record. Add extra units as a new asset.',
                'الأصل مرتبط بالحسابات. سجّل القطع الزيادة من «إضافة أصل».',
              )
            : e is PostgrestException && e.message == 'duplicate_serial'
            ? bi(
                'Serial in use. Check it or generate another.',
                'الباركود مسجل قبل كده. راجع كود الأصل والأرقام المسلسلة واكتب رقم مختلف.',
              )
            : e is PostgrestException && e.code == '23505'
            ? (widget.asset
                  ? bi('Asset number already exists', 'رقم الأصل مسجل بالفعل')
                  : bi(
                      'SKU or barcode already exists',
                      'كود الصنف أو الباركود مسجل بالفعل',
                    ))
            : context.errorText(e);
      });
    }
  }

  Widget descriptionField() => field('notes', bi('Description', 'وصف'));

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
    final multiline = key == 'notes';
    String? validate(String? v) {
      final text = normalize(key, v ?? '');
      if (multiline && text.runes.length > 4000) {
        return bi(
          'Shorten the description to 4,000 characters.',
          'اختصر الوصف إلى ٤٠٠٠ حرف أو أقل.',
        );
      }
      if (required && text.isEmpty) return bi('Required', 'مطلوب');
      if (quantity && !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(text)) {
        return bi('Enter 1 to 999999', 'أدخل عددًا من 1 إلى 999999');
      }
      if (text.isNotEmpty && widget.details) {
        final problem = checkDetail(key, text);
        if (problem != null) return problem;
      }
      if (key == 'units' &&
          individual &&
          (batchCount > 50 || batchCount < previousCount)) {
        return trackingHint;
      }
      if (canTrack &&
          (key == 'serial' ||
              key.startsWith('batch.sn') ||
              (key == 'number' &&
                  !individual &&
                  value('batch.restoredBarcode').isEmpty)) &&
          !(lockedCode && !key.startsWith('batch.sn')) &&
          text.isNotEmpty &&
          !printableCode(text)) {
        return bi(
          'Use up to 24 English characters or digits for printing.',
          'للطباعة استخدم حتى ٢٤ حرف إنجليزي أو رقم.',
        );
      }
      if (key.startsWith('batch.sn') && text.isNotEmpty) {
        final i = int.parse(key.substring(8));
        final label = western(text).toUpperCase();
        for (int j = 0; j < i; j++) {
          if (label ==
              (j == 0 ? primaryBarcode : western(value('batch.sn$j')))
                  .toUpperCase()) {
            return bi(
              'Already used for unit ${j + 1}. Enter a different serial.',
              'مستخدم للقطعة ${j + 1}. اكتب رقم مختلف.',
            );
          }
        }
      }
      if (!canTrack &&
          key == 'serial' &&
          text.isNotEmpty &&
          normalize('units', values['units'] ?? '') != '1') {
        return bi(
          'For a shared label clear the serial, or enter each device separately.',
          'للقطع المتطابقة سيب الرقم المسلسل فاضي، أو سجّل كل جهاز لوحده.',
        );
      }
      if (key == 'barcode' && text.isNotEmpty && !printableCode(text)) {
        return bi(
          'Use 1–24 Latin characters or digits',
          'استخدم حتى 24 حرفًا إنجليزيًا أو رقمًا',
        );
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
          'الباركود يجب أن يختلف عن كود الصنف',
        );
      }
      return null;
    }

    paneFields[key] = building;
    rules[key] = validate;
    labels[key] = name;
    final suggest = widget.details && _remember(key);
    final input = TextFormField(
      key: ValueKey('entry-$key'),
      autofocus: focus,
      controller: ctrl,
      readOnly:
          lockedCode && const {'number', 'serial'}.contains(key) ||
          widget.row?['linked'] == true &&
              const {'number', 'units', 'serial'}.contains(key),
      textDirection:
          quantity ||
              generate ||
              const {'number', 'serial'}.contains(key) ||
              key.startsWith('batch.sn') ||
              _numericField(key) ||
              _dateField(key)
          ? TextDirection.ltr
          : null,
      minLines: 1,
      maxLines: multiline ? 4 : 1,
      keyboardType: multiline
          ? TextInputType.multiline
          : quantity
          ? TextInputType.number
          : _numericField(key)
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      textInputAction: multiline
          ? TextInputAction.newline
          : TextInputAction.next,
      maxLength: multiline ? null : max,
      decoration: InputDecoration(
        labelText: required ? '$name *' : name,
        counterText: '',
        errorMaxLines: 4,
        alignLabelWithHint: multiline,
        hintText: multiline
            ? bi('Optional', 'اختياري')
            : _dateField(key)
            ? 'YYYY-MM-DD'
            : suggest
            ? switch (key) {
                'category' => bi('Choose a category', 'اختر التصنيف أو ابحث'),
                'type' => bi('Choose or type', 'اختر النوع أو اكتب نوع جديد'),
                _ => bi('Select or type', 'اختر أو اكتب'),
              }
            : null,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixIcon: suggest
            ? const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: financeOliveDark,
              )
            : _dateField(key)
            ? IconButton(
                tooltip: bi('Choose date', 'اختيار التاريخ'),
                icon: const Icon(Icons.calendar_today_outlined, size: 19),
                onPressed: () => pickDate(key),
              )
            : null,
      ),
      validator: validate,
      focusNode: focusNodes.putIfAbsent(key, () => FocusNode()),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: (s) {
        values[key] = s;
        if (key.startsWith('buy.quick.') &&
            lots.isEmpty &&
            s.trim().isNotEmpty) {
          lots.add('quick');
          values['buy.quick.currency'] ??= 'EGP';
          values['buy.quick.legacy'] = 'false';
        }
        if (key == 'type') clearOldExtras();

        if (key.startsWith('batch.sn')) {
          values['batch.manual${key.substring(8)}'] = 'true';
        }
        if (key == 'serial') values['serialOrigin'] = 'manual';
        stage();
      },
    );
    if (suggest) {
      return _ChoicePopup(
        key: ValueKey('choice-$key'),
        editor: this,
        id: key,
        input: input,
      );
    }
    if (!generate || widget.row?['linked'] == true && widget.asset) {
      return input;
    }
    final caption = switch (key) {
      'serial' => bi('Generate serial', 'إنشاء رقم'),
      'number' => bi('Generate number', 'إنشاء كود'),
      'barcode' => bi('Generate barcode', 'إنشاء باركود'),
      _ => bi('Generate SKU', 'إنشاء كود'),
    };
    final generateButton = OutlinedButton.icon(
      key: ValueKey('generate-$key'),
      onPressed: () {
        ctrl.text = catalogCode(key, math.Random.secure());
        values[key] = ctrl.text;
        if (key == 'serial') values['serialOrigin'] = 'internal';
        stage();
      },
      icon: const Icon(Icons.add, size: 17),
      label: Text(caption),
    );
    return LayoutBuilder(
      builder: (_, c) =>
          c.maxWidth < 332 || MediaQuery.textScalerOf(context).scale(16) > 22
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
        key: ValueKey('select-$key'),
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
          descriptionField(),

          field('location', bi('Location', 'الموقع'), required: true, max: 120),
          field('units', bi('Units', 'عدد الوحدات'), required: true, max: 6),
          if (!widget.details) field('category', bi('Category', 'التصنيف')),

          if (!batch) ...[
            field(
              'serial',
              bi('Serial number', 'الرقم المسلسل'),
              generate: true,
            ),
            Text(
              bi(
                'Use the device serial if available, or generate an internal label for one asset.',
                'اكتب الرقم الموجود على الجهاز أو اضغط «إنشاء رقم».',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if ((values['serial'] ?? '').trim().isNotEmpty)
              BarcodePreview(normalize('serial', values['serial']!)),
          ],
          ...[
            field('tag', bi('Asset tag', 'ملصق الأصل')),
            field('manufacturer', bi('Manufacturer', 'الشركة المصنعة')),
            field('model', bi('Model', 'الموديل')),
            field('employee', bi('Custodian', 'صاحب العهدة')),
            field('comments', bi('Notes', 'ملاحظات'), max: 160),
          ],
        ]
      : [
          field(
            'code',
            bi('SKU', 'كود الصنف (SKU)'),
            generate: true,
            required: true,
            focus: true,
            max: 48,
          ),
          field('name', bi('Item name', 'اسم الصنف'), required: true),
          descriptionField(),
          field('arabic', bi('Arabic name', 'الاسم بالعربي')),
          field('barcode', bi('Barcode', 'الباركود'), generate: true, max: 80),
          if ((values['barcode'] ?? '').trim().isNotEmpty)
            BarcodePreview(labelValue(values, false)),
          field('category', bi('Category', 'التصنيف'), required: true, max: 70),
          choice('kind', bi('Ownership and use', 'استخدام الصنف'), {
            'stock': bi('Stock', 'مخزون'),
            'consumable': bi('Consumable', 'مستهلكات'),
            'tool': bi('Tool', 'أداة'),
            'customer': bi('Customer property', 'ملك العميل'),
          }),
          field('uom', bi('Base unit', 'وحدة الصرف'), required: true, max: 16),
          field(
            'pack',
            bi('Units per pack', 'عدد الوحدات في العبوة'),
            required: true,
            max: 6,
          ),
          if (widget.registers) ...[
            field('color', bi('Color', 'اللون'), max: 60),
            field(
              'specification',
              bi('Specifications / size', 'المواصفات أو المقاس'),
            ),
            Text(
              bi(
                'Use a separate SKU and barcode for each color or specification.',
                'لكل لون أو مواصفات مختلفة رمز صنف وباركود مستقلان.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          choice('tracking', bi('Tracking', 'التتبع'), {
            'none': bi('None', 'بدون تتبع'),
            'lot': bi('Lot', 'دفعة'),
            'serial': bi('Serial', 'رقم مسلسل'),
          }),
          if (values['tracking'] != 'none')
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(bi('Require expiry dates', 'تاريخ الصلاحية مطلوب')),
              value: values['expires'] == 'true',
              onChanged: (v) {
                setState(() => values['expires'] = '$v');
                stage();
              },
            ),
        ];
  @override
  Widget build(BuildContext context) {
    labels.clear();
    rules.clear();
    final controls = ready
        ? (widget.details ? editorInputs() : inputs())
        : <Widget>[];
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.details ? 1000 : 640),
          child: Padding(
            padding: EdgeInsets.all(wide ? 18 : 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PopupHeading(
                  title: widget.row != null
                      ? bi('Edit', 'تعديل البيانات')
                      : widget.variant != null
                      ? bi('New variant', 'إضافة لون أو مواصفات')
                      : _title(widget.asset),
                  translateTitle: false,
                  guideStep: () {
                    final missing = issues;
                    if (missing.isNotEmpty) {
                      return issueSummary(missing);
                    }
                    return widget.manager
                        ? bi(
                            'Check the details and select Save.',
                            'راجع البيانات ثم اضغط على زر الحفظ.',
                          )
                        : bi(
                            'Check the details and submit for review.',
                            'راجع البيانات ثم أرسلها للمراجعة.',
                          );
                  },
                  onClose: busy ? null : () => Navigator.pop(context),
                ),
                if (!ready)
                  const LinearProgressIndicator()
                else ...[
                  if (widget.details) paneBar(),
                  if (!widget.details || issues.isNotEmpty) progress(),
                  Flexible(
                    // Keep FormState mounted when switching a pane. Reparenting
                    // a focused autocomplete overlay during layout is unsafe.
                    child: Form(
                      key: form,
                      child: SingleChildScrollView(
                        key: ValueKey('editor-scroll-$pane'),
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                          horizontal: 3,
                        ),
                        child: AbsorbPointer(
                          absorbing: busy,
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
                              if (widget.row?['linked'] == true)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Text(
                                    bi(
                                      'Accounting has locked the code, quantity and label. Add extra units as a new asset. Price edits here do not change the book.',
                                      'الكود والكمية والباركود مرتبطين بالحسابات. سجّل القطع الزيادة من «إضافة أصل». تعديل السعر هنا مش هيغيّر قيمة الدفتر.',
                                    ),
                                  ),
                                ),
                              if (widget.details)
                                ...controls
                              else
                                for (final input in controls)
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: Text(
                          widget.manager
                              ? widget.row == null
                                    ? bi('Save', 'حفظ')
                                    : bi('Save changes', 'حفظ التعديلات')
                              : bi('Submit for review', 'إرسال للمراجعة'),
                        ),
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
}
