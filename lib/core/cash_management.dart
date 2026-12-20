import 'finance.dart' show Data;

class StatementSummary {
  StatementSummary(this.record) : endDay = record['body']['endDay'] ?? '';
  final Data record;
  String endDay;
  int matched = 0, open = 0, ambiguous = 0, noMatch = 0;
  int get exceptions => ambiguous + noMatch;
  String get bank => record['body']['bank'];
  String get code => record['code'];
  BigInt get closing => BigInt.parse(record['body']['closing']);
}

class CashBalance {
  CashBalance(this.account, this.statement);
  final Data account;
  final StatementSummary? statement;
  String get code => account['code'];
  BigInt get target => BigInt.parse(account['body']['balanceTarget'] ?? '0');
  BigInt? get variance =>
      statement == null ? null : statement!.closing - target;
}

// Reproduce the posting engine's exact-match rule for the preview, including
// competition for a journal line from another statement of the same account.
typedef _MatchKey = (String, String, String, String);

class CashOverview {
  CashOverview(List<Data> items, List<Data> ledger) {
    final statements = <int, StatementSummary>{};
    final claimed = <String>{};
    final pending = <_MatchKey, int>{}, available = <_MatchKey, int>{};
    _MatchKey key(Data b) => (b['bank'], b['day'], b['ref'], b['amount']);
    final lines = <Data>[];
    for (final row in items) {
      if (row['kind'] == 'statement') {
        statements[row['id']] = StatementSummary(row);
      } else if (row['kind'] == 'statement_line') {
        lines.add(row);
        final Data b = row['body'];
        if (row['state'] == 'matched') {
          claimed.add(b['match']);
        } else {
          pending.update(key(b), (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }
    for (final row in ledger) {
      if (row['ref'] != null && !claimed.contains(row['key'])) {
        available.update(key(row), (v) => v + 1, ifAbsent: () => 1);
      }
    }
    for (final line in lines) {
      final s = statements[line['parent_id']];
      if (s == null) continue;
      final Data b = line['body'];
      final String day = b['day'];
      // Older statements did not store their closing date.
      if (day.compareTo(s.endDay) > 0) s.endDay = day;
      if (line['state'] == 'matched') {
        s.matched++;
      } else {
        s.open++;
        final k = key(b);
        if (!available.containsKey(k)) {
          s.noMatch++;
        } else if (available[k] != 1 || pending[k] != 1) {
          s.ambiguous++;
        }
      }
    }
    summaries.addAll(statements.values);
    summaries.sort((x, y) {
      final date = y.endDay.compareTo(x.endDay);
      return date != 0
          ? date
          : (y.record['id'] as int).compareTo(x.record['id']);
    });
    final latest = <String, StatementSummary>{};
    for (final s in summaries) {
      latest.putIfAbsent(s.bank, () => s);
    }
    for (final row in items.where((r) => r['kind'] == 'bank')) {
      balances.add(CashBalance(row, latest[row['code']]));
    }
  }
  final summaries = <StatementSummary>[];
  final balances = <CashBalance>[];
}
