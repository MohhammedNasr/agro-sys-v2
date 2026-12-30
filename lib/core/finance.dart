import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

typedef Data = Map<String, dynamic>;
const segmentNames = [
  'Company',
  'Business Line',
  'Natural Account',
  'Cost Center',
  'Project',
  'Future1',
  'Future2',
];
const segmentLabels = [
  'الشركة',
  'خط الأعمال',
  'الحساب الطبيعي',
  'مركز التكلفة',
  'المشروع',
  'مستقبلي ١',
  'مستقبلي ٢',
];
const ledgerHeaders = {
  'Ledger': ['Ledger Name', 'Currency', 'Decimal Places', 'Fiscal Start Month'],
  'Segments': ['Position', 'Segment', 'Digits'],
  'Legal Entities': [
    'Company',
    'Legal Entity',
    'Identifier',
    'Country',
    'Address',
    'City',
    'Region',
    'Postal Code',
    'Registration Number',
  ],
  'Business Units': ['BU Code', 'Business Unit', 'Company'],
  'Segment Values': [
    'Segment',
    'Code',
    'Description',
    'Account Type',
    'Parent Code',
    'Value Type',
    'Allow Posting',
  ],
};
const categories = {
  'GL': {'manual': 'قيد يدوي', 'recurring': 'قيد متكرر'},
  'AR': {
    'invoice': 'فاتورة عميل',
    'receipt': 'تحصيل',
    'credit': 'إشعار دائن',
    'debit': 'إشعار مدين',
    'recognition': 'إثبات إيراد',
    'reversal': 'عكس تحصيل',
  },
  'AP': {'bill': 'فاتورة مورد', 'payment': 'سداد', 'credit': 'إشعار دائن'},
  'FA': {
    'acquisition': 'إضافة أصل',
    'depreciation': 'إهلاك',
    'disposal': 'استبعاد أصل',
  },
  'CM': {'deposit': 'إيداع', 'withdrawal': 'سحب', 'transfer': 'تحويل بنكي'},
};

String western(String s) => s
    .trim()
    .replaceAllMapped(
      RegExp('[٠-٩]'),
      (m) => (m[0]!.codeUnitAt(0) - 1632).toString(),
    )
    .replaceAll('٫', '.');

/// Asset books store whole depreciation periods. The UI uses years.
/// Six decimal places also preserve legacy periods such as 37 months.
String assetLifeYears(Object? months) {
  final n = int.tryParse('$months');
  if (n == null || n < 1 || n > 999) return '';
  return (n / 12).toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Empty means inherit where allowed. Null means invalid, never silently round
/// an entered life to a different depreciation schedule.
String? assetLifeMonths(String years) {
  final text = western(years).replaceAll(',', '.').replaceAll('،', '.');
  if (text.isEmpty) return '';
  if (!RegExp(
    r'^(?:[0-9]{1,3}(?:\.[0-9]{1,6})?|\.[0-9]{1,6})$',
  ).hasMatch(text)) {
    return null;
  }
  final value = double.parse(text);
  final n = (value * 12).round();
  if (n < 1 || n > 999 || value != double.parse(assetLifeYears(n))) return null;
  return '$n';
}

BigInt minor(String s, int scale) {
  final a = western(s);
  if (a.isEmpty) return BigInt.zero;
  final parts = a.split('.');
  if (!RegExp(r'^[0-9]+(\.[0-9]+)?$').hasMatch(a) ||
      (parts.length > 1 && parts.last.length > scale)) {
    throw FormatException(
      'أدخل مبلغاً موجباً بحد أقصى $scale منازل عشرية دون فواصل الآلاف.',
    );
  }
  final n = BigInt.parse(
    parts.first + (parts.length > 1 ? parts.last : '').padRight(scale, '0'),
  );
  if (n.toString().length > 15) {
    throw const FormatException('المبلغ أكبر من الحد المسموح.');
  }
  return n;
}

String money(Object n, int scale) {
  if (n.toString().startsWith('-')) {
    return '-${money(n.toString().substring(1), scale)}';
  }
  final digits = n.toString().padLeft(scale + 1, '0');
  if (scale == 0) return digits;
  final i = digits.length - scale;
  return '${digits.substring(0, i)}.${digits.substring(i)}';
}

BigInt total(List lines, String column) =>
    lines.fold<BigInt>(BigInt.zero, (sum, l) => sum + BigInt.parse(l[column]));
String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

/// Match the database schedule. Always offset the original date so a
/// short February does not shift the March entry away from the 31st.
List<String> recurringDates(
  String first, {
  required int months,
  required int count,
}) {
  if (count < 2 || count > 60) {
    throw const FormatException('أدخل عدد مرات التكرار من ٢ إلى ٦٠.');
  }
  if (!const [1, 3, 12].contains(months)) {
    throw const FormatException('اختر تكراراً شهرياً أو ربع سنوي أو سنوياً.');
  }
  final start = DateTime.parse(first);
  return List.generate(count, (index) {
    final end = DateTime.utc(start.year, start.month + months * index + 1, 0);
    if (end.year > 2999) {
      throw const FormatException('يجب ألا يتجاوز آخر قيد سنة 2999.');
    }
    return dayKey(
      DateTime.utc(end.year, end.month, start.day.clamp(1, end.day)),
    );
  });
}

// Read only literal worksheet cells. Formula caches and macros are never used.
typedef SheetRows = Map<String, Map<int, List<String>>>;
SheetRows readSheets(
  Uint8List bytes, {
  bool singleSegment = false,
  Map<String, List<String>> headers = ledgerHeaders,
}) {
  if (bytes.length > 5 * 1024 * 1024) {
    throw const FormatException('الحد الأقصى للملف ٥ ميجابايت.');
  }
  final zip = ZipDecoder().decodeBytes(bytes);
  if (zip.length > 250 ||
      zip.files.fold<int>(0, (n, f) => n + f.size) > 32 * 1024 * 1024 ||
      zip.files.any((f) => f.name.toLowerCase().endsWith('vbaproject.bin'))) {
    throw const FormatException(
      'استخدم قالب Excel دون وحدات ماكرو وبحجم أصغر.',
    );
  }
  XmlDocument xml(String name) {
    final file = zip.findFile(name);
    if (file == null) throw const FormatException('ملف Excel غير مكتمل.');
    final raw = utf8.decode(file.content);
    if (raw.contains('<!DOCTYPE')) {
      throw const FormatException('صيغة غير مدعومة.');
    }
    return XmlDocument.parse(raw);
  }

  Iterable<XmlElement> nodes(XmlNode node, String tag) => node.descendants
      .whereType<XmlElement>()
      .where((n) => n.name.local == tag);
  String literal(XmlNode node) =>
      nodes(node, 't').map((n) => n.innerText).join();
  final strings = zip.findFile('xl/sharedStrings.xml') == null
      ? <String>[]
      : nodes(xml('xl/sharedStrings.xml'), 'si').map(literal).toList();
  final paths = {
    for (final r in nodes(xml('xl/_rels/workbook.xml.rels'), 'Relationship'))
      r.getAttribute('Id'): r.getAttribute('Target')!,
  };
  final out = <String, Map<int, List<String>>>{};
  final tabs = nodes(xml('xl/workbook.xml'), 'sheet').toList();
  for (final sheet in tabs) {
    final name = singleSegment && tabs.length == 1
        ? 'Segment Values'
        : sheet.getAttribute('name')!;
    if (!headers.containsKey(name)) continue;
    if (singleSegment && name != 'Segment Values') continue;
    final id = sheet.attributes.firstWhere((a) => a.name.local == 'id').value;
    final path = paths[id]!;
    final content = xml(path.startsWith('/') ? path.substring(1) : 'xl/$path');
    final rows = out[name] = <int, List<String>>{};
    for (final cell in nodes(content, 'c')) {
      final addr = cell.getAttribute('r')!;
      // G is an Excel display aid. Never read or trust its cached posting flag.
      if (name == 'Segment Values' &&
          addr != 'G1' &&
          RegExp(r'^G[0-9]+$').hasMatch(addr)) {
        continue;
      }
      final type = cell.getAttribute('t');
      if (type == 'e' || nodes(cell, 'f').isNotEmpty) {
        throw FormatException('$name $addr — الصق القيم فقط.');
      }
      var value = type == 'inlineStr'
          ? literal(cell)
          : nodes(cell, 'v').firstOrNull?.innerText ?? '';
      if (value.isEmpty) continue;
      if (type == 's') value = strings[int.parse(value)];
      value = value.trim();
      if (value.isEmpty) continue;
      final m = RegExp(r'^([A-Z])(\d+)$').firstMatch(addr);
      final size = headers[name]!.length;
      if (m == null || addr.codeUnitAt(0) - 65 >= size || value.length > 250) {
        throw FormatException('$name $addr — راجع موضع الخلية وطول النص.');
      }
      final row = rows.putIfAbsent(
        int.parse(m[2]!),
        () => List.filled(size, ''),
      );
      row[addr.codeUnitAt(0) - 65] = value;
    }
  }
  return out;
}

Data setupFromRows(SheetRows sheets) {
  const input = 'Segment Values';
  final header = sheets[input]?[1];
  final legacy =
      header != null &&
      header.take(4).join('|') == ledgerHeaders[input]!.take(4).join('|') &&
      header.skip(4).every((v) => v.isEmpty);
  for (final h in ledgerHeaders.entries) {
    if (h.key == input && legacy) continue;
    if (sheets[h.key]?[1]?.join('|') != h.value.join('|')) {
      throw FormatException('راجع الورقة وعناوين الأعمدة في ${h.key}.');
    }
  }
  final ledger = sheets['Ledger']!;
  final l = ledger[2];
  if (ledger.length != 2 ||
      l == null ||
      l.first.isEmpty ||
      l.first.length > 140 ||
      !RegExp(r'^[A-Za-z]{3}$').hasMatch(l[1]) ||
      !RegExp(r'^[0-3]$').hasMatch(l[2]) ||
      !RegExp(r'^([1-9]|1[0-2])$').hasMatch(l[3])) {
    throw const FormatException(
      'Ledger 2 — أدخل الاسم والعملة من ثلاثة حروف والمنازل العشرية (٠–٣) وشهر البداية (١–١٢).',
    );
  }
  final widths = <int>[];
  final segments = sheets['Segments']!;
  for (var i = 0; i < 7; i++) {
    final r = segments[i + 2];
    final width = r == null ? 0 : int.tryParse(r[2]) ?? 0;
    if (segments.length != 8 ||
        r == null ||
        r[0] != '${i + 1}' ||
        r[1] != segmentNames[i] ||
        width < 1 ||
        width > 18) {
      throw FormatException(
        'Segments ${i + 2} — احتفظ بالترتيب وحدد الطول من ١ إلى ١٨.',
      );
    }
    widths.add(width);
  }
  final units = <String, List<String>>{};
  // The RPC's journal allowlist contains only details. Reporting nodes live
  // separately, including company descriptions independent of legal names.
  final hierarchy = {for (int i = 0; i < 7; i++) '$i': <String, Data>{}};
  final rowNumbers = <(int, String), int>{};
  final values = {for (int i = 0; i < 7; i++) '$i': <String, List<String>>{}};
  final identifiers = <String>{};
  final errors = <String>[];
  for (final name in ['Legal Entities', 'Business Units', 'Segment Values']) {
    for (final e in sheets[name]!.entries) {
      if (e.key == 1) continue;
      final r = e.value;
      void issue(String text) {
        if (errors.length < 10) errors.add('$name ${e.key} — $text');
      }

      if (name == 'Business Units') {
        if (!RegExp(r'^[a-zA-Z0-9_-]{1,30}$').hasMatch(r[0]) ||
            r[1].isEmpty ||
            units.containsKey(r[0]) ||
            !values['0']!.containsKey(r[2])) {
          issue('راجع رمز الوحدة الفريد واسمها ورمز الشركة.');
          continue;
        }
        units[r[0]] = r.sublist(1);
        continue;
      }
      final entity = name == 'Legal Entities';
      final pos = entity ? 0 : segmentNames.indexOf(r.first);
      final code = entity ? r.first : r[1];
      if (!entity && pos < 0) {
        issue('اختر مقطعاً من القائمة.');
        continue;
      }
      if (!RegExp(r'^[0-9]+$').hasMatch(code) || code.length != widths[pos]) {
        issue('يتطلب ${segmentNames[pos]} رمزاً من ${widths[pos]} أرقام.');
        continue;
      }
      if (entity
          ? values['0']!.containsKey(code)
          : hierarchy['$pos']!.containsKey(code)) {
        issue('الرمز $code مكرر.');
        continue;
      }
      if (entity) {
        if (r.sublist(1, 5).contains('') ||
            !identifiers.add(r[2].toLowerCase())) {
          issue('أدخل الاسم ومعرّفاً فريداً والدولة والعنوان.');
          continue;
        }
        values['0']![code] = r.sublist(1);
        continue;
      }
      if (r[2].isEmpty ||
          (pos == 2
              ? ![
                  'Asset',
                  'Liability',
                  'Equity',
                  'Revenue',
                  'Expense',
                ].contains(r[3])
              : r[3].isNotEmpty)) {
        issue('الوصف مطلوب. اختر نوع الحساب للحساب الطبيعي فقط.');
        continue;
      }
      if (legacy && r.skip(4).any((v) => v.isNotEmpty)) {
        issue('استخدم القالب الجديد لتحديد نوع القيمة والرمز الأب.');
        continue;
      }
      final type = legacy ? 'Detail' : r[5];
      if (!const ['Parent', 'Detail'].contains(type)) {
        issue('اختر Parent أو Detail في عمود Value Type.');
        continue;
      }
      if (pos == 0 && values['0']!.containsKey(code) != (type == 'Detail')) {
        issue('يجب أن يظهر رمز الشركة التفصيلي وحده في Legal Entities.');
        continue;
      }
      rowNumbers[(pos, code)] = e.key;
      hierarchy['$pos']![code] = {
        'name': r[2],
        'account': r[3],
        'parent': legacy ? '' : r[4],
        'type': type,
      };
      if (type == 'Detail' && pos != 0) values['$pos']![code] = r.sublist(2, 4);
    }
  }
  if (errors.isNotEmpty) throw FormatException(errors.join('\n'));
  for (final company in values['0']!.entries) {
    hierarchy['0']!.putIfAbsent(company.key, () => _detail(company.value, 0));
  }
  for (int i = 0; i < 7; i++) {
    final nodes = hierarchy['$i']!;
    for (final entry in nodes.entries) {
      final line = rowNumbers[(i, entry.key)];
      final prefix = '$input $line — ${segmentNames[i]} ${entry.key}';
      final seen = {entry.key};
      String code = entry.value['parent'];
      while (code.isNotEmpty) {
        final ancestor = nodes[code];
        if (ancestor == null || ancestor['type'] != 'Parent') {
          throw FormatException(
            '$prefix — اختر رمزاً أباً من نفس المقطع. راجع $code.',
          );
        }
        if (!seen.add(code)) {
          throw FormatException('$prefix — يوجد ارتباط دائري عند الرمز $code.');
        }
        if (seen.length > 64) {
          throw FormatException('$prefix — الحد الأقصى ٦٤ مستوى.');
        }
        if (entry.value['account'] != ancestor['account']) {
          throw FormatException(
            '$prefix — نوع الحساب يختلف عن نوع الحساب الأب $code.',
          );
        }
        code = ancestor['parent'];
      }
    }
    if (values['$i']!.length < (i == 2 ? 2 : 1)) {
      throw FormatException(
        'أكمل القيم التفصيلية في ${segmentNames[i]}. يلزم حسابان طبيعيان تفصيليان على الأقل.',
      );
    }
  }
  for (final key in values['0']!.keys) {
    if (!units.values.any((u) => u[1] == key)) {
      throw FormatException('أضف وحدة أعمال للشركة $key.');
    }
  }
  return {
    'ledger': {
      'name': l[0],
      'currency': l[1].toUpperCase(),
      'scale': int.parse(l[2]),
      'start': int.parse(l[3]),
    },
    'widths': widths,
    'units': units,
    'values': values,
    'hierarchy': hierarchy,
  };
}

Data _detail(List item, int segment) => {
  'name': item[0],
  'account': segment == 2 ? item[1] : '',
  'type': 'Detail',
  'parent': '',
};

// Workspaces configured with the original flat workbook remain readable.
Map<String, Data> segmentNodes(Data setup, int segment) {
  final Map? nodes = setup['hierarchy']?['$segment'];
  if (nodes != null) return nodes.cast<String, Data>();
  final Map values = setup['values']['$segment'];
  return {
    for (final e in values.entries) e.key as String: _detail(e.value, segment),
  };
}

bool disabledCode(Data setup, int segment, String code) =>
    setup['disabled']?['$segment:$code'] == true;

bool isParentCode(Data setup, int segment, String code) =>
    setup['hierarchy']?['$segment']?[code]?['type'] == 'Parent';

Map enabledValues(Data setup, int segment) {
  final Map all = setup['values']['$segment'];
  if (setup['disabled'] == null && setup['hierarchy'] == null) return all;
  return {
    for (final e in all.entries)
      if (!disabledCode(setup, segment, e.key) &&
          !isParentCode(setup, segment, e.key))
        e.key: e.value,
  };
}

Map enabledUnits(Data setup) => {
  for (final e in (setup['units'] as Map).entries)
    if (!disabledCode(setup, 0, e.value[1])) e.key: e.value,
};

bool usesDisabled(Data setup, List lines) => lines.any((line) {
  for (int i = 0; i < 7; i++) {
    if (disabledCode(setup, i, line['codes'][i])) return true;
  }
  return false;
});

String journalKind(Data d) => d['kind'] == 'opening'
    ? 'أرصدة افتتاحية'
    : categories[d['source']]![d['kind']]!;

// Roll up each combination once along its unique path to the root.
Map<String, List<BigInt>> segmentBalances(
  Map<String, List<BigInt>> trial,
  int segment,
  Map<String, Data> nodes,
) {
  final result = <String, List<BigInt>>{};
  for (final entry in trial.entries) {
    var code = entry.key.split('-')[segment];
    while (code.isNotEmpty) {
      final sums = result.putIfAbsent(code, () => [BigInt.zero, BigInt.zero]);
      sums[0] += entry.value[0];
      sums[1] += entry.value[1];
      code = nodes[code]?['parent'] ?? '';
    }
  }
  return result;
}

List<Data> filterJournals(
  List<Data> rows, {
  String source = '',
  String status = '',
  String search = '',
  String from = '',
  String to = '',
}) {
  final q = search.trim().toLowerCase();
  return rows.where((row) {
    final Data d = row['document'];
    final String day = d['day'];
    return (source.isEmpty || d['source'] == source) &&
        (status.isEmpty || row['status'] == status) &&
        (from.isEmpty || day.compareTo(from) >= 0) &&
        (to.isEmpty || day.compareTo(to) <= 0) &&
        (q.isEmpty ||
            [
              row['id'],
              d['ref'],
              d['description'],
              d['batch'] ?? '',
              row['gl_batch'] ?? '',
              row['gl_request_id'] ?? '',
              d['batchDescription'] ?? '',
              d['category'] ?? '',
              d['party'],
              d['unit'],
              journalKind(d),
              for (final l in d['lines']) ...[l['codes'].join('-'), l['note']],
            ].join(' ').toLowerCase().contains(q));
  }).toList();
}

Map<String, List<BigInt>> postedBalances(List<Data> rows) {
  final result = <String, List<BigInt>>{};
  for (final r in rows.where((r) => r['status'] == 'final')) {
    for (final line in r['document']['lines']) {
      final sums = result.putIfAbsent(
        line['codes'].join('-'),
        () => [BigInt.zero, BigInt.zero],
      );
      sums[0] += BigInt.parse(line['dr']);
      sums[1] += BigInt.parse(line['cr']);
    }
  }
  return result;
}

Uint8List journalCsv(List<Data> rows, Data setup) {
  final buf = StringBuffer('\ufeff');
  void record(List fields) {
    buf.writeln(
      fields
          .map((v) {
            var s = v.toString();
            if (RegExp(r'^[\s]*[=+@-]').hasMatch(s)) s = "'$s";
            return '"${s.replaceAll('"', '""')}"';
          })
          .join(','),
    );
  }

  record([
    'Journal ID',
    'Status',
    'Source',
    'Type',
    'Reference',
    'Date',
    'Description',
    'Party / asset / bank',
    'BU',
    'Currency',
    ...segmentNames,
    'Combination',
    'Account name',
    'Debit',
    'Credit',
    'Line note',
    'Created',
    'Posted',
    'Series',
    'Occurrence',
    'Batch',
    'Batch description',
    'Category',
    'Completion',
    'Accounting month',
    'GL Batch',
    'GL Request',
  ]);
  final ledger = setup['ledger'];
  for (final r in rows) {
    final d = r['document'];
    for (final l in d['lines']) {
      record([
        r['id'],
        r['status'],
        d['source'],
        d['kind'],
        d['ref'],
        d['day'],
        d['description'],
        d['party'],
        d['unit'],
        ledger['currency'],
        ...l['codes'],
        l['codes'].join('-'),
        setup['values']['2'][l['codes'][2]][0],
        money(l['dr'], ledger['scale']),
        money(l['cr'], ledger['scale']),
        l['note'],
        r['created_at'] ?? '',
        r['posted_at'] ?? '',
        d['series'] ?? '',
        d['occurrence'] ?? '',
        d['batch'] ?? '',
        d['batchDescription'] ?? '',
        d['category'] ?? '',
        if (d['kind'] == 'manual' || d['kind'] == 'recurring')
          r['status'] == 'final' || d['completed'] == true
              ? 'Complete'
              : 'Incomplete'
        else
          '',
        (d['day'] as String).substring(0, 7),
        r['gl_batch'] ?? '',
        r['gl_request_id'] ?? '',
      ]);
    }
  }
  return Uint8List.fromList(utf8.encode(buf.toString()));
}
