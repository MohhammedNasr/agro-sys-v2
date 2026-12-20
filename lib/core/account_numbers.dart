import 'finance.dart';

typedef AccountRequest = Future<dynamic> Function(String, Data);

/// Scoped to a company and workspace. A loaded form retains its own numbering
/// snapshot until refreshed, so an edit in another window can't reroute it.
class NumberedWorkspace {
  NumberedWorkspace(this.numbering);
  final AccountRequest numbering;
  Data _catalog = {};
  AccountNumbers _numbers = AccountNumbers({});

  void _use(Data data) {
    _catalog = {...data}..remove('setup');
    _numbers = AccountNumbers(_catalog);
  }

  AccountRequest wrap(AccountRequest request) => (action, input) async {
    if (action == 'load') _use(await numbering('number_list', {}));
    final numbers = _numbers;
    final translated = numbers.write(input);
    final result = await request(action, translated);
    final mapped = numbers.read(result);
    if (action == 'draft_load' && _catalog.containsKey('sequence')) {
      return <String, dynamic>{...mapped, 'numbering': _catalog};
    }
    return mapped;
  };
}

/// The third GL segment has a stable database key and a current business code.
/// Transform only known account fields. Document numbers, amounts, employee
/// numbers and all other segments may contain the exact same digits.
class AccountNumbers {
  AccountNumbers(Data catalog)
    : current = Map<String, String>.from(catalog['numbers'] ?? const {}),
      sequence = catalog['sequence'] ?? 0,
      reserved = Set<String>.from(catalog['reserved'] ?? const []);

  final Map<String, String> current;
  final Set<String> reserved;
  final int sequence;
  late final original = {for (final e in current.entries) e.value: e.key};

  static const _distributions = {
    'codes',
    'account',
    'accrual',
    'variance',
    'expense',
    'offset',
    'deferred',
    'revenueAccount',
    'deferredAccount',
    'assetAccount',
    'costAccount',
    'clearing',
    'reserve',
    'cash',
    'tax_account',
    'gain',
    'loss',
    'asset',
    'revenue',
    'debit',
    'credit',
    'receivable',
  };

  dynamic read(dynamic value) => _translate(value, current);
  Data write(Data value) => _translate(value, original);

  dynamic _translate(dynamic input, Map<String, String> mapping) {
    if (mapping.isEmpty && reserved.isEmpty) return input;
    final writing = identical(mapping, original);
    String code(String s) {
      final mapped = mapping[s];
      if (mapped != null) return mapped;
      // Never silently accept a withdrawn number from an imported workbook.
      if (writing && (current.containsKey(s) || reserved.contains(s))) {
        throw const FormatException('number_reserved');
      }
      return s;
    }

    String disabled(String s) =>
        s.startsWith('2:') ? '2:${code(s.substring(2))}' : s;
    Data chart(Data cfg) {
      final result = {...cfg};
      for (final key in ['values', 'hierarchy']) {
        final segments = cfg[key] as Map?;
        if (segments == null) continue;
        final mapped = <String, dynamic>{};
        for (final e in (segments['2'] as Map).entries) {
          final k = code(e.key);
          if (mapped.containsKey(k)) {
            throw const FormatException('number_reserved');
          }
          mapped[k] = key == 'values'
              ? e.value
              : <String, dynamic>{
                  ...(e.value as Map).cast<String, dynamic>(),
                  'parent': code(e.value['parent']),
                };
        }
        result[key] = <String, dynamic>{
          ...segments.cast<String, dynamic>(),
          // Stable keys can have a different order from the numbers now
          // printed on the chart, pickers and Excel review.
          '2': writing
              ? mapped
              : <String, dynamic>{
                  for (final key in mapped.keys.toList()..sort())
                    key: mapped[key],
                },
        };
      }
      if (cfg['disabled'] is Map) {
        result['disabled'] = {
          for (final e in (cfg['disabled'] as Map).entries)
            disabled(e.key): e.value,
        };
      }
      return result;
    }

    dynamic row(dynamic v) {
      if (v is! List || v.length < 5 || v[0] != segmentNames[2]) return v;
      return [...v]
        ..[1] = code(v[1])
        ..[4] = code(v[4]);
    }

    dynamic visit(dynamic v, [String? field]) {
      if (v is String && (field == 'liability' || field == 'taxAccount')) {
        return code(v);
      }
      if (v is List) {
        if (_distributions.contains(field) &&
            v.length == 7 &&
            v.every((s) => s is String)) {
          return List<String>.from(v)..[2] = code(v[2]);
        }
        return [for (final item in v) visit(item)];
      }
      if (v is! Map) return v;
      if (v['ledger'] is Map && v['widths'] is List && v['values'] is Map) {
        return chart(v.cast<String, dynamic>());
      }
      if (v['sheets'] is Map && v['sheets']['Segment Values'] is Map) {
        final sheets = v['sheets'] as Map;
        return <String, dynamic>{
          ...v.cast<String, dynamic>(),
          'sheets': <String, dynamic>{
            ...sheets.cast<String, dynamic>(),
            'Segment Values': {
              for (final e in (sheets['Segment Values'] as Map).entries)
                e.key: row(e.value),
            },
          },
          if (v['originals'] is Map)
            'originals': {
              for (final e in (v['originals'] as Map).entries)
                e.key: row(e.value),
            },
          if (v['disabled'] is List)
            'disabled': [for (final s in v['disabled']) disabled(s)],
        };
      }
      return <String, dynamic>{
        for (final e in v.entries) e.key: visit(e.value, e.key),
      };
    }

    return visit(input);
  }
}
