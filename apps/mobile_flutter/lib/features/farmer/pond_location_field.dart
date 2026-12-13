import 'package:flutter/material.dart';
import '../../core/domain/pond_location.dart';
import 'compact_record_controls.dart';
import 'pond_location_screen.dart';

class PondLocationField extends StatefulWidget {
  const PondLocationField({
    super.key,
    this.value,
    required this.pondName,
    required this.onChanged,
    this.enabled = true,
  });
  final PondLocation? value;
  final String pondName;
  final ValueChanged<PondLocation> onChanged;
  final bool enabled;

  @override
  State<PondLocationField> createState() => _PondLocationFieldState();
}

class _PondLocationFieldState extends State<PondLocationField> {
  bool picking = false;
  Future<void> choose() async {
    if (picking || !widget.enabled) return;
    setState(() => picking = true);
    FocusScope.of(context).unfocus();
    try {
      final location = await Navigator.of(context).push<PondLocation>(
        MaterialPageRoute(
          builder: (_) => PondLocationScreen(
            pondName: widget.pondName,
            initialLocation: widget.value,
          ),
        ),
      );
      if (mounted && location != null) widget.onChanged(location);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => CompactRecordLabel(
    'Pond Location (optional)',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('locate-pond'),
          onPressed: !widget.enabled || picking ? null : choose,
          icon: const Icon(Icons.location_on_outlined),
          label: Text(
            widget.value == null ? 'Locate Pond' : 'Change Pond Location',
          ),
        ),
        if (widget.value != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              widget.value!.label,
              style: CompactRecordControls.value,
            ),
          ),
      ],
    ),
  );
}
