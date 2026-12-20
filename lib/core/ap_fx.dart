import 'finance.dart' show western;

// Exact integer arithmetic in both native and web builds. SQL uses the same
// cumulative allocation so a final payment clears the last minor unit.
BigInt _rounded(BigInt a, BigInt b) => (a + b ~/ BigInt.two) ~/ b;

BigInt apFxAmount(BigInt cents, String rate, int scale) {
  final raw = western(rate);
  if (!RegExp(r'^[0-9]{1,12}(\.[0-9]{1,12})?$').hasMatch(raw) ||
      cents <= BigInt.zero ||
      cents.toString().length > 15 ||
      scale < 0 ||
      scale > 6) {
    throw const FormatException('fx_amount');
  }
  final parts = raw.split('.');
  final denominator = BigInt.from(
    10,
  ).pow(2 + (parts.length == 2 ? parts.last.length : 0));
  final result = _rounded(
    cents * BigInt.parse(parts.join()) * BigInt.from(10).pow(scale),
    denominator,
  );
  if (result <= BigInt.zero || result.toString().length > 15) {
    throw const FormatException('fx_amount');
  }
  return result;
}

class ApFxQuote {
  final BigInt cash, released;
  BigInt get loss => cash - released;
  String? get account => loss.isNegative
      ? '430001'
      : loss == BigInt.zero
      ? null
      : '540001';
  ApFxQuote._(this.cash, this.released);
  factory ApFxQuote({
    required BigInt usd,
    required String invoiceRate,
    required BigInt gross,
    required BigInt previous,
    required BigInt paid,
    required String paymentRate,
    required int scale,
  }) {
    if (apFxAmount(usd, invoiceRate, scale) != gross) {
      throw const FormatException('fx_basis');
    }
    if (previous.isNegative || paid + previous > usd) {
      throw const FormatException('fx_excess');
    }
    final cash = apFxAmount(paid, paymentRate, scale);
    final after = _rounded(gross * (previous + paid), usd);
    final released = after - _rounded(gross * previous, usd);
    if (released <= BigInt.zero || (after >= gross && paid + previous < usd)) {
      throw const FormatException('fx_amount');
    }
    return ApFxQuote._(cash, released);
  }
}
