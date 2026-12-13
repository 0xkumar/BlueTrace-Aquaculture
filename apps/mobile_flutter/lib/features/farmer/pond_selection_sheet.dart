import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/data/pond_selection_repository.dart';
import '../../core/data/quick_input_repository.dart';

Future<PondSelection?> showPondSelection(
  BuildContext context, {
  String? farmId,
  String? excludePondId,
  bool activeOnly = false,
  bool readyOnly = false,
}) => showModalBottomSheet<PondSelection>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.white,
  barrierColor: Colors.black.withValues(alpha: .50),
  constraints: const BoxConstraints(maxWidth: 640),
  elevation: 0,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
  ),
  clipBehavior: Clip.antiAlias,
  builder: (_) => _PondSelectionSheet(
    farmId: farmId,
    excludePondId: excludePondId,
    activeOnly: activeOnly,
    readyOnly: readyOnly,
  ),
);

class _PondSelectionSheet extends ConsumerWidget {
  const _PondSelectionSheet({
    this.farmId,
    this.excludePondId,
    required this.activeOnly,
    required this.readyOnly,
  });
  final String? farmId, excludePondId;
  final bool activeOnly, readyOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final height = math.min(
      size.height * .85,
      math.max(size.height * .40, scale > 1.3 ? 390.0 : 300.0),
    );
    return SizedBox(
      key: const ValueKey('pond-picker-sheet'),
      height: height,
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 3),
                width: 42,
                height: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFF9BA5A6),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Ponds',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: AquaColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(52, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: AquaColors.brand,
                      textStyle: const TextStyle(
                        fontFamily: 'Noto Sans',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AquaColors.line),
            Expanded(
              child:
                  (readyOnly
                          ? ref.watch(quickPondsProvider).whenData((ponds) {
                              final choices = ponds
                                  .where((pond) => !pond.active)
                                  .map((pond) => PondSelection(pond: pond))
                                  .toList();
                              choices.sort(
                                (a, b) =>
                                    '${a.pond.farmId}/${a.pond.name}'.compareTo(
                                      '${b.pond.farmId}/${b.pond.name}',
                                    ),
                              );
                              return choices;
                            })
                          : ref.watch(pondSelectionsProvider))
                      .when(
                        skipLoadingOnRefresh: false,
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (error, _) => Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  error is FormatException
                                      ? error.message
                                      : 'Could not load your ponds. Check your connection and retry.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: AquaColors.muted,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    ref.invalidate(quickPondsProvider);
                                    ref.invalidate(pondSelectionsProvider);
                                  },
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        data: (rows) {
                          final choices = rows
                              .where(
                                (row) =>
                                    (farmId == null ||
                                        row.pond.farmId == farmId) &&
                                    row.pond.id != excludePondId &&
                                    (!activeOnly || row.pond.active) &&
                                    (!readyOnly || !row.pond.active),
                              )
                              .toList();
                          if (choices.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  activeOnly
                                      ? 'No running ponds'
                                      : readyOnly
                                      ? 'No ready ponds'
                                      : 'No running or ready ponds',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: AquaColors.muted,
                                  ),
                                ),
                              ),
                            );
                          }
                          final multipleFarms =
                              choices
                                  .map((row) => row.pond.farmId)
                                  .toSet()
                                  .length >
                              1;
                          return Scrollbar(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              children: [
                                for (var i = 0; i < choices.length; i++) ...[
                                  if (multipleFarms &&
                                      (i == 0 ||
                                          choices[i - 1].pond.farmId !=
                                              choices[i].pond.farmId))
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        12,
                                        16,
                                        4,
                                      ),
                                      child: Text(
                                        choices[i].pond.farmName,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AquaColors.muted,
                                        ),
                                      ),
                                    ),
                                  Semantics(
                                    button: true,
                                    child: InkWell(
                                      key: ValueKey(
                                        'choose-pond-${choices[i].pond.id}',
                                      ),
                                      onTap: () =>
                                          Navigator.pop(context, choices[i]),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 6,
                                          ),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              choices[i].label,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                height: 1.5,
                                                color: AquaColors.ink,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
