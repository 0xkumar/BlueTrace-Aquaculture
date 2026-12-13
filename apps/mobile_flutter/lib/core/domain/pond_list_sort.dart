import '../models/models.dart';

enum PondListSort { doc, pondName }

String pondListSortLabel(PondListSort value) => switch (value) {
  PondListSort.doc => 'DOC',
  PondListSort.pondName => 'Pond Name',
};

int comparePondsForList(PondSummary a, PondSummary b, PondListSort sort) {
  if (sort == PondListSort.doc) {
    final aDoc = a.isStocked && !a.cycleClosed ? a.doc : -1;
    final bDoc = b.isStocked && !b.cycleClosed ? b.doc : -1;
    final doc = bDoc.compareTo(aDoc);
    if (doc != 0) return doc;
  }
  final parts = RegExp(r'\d+|\D+');
  final left = parts
      .allMatches(a.name.trim().toLowerCase())
      .map((m) => m[0]!)
      .toList();
  final right = parts
      .allMatches(b.name.trim().toLowerCase())
      .map((m) => m[0]!)
      .toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]), y = BigInt.tryParse(right[i]);
    final comparison = x != null && y != null
        ? x.compareTo(y)
        : left[i].compareTo(right[i]);
    if (comparison != 0) return comparison;
  }
  final length = left.length.compareTo(right.length);
  return length != 0 ? length : a.id.compareTo(b.id);
}
