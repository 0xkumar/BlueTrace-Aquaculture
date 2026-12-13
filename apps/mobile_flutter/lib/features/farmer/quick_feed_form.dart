import 'package:flutter/material.dart';
import '../../core/data/quick_input_repository.dart';
import 'inline_pond_record_form.dart';

/// Reference-style feed form backed by the existing pond record save flow.
class QuickFeedForm extends StatelessWidget {
  const QuickFeedForm({
    super.key,
    required this.pond,
    this.now,
    this.initialDate,
    this.onSaved,
  });
  final QuickPond pond;
  final DateTime Function()? now;
  final DateTime? initialDate;
  final VoidCallback? onSaved;
  @override
  Widget build(BuildContext context) => InlinePondRecordForm(
    pond: pond,
    feed: true,
    now: now,
    initialDate: initialDate,
    onSaved: onSaved,
  );
}
