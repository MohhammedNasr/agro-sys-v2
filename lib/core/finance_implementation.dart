import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'finance.dart';

const valueSheet = 'Segment Values';
const accountTypes = ['Asset', 'Liability', 'Equity', 'Revenue', 'Expense'];
const builderStates = {
  'valid': 'سليم',
  'suggested': 'مقترح',
  'error': 'خطأ',
  'manual': 'يدوي',
  'unassigned': 'غير معيّن',
};
const hierarchyRules = {
  'code': 'نمط الأرقام',
  'both': 'الأرقام ثم تشابه الوصف',
  'name': 'تشابه الوصف فقط',
  'manual': 'تعيين يدوي',
};

typedef Rows = Map<int, List<String>>;
typedef Link = (String, String);

/// A lossless working copy of the input cells. Row identities survive sorting,
/// duplicate codes and invalid drafts so nothing silently disappears on import.
class FinanceDraft {
  FinanceDraft._(this.sheets);
  final SheetRows sheets;
  final Map<int, String> suggestions = {};
  final Map<int, List<String>> originals = {};
  final Set<int> manual = {};
  final Set<int> reviewed = {};
  final Set<int> unresolved = {};
  final Set<String> disabled = {};
  final List<String> rules = List.filled(7, 'code');
  Rows get rows => sheets[valueSheet]!;
  List<int> inSegment(int segment) => [
    for (final e in rows.entries)
      if (e.key != 1 && e.value[0] == segmentNames[segment]) e.key,
  ];
  int next(String key) =>
      sheets[key]!.keys.fold(1, (a, b) => a > b ? a : b) + 1;

  /// Prefer the first unused suffix of the selected natural-account parent.
  /// Nested groups own their entire prefix, even when currently empty.
  String? nextChildCode(int parentId, {Iterable<String> reserved = const []}) {
    final row = rows[parentId];
    if (row == null || row[0] != segmentNames[2] || row[5] != 'Parent') {
      return null;
    }
    final parent = row[1];
    final zeros = RegExp(r'0+$');
    final prefix = parent.replaceFirst(zeros, '');
    if (parent.length > 18 ||
        prefix.isEmpty ||
        prefix == parent ||
        !RegExp(r'^[0-9]+$').hasMatch(parent)) {
      return null;
    }
    final used = reserved.toSet();
    final groups = <String>{};
    for (final id in inSegment(2)) {
      final account = rows[id]!;
      used.add(account[1]);
      if (account[5] == 'Parent') groups.add(account[1]);
    }
    var next = BigInt.parse(parent, radix: 10) + BigInt.one;
    while (true) {
      final candidate = next.toString().padLeft(parent.length, '0');
      if (candidate.length != parent.length || !candidate.startsWith(prefix)) {
        return null;
      }
      if (!used.contains(candidate)) return candidate;
      final jump = groups.contains(candidate)
          ? zeros.firstMatch(candidate)?.group(0)?.length ?? 0
          : 0;
      next += BigInt.from(10).pow(jump);
    }
  }

  factory FinanceDraft.empty() {
    final sheet = {
      for (final e in ledgerHeaders.entries)
        e.key: <int, List<String>>{
          1: [...e.value],
        },
    };
    sheet['Ledger']![2] = ['', '', '', ''];
    for (var i = 0; i < 7; i++) {
      sheet['Segments']![i + 2] = [
        '${i + 1}',
        segmentNames[i],
        '${[2, 2, 6, 3, 4, 2, 2][i]}',
      ];
    }
    return FinanceDraft._(sheet);
  }
  factory FinanceDraft.fromConfig(Data s) {
    final d = FinanceDraft.empty();
    d.disabled.addAll((s['disabled'] as Map? ?? {}).keys.cast<String>());
    final l = s['ledger'];
    d.sheets['Ledger']![2] = [
      l['name'],
      l['currency'],
      '${l['scale']}',
      '${l['start']}',
    ];
    final legal = d.sheets['Legal Entities']!,
        units = d.sheets['Business Units']!;
    for (final e in (s['values']['0'] as Map).entries) {
      legal[legal.length + 1] = [e.key, ...List<String>.from(e.value)];
    }
    for (final e in (s['units'] as Map).entries) {
      units[units.length + 1] = [e.key, ...List<String>.from(e.value)];
    }
    for (var i = 0; i < 7; i++) {
      d.sheets['Segments']![i + 2]![2] = '${s['widths'][i]}';
      for (final e in segmentNodes(s, i).entries) {
        final n = e.value;
        d.rows[d.rows.length + 1] = [
          segmentNames[i],
          e.key,
          n['name'],
          n['account'],
          n['parent'],
          n['type'],
          '',
        ];
      }
    }
    return d;
  }
  static bool _header(List<String>? h, List<String> cols) {
    return h != null &&
        h.take(cols.length).join('|') == cols.join('|') &&
        h.skip(cols.length).every((c) => c.isEmpty);
  }

  /// A full import may omit the last three fields. A single segment file can
  /// omit Segment too, in which case the selected segment supplies it.
  static Rows _values(Rows? source, {int? target}) {
    final header = source?[1];
    final fields = ledgerHeaders[valueSheet]!;
    final compact =
        target != null &&
        (_header(header, fields.sublist(1, 4)) ||
            _header(header, fields.sublist(1, 3)));
    if (source == null ||
        (!compact &&
            ![
              3,
              4,
              6,
              7,
            ].any((n) => _header(header, fields.take(n).toList())))) {
      throw const FormatException(
        'راجع عناوين Segment Values. استخدم القالب أو أعمدة Code وDescription وAccount Type عند استيراد مقطع واحد.',
      );
    }
    final result = <int, List<String>>{
      1: [...fields],
    };
    for (final e in source.entries) {
      if (e.key == 1) continue;
      final input = [...e.value];
      if (compact) {
        if (input.skip(3).any((s) => s.isNotEmpty)) {
          throw FormatException('راجع الأعمدة في الصف ${e.key}.');
        }
        input.insert(0, segmentNames[target]);
      }
      while (input.length < 7) {
        input.add('');
      }
      if (!segmentNames.contains(input.first)) {
        throw FormatException(
          'الصف ${e.key} — اختر اسم مقطع من القائمة في العمود A.',
        );
      }
      if (target != null && input.first != segmentNames[target]) continue;
      result[e.key] = [...input.take(6), ''];
    }
    return result;
  }

  factory FinanceDraft.fromRows(SheetRows input) {
    final d = FinanceDraft.empty();
    for (final e in ledgerHeaders.entries) {
      if (e.key == valueSheet) continue;
      final table = input[e.key];
      if (table == null || !_header(table[1], e.value)) {
        throw FormatException('راجع ورقة ${e.key} وعناوين الأعمدة.');
      }
      d.sheets[e.key] = {
        for (final row in table.entries) row.key: [...row.value],
      };
    }
    if (d.sheets['Ledger']!.keys.any((i) => i > 2)) {
      throw const FormatException('أدخل دفتراً واحداً في الصف الثاني.');
    }
    d.sheets['Ledger']!.putIfAbsent(2, () => ['', '', '', '']);
    final seg = d.sheets['Segments']!;
    for (int i = 0; i < 7; i++) {
      if (seg.length != 8 ||
          seg[i + 2]?[0] != '${i + 1}' ||
          seg[i + 2]?[1] != segmentNames[i]) {
        throw const FormatException(
          'احتفظ بأسماء المقاطع السبعة وترتيبها في ورقة Segments.',
        );
      }
    }
    d.sheets[valueSheet] = _values(input[valueSheet]);
    d.syncCompanies();
    for (var i = 0; i < 7; i++) {
      d.generate(i);
    }
    return d;
  }
  void syncCompanies() {
    final codes = inSegment(0).map((id) => rows[id]![1]).toSet();
    for (final e in sheets['Legal Entities']!.entries) {
      if (e.key == 1 || !codes.add(e.value[0])) continue;
      rows[next(valueSheet)] = [
        'Company',
        e.value[0],
        e.value[1],
        '',
        '',
        'Detail',
        '',
      ];
    }
  }

  int appendValues(SheetRows sheet, int segment) {
    final add = _values(sheet[valueSheet], target: segment)..remove(1);
    if (add.isEmpty) {
      throw FormatException('لا توجد قيم في مقطع ${segmentLabels[segment]}.');
    }
    var index = next(valueSheet);
    for (final row in add.values) {
      rows[index++] = row;
    }
    generate(segment);
    return add.length;
  }

  Data encode() => {
    'disabled': disabled.toList()..sort(),
    'sheets': {
      for (final e in sheets.entries)
        e.key: {for (final item in e.value.entries) '${item.key}': item.value},
    },
    'suggestions': {for (final e in suggestions.entries) '${e.key}': e.value},
    'originals': {for (final e in originals.entries) '${e.key}': e.value},
    'manual': manual.toList(),
    'reviewed': reviewed.toList(),
    'unresolved': unresolved.toList(),
    'rules': rules,
  };
  factory FinanceDraft.decode(Data data) {
    final draft = FinanceDraft._({
      for (final table in (data['sheets'] as Map).entries)
        table.key: {
          for (final e in (table.value as Map).entries)
            int.parse(e.key): List<String>.from(e.value),
        },
    });
    for (final e in (data['suggestions'] as Map).entries) {
      draft.suggestions[int.parse(e.key)] = e.value;
    }
    for (final e in (data['originals'] as Map).entries) {
      draft.originals[int.parse(e.key)] = List<String>.from(e.value);
    }
    draft.manual.addAll(List<int>.from(data['manual']));
    draft.reviewed.addAll(List<int>.from(data['reviewed']));
    draft.unresolved.addAll(List<int>.from(data['unresolved']));
    draft.disabled.addAll(List<String>.from(data['disabled'] ?? []));
    draft.rules.setAll(0, List<String>.from(data['rules']));
    return draft;
  }
  void _forget(int id) {
    suggestions.remove(id);
    originals.remove(id);
    unresolved.remove(id);
    manual.remove(id);
    reviewed.remove(id);
  }

  void edit(int id, List<String> row) {
    _forget(id);
    rows[id] = [...row.take(6), ''];
    manual.add(id);
  }

  void editDescription(int id, String value) {
    final description = value.trim();
    if (description.isEmpty || description.runes.length > 250) {
      throw const FormatException('أدخل وصفًا من حرف واحد إلى ٢٥٠ حرفًا.');
    }
    // Keep pending hierarchy suggestions and their review status intact.
    rows[id]![2] = description;
    originals[id]?[2] = description;
  }

  void remove(int id) {
    _forget(id);
    rows.remove(id);
  }

  void move(int id, int? target) {
    final child = rows[id]!;
    final parent = target == null ? null : rows[target];
    if (target != null &&
        (parent == null ||
            parent[5] != 'Parent' ||
            parent[0] != child[0] ||
            parent[3] != child[3])) {
      throw const FormatException('اختر أباً من المقطع ونوع الحساب نفسيهما.');
    }
    final byCode = {
      for (final e in rows.entries)
        if (e.value[0] == child[0]) e.value[1]: e.value[4],
    };
    var code = parent?[1] ?? '';
    final path = {child[1]};
    while (code != '') {
      if (!path.add(code) || path.length > 64) {
        throw const FormatException('هذا النقل ينشئ حلقة أو يتجاوز ٦٤ مستوى.');
      }
      code = byCode[code] ?? '';
    }
    final changed = [...child];
    changed[4] = parent?[1] ?? '';
    edit(id, changed);
  }

  void accept(Iterable<int> ids) {
    reviewed.addAll(ids.where(suggestions.containsKey));
  }

  int get pending =>
      suggestions.keys.where((id) => !reviewed.contains(id)).length;

  // Resolve hierarchy in three passes so input order never determines parentage.
  // Explicit types/links and manual edits win. A zero suffix alone never makes a parent.
  void generate(int segment) {
    final ids = inSegment(segment);
    final rule = rules[segment];
    final useCodes = rule == 'code' || rule == 'both';
    final useNames = rule == 'name' || rule == 'both';
    for (final id in ids) {
      if (manual.contains(id)) continue;
      final old = originals[id];
      if (old != null) rows[id] = [...old];
      _forget(id);
    }
    if (rule == 'manual') return;
    final byCode = <String, int>{};
    final referenced = <String>{};
    final hasChildren = <String>{};
    final duplicates = <String>{};
    for (final id in ids) {
      final row = rows[id]!;
      if (byCode.containsKey(row[1])) duplicates.add(row[1]);
      byCode[row[1]] = id;
      if (row[4] != '') referenced.add(row[4]);
      if (useCodes) hasChildren.addAll(_prefixes(row[1]));
    }
    void suggest(int id, int col, String value, String reason) {
      final r = rows[id]!;
      originals.putIfAbsent(id, () => [...r]);
      r[col] = value;
      suggestions[id] = [
        if (suggestions.containsKey(id)) suggestions[id]!,
        reason,
      ].join(' • ');
    }

    final companies = {
      for (final e in sheets['Legal Entities']!.entries)
        if (e.key != 1) e.value[0],
    };
    for (final id in ids) {
      final r = rows[id]!;
      if (manual.contains(id) || duplicates.contains(r[1])) continue;
      if (segment == 2 && r[3] == '') {
        final type = _guessAccount(r[1], r[2], useCodes, useNames);
        if (type != null) suggest(id, 3, type, 'نوع الحساب $type');
      }
      if (r[5] == '') {
        final group =
            referenced.contains(r[1]) ||
            hasChildren.contains(r[1]) ||
            (useNames && _isTotal(r[2])) ||
            (segment == 0 && !companies.contains(r[1]));
        final parent = group && !(segment == 0 && companies.contains(r[1]));
        suggest(
          id,
          5,
          parent ? 'Parent' : 'Detail',
          parent ? 'تجميع' : 'تفصيلي',
        );
      }
    }
    final parents = ids
        .where(
          (id) =>
              rows[id]![5] == 'Parent' && !duplicates.contains(rows[id]![1]),
        )
        .toList();
    final matcher = useNames ? _DescriptionIndex(rows, parents, ids) : null;
    for (final id in ids) {
      final r = rows[id]!;
      if (manual.contains(id) || r[4] != '' || duplicates.contains(r[1])) {
        continue;
      }
      int? match;
      if (useCodes) {
        for (final code in _prefixes(r[1])) {
          final p = byCode[code];
          if (p != null &&
              !duplicates.contains(code) &&
              rows[p]![5] == 'Parent' &&
              rows[p]![3] == r[3]) {
            match = p;
            break;
          }
        }
      }
      String reason = 'نمط الرمز';
      if (match == null && matcher != null && r[5] == 'Detail') {
        match = matcher.closest(id);
        reason = 'تشابه الوصف';
      }
      if (match != null) {
        suggest(id, 4, rows[match]![1], '$reason ← ${rows[match]![1]}');
      } else if (r[5] == 'Detail' && originals[id]?[5] == '') {
        unresolved.add(id);
      }
    }
  }

  DraftAnalysis analyze() => DraftAnalysis(this);
  Data configuration({
    bool requireReview = true,
    Data? active,
    bool canDelete = false,
  }) {
    final analysis = analyze();
    if (analysis.errors.isNotEmpty) {
      throw FormatException(
        'Segment Values ${analysis.errors.keys.first} — ${analysis.errors.values.first}',
      );
    }
    if (unresolved.isNotEmpty) {
      throw const FormatException(
        'عيّن الأب أو اختر قيمة مستقلة للرموز غير المعيّنة.',
      );
    }
    final result = setupFromRows(sheets);
    final off = <String, bool>{};
    for (var i = 0; i < 7; i++) {
      for (final e in segmentNodes(result, i).entries) {
        final key = '$i:${e.key}';
        if (disabled.contains(key)) off[key] = true;
        final parent = e.value['parent'];
        if (parent != '' &&
            disabled.contains('$i:$parent') &&
            active?['hierarchy']?['$i']?[e.key]?['parent'] != parent) {
          throw FormatException('لا يمكن ربط ${e.key} بالأب المعطّل $parent.');
        }
      }
    }
    if (off.isNotEmpty) result['disabled'] = off;
    if (active != null) _checkActive(result, active, canDelete);
    if (requireReview && pending != 0) {
      throw FormatException('راجع $pending من الاقتراحات قبل الاعتماد.');
    }
    return result;
  }

  // Give the reviewer a specific conflict before the server enforces its
  // immutable ledger, codes and existing parent links.
  void _checkActive(Data next, Data live, bool canDelete) {
    for (final field in ['name', 'currency', 'scale', 'start']) {
      if (next['ledger'][field] != live['ledger'][field]) {
        throw const FormatException(
          'تختلف بيانات الدفتر عن الإعداد المفعّل. احتفظ بإعدادات الدفتر الأصلية.',
        );
      }
    }
    void checkEntries(
      Map current,
      Map previous,
      String label, {
      bool units = false,
      bool allowDescription = false,
    }) {
      for (final e in previous.entries) {
        if (!current.containsKey(e.key)) {
          if (canDelete &&
              (!units || next['values']['0'][e.value[1]] == null)) {
            continue;
          }
          throw FormatException(
            'لا يمكن إزالة الرمز ${e.key} من $label. احتفظ بالرمز واستخدم التعطيل للقيم المفعّلة.',
          );
        }
        // The first cell of a company detail is its legal entity name.
        // Its segment description is held separately in the hierarchy.
        final start = allowDescription ? 1 : 0;
        if (jsonEncode((current[e.key] as List).sublist(start)) !=
            jsonEncode((e.value as List).sublist(start))) {
          throw FormatException(
            'احتفظ ببيانات الرمز المفعّل ${e.key} في $label.',
          );
        }
      }
    }

    checkEntries(next['units'], live['units'], 'وحدات الأعمال', units: true);
    for (int i = 0; i < 7; i++) {
      if (next['widths'][i] != live['widths'][i]) {
        throw FormatException(
          'احتفظ بعدد أرقام مقطع ${segmentLabels[i]} المفعّل.',
        );
      }
      checkEntries(
        next['values']['$i'],
        live['values']['$i'],
        segmentLabels[i],
        allowDescription: i != 0,
      );
      if (live['hierarchy'] == null) continue;
      final nodes = segmentNodes(next, i);
      for (final e in segmentNodes(live, i).entries) {
        final n = nodes[e.key];
        if (n == null && canDelete) continue;
        if (n == null ||
            [
              'account',
              'type',
              if (e.value['parent'] != '' &&
                  (!canDelete || nodes.containsKey(e.value['parent'])))
                'parent',
            ].any((k) => n[k] != e.value[k])) {
          throw FormatException(
            'راجع ${segmentLabels[i]} — الرمز ${e.key}. يجب الاحتفاظ ببياناته وعلاقته المعتمدة.',
          );
        }
      }
    }
  }
}

Iterable<String> _prefixes(String code) sync* {
  if (code.length > 18) return;
  var prev = code;
  for (var cut = code.length - 1; cut >= 0; cut--) {
    final candidate = code.substring(0, cut).padRight(code.length, '0');
    if (candidate != prev) yield candidate;
    prev = candidate;
  }
}

bool _isTotal(String s) => RegExp(
  r'(^total\b|^all |^إجمالي|^اجمالي|^مجموع|^إجمالى)',
  caseSensitive: false,
).hasMatch(s.trim());
String? _guessAccount(
  String code,
  String name,
  bool numeric,
  bool description,
) {
  const classes = {
    '1': 'Asset',
    '2': 'Liability',
    '3': 'Equity',
    '4': 'Revenue',
    '5': 'Expense',
    '6': 'Expense',
  };
  final byCode = numeric && code.isNotEmpty ? classes[code[0]] : null;
  if (!description) return byCode;
  final words = name.toLowerCase();
  final patterns = {
    'Liability': 'payable|liabilit|supplier|مورد|التزامات|مستحق',
    'Asset': 'asset|inventory|cash|receivable|أصول|الأصول|مخزون|خزين|نقدية',
    'Equity': 'equity|capital|retained earnings|رأس المال|ملكية|محتجزة',
    'Revenue': 'revenue|income|إيراد|ايراد',
    'Expense': 'expense|cost|تكاليف|مصروف|أجور|إيجار|مرتبات',
  };
  final matches = patterns.entries
      .where((e) => RegExp(e.value).hasMatch(words))
      .map((e) => e.key)
      .toSet();
  if (matches.length == 1) return matches.first;
  return byCode;
}

/// Local nearest-neighbour descriptions. Candidate terms come from each
/// parent's name and previously assigned examples. Ambiguous matches abstain.
class _DescriptionIndex {
  final Rows rows;
  final Map<String, Set<int>> terms = {};
  static const aliases = {
    'suppliers': 'supplier',
    'موردين': 'supplier',
    'موردون': 'supplier',
    'موردو': 'supplier',
    'مورد': 'supplier',
    'مقاولين': 'contractor',
    'مقاولون': 'contractor',
    'contractors': 'contractor',
    'بنوك': 'bank',
    'بنكيه': 'bank',
    'banks': 'bank',
    'نقديه': 'cash',
    'خزينه': 'cash',
    'مخزون': 'inventory',
    'مصروفات': 'expense',
    'expenses': 'expense',
    'إيرادات': 'revenue',
    'ايرادات': 'revenue',
    'اصول': 'asset',
    'assets': 'asset',
    'payables': 'payable',
    'مستحقات': 'payable',
    'مشروعات': 'project',
    'مشروع': 'project',
    'صيانة': 'maintenance',
    'صيانه': 'maintenance',
    'تركيبات': 'installation',
    'بيفوت': 'pivot',
  };
  static Set<String> tokens(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .split(RegExp('[^a-z0-9ء-ي]+'))
      .map((w) => w.replaceFirst(RegExp('^و?ال'), ''))
      .where(
        (w) =>
            w.length > 2 &&
            !{
              'and',
              'the',
              'all',
              'total',
              'حساب',
              'اجمالي',
              'مجموع',
            }.contains(w),
      )
      .map((w) => aliases[w] ?? w)
      .toSet();
  _DescriptionIndex(this.rows, List<int> parents, List<int> ids) {
    final lookup = {for (final id in parents) rows[id]![1]: id};
    for (final id in ids) {
      final r = rows[id]!;
      final p = r[5] == 'Parent' ? lookup[r[1]] : lookup[r[4]];
      if (p == null) continue;
      for (final term in tokens(r[2])) {
        terms.putIfAbsent(term, () => {}).add(p);
      }
    }
  }
  int? closest(int id) {
    final row = rows[id]!;
    final scores = <int, double>{};
    for (final word in tokens(row[2])) {
      final results = terms[word];
      if (results == null) continue;
      for (final p in results) {
        if (rows[p]![3] == row[3]) {
          scores[p] = (scores[p] ?? 0) + 1 / results.length;
        }
      }
    }
    if (scores.isEmpty) return null;
    final ranked = scores.keys.toList()
      ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    if (ranked.length > 1 && scores[ranked[0]] == scores[ranked[1]]) {
      return null;
    }
    return ranked.first;
  }
}

class DraftAnalysis {
  final FinanceDraft draft;
  final Map<int, String> errors = {};
  final Map<Link, int> index = {};
  final Map<int, List<int>> children = {};
  final Map<int, int> depth = {};
  final Set<int> roots = {};
  DraftAnalysis(this.draft) {
    for (final e in draft.rows.entries) {
      if (e.key == 1) continue;
      final r = e.value, id = e.key;
      final seg = segmentNames.indexOf(r[0]);
      final width = int.tryParse(draft.sheets['Segments']![seg + 2]![2]);
      final old = index[(r[0], r[1])];
      index[(r[0], r[1])] = id;
      if (old != null) {
        errors[old] = errors[id] = 'رمز مكرر في المقطع نفسه';
      } else if (r[1].length != width || !RegExp(r'^[0-9]+$').hasMatch(r[1])) {
        errors[id] = 'راجع طول الرمز وأرقامه';
      } else if (r[2].isEmpty) {
        errors[id] = 'الوصف مطلوب';
      } else if (r[2].trim().isEmpty || r[2].runes.length > 250) {
        errors[id] = 'أدخل وصفًا من حرف واحد إلى ٢٥٠ حرفًا.';
      } else if (!['Parent', 'Detail'].contains(r[5])) {
        errors[id] = 'حدّد نوع القيمة';
      } else if (seg == 2 ? !accountTypes.contains(r[3]) : r[3] != '') {
        errors[id] = 'راجع نوع الحساب';
      } else if (seg == 0 &&
          (r[5] == 'Detail') !=
              draft.sheets['Legal Entities']!.entries.any(
                (e) => e.key != 1 && e.value[0] == r[1],
              )) {
        errors[id] = 'يجب أن يرتبط رمز الشركة التفصيلي بكيان قانوني';
      }
    }
    for (final id in draft.rows.keys.where((k) => k != 1)) {
      final r = draft.rows[id]!;
      final path = {id};
      var parent = r[4];
      int? immediate;
      while (parent.isNotEmpty) {
        final p = index[(r[0], parent)];
        if (p == null || draft.rows[p]![5] != 'Parent') {
          errors[id] = 'الرمز $parent ليس أباً في هذا المقطع';
          break;
        }
        if (!path.add(p)) {
          errors[id] = 'ارتباط دائري عند $parent';
          break;
        }
        if (path.length > 64) {
          errors[id] = 'تجاوز ٦٤ مستوى';
          break;
        }
        if (draft.rows[p]![3] != r[3]) {
          errors[id] = 'نوع الحساب مختلف عن الأب';
          break;
        }
        immediate ??= p;
        parent = draft.rows[p]![4];
      }
      depth[id] = errors.containsKey(id) ? 1 : path.length;
      if (immediate == null || errors.containsKey(id)) {
        roots.add(id);
      } else {
        children.putIfAbsent(immediate, () => []).add(id);
      }
    }
  }
  String status(int id) {
    if (errors.containsKey(id)) return 'error';
    if (draft.unresolved.contains(id)) return 'unassigned';
    if (draft.manual.contains(id)) return 'manual';
    if (draft.suggestions.containsKey(id) && !draft.reviewed.contains(id)) {
      return 'suggested';
    }
    return 'valid';
  }
}

/// Create a fresh, macro-free XLSX in the application. Only literal, inline
/// string cells are emitted, including for descriptions beginning with '='.
/// The five standard tabs can be re-imported; the sixth is a review report.
Uint8List implementationXlsx(FinanceDraft draft) {
  final graph = draft.analyze();
  bool off(List<String> r) =>
      draft.disabled.contains('${segmentNames.indexOf(r[0])}:${r[1]}');
  final tables = <String, List<List<String>>>{};
  for (final name in ledgerHeaders.keys) {
    final data = draft.sheets[name]!;
    final ids = data.keys.toList()..sort();
    tables[name] = [
      for (final i in ids)
        if (name != valueSheet || i == 1)
          [...data[i]!]
        else
          [
            ...data[i]!.take(6),
            off(data[i]!)
                ? 'No'
                : switch (data[i]![5]) {
                    'Parent' => 'No',
                    'Detail' => 'Yes',
                    _ => '',
                  },
          ],
    ];
  }
  tables['Hierarchy Review'] = [
    [
      ...ledgerHeaders[valueSheet]!,
      'Level',
      'Review status',
      'Reason',
      'Enabled',
      'Hierarchy label',
    ],
    for (final e in draft.rows.entries)
      if (e.key != 1)
        [
          ...e.value.take(6),
          off(e.value)
              ? 'No'
              : switch (e.value[5]) {
                  'Parent' => 'No',
                  'Detail' => 'Yes',
                  _ => '',
                },
          '${graph.depth[e.key]}',
          builderStates[graph.status(e.key)]!,
          graph.errors[e.key] ?? draft.suggestions[e.key] ?? '',
          off(e.value) ? 'No' : 'Yes',
          e.value[5] == 'Parent' ? 'Parent ${graph.depth[e.key]}' : e.value[5],
        ],
  ];
  return operationWorkbook(tables);
}

Uint8List operationTemplate(
  String name,
  List<String> headers,
  List<String> guidance,
) => operationWorkbook({
  name: [headers],
  if (guidance.isNotEmpty)
    'Instructions': [
      for (final line in guidance) [line],
    ],
});

Uint8List operationWorkbook(Map<String, List<List<String>>> tables) {
  final zip = Archive();
  const doc =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pkg = 'http://schemas.openxmlformats.org/package/2006/relationships';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  void file(String name, String s) => zip.addFile(
    ArchiveFile.string(
      name,
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$s',
    ),
  );
  final names = tables.keys.toList();
  String each(String Function(int) f) =>
      List.generate(names.length, (i) => f(i + 1)).join();
  file(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$mime.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$mime.styles+xml"/>'
        '${each((i) => '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$mime.worksheet+xml"/>')}</Types>',
  );
  file(
    '_rels/.rels',
    '<Relationships xmlns="$pkg"><Relationship Id="rId1" Type="$doc/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  file(
    'xl/workbook.xml',
    '<workbook xmlns="$main" xmlns:r="$doc"><sheets>'
        '${each((i) => '<sheet name="${names[i - 1]}" sheetId="$i" r:id="rId$i"/>')}</sheets></workbook>',
  );
  file(
    'xl/_rels/workbook.xml.rels',
    '<Relationships xmlns="$pkg">'
        '${each((i) => '<Relationship Id="rId$i" Type="$doc/worksheet" Target="worksheets/sheet$i.xml"/>')}'
        '<Relationship Id="style" Type="$doc/styles" Target="styles.xml"/></Relationships>',
  );
  file(
    'xl/styles.xml',
    '<styleSheet xmlns="$main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF18456B"/></patternFill></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FFE0EFF9"/></patternFill></fill></fills>'
        '<borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="3">${List.generate(3, (i) => '<xf numFmtId="49" fontId="${i == 1 ? 1 : 0}" fillId="${i == 0 ? 0 : i + 1}" borderId="0" xfId="0" applyFont="1" applyFill="1" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>').join()}</cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  for (int i = 0; i < names.length; i++) {
    final items = tables[names[i]]!;
    final width = items.first.length;
    final b = StringBuffer(
      '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>',
    );
    for (var j = 1; j <= width; j++) {
      final w = [3, 5, 10].contains(j) ? 45 : 23;
      b.write('<col min="$j" max="$j" width="$w" customWidth="1" style="0"/>');
    }
    b.write('</cols><sheetData>');
    for (int n = 0; n < items.length; n++) {
      final row = items[n];
      final style = n == 0
          ? 1
          : (row.length > 5 && names[i] == valueSheet && row[5] == 'Parent'
                ? 2
                : 0);
      b.write('<row r="${n + 1}" ht="32" customHeight="1">');
      for (int j = 0; j < row.length; j++) {
        final address = '${String.fromCharCode(65 + j)}${n + 1}';
        final text = const HtmlEscape(HtmlEscapeMode.element).convert(
          row[j].replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''),
        );
        b.write(
          '<c r="$address" s="$style" t="inlineStr"><is><t xml:space="preserve">$text</t></is></c>',
        );
      }
      b.write('</row>');
    }
    b.write(
      '</sheetData><autoFilter ref="A1:${String.fromCharCode(64 + width)}${items.length}"/></worksheet>',
    );
    file('xl/worksheets/sheet${i + 1}.xml', b.toString());
  }
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

const openingHeaders = {
  'Opening Balances': [
    'Reference',
    'BU Code',
    'Party or Asset',
    ...segmentNames,
    'Debit',
    'Credit',
    'Line Description',
  ],
  'Opening Period': [
    'Ledger',
    'Module',
    'First Month',
    'Currency',
    'Decimal Places',
  ],
};

List<String> _openingInfo(Data setup, String source, String month) => [
  setup['ledger']['name'],
  source,
  month,
  setup['ledger']['currency'],
  setup['ledger']['scale'].toString(),
];

Uint8List openingTemplate(
  Data setup,
  String source,
  String month,
) => operationWorkbook({
  'Opening Balances': [
    openingHeaders['Opening Balances']!,
    for (int i = 0; i < 20; i++) List<String>.filled(13, ''),
  ],
  'Opening Period': [
    openingHeaders['Opening Period']!,
    _openingInfo(setup, source, month),
  ],
  'Instructions': [
    ['Column', 'Instructions'],
    [
      'Reference',
      'Repeat a unique reference on each line of the same balanced entry.',
    ],
    ['BU Code', 'Use a business unit listed on the Units tab. One per entry.'],
    [
      'Party or Asset',
      source == 'GL'
          ? 'Optional for GL.'
          : 'Required. Use the same party or asset on all lines per reference.',
    ],
    [
      'Company through Future2',
      'Paste all seven detail codes as text. Keep leading zeros.',
    ],
    [
      'Debit and Credit',
      'Enter a positive amount on one side only in the ledger currency.',
    ],
    [
      'Opening Period',
      'Keep this tab unchanged. The date is the first day of the month.',
    ],
    [
      'Limits',
      '2–200 lines per reference. Up to 100 references per file. Use plain values.',
    ],
    [
      'Accounting',
      'Draft journal entries only. Avoid duplicating subledger balances in GL.',
    ],
  ],
  'Units': [
    ['BU Code', 'Business Unit', 'Company'],
    for (final e in enabledUnits(setup).entries)
      [e.key, e.value[0], e.value[1]],
  ],
  'Enabled Codes': [
    ['Segment', 'Code', 'Description'],
    for (int i = 0; i < 7; i++)
      for (final e in enabledValues(setup, i).entries)
        [segmentNames[i], e.key, e.value[0]],
  ],
});

List<Data> openingEntries(
  SheetRows sheets,
  Data setup,
  String source,
  String month,
) {
  for (final e in openingHeaders.entries) {
    if (sheets[e.key]?[1]?.join('|') != e.value.join('|')) {
      throw FormatException(
        'راجع عناوين ورقة ${e.key}. استخدم قالب الأرصدة الافتتاحية لهذا الدفتر.',
      );
    }
  }
  if (!categories.containsKey(source) ||
      !RegExp(r'^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])$').hasMatch(month) ||
      sheets['Opening Period']!.length != 2 ||
      sheets['Opening Period']![2]?.join('|') !=
          _openingInfo(setup, source, month).join('|')) {
    throw const FormatException(
      'الملف لا يطابق الدفتر أو أول فترة أو العملة. نزّل القالب من الدفتر المحدد.',
    );
  }
  final units = enabledUnits(setup),
      codes = List.generate(7, (i) => enabledValues(setup, i));
  final int scale = setup['ledger']['scale'];
  final grouped = <String, Data>{};
  for (final item in sheets['Opening Balances']!.entries) {
    if (item.key == 1 || item.value.every((v) => v.isEmpty)) continue;
    final row = item.value;
    Never fail(String msg) => throw FormatException('الصف ${item.key} — $msg');
    if (row.length != 13) fail('راجع أعمدة القالب.');
    final ref = row[0], unit = row[1], party = row[2];
    if (ref.isEmpty || ref.length > 100) fail('أدخل مرجعاً لا يتجاوز ١٠٠ حرف.');
    if (!units.containsKey(unit) || units[unit][1] != row[3]) {
      fail('راجع وحدة الأعمال ورمز الشركة.');
    }
    if ((source != 'GL' && party.isEmpty) || party.length > 160) {
      fail('راجع اسم الطرف أو الأصل.');
    }
    final lineCodes = row.sublist(3, 10);
    for (int i = 0; i < 7; i++) {
      if (!codes[i].containsKey(lineCodes[i])) {
        fail(
          '${segmentLabels[i]} — اختر رمزاً تفصيلياً مفعّلاً مع الأصفار في بداية الرمز.',
        );
      }
    }
    BigInt parse(String s) {
      try {
        return minor(s, scale);
      } on FormatException catch (e) {
        fail(e.message);
      }
    }

    final dr = parse(row[10]), cr = parse(row[11]);
    if ((dr == BigInt.zero) == (cr == BigInt.zero) ||
        dr.toString().length > 15 ||
        cr.toString().length > 15) {
      fail(
        'أدخل مبلغاً موجباً في المدين أو الدائن فقط، بحد أقصى ١٥ رقماً مع الكسور.',
      );
    }
    final d = grouped.putIfAbsent(
      ref.toLowerCase(),
      () => <String, dynamic>{
        'source': source,
        'day': '$month-01',
        'kind': 'opening',
        'unit': unit,
        'ref': ref,
        'description': 'أرصدة افتتاحية $source $month',
        'party': party,
        'lines': <Data>[],
        if (source == 'GL') ...{
          'batch': 'Opening $month',
          'category': 'أرصدة افتتاحية',
        },
      },
    );
    if (grouped.length > 100) fail('الحد الأقصى ١٠٠ قيد في كل ملف.');
    if (d['ref'] != ref || d['unit'] != unit || d['party'] != party) {
      fail('استخدم نفس المرجع ووحدة الأعمال والطرف داخل القيد الواحد.');
    }
    if (d['lines'].length >= 200) {
      fail('قسم القيد إلى قيود متوازنة بحد أقصى ٢٠٠ سطر لكل قيد.');
    }
    d['lines'].add({
      'codes': lineCodes,
      'dr': '$dr',
      'cr': '$cr',
      'note': row[12],
    });
  }
  if (grouped.isEmpty) {
    throw const FormatException('أدخل أرصدة في ورقة Opening Balances.');
  }
  for (final d in grouped.values) {
    if (total(d['lines'], 'dr') != total(d['lines'], 'cr')) {
      throw FormatException(
        'المرجع ${d['ref']} غير متوازن. راجع المدين والدائن.',
      );
    }
  }
  return grouped.values.toList();
}
