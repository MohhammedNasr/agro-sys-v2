enum AssetMethod { straightLine, doubleDeclining }

enum AssetProrate { fullMonth, midMonth, followingMonth }

class AssetForecastMonth {
  const AssetForecastMonth({
    required this.month,
    required this.depreciation,
    required this.accumulated,
    required this.nbv,
    required this.method,
  });

  /// First day of the calendar month, represented in UTC.
  final DateTime month;
  final BigInt depreciation, accumulated, nbv;

  /// Method used this month, including any switch to straight-line.
  final AssetMethod method;
}

/// Projects remaining depreciation in integer minor units. This never posts
/// journals or checks open periods. The posting RPC currently supports only
/// full-month straight-line depreciation and rejects zero charges.
///
/// For a prospective change, supply the number of schedule rows already
/// recognized in [monthsUsed] and the corresponding opening [accumulated]
/// reserve. Construction in progress ([cip]) earns no depreciation.
List<AssetForecastMonth> assetForecast({
  required BigInt cost,
  required BigInt residual,
  required int lifeMonths,
  required DateTime inService,
  AssetMethod method = AssetMethod.straightLine,
  AssetProrate prorate = AssetProrate.fullMonth,
  bool cip = false,
  int monthsUsed = 0,
  BigInt? accumulated,
}) {
  if (cost <= BigInt.zero || cost.toString().length > 15) {
    throw ArgumentError.value(cost, 'cost', 'Expected 1–15 positive digits');
  }
  if (residual.isNegative || residual >= cost) {
    throw ArgumentError.value(residual, 'residual', 'Must be ≥ 0 and < cost');
  }
  RangeError.checkValueInInterval(lifeMonths, 1, 999, 'lifeMonths');
  RangeError.checkValueInInterval(inService.year, 1900, 2999, 'inService');
  final midMonth = prorate == AssetProrate.midMonth;
  final periods = lifeMonths + (midMonth ? 1 : 0);
  RangeError.checkValueInInterval(monthsUsed, 0, periods, 'monthsUsed');

  var reserve = accumulated ?? BigInt.zero;
  final basis = cost - residual;
  if (reserve.isNegative ||
      reserve > basis ||
      (monthsUsed == 0 && reserve != BigInt.zero) ||
      (monthsUsed > 0 && accumulated == null) ||
      (monthsUsed == periods && reserve != basis)) {
    throw ArgumentError.value(
      accumulated,
      'accumulated',
      'Reserve must match elapsed periods and stay within depreciable cost',
    );
  }
  if (cip) {
    if (monthsUsed != 0) {
      throw ArgumentError.value(
        monthsUsed,
        'monthsUsed',
        'CIP cannot depreciate',
      );
    }
    return const [];
  }

  final start =
      inService.month + (prorate == AssetProrate.followingMonth ? 1 : 0);
  final life = BigInt.from(lifeMonths);
  final rows = <AssetForecastMonth>[];
  for (var i = monthsUsed; i < periods && reserve < basis; i++) {
    // Half-month weights let the first and last halves share a full month.
    final weight = midMonth && (i == 0 || i == lifeMonths)
        ? BigInt.one
        : BigInt.two;
    final remaining = BigInt.from(
      2 * (lifeMonths - i) + (midMonth && i > 0 ? 1 : 0),
    );
    final opening = cost - reserve;
    final available = opening - residual;

    // Compare exact rates before rounding. Double-declining charges twice
    // the monthly rate on opening NBV, then switches permanently at parity.
    if (opening * remaining <= available * life) {
      method = AssetMethod.straightLine;
    }
    final (base, divisor) = method == AssetMethod.doubleDeclining
        ? (opening, life)
        : (available, remaining);
    // Positive amounts round half up, as in the full-month posting RPC.
    final rounded = (base * weight + divisor ~/ BigInt.two) ~/ divisor;
    final charge = rounded > available ? available : rounded;
    reserve += charge;
    rows.add(
      AssetForecastMonth(
        month: DateTime.utc(inService.year, start + i),
        depreciation: charge,
        accumulated: reserve,
        nbv: cost - reserve,
        method: method,
      ),
    );
  }
  return rows;
}
