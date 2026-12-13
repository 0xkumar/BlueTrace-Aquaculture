import 'package:flutter/material.dart';

/// The in-place editing state shared by selectors with a manual-entry option.
class InlineManualInput extends StatelessWidget {
  const InlineManualInput({
    super.key,
    required this.inputKey,
    required this.controller,
    required this.enabled,
    required this.decoration,
    required this.style,
    required this.onSelectSaved,
    this.focusNode,
    this.keyboardType = TextInputType.text,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction = TextInputAction.done,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.selectTooltip = 'Choose from list',
    this.hideDisabledIcon = false,
  });

  final Key inputKey;
  final TextEditingController controller;
  final bool enabled;
  final bool hideDisabledIcon;
  final InputDecoration decoration;
  final TextStyle style;
  final FocusNode? focusNode;
  final TextInputType keyboardType;
  final TextCapitalization textCapitalization;
  final TextInputAction textInputAction;
  final int? maxLength;
  final ValueChanged<String>? onChanged, onSubmitted;
  final FormFieldValidator<String>? validator;
  final VoidCallback onSelectSaved;
  final String selectTooltip;

  @override
  Widget build(BuildContext context) {
    final input = decoration.copyWith(
      counterText: '',
      errorMaxLines: 3,
      suffixIcon: hideDisabledIcon && !enabled
          ? null
          : IconButton(
              tooltip: selectTooltip,
              onPressed: enabled ? onSelectSaved : null,
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            ),
    );
    if (validator != null) {
      return TextFormField(
        key: inputKey,
        controller: controller,
        focusNode: focusNode,
        autofocus: enabled,
        enabled: enabled,
        keyboardType: keyboardType,
        textCapitalization: textCapitalization,
        textInputAction: textInputAction,
        maxLength: maxLength,
        style: style,
        decoration: input,
        validator: validator,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
      );
    }
    return TextField(
      key: inputKey,
      controller: controller,
      focusNode: focusNode,
      autofocus: enabled,
      enabled: enabled,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      textInputAction: textInputAction,
      maxLength: maxLength,
      style: style,
      decoration: input,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}
