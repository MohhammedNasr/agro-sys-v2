import 'dart:math' as math;

String catalogCode(String field, math.Random random) {
  if (field == 'barcode') {
    // EAN-13 for internal use only.
    final digits = [2, 0, for (var i = 0; i < 10; i++) random.nextInt(10)];
    var sum = 0;
    for (var i = 0; i < digits.length; i++) {
      sum += digits[i] * (i.isEven ? 1 : 3);
    }
    return '${digits.join()}${(10 - sum % 10) % 10}';
  }
  const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  final suffix = List.generate(
    10,
    (_) => alphabet[random.nextInt(alphabet.length)],
  ).join();
  if (field == 'serial') return 'SN-$suffix';
  return field == 'number' ? 'FA-$suffix' : 'SKU-$suffix';
}
