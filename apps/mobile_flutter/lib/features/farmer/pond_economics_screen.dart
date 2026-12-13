import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';
import 'farmer_screens.dart' show pondsProvider;
import '../../core/data/running_pond_cycle_provider.dart';
import 'pond_history_economics.dart';

/// The full economics report for the pond's current/latest crop.
class PondEconomicsScreen extends ConsumerStatefulWidget {
  const PondEconomicsScreen({super.key, required this.pondId});
  final String pondId;

  @override
  ConsumerState<PondEconomicsScreen> createState() =>
      _PondEconomicsScreenState();
}

class _PondEconomicsScreenState extends ConsumerState<PondEconomicsScreen>
    with WidgetsBindingObserver {
  Timer? _nextPriceDay;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedulePriceRefresh();
  }

  void _schedulePriceRefresh() {
    _nextPriceDay?.cancel();
    final now = DateTime.now().toUtc();
    final indiaNow = now.add(const Duration(hours: 5, minutes: 30));
    final nextMidnight = DateTime.utc(
      indiaNow.year,
      indiaNow.month,
      indiaNow.day + 1,
    ).subtract(const Duration(hours: 5, minutes: 30));
    _nextPriceDay = Timer(nextMidnight.difference(now), () {
      if (!mounted) return;
      invalidateRunningPondCycle(ref, widget.pondId);
      _schedulePriceRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      invalidateRunningPondCycle(ref, widget.pondId);
      _schedulePriceRefresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nextPriceDay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((pond) => pond.id == widget.pondId)
        .firstOrNull;
    final history = ref.watch(runningPondCycleProvider(widget.pondId));
    final valuation = ref
        .watch(runningPondValuationProvider(widget.pondId))
        .asData
        ?.value;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: pageBackButton(context),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pond Economics'),
            Text(pond?.name ?? 'Pond', style: const TextStyle(fontSize: 13)),
          ],
        ),
        backgroundColor: AquaColors.brand,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: AquaColors.brand,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
      body: SafeArea(
        child: history.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is FormatException
                        ? error.message
                        : 'Pond economics is unavailable right now. Please try again.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () =>
                        invalidateRunningPondCycle(ref, widget.pondId),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (data) => data == null
              ? const Center(
                  child: Text(
                    'No running cycle. Start a cycle to see its economics.',
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    invalidateRunningPondCycle(ref, widget.pondId);
                    await ref.read(
                      runningPondCycleProvider(widget.pondId).future,
                    );
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 28),
                    children: [
                      PondHistoryEconomics(cycle: data, valuation: valuation),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
