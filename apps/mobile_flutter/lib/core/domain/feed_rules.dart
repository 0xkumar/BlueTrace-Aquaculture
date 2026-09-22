import '../models/models.dart';

/// Version 1 field defaults used by the offline demo.
///
/// Production calculations use the versioned `feed_rules` rows in Postgres.
/// These defaults mirror those rows so offline and server results agree. They
/// are starting rules only: real rations still need tray response, water
/// quality, temperature and farm-manager judgement.
abstract final class ShrimpFeedRules {
  static const version = 1;

  static double? percentFor({
    required Species species,
    required double averageBodyWeightG,
  }) {
    if (!averageBodyWeightG.isFinite || averageBodyWeightG <= 0) return null;
    final rules = species == Species.tiger ? _tiger : _vannamei;
    for (final rule in rules) {
      if (averageBodyWeightG >= rule.minG &&
          averageBodyWeightG < rule.maxExclusiveG) {
        return rule.percent;
      }
    }
    return null;
  }

  // ICAR-CIBA vannamei grow-out guidance, represented as conservative bands.
  // Below 5 g CIBA recommends blind feeding rather than biomass inversion.
  static const _vannamei = <_FeedBand>[
    _FeedBand(5, 10, 5.0),
    _FeedBand(10, 15, 4.25),
    _FeedBand(15, 20, 3.75),
    _FeedBand(20, 25, 2.75),
    _FeedBand(25, 30, 2.25),
    _FeedBand(30, 1000, 2.0),
  ];

  // FAO/CP India monodon guidance with BlueTrace's approved field rule of
  // 3.2% around 20 g.
  static const _tiger = <_FeedBand>[
    _FeedBand(.6, 5, 12.5),
    _FeedBand(5, 10, 8.0),
    _FeedBand(10, 15, 5.0),
    _FeedBand(15, 18, 3.8),
    _FeedBand(18, 22, 3.2),
    _FeedBand(22, 27, 3.0),
    _FeedBand(27, 33, 2.8),
    _FeedBand(33, 1000, 2.5),
  ];
}

class _FeedBand {
  const _FeedBand(this.minG, this.maxExclusiveG, this.percent);

  final double minG;
  final double maxExclusiveG;
  final double percent;
}
