// Concept previews only. These widgets are not used by the released app.
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:aqualedger_mobile/features/farmer/lunar_phase_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum MoonConcept {
  pearlLine('A', 'Pearl Line', 'A fine outline. A quiet calendar rail.'),
  moonFocus('B', 'Moon Focus', 'A larger moon. An open, borderless layout.'),
  softLagoon(
    'C',
    'Soft Lagoon',
    'A soft teal surface. A clean white calendar.',
  );

  const MoonConcept(this.letter, this.title, this.description);
  final String letter, title, description;
}

const _type = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);

class MoonConceptPreview extends StatelessWidget {
  const MoonConceptPreview({
    super.key,
    required this.concept,
    required this.snapshot,
    this.reminderText = 'Observe carefully, shrimp usually moult.',
    this.eventPreview,
  });

  final MoonConcept concept;
  final LunarSnapshot snapshot;
  final String reminderText;
  final Widget? eventPreview;

  Widget _moon(double size) => LunarPhaseImage(
    phaseDegrees: snapshot.today.phaseDegrees,
    semanticLabel: 'Moon image for ${snapshot.today.tithi}',
    size: size,
  );

  Widget _title({double size = 25}) => Text(
    snapshot.today.tithiTelugu,
    key: const ValueKey('concept-telugu-tithi'),
    locale: const Locale('te'),
    style: TextStyle(
      fontFamily: 'Noto Sans Telugu',
      fontSize: size,
      height: 1.45,
      fontWeight: FontWeight.w700,
      color: AquaColors.brand,
    ),
  );

  Widget _reminder() => Text(
    reminderText,
    key: const ValueKey('concept-reminder'),
    style: _type.copyWith(color: AquaColors.muted, fontSize: 12, height: 1.5),
  );

  Widget _titleAndReminder({double size = 25}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _title(size: size),
      if (snapshot.showMoultingReminder) ...[
        const SizedBox(height: 5),
        _reminder(),
      ],
    ],
  );

  Widget _header({
    bool moonFirst = false,
    double size = 64,
    double titleSize = 25,
  }) => LayoutBuilder(
    builder: (context, box) {
      if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _moon(56),
            const SizedBox(height: 12),
            _titleAndReminder(size: titleSize),
          ],
        );
      }
      final image = _moon(moonFirst && box.maxWidth < 320 ? 80 : size);
      final text = Expanded(child: _titleAndReminder(size: titleSize));
      return Row(
        children: moonFirst
            ? [image, const SizedBox(width: 20), text]
            : [text, const SizedBox(width: 16), image],
      );
    },
  );

  Widget _event() {
    if (eventPreview case final replacement?) return replacement;
    final event = snapshot.event;
    final detail = '${event.name} · ${DateFormat('d MMM').format(event.at)}';
    final remaining = event.daysLeft == 0
        ? 'Today'
        : '${event.daysLeft} ${event.daysLeft == 1 ? 'day' : 'days'} left';
    return LayoutBuilder(
      builder: (context, box) {
        final label = Text(
          detail,
          style: _type.copyWith(
            color: AquaColors.muted,
            fontSize: 12,
            height: 1.5,
          ),
        );
        final count = Text(
          remaining,
          style: _type.copyWith(
            color: AquaColors.brand,
            fontSize: 13,
            height: 1.5,
            fontWeight: FontWeight.w800,
          ),
        );
        if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [label, const SizedBox(height: 4), count],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            const SizedBox(width: 12),
            count,
          ],
        );
      },
    );
  }

  Widget _pearl() => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AquaColors.line),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 17, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(titleSize: 24),
          const SizedBox(height: 18),
          _DayRail(snapshot: snapshot, underline: true),
          const SizedBox(height: 14),
          const Divider(height: 1, thickness: 1),
          const SizedBox(height: 11),
          _event(),
        ],
      ),
    ),
  );

  Widget _focus() => Padding(
    padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(moonFirst: true, size: 94),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: AquaColors.line),
              bottom: BorderSide(color: AquaColors.line),
            ),
          ),
          child: _DayRail(snapshot: snapshot, dividers: true),
        ),
        const SizedBox(height: 13),
        _event(),
      ],
    ),
  );

  Widget _lagoon() => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: ColoredBox(
      color: AquaColors.brandSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 17, 18, 17),
            child: _header(size: 72, titleSize: 24),
          ),
          ColoredBox(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 15, 14, 13),
              child: Column(
                children: [
                  _DayRail(snapshot: snapshot, selectedLabel: true),
                  const SizedBox(height: 13),
                  const Divider(height: 1, thickness: 1),
                  const SizedBox(height: 11),
                  _event(),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Moon Phase',
        style: _type.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -.4,
        ),
      ),
      const SizedBox(height: 12),
      KeyedSubtree(
        key: const ValueKey('concept-card'),
        child: switch (concept) {
          MoonConcept.pearlLine => _pearl(),
          MoonConcept.moonFocus => _focus(),
          MoonConcept.softLagoon => _lagoon(),
        },
      ),
    ],
  );
}

class _DayRail extends StatelessWidget {
  const _DayRail({
    required this.snapshot,
    this.underline = false,
    this.dividers = false,
    this.selectedLabel = false,
  });
  final LunarSnapshot snapshot;
  final bool underline, dividers, selectedLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final vertical = box.maxWidth < 290 || scale > 1.3;
      Widget day(int index) {
        final current = index == 1;
        final label = Text(
          const ['Yesterday', 'Today', 'Tomorrow'][index],
          style: _type.copyWith(
            fontSize: 11.5,
            height: 1.5,
            fontWeight: current ? FontWeight.w800 : FontWeight.w500,
            color: current ? AquaColors.brand : AquaColors.muted,
          ),
        );
        final tithi = Text(
          snapshot.readings[index].tithi,
          style: _type.copyWith(
            fontSize: 12.5,
            height: 1.5,
            letterSpacing: -.3,
            fontWeight: current ? FontWeight.w800 : FontWeight.w600,
            color: current ? AquaColors.brand : AquaColors.ink,
          ),
        );
        if (vertical) {
          return Padding(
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
          );
        }
        return Column(
          children: [
            if (current && selectedLabel)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: label,
                ),
              )
            else
              label,
            const SizedBox(height: 5),
            tithi,
            if (underline) ...[
              const SizedBox(height: 7),
              Container(
                width: 18,
                height: 2,
                color: current ? AquaColors.brand : Colors.transparent,
              ),
            ],
          ],
        );
      }

      if (vertical) {
        return Column(children: [for (var i = 0; i < 3; i++) day(i)]);
      }
      return IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0 && dividers)
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 5,
                  endIndent: 5,
                ),
              Expanded(child: day(i)),
            ],
          ],
        ),
      );
    },
  );
}
