// Keep the existing Avanti stock identity; show the farmer's preferred spelling.
const storeFeedNumbers = <String, List<String>>{
  'Avanti': ['1', '2', '3', '3SP', '3P', '3S', '3M', '3L'],
  'CP': ['7701', '7702', '7703', '7703-S', '7703-P', '7704-S', '7704'],
  'Sandhya': [
    'Starter 1',
    'Starter 2',
    'Starter 3',
    'Grower 1',
    'Grower 2',
    'Grower 3',
    'Finisher',
  ],
  'Devi': ['1C', '2C', '2P', '3SP', '3MP', '3P', '4S', '4'],
};
const storeRecordCategories = [
  'Feed',
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'PL Purchase',
  'Other',
];
String canonicalStoreBrand(String value) {
  final name = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (['avanti', 'avanthi'].contains(name.toLowerCase())) return 'Avanti';
  return storeFeedNumbers.keys
          .where((b) => b.toLowerCase() == name.toLowerCase())
          .firstOrNull ??
      name;
}

String storeBrandLabel(String value) => value == 'Avanti' ? 'Avanthi' : value;
List<String>? feedNumbersFor(String brand) =>
    storeFeedNumbers[canonicalStoreBrand(brand)];

int compareStoreFeedCodes(String brand, String a, String b) {
  final codes = feedNumbersFor(brand);
  if (codes != null && codes.contains(a) && codes.contains(b)) {
    return codes.indexOf(a).compareTo(codes.indexOf(b));
  }
  final an = int.tryParse(a), bn = int.tryParse(b);
  return an != null && bn != null ? an.compareTo(bn) : a.compareTo(b);
}
