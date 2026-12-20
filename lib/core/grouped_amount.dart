import 'package:flutter/services.dart';
import 'finance.dart' show western;

/// Formats only the integer part. Keep partial decimals while typing. Never
/// convert money through a double or put the separators into an RPC payload.
class GroupedAmount extends TextInputFormatter {
  const GroupedAmount();
  static final _digits = RegExp(r'^\d*(?:\.\d*)?$');
  static final _grouped = RegExp(r'^\d{1,3}(?:,\d{3})+(?:\.\d*)?$');
  static final _boundary = RegExp(r'(?<=\d)(?=(?:\d{3})+$)');

  static String raw(String text) {
    final value = western(text).replaceAll('٬', ',');
    return _grouped.hasMatch(value) ? value.replaceAll(',', '') : value;
  }

  static String display(String amount) {
    final parts = amount.split('.');
    parts.first = parts.first.replaceAll(_boundary, ',');
    return parts.join('.');
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final input = western(newValue.text).replaceAll('٬', ',');
    final plain = input.replaceAll(',', '');
    if (!_digits.hasMatch(plain)) return newValue;
    // A pasted decimal comma must never be mistaken for a thousands group.
    if (input.contains(',') &&
        !_grouped.hasMatch(input) &&
        (!oldValue.text.contains(',') ||
            input.length - oldValue.text.length > 1 ||
            input.split(',').length > oldValue.text.split(',').length ||
            !_grouped.hasMatch(oldValue.text) ||
            !oldValue.selection.isCollapsed &&
                oldValue.selection.start == 0 &&
                oldValue.selection.end == oldValue.text.length)) {
      return newValue;
    }
    final formatted = display(plain);
    int offset(int pos) {
      if (pos < 0) return formatted.length;
      var count = western(
        newValue.text.substring(0, pos),
      ).replaceAll(RegExp('[,٬]'), '').length;
      var i = 0;
      while (i < formatted.length && count > 0) {
        if (formatted[i++] != ',') count--;
      }
      if (i < formatted.length &&
          formatted[i] == ',' &&
          (pos > 0 && newValue.text[pos - 1] == ',' ||
              oldValue.selection.baseOffset == pos &&
                  oldValue.text.length > newValue.text.length)) {
        i++;
      }
      return i;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection(
        baseOffset: offset(newValue.selection.baseOffset),
        extentOffset: offset(newValue.selection.extentOffset),
      ),
    );
  }
}
