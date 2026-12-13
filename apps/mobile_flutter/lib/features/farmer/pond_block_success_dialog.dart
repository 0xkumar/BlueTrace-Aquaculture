import 'package:flutter/material.dart';

import 'compact_record_controls.dart';

Future<void> showPondBlockSuccessDialog(
  BuildContext context, {
  required bool edited,
}) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    key: const ValueKey('block-success-dialog'),
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: Color(0xFFD9DEE2)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF168B4E), width: 2.5),
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 48,
                color: Color(0xFF168B4E),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            edited ? 'Block updated' : 'Block created',
            textAlign: TextAlign.center,
            style: CompactRecordControls.label.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF252B2E),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            edited
                ? 'Your changes have been saved.'
                : 'Your block has been created successfully.',
            textAlign: TextAlign.center,
            style: CompactRecordControls.value.copyWith(
              color: const Color(0xFF667078),
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            key: const ValueKey('block-success-done'),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: const Color(0xFF30383B),
              side: const BorderSide(color: Color(0xFF30383B)),
              minimumSize: const Size.fromHeight(42),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              textStyle: CompactRecordControls.label.copyWith(fontSize: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  ),
);
