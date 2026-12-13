import 'store_feed_catalog.dart';

String normalizedStoreProductName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ');

String storeProductNameKey(String name) =>
    normalizedStoreProductName(name).toLowerCase();

String storeProductIdentityName({
  required String category,
  required String name,
  String? brand,
  String? feedCode,
}) => normalizedStoreProductName(
  category == 'Feed'
      ? '${canonicalStoreBrand(brand ?? name)} · Feed ${feedCode ?? ''}'
      : name,
);

/// Gives entered and older Store names the same readable word capitalization.
/// Preserve legacy display spacing; product identity separately normalizes
/// repeated whitespace and case across the farm.
String formatStoreProductName(String raw) => raw.trim().replaceAllMapped(
  RegExp(r'\d[^\s/()·]*|[^\s/()·-]+'),
  (match) => _formatWord(match.group(0)!),
);

String _formatWord(String word) {
  const abbreviations = {'cp': 'CP', 'ph': 'pH', 'pl': 'PL', 'uv': 'UV'};
  // Catalog feed codes are identifiers, rather than words (3SP, 7703-S).
  if (RegExp(r'^\d').hasMatch(word)) return word;
  final letters = word.toLowerCase().runes.toList();
  for (var index = 0; index < letters.length; index++) {
    final letter = String.fromCharCode(letters[index]);
    if (letter.toUpperCase() == letter.toLowerCase()) continue;
    var end = letters.length;
    while (end > index) {
      final last = String.fromCharCode(letters[end - 1]);
      if (last.toUpperCase() != last.toLowerCase()) break;
      end--;
    }
    final abbreviation =
        abbreviations[String.fromCharCodes(letters.sublist(index, end))];
    if (abbreviation != null) {
      return String.fromCharCodes(letters.take(index)) +
          abbreviation +
          String.fromCharCodes(letters.skip(end));
    }
    final capital = letter.toUpperCase();
    return String.fromCharCodes(letters.take(index)) +
        (capital.toLowerCase() == letter ? capital : letter) +
        String.fromCharCodes(letters.skip(index + 1));
  }
  // Scripts without letter case, such as Telugu, retain their original text.
  return word;
}

/// Use catalog spelling only for feed brands, never for a user-entered product
/// with a similar name. This keeps Avanti's saved product identity unchanged.
String storeFeedDisplayName(String brand, String code) =>
    '${formatStoreProductName(storeBrandLabel(canonicalStoreBrand(brand)))} ${code.trim()}';
