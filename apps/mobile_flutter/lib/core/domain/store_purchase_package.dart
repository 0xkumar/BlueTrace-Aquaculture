const storePackageTypes = <String, String>{
  'bottles': 'Bottle',
  'buckets': 'Bucket',
  'boxes': 'Box',
  'packets': 'Packet',
  'bags': 'Bag',
  'drums': 'Drum',
  'cans': 'Can',
};

bool validStorePackageUnit(String? value) =>
    value != null &&
    value.trim().isNotEmpty &&
    value.trim().length <= 24 &&
    !RegExp(r'[\x00-\x1F\x7F]').hasMatch(value) &&
    !['enter manually', '__manual__'].contains(value.trim().toLowerCase());
