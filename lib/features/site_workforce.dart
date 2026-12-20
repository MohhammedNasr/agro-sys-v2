import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../core/design.dart';
import '../core/workspace.dart';
import '../core/workspace_route.dart';
import 'caravan_plan.dart';
part 'caravan_dialogs.dart';

typedef _Row = Map<String, dynamic>;
const _categories = {
  'A': 'إدارة',
  'GS': 'خدمات عامة',
  'T': 'فنيون ومشرفون',
  'W': 'عمال',
  'D': 'سائقون',
};
const _states = {
  'complete': 'مكتمل',
  'open': 'ينقصه انصراف',
  'conflict': 'يحتاج مراجعة',
  'present': 'حضور معتمد',
  'leave': 'إجازة',
  'excused': 'غياب بإذن',
  'absent': 'غياب',
  'unrecorded': 'لم يُسجّل',
};
final _cairo = (() {
  zones.initializeTimeZones();
  return tz.getLocation('Africa/Cairo');
})();
String _two(int i) => i.toString().padLeft(2, '0');
String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';
String _clock(dynamic value) {
  if (value == null) return '—';
  final t = tz.TZDateTime.from(DateTime.parse(value.toString()), _cairo);
  return '${_two(t.hour)}:${_two(t.minute)}';
}

String _localStamp(dynamic value) {
  if (value == null) return '';
  final t = tz.TZDateTime.from(DateTime.parse(value.toString()), _cairo);
  return '${_date(t)} ${_clock(value)}';
}

String? _utc(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final s = value.trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(s)) {
    throw const FormatException('اكتب التاريخ والوقت مثل 2026-12-05 08:30');
  }
  final v = DateTime.parse('${s.replaceAll(' ', 'T')}Z');
  final t = tz.TZDateTime(_cairo, v.year, v.month, v.day, v.hour, v.minute);
  if (_localStamp(t.toUtc().toIso8601String()) != s) {
    throw const FormatException('التاريخ أو الوقت غير صالح');
  }
  return t.toUtc().toIso8601String();
}

String _error(Object e) {
  if (e is FormatException) return e.message;
  final s = e.toString();
  if (s.contains('stale_version')) {
    return 'عُدّل السجل أثناء العمل. أغلق النافذة وحدّث السجل.';
  }
  if (s.contains('housing_in_use')) {
    return 'انقل المقيمين وراجع بنود التسكين المعلّقة أولًا.';
  }
  if (s.contains('unit_not_livable') || s.contains('unit_archived')) {
    return 'الوحدة غير متاحة للتسكين.';
  }
  if (s.contains('invalid_unit')) return 'أكمل بيانات الوحدة وراجع الأعداد.';
  if (s.contains('unit_full')) return 'اكتملت سعة الكرفان.';
  if (s.contains('already_housed')) {
    return 'العامل مسكّن بالفعل في هذا الكرفان.';
  }
  if (s.contains('worker_already_matched')) {
    return 'رُبط هذا العامل بسطر آخر من كشف التسكين.';
  }
  if (s.contains('23505')) return 'هذا السجل موجود بالفعل.';
  if (s.contains('42501')) return 'لا توجد صلاحية لتنفيذ الإجراء.';
  return 'تعذّر إتمام الطلب. راجع القيم والاتصال ثم أعد المحاولة.';
}

class SiteWorkforcePage extends StatefulWidget {
  const SiteWorkforcePage({
    super.key,
    required this.controller,
    required this.section,
    required this.onOpen,
    this.siteId,
    this.unitId,
  });
  final WorkspaceController controller;
  final WorkspaceSection section;
  final String? siteId, unitId;
  final void Function(
    WorkspaceSection section, {
    String? siteId,
    String? unitId,
  })
  onOpen;
  @override
  State<SiteWorkforcePage> createState() => _WorkforceState();
}

abstract class SiteWorkforcePageState extends State<SiteWorkforcePage> {
  Future<bool> refreshRegister();
}

class _WorkforceState extends SiteWorkforcePageState
    with VisibleWorkspacePage<SiteWorkforcePage> {
  @override
  void refreshOnReturn() {
    if (site != null) unawaited(_load());
  }

  SupabaseClient get db => widget.controller.repository.client;
  String get company => widget.controller.company.id;
  String get table => widget.section.relation!;
  String search = '';
  _Row? site, currentUnit;
  List<_Row> rows = [];
  int page = 0, generation = 0;
  bool loading = true, next = false;
  String? problem;
  DateTime sheetDay = tz.TZDateTime.now(_cairo);
  DateTime? from, to;
  Timer? debounce;
  final searchBox = TextEditingController();
  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    debounce?.cancel();
    searchBox.dispose();
    super.dispose();
  }

  @override
  Future<bool> refreshRegister() async {
    if (loading) return false;
    if (site == null) {
      await _start();
    } else {
      await _load();
    }
    return mounted && problem == null;
  }

  Future<void> _start() async {
    try {
      var sites = db
          .from('wf_sites')
          .select('id,name')
          .eq('company_id', company);
      if (widget.siteId != null) sites = sites.eq('id', widget.siteId!);
      final list = await sites.order('name').order('id').limit(1);
      if (!mounted) return;
      site = list.firstOrNull;
      if (widget.siteId != null && site == null) {
        throw const FormatException('هذا الموقع غير متاح.');
      }
      if (widget.unitId != null &&
          (widget.section == WorkspaceSection.matches ||
              widget.section == WorkspaceSection.residents)) {
        if (site == null) throw const FormatException('هذا الموقع غير متاح.');
        final unit = await db
            .from('wf_units')
            .select('id,name')
            .eq('company_id', company)
            .eq('site_id', site!['id'])
            .eq('id', widget.unitId!)
            .maybeSingle();
        if (!mounted) return;
        if (unit == null) throw const FormatException('هذه الوحدة غير متاحة.');
        currentUnit = unit;
      }
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          problem = _error(e);
        });
      }
    }
  }

  void _open(WorkspaceSection section, {_Row? unit}) {
    widget.onOpen(
      section,
      siteId: unit == null ? widget.siteId : site?['id'],
      unitId: unit?['id'],
    );
  }

  Future<void> _load() async {
    final id = ++generation;
    if (site == null) {
      setState(() {
        loading = false;
        problem = null;
      });
      return;
    }
    setState(() {
      loading = true;
      problem = null;
    });
    try {
      late final List<_Row> result;
      if (table == 'sheet') {
        final data = await db.rpc(
          'wf_sheet_page',
          params: {
            'p_company': company,
            'p_site': site!['id'],
            'p_day': _date(sheetDay),
            'p_search': search,
            'p_skip': page * 20,
            'p_take': 21,
          },
        );
        result = List<_Row>.from(data);
      } else {
        var q = db
            .from(table)
            .select()
            .eq('company_id', company)
            .eq('site_id', site!['id']);
        if (table == 'wf_unmatched' && widget.unitId != null) {
          q = q.eq('unit_id', widget.unitId!);
        }
        if (table == 'wf_residents' && widget.unitId != null) {
          q = q.eq('unit_id', widget.unitId!).isFilter('exited', null);
        }
        if (search.isNotEmpty) {
          q = q.ilike(
            table == 'wf_devices' ? 'name' : 'search_text',
            '%${search.replaceAll('%', r'\%').replaceAll('_', r'\_')}%',
          );
        }
        if (table == 'wf_days') {
          if (from != null) q = q.gte('day', _date(from!));
          if (to != null) q = q.lte('day', _date(to!));
        }
        final sort = switch (table) {
          'wf_people' => 'serial',
          'wf_residents' => 'entered',
          'wf_unmatched' => 'source_row',
          'wf_days' => 'day',
          _ => 'name',
        };
        var sorted = q.order(
          sort,
          ascending: table != 'wf_days' && table != 'wf_residents',
        );
        sorted = sorted.order(table == 'wf_days' ? 'worker_id' : 'id');
        result = await sorted.range(page * 20, page * 20 + 20);
      }
      if (mounted && id == generation) {
        if (result.isEmpty && page > 0) {
          page = 0;
          return await _load();
        }
        setState(() {
          rows = result.take(20).toList();
          next = result.length > 20;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && id == generation) {
        setState(() {
          loading = false;
          problem = _error(e);
        });
      }
    }
  }

  Future<_Row?> _pick(
    String relation,
    String title, {
    BuildContext? origin,
    Future<bool> Function(BuildContext, _Row)? onSelect,
  }) => showWorkspaceDialog<_Row>(
    context: origin ?? context,
    builder: (_) => _RecordPicker(
      onSelect: onSelect,
      db: db,
      company: company,
      site: site?['id'],
      relation: relation,
      title: title,
    ),
  );
  Future<dynamic> _write(String action, String request, _Row data) => db.rpc(
    'wf_manage',
    params: {
      'p_company': company,
      'p_request': request,
      'p_action': action,
      'p_data': {'site': site?['id'], ...data},
    },
  );
  Future<_Row?> _form(
    String title,
    List<_Field> fields,
    Future<_Row> Function(Map<String, String>, String) save, {
    String? draft,
    BuildContext? origin,
  }) async {
    if (origin != null &&
        (!origin.mounted || ModalRoute.isCurrentOf(origin) != true)) {
      return null;
    }
    final result = await showWorkspaceDialog<_Row>(
      context: origin ?? context,
      builder: (_) => _Edit(
        title: title,
        fields: fields,
        save: save,
        draftKey: draft == null
            ? null
            : 'wf:${db.auth.currentUser?.id}:$company:${site?['id']}:$draft',
      ),
    );
    if (result != null && mounted) {
      showFeedback(context, 'تم الحفظ');
      await _load();
    }
    return result;
  }

  Future<void> _addSite() async {
    final r = await _form('إضافة موقع', [
      const _Field('name', 'اسم الموقع'),
    ], (v, id) async => Map.from(await _write('site', id, v)));
    if (r != null && mounted) {
      widget.onOpen(widget.section, siteId: r['id']);
    }
  }

  Future<bool> _worker([_Row? r, BuildContext? origin]) async {
    final saved = await _form(
      r == null ? 'إضافة موظف' : 'تعديل بيانات العامل',
      [
        _Field('name', 'اسم العامل', start: r?['name']),
        _Field('job', 'المسمى الوظيفي', start: r?['job']),
        _Field(
          'category',
          'التصنيف',
          choices: _categories,
          start: r?['category'] ?? 'W',
        ),
        _Field(
          'work',
          'أيام العمل',
          number: true,
          start: r?['work_days']?.toString(),
        ),
        _Field(
          'rest',
          'أيام الراحة',
          number: true,
          start: r?['rest_days']?.toString(),
        ),
      ],
      (v, id) async => Map.from(
        await _write('worker', id, {
          ...v,
          if (r != null) ...{'worker': r['id'], 'version': r['version']},
        }),
      ),
      draft: r == null ? 'worker' : null,
      origin: origin,
    );
    return saved != null;
  }

  Future<bool> _unit([_Row? existing, BuildContext? origin]) async {
    final saved = await showWorkspaceDialog<bool>(
      context: origin ?? context,
      builder: (_) => _CaravanEditor(
        db: db,
        company: company,
        site: site!['id'],
        unit: existing,
      ),
    );
    if (saved == true && mounted) {
      showFeedback(context, 'تم حفظ الكرفان');
      await _load();
    }
    return saved == true;
  }

  Future<void> _plan(_Row row) async {
    final result = await showWorkspaceDialog<(String, _Row)>(
      context: context,
      builder: (_) => _CaravanPlanDialog(
        edit: (ctx, u) => _unit(u, ctx),
        assign: (ctx, u) => _house(unit: u, origin: ctx),
        db: db,
        company: company,
        site: site!['id'],
        id: row['id'],
      ),
    );
    if (!mounted || result == null) return;
    final (action, unit) = result;
    switch (action) {
      case 'residents':
        _open(WorkspaceSection.residents, unit: unit);
      case 'deleted':
        showFeedback(context, 'تم حذف الكرفان');
        await _load();
    }
  }

  Future<bool> _house({
    _Row? worker,
    _Row? source,
    _Row? unit,
    bool release = false,
    BuildContext? origin,
  }) async {
    if (worker == null) {
      final selected = await _pick(
        'wf_people',
        source == null
            ? 'اختيار العامل'
            : "مطابقة ${source['source_name']} · ${source['unit_name']}",
        origin: origin,
        onSelect: (ctx, w) => _house(
          worker: w,
          source: source,
          unit: unit,
          release: release,
          origin: ctx,
        ),
      );
      return selected != null;
    }
    final relocate = source != null && source['use_kind'] != 'residential';
    if (!release && unit == null && (source == null || relocate)) {
      final selected = await _pick(
        'wf_homes',
        'اختيار الكرفان',
        origin: origin,
        onSelect: (ctx, u) =>
            _house(worker: worker, source: source, unit: u, origin: ctx),
      );
      return selected != null;
    }
    final w = worker;
    try {
      final old = await db
          .from('wf_residents')
          .select()
          .eq('site_id', site!['id'])
          .eq('worker_id', w['id'])
          .isFilter('exited', null)
          .maybeSingle();
      if (!mounted || (origin != null && !origin.mounted)) return false;
      if (release && old == null) {
        showFeedback(context, 'العامل غير مسكّن حاليًا', error: true);
        return false;
      }
      final u = unit;
      final title = release
          ? 'إخلاء السكن'
          : source != null
          ? 'اعتماد مطابقة الكشف'
          : 'تسكين العامل';
      final saved = await _form(
        '$title · ${w['name']}',
        [
          _Field.info(
            'الكرفان',
            caravanName(
              release
                  ? old!['unit_name']
                  : (u?['name'] ?? source!['unit_name']),
            ),
          ),
          if (relocate)
            _Field.info('الوحدة في الكشف', caravanName(source['unit_name'])),
          if (old != null && !release)
            _Field.info('السكن السابق', caravanName(old['unit_name'])),
          if (source != null)
            _Field.info('الاسم في الكشف', source['source_name']),
          if (!release) ...[
            _Field(
              'bed',
              'سرير',
              choices: const {'yes': 'متوفر', 'no': 'غير متوفر'},
              start: (source?['bed'] ?? true) ? 'yes' : 'no',
              readOnly: source != null,
            ),
            _Field(
              'mattress',
              'مرتبة',
              choices: const {'yes': 'متوفرة', 'no': 'غير متوفرة'},
              start: (source?['mattress'] ?? true) ? 'yes' : 'no',
              readOnly: source != null,
            ),
          ],
        ],
        (v, id) async => Map.from(
          relocate
              ? await db.rpc(
                  'wf_match_relocated_home',
                  params: {
                    'p_company': company,
                    'p_request': id,
                    'p_data': {
                      'site': site!['id'],
                      'worker': w['id'],
                      'unit': u!['id'],
                      'source': source['id'],
                      'previous': old?['id'],
                    },
                  },
                )
              : await _write(release ? 'release' : 'assign', id, {
                  'worker': w['id'],
                  'previous': old?['id'],
                  'unit': u?['id'],
                  'source': source?['id'],
                  'bed': v['bed'] == 'yes',
                  'mattress': v['mattress'] == 'yes',
                }),
        ),
        origin: origin,
      );
      return saved != null;
    } catch (e) {
      if (mounted) showFeedback(context, _error(e), error: true);
      return false;
    }
  }

  Future<void> _token(
    String title,
    String value, [
    BuildContext? origin,
  ]) async {
    if (!mounted || (origin != null && !origin.mounted)) return;
    await showWorkspaceDialog<void>(
      context: origin ?? context,
      builder: (ctx) => AlertDialog(
        title: PopupHeading(title: title, onClose: () => Navigator.pop(ctx)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ui('الصلاحية ١٥ دقيقة. أدخل الرمز على جهاز الموقع.')),
              const SizedBox(height: 12),
              SelectableText(
                value,
                textDirection: TextDirection.ltr,
                maxLines: 4,
              ),
            ],
          ),
        ),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (ctx.mounted) showFeedback(ctx, 'تم نسخ الرمز');
            },
            icon: const Icon(Icons.copy),
            label: Text(ui('نسخ الرمز')),
          ),
        ],
      ),
    );
  }

  Future<_Row> _issue(
    String id,
    String token, {
    String? name,
    String? worker,
  }) async {
    return Map.from(
      await db.rpc(
        'wf_issue',
        params: {
          'p_company': company,
          'p_site': site!['id'],
          'p_request': id,
          'p_worker': worker,
          'p_name': name,
          'p_token': token,
        },
      ),
    );
  }

  Future<void> _device() async {
    final token = const Uuid().v4();
    final r = await _form('ربط جهاز حضور', [
      const _Field('name', 'اسم الجهاز'),
    ], (v, id) => _issue(id, token, name: v['name']));
    if (r == null) return;
    final code = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'device': r['id'],
          'token': token,
          'url': const String.fromEnvironment('SUPABASE_URL'),
          'apiKey': const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
        }),
      ),
    );
    await _token('رمز ربط الجهاز', code);
  }

  Future<bool> _face(_Row w, bool forget, BuildContext origin) async {
    final token = const Uuid().v4();
    final r = await _form(
      forget ? 'سحب تسجيل الوجه' : 'إذن تسجيل الوجه',
      [_Field.info('العامل', "${w['code']} · ${w['name']}")],
      (v, id) async => forget
          ? Map.from(await _write('forget', id, {'worker': w['id']}))
          : await _issue(id, token, worker: w['id']),
      origin: origin,
    );
    if (!forget && r != null) {
      if (origin.mounted) await _token('رمز تسجيل وجه العامل', token, origin);
    }
    return r != null;
  }

  Future<void> _manual() async {
    await _pick(
      'wf_people',
      'اختيار العامل',
      onSelect: (ctx, w) async {
        final saved = await _form(
          'تسجيل حركة يدويًا',
          [
            _Field.info('العامل', w['name']),
            const _Field(
              'direction',
              'الحركة',
              choices: {'in': 'حضور', 'out': 'انصراف'},
              start: 'in',
            ),
            _Field(
              'at',
              'التاريخ والوقت بتوقيت القاهرة',
              start: _localStamp(DateTime.now().toUtc().toIso8601String()),
            ),
            const _Field('reason', 'سبب التسجيل اليدوي'),
          ],
          (v, id) async => Map.from(
            await _write('manual', id, {
              'worker': w['id'],
              'at': _utc(v['at']),
              'direction': v['direction'],
              'reason': v['reason'],
            }),
          ),
          origin: ctx,
        );
        return saved != null;
      },
    );
  }

  Future<bool> _review([_Row? row, BuildContext? origin]) async {
    if (row != null) {
      return _reviewDay(row['worker_id'], row['name'], row['day'], origin);
    }
    final selected = await _pick(
      'wf_people',
      'اختيار العامل',
      origin: origin,
      onSelect: (ctx, w) async {
        final confirmed = await _calendar(
          null,
          origin: ctx,
          onConfirm: (dateContext, day) =>
              _reviewDay(w['id'], w['name'], _date(day), dateContext),
        );
        return confirmed != null;
      },
    );
    return selected != null;
  }

  Future<bool> _reviewDay(
    String wid,
    String name,
    String date,
    BuildContext? origin,
  ) async {
    try {
      final current = await db
          .from('wf_days')
          .select()
          .eq('site_id', site!['id'])
          .eq('worker_id', wid)
          .eq('day', date)
          .maybeSingle();
      final previous = await db
          .from('wf_reviews')
          .select('id')
          .eq('site_id', site!['id'])
          .eq('worker_id', wid)
          .eq('day', date)
          .order('reviewed_at', ascending: false)
          .order('id', ascending: false)
          .limit(1);
      if (!mounted || (origin != null && !origin.mounted)) return false;
      final saved = await _form(
        'مراجعة يوم العامل',
        [
          _Field.info('العامل', name),
          _Field.info('تاريخ العمل', date),
          _Field(
            'status',
            'القرار',
            choices: const {
              'present': 'حضور معتمد',
              'leave': 'إجازة',
              'excused': 'غياب بإذن',
              'absent': 'غياب',
            },
            start: ['leave', 'excused', 'absent'].contains(current?['status'])
                ? current!['status']
                : 'present',
          ),
          _Field(
            'first',
            'الحضور بتوقيت القاهرة',
            optional: true,
            start: _localStamp(current?['first_in']),
          ),
          _Field(
            'last',
            'الانصراف بتوقيت القاهرة',
            optional: true,
            start: _localStamp(current?['last_out']),
          ),
          const _Field('reason', 'سبب القرار'),
        ],
        (v, id) async {
          final present = v['status'] == 'present',
              first = present ? _utc(v['first']) : null,
              last = present ? _utc(v['last']) : null;
          if (present &&
              (first == null ||
                  last == null ||
                  DateTime.parse(last).isBefore(DateTime.parse(first)))) {
            throw const FormatException('راجع وقتي الحضور والانصراف');
          }
          return Map.from(
            await _write('review', id, {
              'worker': wid,
              'day': date,
              'first': first,
              'last': last,
              'status': v['status'],
              'reason': v['reason'],
              'previous_review': previous.firstOrNull?['id'],
              'count': current?['event_count'] ?? 0,
            }),
          );
        },
        origin: origin,
      );
      return saved != null;
    } catch (e) {
      if (mounted) showFeedback(context, _error(e), error: true);
      return false;
    }
  }

  Future<bool> _sheet(_Row r, BuildContext origin) async {
    final n = r['sheet'] as _Row? ?? {};
    final saved = await _form(
      'بيانات الكشف · ${r['name']}',
      [
        _Field.info('اليوم', r['day']),
        _Field(
          'location',
          'مكان العمل داخل الموقع',
          optional: true,
          start: n['location'],
        ),
        _Field(
          'meal',
          'الإعاشة',
          choices: const {
            'unknown': 'غير مسجّلة',
            'yes': 'صُرفت',
            'no': 'لم تُصرف',
          },
          start: n['meal'] == null
              ? 'unknown'
              : n['meal']
              ? 'yes'
              : 'no',
        ),
        _Field(
          'left',
          'خروج أثناء الدوام (HH:mm)',
          optional: true,
          start: n['left_at']?.toString().substring(0, 5),
        ),
        _Field(
          'returned',
          'عودة أثناء الدوام (HH:mm)',
          optional: true,
          start: n['returned_at']?.toString().substring(0, 5),
        ),
        _Field(
          'late',
          'دقائق التأخير',
          optional: true,
          start: n['late_minutes']?.toString(),
        ),
        _Field(
          'deduction',
          'الخصم كما سجّله المدير',
          optional: true,
          start: n['deduction'],
        ),
        _Field(
          'signature',
          'مرجع التوقيع الورقي',
          optional: true,
          start: n['signature_ref'],
        ),
      ],
      (v, id) async {
        for (final key in ['left', 'returned']) {
          if (v[key]!.isNotEmpty &&
              !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v[key]!)) {
            throw const FormatException('اكتب الوقت بصيغة 08:30');
          }
        }
        final late = int.tryParse(v['late']!);
        if (v['late']!.isNotEmpty &&
            (late == null || late < 0 || late > 1440)) {
          throw const FormatException('راجع دقائق التأخير');
        }
        await db.rpc(
          'wf_save_sheet',
          params: {
            'p_company': company,
            'p_site': r['site_id'],
            'p_worker': r['worker_id'],
            'p_day': r['day'],
            'p_request': id,
            'p_previous': n['id'],
            'p_data': {
              ...v,
              'meal': v['meal'] == 'unknown' ? null : v['meal'] == 'yes',
            },
          },
        );
        return {'id': id};
      },
      draft: 'sheet:${r['day']}:${r['worker_id']}:${n['id'] ?? 'new'}',
      origin: origin,
    );
    return saved != null;
  }

  Future<DateTime?> _calendar(
    DateTime? initial, {
    String title = 'اختيار التاريخ',
    BuildContext? origin,
    Future<bool> Function(BuildContext, DateTime)? onConfirm,
  }) => showWorkspaceDialog<DateTime>(
    context: origin ?? context,
    builder: (_) => WorkspaceDateDialog(
      title: title,
      onConfirm: onConfirm,
      initialDate: initial ?? tz.TZDateTime.now(_cairo),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    ),
  );
  Future<void> _openKiosk() async {
    const configured = String.fromEnvironment('KIOSK_WEB_URL');
    final uri = configured.isNotEmpty
        ? Uri.tryParse(configured)
        : kIsWeb
        ? Uri.base.resolve('kiosk/')
        : null;
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        showFeedback(
          context,
          'افتح مسار /kiosk/ في متصفح جهاز الموقع.',
          error: true,
        );
      }
    }
  }

  Map<String, (String, IconData)> _choices(_Row r) => switch (table) {
    'wf_people' => const {
      'edit': ('تعديل بيانات العامل', Icons.edit_outlined),
      'house': ('تسكين أو نقل', Icons.home_outlined),
      'enroll': ('إذن تسجيل الوجه', Icons.face_outlined),
      'forget': ('سحب تسجيل الوجه', Icons.person_remove_outlined),
    },
    'wf_homes' => const {'plan': ('المخطط الداخلي', Icons.map_outlined)},
    'wf_unmatched' => const {'match': ('مطابقة مع عامل', Icons.link)},
    'wf_residents' =>
      r['exited'] == null
          ? const {
              'move': ('نقل إلى كرفان', Icons.home_outlined),
              'release': ('إخلاء السكن', Icons.logout),
            }
          : const {},
    'sheet' => const {
      'sheet': ('بيانات الكشف', Icons.edit_outlined),
      'events': ('حركات الأجهزة والقرارات', Icons.history),
      'review': ('مراجعة اليوم', Icons.fact_check_outlined),
    },
    'wf_days' => const {
      'events': ('حركات الأجهزة والقرارات', Icons.history),
      'review': ('مراجعة اليوم', Icons.fact_check_outlined),
    },
    _ =>
      r['active'] == true
          ? const {'revoke': ('إيقاف الجهاز', Icons.block)}
          : const {},
  };

  Future<void> _actions(_Row r) async {
    if (table == 'wf_homes') {
      await _plan(r);
      return;
    }
    final choices = _choices(r);
    if (choices.isEmpty) return;
    bool opening = false;
    await showWorkspaceDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => PopScope(
          canPop: !opening,
          child: Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupHeading(
                      title: r['source_name'] ?? r['name'] ?? 'الإجراءات',
                      onClose: opening ? null : () => Navigator.pop(ctx),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          spacing: 8,
                          children: [
                            for (final item in choices.entries)
                              WorkspaceOption(
                                label: item.value.$1,
                                icon: item.value.$2,
                                destructive: const {
                                  'forget',
                                  'release',
                                  'revoke',
                                }.contains(item.key),
                                onPressed: () async {
                                  if (opening) return;
                                  change(() => opening = true);
                                  try {
                                    final saved = await _runAction(
                                      r,
                                      item.key,
                                      ctx,
                                    );
                                    if (saved &&
                                        ctx.mounted &&
                                        ModalRoute.isCurrentOf(ctx) == true) {
                                      Navigator.pop(ctx);
                                    }
                                  } finally {
                                    if (ctx.mounted) {
                                      change(() => opening = false);
                                    }
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _runAction(_Row r, String action, BuildContext origin) async {
    switch (action) {
      case 'edit':
        return _worker(r, origin);
      case 'house':
        return _house(worker: r, origin: origin);
      case 'move':
      case 'release':
        return _house(
          origin: origin,
          worker: {'id': r['worker_id'], 'name': r['name']},
          release: action == 'release',
        );
      case 'match':
        return _house(source: r, origin: origin);
      case 'enroll':
      case 'forget':
        return _face(r, action == 'forget', origin);
      case 'sheet':
        return _sheet(r, origin);
      case 'review':
        return _review(r, origin);
      case 'events':
        await showWorkspaceDialog<void>(
          context: origin,
          builder: (_) => _DayLog(db: db, row: r),
        );
        return false;
      case 'revoke':
        final saved = await _form(
          'إيقاف جهاز الحضور',
          [_Field.info('الجهاز', r['name'])],
          (v, id) async =>
              Map.from(await _write('revoke_device', id, {'device': r['id']})),
          origin: origin,
        );
        return saved != null;
      default:
        return false;
    }
  }

  List<String> get _headers => switch (table) {
    'wf_people' => [
      'الكود',
      'كود التصنيف',
      'اسم العامل',
      'المسمى الوظيفي',
      'التصنيف',
      'أيام العمل',
      'أيام الراحة',
    ],
    'wf_homes' => [
      'اسم الوحدة',
      'الكود',
      'النوع',
      'الطول',
      'الموقع',
      'السراير',
      'المقيمون',
      'السراير الفاضية',
      'الحمامات',
      'بانتظار المطابقة',
    ],
    'wf_residents' => ['العامل', 'الكرفان', 'من', 'إلى', 'التجهيز'],
    'wf_unmatched' => ['سطر الكشف', 'الاسم في الكشف', 'المسمى', 'الكرفان'],
    'sheet' => ['العامل', 'الكود', 'الحضور', 'الانصراف', 'الحالة', 'الإعاشة'],
    'wf_days' => [
      'العامل',
      'اليوم',
      'الحضور',
      'الانصراف',
      'الحالة',
      'التسجيلات المكررة',
    ],
    _ => ['الجهاز', 'الحالة'],
  };
  List<String> _cells(_Row r) => switch (table) {
    'wf_people' => [
      r['code'],
      r['classified'],
      r['name'],
      r['job'],
      _categories[r['category']]!,
      '${r['work_days']}',
      '${r['rest_days']}',
    ],
    'wf_homes' => [
      caravanName(r['name']),
      r['code'] ?? '—',
      ui(caravanUses[r['use_kind']] ?? '—'),
      r['length_m'] == null ? '—' : caravanLength(r['length_m']),
      r['location'] ?? '—',
      caravanCount(r['capacity']),
      '${r['occupied']}',
      caravanVacancies(r),
      caravanCount(r['bathrooms']),
      '${r['pending']}',
    ],
    'wf_residents' => [
      r['name'],
      caravanName(r['unit_name']),
      _localStamp(r['entered']),
      r['exited'] == null ? ui('حالي') : _localStamp(r['exited']),
      [if (r['bed']) ui('سرير'), if (r['mattress']) ui('مرتبة')].join(' + '),
    ],
    'wf_unmatched' => [
      '${r['source_row']}',
      r['source_name'],
      r['source_job'],
      caravanName(r['unit_name']),
    ],
    'sheet' => [
      r['name'],
      r['code'],
      _clock(r['first_in']),
      _clock(r['last_out']),
      _states[r['status']] ?? '—',
      r['sheet']?['meal'] == null
          ? '—'
          : r['sheet']['meal']
          ? 'نعم'
          : 'لا',
    ],
    'wf_days' => [
      r['name'],
      r['day'],
      _clock(r['first_in']),
      _clock(r['last_out']),
      _states[r['status']] ?? '—',
      '${r['repeats'] ?? 0}',
    ],
    _ => [
      r['name'],
      r['active'] == false
          ? 'موقوف'
          : r['paired_at'] == null
          ? 'بانتظار الربط'
          : 'مرتبط',
    ],
  };
  Widget _button(
    String text,
    IconData icon,
    VoidCallback fn, {
    bool primary = false,
  }) {
    final glyph = Icon(icon, size: 18);
    return primary
        ? FilledButton.icon(onPressed: fn, icon: glyph, label: Text(ui(text)))
        : OutlinedButton.icon(
            onPressed: fn,
            icon: glyph,
            label: Text(ui(text)),
          );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final housing = widget.section == WorkspaceSection.housing;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Semantics(
              container: true,
              headingLevel: 1,
              child: Text(
                ui(widget.section.registerTitle!),
                style: theme.textTheme.headlineMedium,
              ),
            ),
            if (!housing)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (site != null)
                    _button(
                      site!['name'],
                      Icons.location_on_outlined,
                      () async {
                        final s = await _pick('wf_sites', 'اختيار الموقع');
                        if (s != null && mounted) {
                          if (site!['id'] != s['id']) {
                            widget.onOpen(widget.section, siteId: s['id']);
                          }
                        }
                      },
                    ),
                  if ((site == null && !loading) ||
                      widget.section == WorkspaceSection.workforce)
                    _button(
                      'إضافة موقع',
                      Icons.add_location_alt_outlined,
                      _addSite,
                      primary: site == null,
                    ),
                ],
              ),
          ],
        ),
        if (site != null) ...[
          const SizedBox(height: 14),
          if (currentUnit != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InputChip(
                label: Text(
                  "${ui(table == 'wf_unmatched' ? 'مطابقة الكشف' : 'المقيمون')} · ${caravanName(currentUnit!['name'])}",
                ),
                onDeleted: () => _open(widget.section),
              ),
            ),
          if (!housing) const Divider(height: 28),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 255,
                child: TextField(
                  controller: searchBox,
                  decoration: InputDecoration(
                    labelText: uiOpt('بحث في السجل'),
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    debounce?.cancel();
                    debounce = Timer(const Duration(milliseconds: 240), () {
                      if (mounted) {
                        search = v.trim();
                        page = 0;
                        _load();
                      }
                    });
                  },
                ),
              ),
              if (table == 'wf_people')
                _button(
                  'إضافة موظف',
                  Icons.person_add_alt,
                  _worker,
                  primary: true,
                ),
              if (table == 'wf_homes')
                _button(
                  'إضافة كرفان',
                  Icons.add_home_outlined,
                  _unit,
                  primary: true,
                ),
              if (table == 'wf_residents')
                _button(
                  'تسكين عامل',
                  Icons.bed_outlined,
                  () => _house(),
                  primary: true,
                ),
              if (table == 'sheet') ...[
                _button(_date(sheetDay), Icons.calendar_month, () async {
                  final d = await _calendar(sheetDay, title: 'تاريخ كشف اليوم');
                  if (d != null && mounted) {
                    sheetDay = d;
                    page = 0;
                    _load();
                  }
                }),
                _button('حركة يدوية', Icons.more_time, _manual),
              ],
              if (widget.section == WorkspaceSection.attendance)
                _button(
                  'سجل الحضور',
                  Icons.history,
                  () => _open(WorkspaceSection.attendanceHistory),
                ),
              if (table == 'wf_days') ...[
                _button('حركة يدوية', Icons.more_time, _manual),
                _button('مراجعة يوم', Icons.fact_check_outlined, _review),
                for (final start in [true, false])
                  _button(
                    "${start ? 'من' : 'إلى'} ${(start ? from : to) == null ? '' : _date((start ? from : to)!)}",
                    Icons.date_range,
                    () async {
                      final date = await _calendar(
                        start ? from : to,
                        title: start ? 'من تاريخ' : 'إلى تاريخ',
                      );
                      if (date == null || !context.mounted) return;
                      if (start && to != null && date.isAfter(to!) ||
                          !start && from != null && date.isBefore(from!)) {
                        showFeedback(
                          context,
                          'راجع ترتيب التاريخين',
                          error: true,
                        );
                        return;
                      }
                      if (start) {
                        from = date;
                      } else {
                        to = date;
                      }
                      page = 0;
                      _load();
                    },
                  ),
                if (from != null || to != null)
                  TextButton(
                    onPressed: () {
                      from = null;
                      to = null;
                      page = 0;
                      _load();
                    },
                    child: Text(ui('مسح الفترة')),
                  ),
              ],
              if (table == 'wf_devices') ...[
                _button(
                  'ربط جهاز حضور',
                  Icons.add_to_queue,
                  _device,
                  primary: true,
                ),
                _button('فتح محطة الحضور', Icons.open_in_new, _openKiosk),
              ],
              if (!housing)
                IconButton(
                  tooltip: uiOpt('تحديث السجل'),
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (rows.isNotEmpty)
            LayoutBuilder(
              builder: (ctx, bounds) =>
                  bounds.maxWidth < 650 && table != 'wf_homes'
                  ? Column(
                      children: [
                        for (final r in rows)
                          _MobileRecord(
                            title: r['source_name'] ?? r['name'],
                            headers: _headers,
                            values: _cells(r),
                            status: r['status'],
                            onTap: _choices(r).isEmpty
                                ? null
                                : () => _actions(r),
                          ),
                      ],
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: bounds.maxWidth),
                        child: DataTable(
                          showCheckboxColumn: false,
                          dataRowMinHeight: 52,
                          dataRowMaxHeight: double.infinity,
                          headingRowColor: const WidgetStatePropertyAll(
                            controlFill,
                          ),
                          columnSpacing: 22,
                          columns: [
                            DataColumn(
                              label: Text(
                                ui(table == 'wf_homes' ? 'المخطط' : 'إجراءات'),
                              ),
                            ),
                            for (final h in _headers)
                              DataColumn(
                                label: Text(
                                  ui(h),
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                          ],
                          rows: [
                            for (final r in rows)
                              DataRow(
                                onSelectChanged: _choices(r).isEmpty
                                    ? null
                                    : (_) => _actions(r),
                                cells: [
                                  DataCell(
                                    _choices(r).isEmpty
                                        ? const SizedBox.shrink()
                                        : CompactIconAction(
                                            tooltip: housing
                                                ? "${ui('المخطط')} · ${caravanName(r['name'])}"
                                                : uiOpt(
                                                    'إجراءات ${r['source_name'] ?? r['name']}',
                                                  ),
                                            onPressed: () => _actions(r),
                                            icon: table == 'wf_homes'
                                                ? Icons.map_outlined
                                                : Icons.more_horiz,
                                          ),
                                  ),
                                  for (final (index, v) in _cells(r).indexed)
                                    DataCell(
                                      (table == 'wf_days' ||
                                                  table == 'sheet') &&
                                              v == _states[r['status']]
                                          ? _Badge(v, r['status'])
                                          : Text(
                                              v,
                                              style:
                                                  table == 'wf_homes' &&
                                                      index == 0
                                                  ? const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      decoration: TextDecoration
                                                          .underline,
                                                    )
                                                  : null,
                                            ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
          if (!loading && problem == null && rows.isEmpty)
            Padding(
              padding: EdgeInsets.all(24),
              child: Text(ui('لا توجد سجلات')),
            ),
          WorkspacePager(
            page: page,
            hasNext: next,
            enabled: !loading,
            onChanged: (value) {
              page = value;
              _load();
            },
          ),
        ] else if (!loading && problem == null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              housing
                  ? bi(
                      'Add a site in Site workforce to start registering cabins.',
                      'أضف موقعًا من «العاملون بالموقع» لتسجيل الكرفانات.',
                    )
                  : ui('أضف أول موقع لتسجيل العاملين.'),
            ),
          ),
        if (loading) const LinearProgressIndicator(),
        if (problem != null)
          TextButton(
            onPressed:
                site == null || (widget.unitId != null && currentUnit == null)
                ? _start
                : _load,
            child: Text(ui('$problem إعادة المحاولة')),
          ),
      ],
    );
  }
}

class _MobileRecord extends StatelessWidget {
  const _MobileRecord({
    required this.title,
    required this.headers,
    required this.values,
    required this.status,
    required this.onTap,
  });
  final String title;
  final List<String> headers, values;
  final String? status;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      color: Colors.white,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: onTap == null ? hairline : controlBorder),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(ui(title), style: t.titleMedium)),
                  if (status != null)
                    _Badge(_states[status] ?? status!, status!),
                  if (onTap != null) const Icon(Icons.chevron_right),
                ],
              ),
              const Divider(),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  for (final pair in headers.indexed)
                    if (values[pair.$1] != title && pair.$2 != 'الحالة')
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            pair.$2,
                            style: t.labelMedium?.copyWith(color: mutedInk),
                          ),
                          Text(values[pair.$1], style: t.bodyMedium),
                        ],
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.status);
  final String text, status;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: switch (status) {
        'complete' || 'present' => const Color(0xffd5efde),
        'open' || 'conflict' => const Color(0xffffe9b7),
        _ => controlFill,
      },
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      child: Text(ui(text)),
    ),
  );
}

class _Field {
  const _Field(
    this.key,
    this.label, {
    this.start,
    this.choices,
    this.optional = false,
    this.number = false,
    this.readOnly = false,
  });
  const _Field.info(String label, String value)
    : this('', label, start: value, readOnly: true);
  final String key, label;
  final String? start;
  final Map<String, String>? choices;
  final bool optional, number, readOnly;
}

class _Edit extends StatefulWidget {
  const _Edit({
    required this.title,
    required this.fields,
    required this.save,
    this.draftKey,
  });
  final String title;
  final List<_Field> fields;
  final String? draftKey;
  final Future<_Row> Function(Map<String, String>, String) save;
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  final controls = <String, TextEditingController>{};
  String request = const Uuid().v4();
  bool busy = false, ready = false;
  String? error;
  SharedPreferences? prefs;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    for (final f in widget.fields) {
      values[f.key] = f.start ?? '';
    }
    if (widget.draftKey != null) {
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = prefs!.getString(widget.draftKey!);
      if (raw != null) {
        try {
          final cached = jsonDecode(raw);
          for (final k in values.keys.toList()) {
            if (cached['values'][k] is String) values[k] = cached['values'][k];
          }
          request = cached['id'] as String;
        } catch (_) {}
      }
    }
    for (final f in widget.fields) {
      if (!f.readOnly && f.choices == null) {
        controls[f.key] = TextEditingController(text: values[f.key]);
      }
    }
    setState(() => ready = true);
  }

  void _change(String key, String value) {
    values[key] = value;
    request = const Uuid().v4();
    if (prefs != null) {
      unawaited(
        prefs!.setString(
          widget.draftKey!,
          jsonEncode({'id': request, 'values': values}),
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.save({
        for (final v in values.entries) v.key: v.value.trim(),
      }, request);
      if (prefs != null) await prefs!.remove(widget.draftKey!);
      if (mounted) {
        setState(() => busy = false);
        Navigator.pop(context, result);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _error(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: PopupHeading(
        title: widget.title,
        guideStep: () {
          for (final field in widget.fields) {
            if (!field.readOnly &&
                !field.optional &&
                (values[field.key] ?? '').trim().isEmpty) {
              final name = ui(field.label);
              return bi('Complete $name.', 'أكمل $name.');
            }
          }
          return null;
        },
        onClose: busy ? null : () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 430,
        child: !ready
            ? const LinearProgressIndicator()
            : Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final f in widget.fields)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: f.readOnly
                            ? Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: RecordValue(
                                  label: f.label,
                                  value: f.choices?[f.start] ?? f.start ?? '—',
                                ),
                              )
                            : f.choices != null
                            ? DropdownButtonFormField<String>(
                                initialValue: values[f.key],
                                isExpanded: true,
                                barrierDismissible: false,
                                decoration: InputDecoration(
                                  labelText: uiOpt(f.label),
                                ),
                                items: [
                                  popupCloseMenuItem<String>(),
                                  for (final e in f.choices!.entries)
                                    DropdownMenuItem(
                                      value: e.key,
                                      child: Text(ui(e.value)),
                                    ),
                                ],
                                onChanged: busy
                                    ? null
                                    : (v) => _change(f.key, v!),
                              )
                            : TextFormField(
                                controller: controls[f.key],
                                enabled: !busy,
                                decoration: InputDecoration(
                                  labelText: uiOpt(f.label),
                                ),
                                maxLength: f.key == 'reason' ? 600 : null,
                                keyboardType: f.number
                                    ? TextInputType.number
                                    : null,
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return f.optional
                                        ? null
                                        : 'هذا الحقل مطلوب';
                                  }
                                  if (f.number) {
                                    final n = int.tryParse(v);
                                    if (n == null ||
                                        n < (f.key == 'rest' ? 0 : 1) ||
                                        n >
                                            (f.key == 'capacity'
                                                ? 1000
                                                : 365)) {
                                      return 'أدخل عددًا صحيحًا ضمن النطاق';
                                    }
                                  }
                                  return null;
                                },
                                onChanged: (v) => _change(f.key, v),
                              ),
                      ),
                    if (error != null)
                      Text(
                        ui(error!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        ActionFooter(
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(ui('إغلاق')),
            ),
            FilledButton(
              onPressed: busy || !ready ? null : _save,
              child: Text(ui(busy ? 'جارٍ الحفظ' : 'حفظ')),
            ),
          ],
        ),
      ],
    ),
  );
}

class _RecordPicker extends StatefulWidget {
  const _RecordPicker({
    required this.db,
    required this.company,
    required this.site,
    required this.relation,
    required this.title,
    this.onSelect,
  });
  final Future<bool> Function(BuildContext, _Row)? onSelect;
  final SupabaseClient db;
  final String company, relation, title;
  final String? site;
  @override
  State<_RecordPicker> createState() => _RecordPickerState();
}

class _RecordPickerState extends State<_RecordPicker> {
  List<_Row> rows = [];
  bool more = false, busy = true;
  int page = 0, seq = 0;
  bool opening = false;
  String? selectedId;
  String term = '';
  String? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final current = ++seq;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      var q = widget.db
          .from(widget.relation)
          .select()
          .eq('company_id', widget.company);
      if (widget.relation != 'wf_sites') q = q.eq('site_id', widget.site!);
      if (widget.relation == 'wf_homes') q = q.eq('use_kind', 'residential');
      if (widget.relation == 'wf_people') q = q.eq('active', true);
      if (term.isNotEmpty) {
        q = q.ilike(
          widget.relation == 'wf_sites' ? 'name' : 'search_text',
          '%$term%',
        );
      }
      final results = await q
          .order('name')
          .order('id')
          .range(page * 15, page * 15 + 15);
      if (mounted && current == seq) {
        if (results.isEmpty && page > 0) {
          page = 0;
          return await load();
        }
        setState(() {
          rows = results.take(15).toList();
          more = results.length > 15;
          busy = false;
        });
      }
    } catch (e) {
      if (mounted && current == seq) {
        setState(() {
          busy = false;
          error = _error(e);
        });
      }
    }
  }

  Future<void> select(_Row record) async {
    if (opening || busy || error != null) return;
    if (widget.onSelect == null) {
      Navigator.pop(context, record);
      return;
    }
    setState(() {
      opening = true;
      selectedId = record['id'];
    });
    try {
      final done = await widget.onSelect!(context, record);
      if (done && mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, record);
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !opening,
    child: AlertDialog(
      title: PopupHeading(
        title: widget.title,
        onClose: opening ? null : () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 390,
        height: 350,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                labelText: uiOpt('بحث بالاسم أو الكود'),
              ),
              onChanged: (v) {
                final query = v.trim();
                if (query == term) return;
                timer?.cancel();
                ++seq;
                setState(() {
                  term = query;
                  page = 0;
                  more = false;
                  busy = true;
                  rows = [];
                  error = null;
                  selectedId = null;
                });
                timer = Timer(const Duration(milliseconds: 230), load);
              },
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              TextButton(onPressed: load, child: Text(ui(error!))),
            Expanded(
              child: ListView(
                children: [
                  if (!busy && error == null && rows.isEmpty)
                    const EmptyNotice('لا توجد نتائج'),
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: WorkspaceOption(
                        label: widget.relation == 'wf_homes'
                            ? caravanName(r['name'])
                            : r['name'],
                        translateLabel: false,
                        detail: r['code'] == null
                            ? null
                            : Text(r['code'], textDirection: TextDirection.ltr),
                        selected: selectedId == r['id'],
                        onPressed: busy || error != null
                            ? null
                            : () => select(r),
                      ),
                    ),
                ],
              ),
            ),
            WorkspacePager(
              page: page,
              hasNext: more,
              enabled: !busy,
              onChanged: (value) {
                page = value;
                load();
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _DayLog extends StatefulWidget {
  const _DayLog({required this.db, required this.row});
  final SupabaseClient db;
  final _Row row;
  @override
  State<_DayLog> createState() => _DayLogState();
}

class _DayLogState extends State<_DayLog> {
  int page = 0;
  bool reviews = false;
  late Future<List<_Row>> future = read();
  Future<List<_Row>> read() async => await widget.db
      .from(reviews ? 'wf_reviews' : 'wf_events')
      .select(reviews ? '*' : '*,wf_devices(name)')
      .eq('site_id', widget.row['site_id'])
      .eq('worker_id', widget.row['worker_id'])
      .eq('day', widget.row['day'])
      .order(reviews ? 'reviewed_at' : 'happened')
      .order('id')
      .range(page * 15, page * 15 + 15);
  void update() {
    setState(() => future = read());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: PopupHeading(
      title: '${widget.row['name']} · ${widget.row['day']}',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(ui('الحركات'))),
              ButtonSegment(value: true, label: Text(ui('القرارات'))),
            ],
            selected: {reviews},
            onSelectionChanged: (s) {
              reviews = s.single;
              page = 0;
              update();
            },
          ),
          FutureBuilder<List<_Row>>(
            key: ValueKey((page, reviews)),
            future: future,
            builder: (_, s) {
              if (s.hasError) {
                return TextButton(
                  onPressed: update,
                  child: Text(ui(_error(s.error!))),
                );
              }
              if (!s.hasData) return const LinearProgressIndicator();
              final rows = s.data!;
              return Column(
                children: [
                  if (rows.isEmpty) Text(ui('لا توجد سجلات')),
                  for (final r in rows.take(15))
                    ListTile(
                      title: Text(
                        ui(
                          reviews
                              ? (_states[r['status']] ?? 'قرار')
                              : (r['direction'] == 'in' ? 'حضور' : 'انصراف'),
                        ),
                      ),
                      subtitle: Text(
                        ui(
                          reviews
                              ? '${_localStamp(r['reviewed_at'])} · ${r['reason']}'
                              : '${_localStamp(r['happened'])} · ${r['wf_devices']?['name'] ?? 'تسجيل يدوي'} ${r['note'] ?? ''}',
                        ),
                      ),
                    ),
                  WorkspacePager(
                    page: page,
                    hasNext: rows.length > 15,
                    enabled: s.connectionState == ConnectionState.done,
                    onChanged: (value) {
                      page = value;
                      update();
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
