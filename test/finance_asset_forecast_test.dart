import 'package:agronova/features/finance_asset_forecast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Inputs in cents. The default asset has a cost of 12,000 and a 5-year life.
  List<AssetForecastMonth> project({
    int cost = 1200000,
    int residual = 0,
    int life = 60,
    DateTime? day,
    AssetMethod method = AssetMethod.straightLine,
    AssetProrate prorate = AssetProrate.fullMonth,
    bool cip = false,
    int used = 0,
    int? reserve,
  }) => assetForecast(
    cost: BigInt.from(cost),
    residual: BigInt.from(residual),
    lifeMonths: life,
    inService: day ?? DateTime(2028, 1, 31),
    method: method,
    prorate: prorate,
    cip: cip,
    monthsUsed: used,
    accumulated: reserve == null ? null : BigInt.from(reserve),
  );

  test('Mid-month straight-line splits 12,000 into 100 + 59 × 200 + 100', () {
    final rows = project(prorate: AssetProrate.midMonth);
    expect(rows, hasLength(61));
    expect(rows.first.month, DateTime.utc(2028, 1));
    expect(rows[1].month, DateTime.utc(2028, 2));
    expect(rows.last.month, DateTime.utc(2033, 1));
    expect(rows.first.depreciation, BigInt.from(10000));
    expect(
      rows.skip(1).take(59).map((r) => r.depreciation),
      everyElement(BigInt.from(20000)),
    );
    expect(rows.last.depreciation, BigInt.from(10000));
    expect(rows.last.accumulated, BigInt.from(1200000));
    expect(rows.last.nbv, BigInt.zero);
  });

  test(
    'Double-declining charges opening NBV until straight-line catches up',
    () {
      final rows = project(life: 12, method: AssetMethod.doubleDeclining);
      expect(rows, hasLength(12));
      expect(
        rows.take(6).map((r) => r.method),
        everyElement(AssetMethod.doubleDeclining),
      );
      expect(
        rows.skip(6).map((r) => r.method),
        everyElement(AssetMethod.straightLine),
      );
      expect(rows.first.depreciation, BigInt.from(200000));
      expect(rows[1].depreciation, BigInt.from(166667));
      expect(rows[5].nbv, BigInt.from(401877));
      expect(rows[6].depreciation, BigInt.from(66980));
      expect(rows.last.nbv, BigInt.zero);
    },
  );

  test('CIP accumulates three invoices and starts depreciation in April', () {
    var cost = 0, month = 1;
    for (final invoice in [300000, 400000, 500000]) {
      cost += invoice;
      expect(
        project(cost: cost, day: DateTime(2028, month++), cip: true),
        isEmpty,
      );
    }
    final rows = project(cost: cost, day: DateTime(2028, 4, 18));
    expect(rows.first.month, DateTime.utc(2028, 4));
    expect(rows.first.depreciation, BigInt.from(20000));
    expect(rows.first.nbv, BigInt.from(1180000));
  });

  test(
    'A backdated increase has a different result than a prospective change',
    () {
      // In April, an increase of 1,180 effective in February raises the charge
      // from 200 to 220. The difference for February and March is 40.
      final march = project()[2];
      final revised = project(cost: 1318000, used: 1, reserve: 20000);
      expect(revised.first.month, DateTime.utc(2028, 2));
      expect(revised[1].accumulated - march.accumulated, BigInt.from(4000));
      expect(revised[2].depreciation, BigInt.from(22000));
      final prospective = project(cost: 1318000, used: 3, reserve: 60000);
      expect(prospective.first.month, DateTime.utc(2028, 4));
      expect(prospective.first.depreciation, BigInt.from(22070));
      expect(prospective.last.nbv, BigInt.zero);
    },
  );

  test(
    'Following month crosses year end and rounds the remaining amount half up',
    () {
      final rows = project(
        cost: 105,
        residual: 5,
        life: 3,
        day: DateTime(2028, 12, 31),
        prorate: AssetProrate.followingMonth,
      );
      expect(rows.first.month, DateTime.utc(2029, 1));
      expect(rows.map((r) => r.depreciation.toInt()), [33, 34, 33]);
      expect(rows.last.nbv, BigInt.from(5));
    },
  );

  test(
    'Charges stop at residual even if declining balance reaches it early',
    () {
      final rows = project(
        residual: 1190000,
        method: AssetMethod.doubleDeclining,
      );
      expect(rows.single.depreciation, BigInt.from(10000));
      expect(rows.single.nbv, BigInt.from(1190000));
      expect(project(used: 60, reserve: 1200000), isEmpty);
    },
  );

  test(
    'Every schedule reconciles to cost, from a single cent to the book limit',
    () {
      for (final method in AssetMethod.values) {
        for (final prorate in AssetProrate.values) {
          for (final cost in [2, 999999999999999]) {
            final rows = project(
              cost: cost,
              residual: 1,
              method: method,
              prorate: prorate,
            );
            var sum = BigInt.zero;
            for (final row in rows) {
              expect(row.depreciation.isNegative, isFalse);
              sum += row.depreciation;
              expect(row.accumulated, sum);
              expect(row.nbv + sum, BigInt.from(cost));
            }
            expect(rows.last.nbv, BigInt.one);
          }
        }
      }
    },
  );

  test('Reject invalid amounts, lives, service dates and opening reserves', () {
    for (final invalid in [
      () => project(cost: 0),
      () => project(cost: 1000000000000000),
      () => project(residual: -1),
      () => project(residual: 1200000),
      () => project(life: 0),
      () => project(life: 1000),
      () => project(day: DateTime(1899)),
      () => project(used: 61),
      () => project(used: 3),
      () => project(used: 3, reserve: -1),
      () => project(used: 3, reserve: 1200000, residual: 1),
      () => project(used: 60, reserve: 0),
      () => project(used: 1, reserve: 20000, cip: true),
    ]) {
      expect(invalid, throwsArgumentError);
    }
  });
}
