import '../models/models.dart';

enum PondListSort { doc, pondName }

String pondListSortLabel(PondListSort value) => switch (value) {
  PondListSort.doc => 'DOC',
  PondListSort.pondName => 'Pond Name',
};

int comparePondsForList(
  PondSummary a,
  PondSummary b,
  PondListSort sort, {
  bool alphabeticalNames = false,
}) {
  if (sort == PondListSort.doc) {
    int group(PondSummary pond) => pond.isStocked && !pond.cycleClosed
        ? 0
        : pond.isPreparing
        ? 1
        : 2;
    final aGroup = group(a), bGroup = group(b);
    final status = aGroup.compareTo(bGroup);
    if (status != 0) return status;
    if (aGroup == 0) {
      final doc = b.doc.compareTo(a.doc);
      if (doc != 0) return doc;
    }
  }
  if (alphabeticalNames) {
    final name = a.name.trim().toLowerCase().compareTo(
      b.name.trim().toLowerCase(),
    );
    return name != 0 ? name : a.id.compareTo(b.id);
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
