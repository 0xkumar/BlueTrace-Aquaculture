import 'pond_activity.dart';
import 'store_activity.dart';

enum FarmActivitySource {
  all('All Activity'),
  ponds('All Pond Activity'),
  store('Store Activity');

  const FarmActivitySource(this.label);
  final String label;
}

enum FarmActivityProduct {
  all('All products'),
  feed('Feed'),
  minerals('Minerals'),
  probiotics('Probiotics'),
  chemicals('Chemicals'),
  seed('Seed');

  const FarmActivityProduct(this.label);
  final String label;
}

class FarmActivityFilter {
  const FarmActivityFilter({
    this.source = FarmActivitySource.all,
    this.product = FarmActivityProduct.all,
    this.query = '',
  });

  final FarmActivitySource source;
  final FarmActivityProduct product;
  final String query;

  String get key =>
      '${source.name}:${product.name}:${query.trim().toLowerCase()}';

  bool accepts(FarmActivity activity) =>
      activity.matchesSearch(query) &&
      (source == FarmActivitySource.all || source == activity.source) &&
      (product == FarmActivityProduct.all ||
          activity.categories.any((category) {
            final normalized = category.trim().toLowerCase();
            return switch (product) {
              FarmActivityProduct.all => true,
              FarmActivityProduct.feed =>
                normalized == 'feed' || normalized == 'feed details',
              FarmActivityProduct.minerals =>
                normalized == 'minerals' || normalized == 'mineral',
              FarmActivityProduct.probiotics =>
                normalized == 'probiotics' || normalized == 'probiotic',
              FarmActivityProduct.chemicals =>
                normalized == 'chemicals' || normalized == 'chemical',
              FarmActivityProduct.seed => const {
                'seed',
                'pl',
                'pl cost',
                'stocking',
              }.contains(normalized),
            };
          }));
}

// Keep each source's historical object so its existing inspector and permission
// redactions remain authoritative. Keys are namespaced across the two feeds.
class FarmActivity {
  FarmActivity.pond(PondActivity activity) : pond = activity, store = null;
  FarmActivity.store(StoreActivity activity) : store = activity, pond = null;

  final PondActivity? pond;
  final StoreActivity? store;

  FarmActivitySource get source =>
      pond != null ? FarmActivitySource.ponds : FarmActivitySource.store;
  String get key => '${source.name}:${pond?.key ?? store!.key}';
  DateTime get occurredAt => pond?.occurredAt ?? store!.occurredAt;
  String get date => pond?.date ?? store!.date;
  String get time => pond?.time ?? store!.time;
  String get actor => pond?.actor ?? store!.actor;
  String get name => pond?.pond ?? 'Store';
  String get action => pond?.type ?? store!.shortLabel;
  String get product => pond?.productLabel ?? store!.product;
  Map<String, dynamic> get value =>
      pond?.value ?? store!.after ?? store!.before ?? const {};
  String get quantity => pondActivityQuantity(value);

  Iterable<String> get categories sync* {
    if (pond != null) yield pond!.category;
    for (final snapshot in [
      pond?.before ?? store?.before,
      pond?.after ?? store?.after,
    ]) {
      final category = snapshot?['category'];
      if (category is String) yield category;
    }
  }

  bool matchesSearch(String query) {
    final text = query.trim().toLowerCase();
    return text.isEmpty ||
        [
          product,
          name,
          actor,
          action,
          ...categories,
          value['product']?.toString() ?? '',
        ].join(' ').toLowerCase().contains(text);
  }
}

int compareFarmActivity(FarmActivity a, FarmActivity b) {
  final time = b.occurredAt.compareTo(a.occurredAt);
  return time != 0 ? time : b.key.compareTo(a.key);
}
