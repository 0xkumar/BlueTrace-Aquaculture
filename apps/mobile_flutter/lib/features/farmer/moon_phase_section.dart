import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/domain/lunar_calendar.dart';
import 'lunar_phase_image.dart';

const _moonText = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);

/// The approved Pearl Line card below an external Moon Phase section heading.
class MoonPhaseSection extends StatefulWidget {
  const MoonPhaseSection({super.key, this.clock});

  final DateTime Function()? clock;

  @override
  State<MoonPhaseSection> createState() => _MoonPhaseSectionState();
}

class _MoonPhaseSectionState extends State<MoonPhaseSection>
    with WidgetsBindingObserver {
  Timer? _timer;
  late LunarSnapshot _snapshot;
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snapshot = LunarCalendar.snapshotAt(_now);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final now = _now;
    final microseconds =
        Duration.microsecondsPerMinute -
        now.second * Duration.microsecondsPerSecond -
        now.millisecond * Duration.microsecondsPerMillisecond -
        now.microsecond;
    _timer = Timer(Duration(microseconds: microseconds), _refresh);
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _snapshot = LunarCalendar.snapshotAt(_now));
    _schedule();
  }

  @override
  void didUpdateWidget(MoonPhaseSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      _snapshot = LunarCalendar.snapshotAt(_now);
      _schedule();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('home-moon-phase-section'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Moon Phase',
        key: const ValueKey('moon-phase-heading'),
        style: _moonText.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -.4,
        ),
      ),
      const SizedBox(height: 12),
      _PearlLineCard(snapshot: _snapshot),
    ],
  );
}

class _PearlLineCard extends StatelessWidget {
  const _PearlLineCard({required this.snapshot});
  final LunarSnapshot snapshot;

  Widget _titleAndReminder() => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Today: ${DateFormat('d MMM yyyy').format(snapshot.today.at)}',
          key: const ValueKey('moon-today-date'),
          style: _moonText.copyWith(
            fontSize: 11,
            height: 1.5,
            color: AquaColors.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: box.maxWidth < 200 ? 10 : 23,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            Text(
              snapshot.today.tithiTelugu,
              key: const ValueKey('moon-telugu-tithi'),
              locale: const Locale('te'),
              style: const TextStyle(
                fontFamily: 'Noto Sans Telugu',
                fontSize: 24,
                height: 1.45,
                fontWeight: FontWeight.w700,
                color: AquaColors.brand,
              ),
            ),
            if (snapshot.showMoultingReminder)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.warning_amber_rounded,
                        key: ValueKey('moon-care-warning'),
                        color: AquaColors.warning,
                        size: 11,
                        semanticLabel: 'Moulting care reminder',
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      "It's Moulting Time,\nTake proper care",
                      key: const ValueKey('moon-moulting-reminder'),
                      semanticsLabel: "It's Moulting Time, Take proper care",
                      style: _moonText.copyWith(
                        color: AquaColors.muted,
                        fontSize: 8.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final moon = LunarPhaseImage(
      phaseDegrees: snapshot.today.phaseDegrees,
      semanticLabel: 'Moon image for ${snapshot.today.tithi}',
      size: large ? 56 : 64,
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [moon, const SizedBox(height: 12), _titleAndReminder()],
      );
    }
    return Row(
      children: [
        Expanded(child: _titleAndReminder()),
        const SizedBox(width: 16),
        moon,
      ],
    );
  }

  Widget _event(BuildContext context) {
    final event = snapshot.moultingEvent;
    final day = switch (event.daysLeft) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => '${event.daysLeft} days left',
    };
    final verb = switch (event.kind) {
      MoultingEventKind.ashtami || MoultingEventKind.navami => 'Starts',
      MoultingEventKind.pournami || MoultingEventKind.amavasya => 'Occurs',
    };
    final detail = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: event.nameTelugu,
            style: const TextStyle(
              fontFamily: 'Noto Sans Telugu',
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: AquaColors.brand,
            ),
          ),
          TextSpan(
            text: ' on ${DateFormat('d MMM').format(event.at)}',
            style: _moonText.copyWith(fontSize: 10, color: AquaColors.muted),
          ),
        ],
      ),
      key: const ValueKey('moon-moulting-date'),
      style: _moonText.copyWith(fontSize: 12, height: 1.7),
    );
    final when = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          day,
          key: const ValueKey('moon-event-day'),
          style: _moonText.copyWith(
            fontSize: 13,
            height: 1.5,
            color: AquaColors.brand,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$verb at ',
                style: _moonText.copyWith(
                  fontSize: 6.5,
                  color: AquaColors.muted,
                ),
              ),
              TextSpan(
                text: DateFormat(
                  'h:mm a',
                ).format(event.at).replaceAll(' ', '\u00a0'),
                style: _moonText.copyWith(
                  color: AquaColors.brand,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          key: const ValueKey('moon-event-time'),
          style: _moonText.copyWith(fontSize: 10.5, height: 1.5),
        ),
      ],
    );
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return KeyedSubtree(
      key: const ValueKey('moon-event-countdown'),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [detail, const SizedBox(height: 8), when],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: detail),
                const SizedBox(width: 12),
                when,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('pearl-moon-card'),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AquaColors.line),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context),
          const SizedBox(height: 12),
          _TithiRail(snapshot: snapshot),
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1),
          const SizedBox(height: 8),
          _event(context),
        ],
      ),
    ),
  );
}

class _TithiRail extends StatelessWidget {
  const _TithiRail({required this.snapshot});
  final LunarSnapshot snapshot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final vertical = box.maxWidth < 290 || scale > 1.3;
      Widget day(int index) {
        final current = index == 1;
        final labelText = const ['Yesterday', 'Today', 'Tomorrow'][index];
        final label = Text(
          labelText,
          style: _moonText.copyWith(
            fontSize: 11.5,
            height: 1.5,
            fontWeight: current ? FontWeight.w800 : FontWeight.w500,
            color: current ? AquaColors.brand : AquaColors.muted,
          ),
        );
        final tithi = Text(
          snapshot.readings[index].tithiTelugu,
          locale: const Locale('te'),
          style: _moonText.copyWith(
            fontFamily: 'Noto Sans Telugu',
            fontSize: 12.5,
            height: 1.7,
            fontWeight: current ? FontWeight.w800 : FontWeight.w600,
            color: current ? AquaColors.brand : AquaColors.ink,
          ),
        );
        final content = vertical
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: scale > 1.3
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 3), tithi],
                      )
                    : Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 12),
                          Flexible(child: tithi),
                        ],
                      ),
              )
            : Column(
                children: [
                  label,
                  const SizedBox(height: 5),
                  tithi,
                  const SizedBox(height: 7),
                  Container(
                    key: current
                        ? const ValueKey('moon-today-underline')
                        : null,
                    width: 18,
                    height: 2,
                    color: current ? AquaColors.brand : Colors.transparent,
                  ),
                ],
              );
        return KeyedSubtree(
          key: ValueKey('moon-tithi-$labelText'),
          child: content,
        );
      }

      if (vertical) {
        return Column(
          children: [for (var index = 0; index < 3; index++) day(index)],
        );
      }
      return IntrinsicHeight(
        child: Row(
          children: [
            for (var index = 0; index < 3; index++) Expanded(child: day(index)),
          ],
        ),
      );
    },
  );
}
