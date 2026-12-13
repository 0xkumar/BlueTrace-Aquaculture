import 'package:flutter/material.dart';

/// Releases a completed input before a touch opens another form control.
///
/// Flutter keeps text inputs focused on outside touches on Android and iOS.
/// A date dialog can then restore that input, reopening its keyboard and
/// scrolling the form back to its caret. Clear the input's focus history on
/// pointer down, before a selector opens its route. Tapping another text input
/// still uses Flutter's normal text-field tap region and focus traversal.
class RecordFormFocus extends StatelessWidget {
  const RecordFormFocus({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      EditableTextTapOutsideIntent:
          CallbackAction<EditableTextTapOutsideIntent>(
            onInvoke: (intent) {
              intent.focusNode.unfocus();
              return null;
            },
          ),
    },
    child: child,
  );
}
