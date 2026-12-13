import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../core/domain/pond_boundary.dart';
import '../../core/domain/pond_location.dart';
import 'compact_record_controls.dart';
import 'pond_boundary_screen.dart';
import 'pond_form_controls.dart';

class PondBoundaryField extends StatefulWidget {
  const PondBoundaryField({
    super.key,
    this.value,
    this.initialPin,
    required this.pondName,
    required this.onChanged,
    this.enabled = true,
    this.required = true,
    this.error,
  });
  final PondBoundary? value;
  final PondLocation? initialPin;
  final String pondName;
  final ValueChanged<PondBoundary> onChanged;
  final bool enabled, required;
  final String? error;

  @override
  State<PondBoundaryField> createState() => _PondBoundaryFieldState();
}

class _PondBoundaryFieldState extends State<PondBoundaryField> {
  bool picking = false;
  Future<void> choose() async {
    if (picking || !widget.enabled) return;
    setState(() => picking = true);
    FocusScope.of(context).unfocus();
    try {
      final boundary = await Navigator.of(context).push<PondBoundary>(
        MaterialPageRoute(
          builder: (_) => PondBoundaryScreen(
            pondName: widget.pondName,
            initialBoundary: widget.value,
            initialCenter: widget.initialPin == null
                ? null
                : LatLng(
                    widget.initialPin!.latitude,
                    widget.initialPin!.longitude,
                  ),
          ),
        ),
      );
      if (mounted && boundary != null) widget.onChanged(boundary);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => CompactRecordLabel(
    'Pond Location',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: const ValueKey('draw-pond'),
          style: PondFormControls.location,
          onPressed: widget.enabled && !picking ? choose : null,
          child: Row(
            children: [
              Icon(
                widget.value == null
                    ? Icons.map_outlined
                    : Icons.check_circle_outline,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.value == null ? 'Draw Pond' : 'Pond boundary saved',
                ),
              ),
              if (widget.value != null) const Text('Edit'),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              widget.error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ),
      ],
    ),
    required: widget.required,
  );
}
