import 'package:flutter/material.dart';
import '../../app/theme.dart';

/// Both creation flows wait for a confirmed save before showing this dialog.
Future<bool> showCreationSuccess(
  BuildContext context, {
  required String title,
  String? message,
  String? nextAction,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                    child: Column(
                      children: [
                        const CircleAvatar(
                          radius: 30,
                          backgroundColor: AquaColors.successSoft,
                          child: Icon(
                            Icons.check_rounded,
                            size: 34,
                            color: AquaColors.success,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: AquaColors.ink,
                          ),
                        ),
                        if (message != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              color: AquaColors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (nextAction != null) ...[
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            child: Text(nextAction),
                          ),
                          const SizedBox(height: 10),
                        ],
                        FilledButton(
                          style: nextAction == null
                              ? null
                              : FilledButton.styleFrom(
                                  backgroundColor: AquaColors.surfaceLow,
                                  foregroundColor: AquaColors.ink,
                                ),
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Back to Pond List'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ) ??
    false;
