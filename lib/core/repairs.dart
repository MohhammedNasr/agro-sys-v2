import 'finance.dart';

/// Read-only company snapshot. IDs come from persisted rows, never a PO label.
class RepairBook {
  RepairBook(Data snapshot)
    : incidents = _rows(snapshot, 'repairs'),
      jobs = _rows(snapshot, 'requests'),
      entries = _rows(snapshot, 'movements'),
      peers = _rows(snapshot, 'peers'),
      readings = _rows(snapshot, 'readings'),
      team = _rows(snapshot, 'team');
  final List<Data> incidents, jobs, entries, peers, readings, team;
  static List<Data> _rows(Data data, String key) =>
      (data[key] as List? ?? const []).cast<Data>();
  late final byId = {for (final r in incidents) r['id']: r};
  late final jobById = {for (final q in jobs) q['id']: q};

  Data tag(Data job, [Data? receipt]) {
    final incident = byId[job['repair_id']]!;
    return {
      'requestId': job['id'],
      'repairId': incident['id'],
      'assetId': incident['asset_id'],
      'vehicle': incident['vehicle'],
      'costType': job['cost_type'],
      if (receipt != null) 'receiptId': receipt['receipt_id'],
      if (job['cost_type'] == 'rental') ...{
        'rentalStart': job['rental_start'],
        'rentalEnd': job['rental_end'],
        'approvedBy': job['approved_by'],
      },
    };
  }

  /// A draft can reclaim its own reservation when the line is edited.
  List<Data> candidates(String supplier, String unit, {int? invoice}) {
    final options = <Data>[];
    for (final q in jobs) {
      if (q['can_bill'] != true ||
          q['supplier_id'] != supplier ||
          byId[q['repair_id']]?['unit'] != unit)
        continue;
      if (q['route'] == 'direct') {
        if (q['linked'] == null || q['linked'] == invoice)
          options.add({'job': q, 'tag': tag(q), 'remaining': q['amount']});
        continue;
      }
      for (final r in entries.where(
        (e) =>
            e['request_id'] == q['id'] &&
            e['source'] == 'receipt' &&
            e['status'] == 'final',
      )) {
        var available = BigInt.parse(r['remaining']);
        if (invoice != null) {
          for (final m in entries.where(
            (e) =>
                e['invoice_id'] == invoice &&
                e['receipt_id'] == r['receipt_id'],
          )) {
            available += BigInt.parse(m['net']);
          }
        }
        if (available > BigInt.zero)
          options.add({
            'job': q,
            'receipt': r,
            'tag': tag(q, r),
            'remaining': available.toString(),
          });
      }
    }
    return options;
  }

  /// Incident counts use report dates. Charges use accounting dates.
  /// Distances require verified boundary readings, independent of fault reports.
  List<VehicleTotals> analyze(
    String from,
    String to, {
    Map<String, String> filters = const {},
    String? today,
  }) {
    final start = DateTime.parse('${from}T00:00:00Z');
    final end = DateTime.parse('${to}T00:00:00Z');
    if (end.isBefore(start)) throw const FormatException('range');
    final now = DateTime.parse('${today ?? dayKey(DateTime.now())}T00:00:00Z');
    bool within(String day) =>
        day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
    bool match(String key, dynamic value) =>
        (filters[key] ?? '').isEmpty || filters[key] == value.toString();
    final vehicles = <int, VehicleTotals>{};
    VehicleTotals totals(int id, String name) =>
        vehicles.putIfAbsent(id, () => VehicleTotals(id, name));
    final profiles = {for (final p in peers) p['asset_id']: p};
    final groups = <int, List<Data>>{}, lines = <int, List<Data>>{};
    for (final q in jobs) {
      if (match('supplier', q['supplier_id']))
        (groups[q['repair_id']] ??= []).add(q);
    }
    for (final e in entries) {
      if (within(e['day'])) (lines[e['request_id']] ??= []).add(e);
    }
    for (final r in incidents) {
      if (!match('employee', r['employee']) ||
          !match('maintenance', r['maintenance']) ||
          !match('fault', r['fault']))
        continue;
      final selected = groups[r['id']] ?? [];
      if ((filters['supplier'] ?? '').isNotEmpty && selected.isEmpty) continue;
      final v = totals(r['asset_id'], r['vehicle']);
      final counted = within(r['reported']);
      var include = counted;
      if (counted) {
        v.count++;
        if (r['maintenance'] == 'unscheduled' && !v.faults.add(r['fault']))
          v.repeats++;
      }
      // Downtime is [stop,ready), rental is inclusive. Merge overlapping days.
      if (r['stopped'] != null) {
        final until = r['ready'] == null
            ? now.add(const Duration(days: 1))
            : DateTime.parse('${r['ready']}T00:00:00Z');
        if (v.addInterval(v.down, r['stopped'], until, start, end))
          include = true;
      }
      for (final q in selected) {
        final rental = q['cost_type'] == 'rental';
        if (rental) {
          final until = DateTime.parse(
            '${q['rental_end']}T00:00:00Z',
          ).add(const Duration(days: 1));
          if (v.addInterval(v.rented, q['rental_start'], until, start, end)) {
            include = true;
            if (r['ready'] != null && q['rental_end'].compareTo(r['ready']) > 0)
              v.lateRental = true;
          }
        }
        for (final e in lines[q['id']] ?? <Data>[]) {
          include = true;
          if (e['source'] == 'settlement') continue;
          final net = BigInt.parse(e['net']);
          if (e['status'] != 'final') {
            v.pending += net;
          } else if (rental) {
            v.rental += net;
          } else if (r['maintenance'] == 'scheduled') {
            v.scheduled += net;
          } else {
            v.unscheduled += net;
          }
        }
        if (q['route'] == 'direct' &&
            q['linked'] == null &&
            q['invoice_date'] != null &&
            within(q['invoice_date'])) {
          include = true;
          if (q['amount'] != null) v.pending += BigInt.parse(q['amount']);
        }
      }
      if (include) {
        v.incidents.add(r);
        v.employees.add(r['employee']);
      }
    }
    // A peer with verified travel and no breakdowns has a valid zero rate.
    for (final p in peers) {
      if (p['vehicle'] is String) totals(p['asset_id'], p['vehicle']);
    }
    for (final v in vehicles.values) {
      final km = {
        for (final x in readings.where((e) => e['asset_id'] == v.id))
          x['day']: x['km'] as int,
      };
      if (km[from] != null && km[to] != null && km[to]! > km[from]!)
        v.km = km[to]! - km[from]!;
      final p = profiles[v.id];
      if (p != null) {
        v.group = (
          p['model'].toString().trim().toLowerCase(),
          p['model_year'] as int,
          p['usage'].toString().trim().toLowerCase(),
        );
        v.overLimit =
            v.rate != null &&
            p['threshold'] != null &&
            v.rate! > (p['threshold'] as num);
      }
    }
    for (final v in vehicles.values) {
      if (v.group == null) continue;
      final others = vehicles.values.where(
        (o) =>
            o != v &&
            o.group == v.group &&
            o.rate != null &&
            (o.incidents.isNotEmpty ||
                filters.entries.every(
                  (e) => e.key == 'asset' || e.value.isEmpty,
                )),
      );
      if (others.isNotEmpty)
        v.average =
            others.fold<double>(0, (s, e) => s + e.rate!) / others.length;
    }
    return vehicles.values
        .where(
          (v) =>
              match('asset', v.id) &&
              (v.incidents.isNotEmpty ||
                  v.km != null &&
                      filters.entries.every(
                        (e) => e.key == 'asset' || e.value.isEmpty,
                      )),
        )
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }
}

class VehicleTotals {
  VehicleTotals(this.id, this.name);
  final int id;
  final String name;
  final incidents = <Data>[];
  final faults = <String>{}, employees = <String>{};
  final down = <(int, int)>[], rented = <(int, int)>[];
  int count = 0, repeats = 0;
  int? km;
  BigInt scheduled = BigInt.zero,
      unscheduled = BigInt.zero,
      rental = BigInt.zero,
      pending = BigInt.zero;
  BigInt get total => scheduled + unscheduled + rental;
  (String, int, String)? group;
  bool lateRental = false, overLimit = false;
  double? average;
  double? get rate => km == null ? null : unscheduled.toDouble() * 1000 / km!;
  double? get variance => average == null || average == 0 || rate == null
      ? null
      : (rate! - average!) * 100 / average!;
  bool addInterval(
    List<(int, int)> list,
    String day,
    DateTime until,
    DateTime from,
    DateTime to,
  ) {
    final first = DateTime.parse('${day}T00:00:00Z');
    final last = to.add(const Duration(days: 1));
    final a = first.isBefore(from) ? from : first,
        b = until.isAfter(last) ? last : until;
    if (!b.isAfter(a)) return false;
    list.add((a.difference(from).inDays, b.difference(from).inDays));
    return true;
  }

  int days(List<(int, int)> ranges) {
    var result = 0, end = 0;
    for (final (a, b) in [...ranges]..sort((x, y) => x.$1.compareTo(y.$1))) {
      if (b > end) {
        result += b - (a > end ? a : end);
        end = b;
      }
    }
    return result;
  }
}
