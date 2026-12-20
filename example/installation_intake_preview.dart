import 'dart:convert';

import 'package:agronova/core/design.dart';
import 'package:agronova/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Data = Map<String, String>;

class Point {
  const Point(
    this.code,
    this.sector,
    this.contractor,
    this.serial,
    this.status, {
    this.installed,
    this.form,
  });
  final String code, sector, contractor, serial, status;
  final String? installed, form;
}

// Status report, November workbook, rows 5, 7, 10, 46, 66, 104 and 695.
const points = [
  Point('G2', 'Hassan Allam', 'Bedaya', '', 'جهاز لمورّد آخر'),
  Point(
    'G25',
    'Hassan Allam',
    'Qassem',
    'Ta 16504',
    'تم التركيب والكهرباء',
    installed: '2026-02-04',
    form: '2026-07-13',
  ),
  Point(
    'G35',
    'Hassan Allam',
    'Qassem',
    'Ta 16501',
    'تم التركيب والكهرباء',
    installed: '2026-02-05',
    form: '2026-05-03',
  ),
  Point(
    'H5',
    'Inovo',
    'Tanta',
    'Ta 16801',
    'تم التركيب والكهرباء • تاريخ التركيب غير مسجّل',
    form: '2026-08-30',
  ),
  Point(
    'H28',
    'Inovo',
    'Tanta',
    'Ta 16501',
    'تم التركيب والكهرباء • تاريخ التركيب غير مسجّل',
    form: '2026-09-09',
  ),
  Point(
    'H119',
    'Inovo',
    'Tanta',
    'Ta 16509',
    'محضر قيد التنفيذ • تم التركيب والكهرباء',
  ),
  Point('N11', 'Concord', 'غير مسند', '', 'التركيب معلّق بتوجيه من المالك'),
];
const stages = [
  'تجهيز',
  'تركيب ميكانيكي',
  'كهرباء',
  'فحص UG',
  'فحص Zimmatic',
  'إبلاغ بالتسليم',
  'ورود محضر مستقبل مصر',
  'عائق بالموقع',
];
const handover = 'إبلاغ بالتسليم', certificate = 'ورود محضر مستقبل مصر';

String digits(String value) => value.replaceAllMapped(
  RegExp('[٠-٩۰-۹]'),
  (m) =>
      ((m[0]!.codeUnitAt(0) >= 0x6f0
              ? m[0]!.codeUnitAt(0) - 0x6f0
              : m[0]!.codeUnitAt(0) - 0x660))
          .toString(),
);
String keyOf(String value) =>
    digits(value.trim()).toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
List<Point> match(String query) {
  final key = keyOf(query);
  if (key.isEmpty) return [];
  return points
      .where(
        (p) =>
            keyOf(p.code) == key ||
            (p.serial.isNotEmpty && keyOf(p.serial) == key),
      )
      .toList();
}

String? dateOf(String input) {
  final s = digits(input.trim());
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s);
  final local = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s);
  if (iso == null && local == null) return null;
  final m = iso ?? local!;
  final y = int.parse(m[iso == null ? 3 : 1]!),
      mo = int.parse(m[2]!),
      d = int.parse(m[iso == null ? 1 : 3]!);
  final dt = DateTime(y, mo, d);
  if (dt.year != y ||
      dt.month != mo ||
      dt.day != d ||
      y < 1900 ||
      dt.isAfter(DateTime.now())) {
    return null;
  }
  return dt.toIso8601String().split('T').first;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    MaterialApp(
      title: 'تحديثات الموقع • AgroNova',
      debugShowCheckedModeBanner: false,
      theme: agronovaTheme(),
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => Theme(
        data: agronovaTheme(
          reduceMotion: MediaQuery.disableAnimationsOf(context),
        ),
        child: child!,
      ),
      home: Intake(prefs: prefs),
    ),
  );
}

class Entry {
  Entry([Data data = const {}])
    : point = TextEditingController(text: data['point']),
      date = TextEditingController(text: data['date']),
      note = TextEditingController(text: data['note']),
      stage = data['stage'];
  final TextEditingController point, date, note;
  final focus = FocusNode();
  String? stage;
  String? issue;
  Data get data => {
    'point': point.text,
    'date': date.text,
    'note': note.text,
    'stage': ?stage,
  };
  bool get empty => data.values.every((v) => v.trim().isEmpty);
  void dispose() {
    point.dispose();
    date.dispose();
    note.dispose();
    focus.dispose();
  }
}

class Intake extends StatefulWidget {
  const Intake({super.key, required this.prefs});
  final SharedPreferences prefs;
  @override
  State<Intake> createState() => _IntakeState();
}

class _IntakeState extends State<Intake> {
  static const store = 'agronova.intake.preview.v1';
  final sender = TextEditingController();
  final senderFocus = FocusNode();
  final entries = <Entry>[];
  final history = <Data>[];
  final scroll = ScrollController();
  bool inHistory = false,
      working = false,
      sourceError = false,
      storageError = false;
  int visible = 10;

  @override
  void initState() {
    super.initState();
    final raw = widget.prefs.getString(store);
    if (raw != null) {
      final state = jsonDecode(raw) as Map;
      sender.text = state['sender'] as String;
      entries.addAll(
        (state['entries'] as List).map((x) => Entry(Data.from(x as Map))),
      );
      history.addAll(
        (state['history'] as List).map((x) => Data.from(x as Map)),
      );
    }
    if (entries.isEmpty) entries.add(Entry());
  }

  @override
  void dispose() {
    sender.dispose();
    senderFocus.dispose();
    scroll.dispose();
    for (final e in entries) {
      e.dispose();
    }
    super.dispose();
  }

  Future<bool> write(List<Entry> rows, List<Data> saved, String source) =>
      widget.prefs.setString(
        store,
        jsonEncode({
          'entries': rows.map((e) => e.data).toList(),
          'history': saved,
          'sender': source,
        }),
      );
  Future<void> draft() async {
    setState(() {
      sourceError = false;
    });
    try {
      final ok = await write(entries, history, sender.text);
      if (mounted && storageError == ok) setState(() => storageError = !ok);
    } catch (_) {
      if (mounted) setState(() => storageError = true);
    }
  }

  void changed(Entry e) {
    e.issue = null;
    draft();
  }

  void choose(Entry e, Point point) {
    e.point.text = point.code;
    changed(e);
  }

  void add() {
    final e = Entry();
    setState(() => entries.add(e));
    draft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) e.focus.requestFocus();
    });
  }

  String identity(Data h) => jsonEncode([h['point'], h['stage'], h['date']]);
  Future<void> save() async {
    if (working) return;
    if (sender.text.trim().isEmpty) {
      setState(() => sourceError = true);
      senderFocus.requestFocus();
      return;
    }
    if (entries.every((e) => e.empty)) {
      showFeedback(context, 'أدخل تحديثاً واحداً على الأقل.', error: true);
      return;
    }
    setState(() => working = true);
    final previous = history.map(identity).toSet();
    final remaining = <Entry>[], added = <Data>[];
    var repeated = 0;
    for (final e in entries) {
      if (e.empty) continue;
      final p = match(e.point.text);
      final day = dateOf(e.date.text);
      e.issue = p.length != 1
          ? 'حدّد نقطة واحدة من العيّنة.'
          : e.stage == null
          ? 'اختر ما حدث.'
          : day == null
          ? 'أدخل تاريخ تنفيذ صحيحاً حتى اليوم.'
          : e.stage == certificate && e.note.text.trim().isEmpty
          ? 'أدخل مرجع المحضر الوارد.'
          : e.stage == 'عائق بالموقع' && e.note.text.trim().isEmpty
          ? 'اكتب سبب العائق.'
          : null;
      if (e.issue != null) {
        remaining.add(e);
        continue;
      }
      final point = p.single;
      final record = {
        'point': point.code,
        'stage': e.stage!,
        'date': day!,
        'sender': sender.text.trim(),
        'note': e.note.text.trim(),
        'logged': DateTime.now().toIso8601String(),
        'status': e.stage == certificate
            ? 'بانتظار التحقق'
            : e.stage == handover
            ? 'بانتظار المحضر'
            : e.stage == 'عائق بالموقع'
            ? 'عائق مفتوح'
            : 'مُسجّل',
      };
      final id = identity(record);
      if ((e.stage == 'تركيب ميكانيكي' && day == point.installed) ||
          !previous.add(id)) {
        e.issue = 'تحديث مماثل مسجّل لهذا الجهاز والتاريخ. راجع المصدر.';
        remaining.add(e);
        repeated++;
        continue;
      }
      added.add(record);
    }
    final keptSource = remaining.isEmpty ? '' : sender.text;
    final nextRows = remaining.isEmpty ? [Entry()] : remaining;
    final nextHistory = [...added.reversed, ...history];
    try {
      if (!await write(nextRows, nextHistory, keptSource)) {
        throw StateError('local save');
      }
      if (!mounted) return;
      final retired = entries.where((e) => !nextRows.contains(e)).toList();
      setState(() {
        entries
          ..clear()
          ..addAll(nextRows);
        history
          ..clear()
          ..addAll(nextHistory);
        sender.text = keptSource;
        working = false;
        storageError = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          if (remaining.isEmpty) {
            senderFocus.requestFocus();
          } else {
            remaining.first.focus.requestFocus();
          }
        }
        for (final e in retired) {
          e.dispose();
        }
      });
      showFeedback(
        context,
        'تم حفظ ${added.length} • يحتاج استكمالاً ${remaining.length - repeated} • مكرر $repeated',
      );
    } catch (_) {
      if (!mounted) return;
      if (remaining.isEmpty) nextRows.first.dispose();
      setState(() {
        working = false;
        storageError = true;
      });
      showFeedback(
        context,
        'تعذّر الحفظ على الجهاز. حاول مجدداً.',
        error: true,
      );
    }
  }

  Widget panel({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: hairline),
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );
  Widget title(String s) =>
      Text(s, style: Theme.of(context).textTheme.titleLarge);
  Widget pill(String label, {bool pending = false}) => DecoratedBox(
    decoration: BoxDecoration(
      color: pending ? const Color(0xffffedcb) : financeSelection,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: pending ? const Color(0xff704600) : financeOlive,
        ),
      ),
    ),
  );
  Widget fields(List<Widget> children) => LayoutBuilder(
    builder: (context, space) {
      if (space.maxWidth < 660 ||
          MediaQuery.textScalerOf(context).scale(16) > 22) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: children,
        );
      }
      return Row(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children.map((w) => Expanded(child: w)).toList(),
      );
    },
  );
  void changeTab(bool historyTab) {
    setState(() => inHistory = historyTab);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget row(Entry e, int i) {
    final matches = match(e.point.text);
    return Container(
      key: ObjectKey(e),
      padding: const EdgeInsets.only(top: 12, bottom: 15),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'تحديث ${i + 1}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (entries.length > 1 || e.issue != null)
                TextButton(
                  onPressed: working
                      ? null
                      : () {
                          setState(() {
                            entries.remove(e);
                            if (entries.isEmpty) entries.add(Entry());
                          });
                          draft();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            e.dispose();
                          });
                        },
                  child: const Text('إزالة السطر'),
                ),
            ],
          ),
          fields([
            TextField(
              controller: e.point,
              focusNode: e.focus,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رقم النقطة أو السيريال',
                hintText: 'H119',
              ),
              onChanged: (_) => changed(e),
            ),
            DropdownButtonFormField<String>(
              initialValue: e.stage,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'ما الذي حدث؟'),
              items: stages
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) {
                e.stage = v;
                changed(e);
              },
            ),
            TextField(
              controller: e.date,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'تاريخ التنفيذ',
                hintText: 'يوم/شهر/سنة',
              ),
              onChanged: (_) => changed(e),
            ),
          ]),
          if (matches.length == 1)
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                Text(
                  '${matches.single.code}  ·  ${matches.single.sector}  ·  ${matches.single.contractor}',
                ),
                Text(
                  'من الكشف: ${matches.single.status}',
                  style: const TextStyle(color: mutedInk),
                ),
                if (matches.single.form != null)
                  Text('تاريخ النموذج في الكشف ${matches.single.form}'),
              ],
            )
          else if (matches.length > 1)
            Wrap(
              spacing: 8,
              children: [
                const Text('اختر النقطة لهذا السيريال'),
                for (final p in matches)
                  OutlinedButton(
                    onPressed: () => choose(e, p),
                    child: Text(p.code),
                  ),
              ],
            )
          else if (e.point.text.trim().isNotEmpty)
            const Text(
              'لم يُعثر على نقطة مطابقة في العيّنة.',
              style: TextStyle(color: mutedInk),
            ),
          TextField(
            controller: e.note,
            onChanged: (_) => changed(e),
            decoration: InputDecoration(
              labelText: e.stage == certificate
                  ? 'مرجع المحضر'
                  : e.stage == 'عائق بالموقع'
                  ? 'سبب العائق'
                  : 'ملاحظات (اختياري)',
            ),
          ),
          if (e.issue != null)
            Text(
              e.issue!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 640;
    return Scaffold(
      backgroundColor: paper,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: EdgeInsets.symmetric(
                horizontal: small ? 16 : 32,
                vertical: 12,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [const Brand(), pill('تجربة محلية')],
              ),
            ),
            const Divider(height: 1, color: hairline),
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                padding: EdgeInsets.symmetric(
                  horizontal: small ? 12 : 32,
                  vertical: small ? 18 : 28,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'عقد 1700 جهاز',
                              style: TextStyle(color: mutedInk),
                            ),
                            Text(
                              'تحديثات الموقع',
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('تسجيل رسالة'),
                              selected: !inHistory,
                              onSelected: (_) => changeTab(false),
                            ),
                            ChoiceChip(
                              label: Text('السجل (${history.length})'),
                              selected: inHistory,
                              onSelected: (_) => changeTab(true),
                            ),
                          ],
                        ),
                        if (storageError)
                          const Text(
                            'تعذّر الحفظ المحلي. احتفظ بالرسالة وأعد المحاولة.',
                          ),
                        if (!inHistory) ...[
                          panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 14,
                              children: [
                                title('رسالة واتساب'),
                                TextField(
                                  controller: sender,
                                  focusNode: senderFocus,
                                  decoration: InputDecoration(
                                    labelText: 'اسم المُبلّغ من الموقع',
                                    errorText: sourceError
                                        ? 'أدخل اسم المُبلّغ.'
                                        : null,
                                  ),
                                  onChanged: (_) => draft(),
                                ),
                              ],
                            ),
                          ),
                          panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 8,
                              children: [
                                title('الأجهزة الواردة في الرسالة'),
                                ExpansionTile(
                                  tilePadding: EdgeInsets.zero,
                                  title: const Text('نقاط العيّنة (٧)'),
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final p in points)
                                          ActionChip(
                                            label: Text(p.code),
                                            onPressed: () {
                                              final empty = entries
                                                  .where(
                                                    (e) => e.point.text
                                                        .trim()
                                                        .isEmpty,
                                                  )
                                                  .firstOrNull;
                                              if (empty != null) {
                                                choose(empty, p);
                                              } else {
                                                final e = Entry();
                                                entries.add(e);
                                                choose(e, p);
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                for (final (i, e) in entries.indexed) row(e, i),
                              ],
                            ),
                          ),
                        ] else
                          panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 10,
                              children: [
                                title('التحديثات المحفوظة على هذا المتصفح'),
                                if (history.isEmpty)
                                  const Text(
                                    'لا توجد تحديثات مسجّلة في التجربة.',
                                  ),
                                for (final h in history.take(visible))
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: const BoxDecoration(
                                      border: Border(
                                        top: BorderSide(color: hairline),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 6,
                                      children: [
                                        Wrap(
                                          spacing: 12,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              '${h['point']}  ·  ${h['stage']}',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleMedium,
                                            ),
                                            pill(
                                              h['status']!,
                                              pending: h['status'] != 'مُسجّل',
                                            ),
                                          ],
                                        ),
                                        Wrap(
                                          spacing: 20,
                                          runSpacing: 4,
                                          children: [
                                            RecordValue(
                                              label: 'تاريخ التنفيذ',
                                              value: h['date']!,
                                            ),
                                            RecordValue(
                                              label: 'المُبلّغ',
                                              value: h['sender']!,
                                            ),
                                            if (h['note']!.isNotEmpty)
                                              RecordValue(
                                                label: h['stage'] == certificate
                                                    ? 'مرجع المحضر'
                                                    : 'ملاحظات',
                                                value: h['note']!,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                if (history.length > visible)
                                  OutlinedButton(
                                    onPressed: () =>
                                        setState(() => visible += 10),
                                    child: const Text('عرض المزيد'),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!inHistory)
              SizedBox(
                width: double.infinity,
                child: ActionFooter(
                  actions: [
                    OutlinedButton.icon(
                      onPressed: working ? null : add,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة سطر'),
                    ),
                    FilledButton(
                      onPressed: working ? null : save,
                      child: const Text('حفظ ومتابعة'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
