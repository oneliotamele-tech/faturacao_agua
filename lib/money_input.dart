double? parseMznAmount(String input) {
  var value = input
      .trim()
      .replaceAll(RegExp(r'mzn', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r"^[`'´]+|[`'´]+$"), '');
  if (value.isEmpty) return null;

  final comma = value.lastIndexOf(',');
  final dot = value.lastIndexOf('.');
  if (comma >= 0 && dot >= 0) {
    if (comma > dot) {
      value = value.replaceAll('.', '').replaceFirst(',', '.');
    } else {
      value = value.replaceAll(',', '');
    }
  } else if (comma >= 0) {
    value = value.replaceFirst(',', '.');
  } else if (dot >= 0 && RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(value)) {
    value = value.replaceAll('.', '');
  }

  if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(value)) return null;
  return double.tryParse(value);
}
