/// Compatibility helpers for legacy crop labels stored on older cycles.
abstract final class CropName {
  /// Cycles use their number and stocking date; no seasonal names are offered.
  static List<String> defaultsFor(DateTime date) => const [];

  /// Recognizes retired presets so they can be excluded from cached suggestions.
  static int? standardYear(String name) {
    final match = RegExp(
      r'^(summer|winter|rainy) crop (\d{4})$',
    ).firstMatch(key(name));
    return match == null ? null : int.parse(match.group(2)!);
  }

  static const manualOption = '__manual_crop__';

  static String clean(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');
  static String key(String value) => clean(value).toLowerCase();

  static String validate(String raw) {
    final name = clean(raw);
    if (name.isEmpty ||
        name.length > 120 ||
        key(name) == 'enter manually' ||
        key(name) == manualOption ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(name)) {
      throw const FormatException('Enter a crop name, up to 120 characters.');
    }
    return name;
  }
}
