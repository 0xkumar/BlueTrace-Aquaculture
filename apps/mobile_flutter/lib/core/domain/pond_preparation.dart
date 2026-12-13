enum PondPhase {
  running('Running'),
  preparation('Pond Preparation'),
  ready('Ready');

  const PondPhase(this.label);
  final String label;

  static PondPhase resolve({
    required bool running,
    required int preparationRecords,
  }) => running
      ? PondPhase.running
      : preparationRecords > 0
      ? PondPhase.preparation
      : PondPhase.ready;
}

/// Phase follows the farm's calendar dates. Stocking-day records belong to
/// cultivation even when entered while the pond was still being prepared.
bool isPondPreparationDate(DateTime day, DateTime? stockingDate) =>
    stockingDate == null ||
    DateTime(day.year, day.month, day.day).isBefore(
      DateTime(stockingDate.year, stockingDate.month, stockingDate.day),
    );
