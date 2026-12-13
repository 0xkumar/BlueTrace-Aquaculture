import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'form_control_design.dart';

/// A form selector whose menu stays anchored to the field, regardless of which
/// option was selected previously. Long lists scroll inside the menu.
class AquaDropdownFormField<T> extends FormField<T> {
  AquaDropdownFormField({
    super.key,
    super.initialValue,
    required this.items,
    required this.onChanged,
    this.onEmptyTap,
    this.decoration = const InputDecoration(),
    this.style = FormControlDesign.value,
    this.hint,
    this.icon,
    this.hideDisabledIcon = false,
    this.isExpanded = true,
    this.itemHeight = kMinInteractiveDimension,
    this.menuMaxHeight = 320,
    this.focusNode,
    this.selectedItemBuilder,
    super.validator,
    super.onSaved,
    super.autovalidateMode,
  }) : super(
         enabled: onChanged != null && (items.isNotEmpty || onEmptyTap != null),
         builder: (field) {
           final widget = field.widget as AquaDropdownFormField<T>;
           return AquaDropdownButton<T>(
             decoration: widget.decoration.copyWith(
               enabled: field.widget.enabled,
               errorText: field.errorText ?? widget.decoration.errorText,
               // The selector renders its own hint. Leaving the decoration's
               // hint in place reserves a second, sometimes wrapped line.
               hintText: widget.decoration.hintText == null ? null : '',
             ),
             value: field.value,
             items: widget.items,
             hint:
                 widget.hint ??
                 (widget.decoration.hintText == null
                     ? null
                     : Text(
                         widget.decoration.hintText!,
                         style: widget.decoration.hintStyle,
                         overflow: TextOverflow.ellipsis,
                       )),
             style: widget.style,
             icon: widget.icon,
             hideDisabledIcon: widget.hideDisabledIcon,
             isExpanded: widget.isExpanded,
             isDense: true,
             itemHeight: widget.itemHeight,
             menuMaxHeight: widget.menuMaxHeight,
             focusNode: widget.focusNode,
             selectedItemBuilder: widget.selectedItemBuilder,
             onEmptyTap: widget.onChanged == null ? null : widget.onEmptyTap,
             onChanged: widget.onChanged == null
                 ? null
                 : (value) {
                     field.didChange(value);
                     widget.onChanged!(value);
                   },
           );
         },
       );

  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final VoidCallback? onEmptyTap;
  final InputDecoration decoration;
  final TextStyle? style;
  final Widget? hint, icon;
  final bool isExpanded;
  final bool hideDisabledIcon;
  final double? itemHeight, menuMaxHeight;
  final FocusNode? focusNode;
  final DropdownButtonBuilder? selectedItemBuilder;

  @override
  FormFieldState<T> createState() => _AquaDropdownFormFieldState<T>();
}

class _AquaDropdownFormFieldState<T> extends FormFieldState<T> {
  @override
  void didUpdateWidget(covariant AquaDropdownFormField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }
}

/// The undecorated version for compact pond, farm and history filters.
class AquaDropdownButton<T> extends StatefulWidget {
  const AquaDropdownButton({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.onEmptyTap,
    this.onOpen,
    this.hint,
    this.style,
    this.icon,
    this.hideDisabledIcon = false,
    this.isExpanded = false,
    this.isDense = false,
    this.itemHeight = kMinInteractiveDimension,
    this.menuMaxHeight = 320,
    this.menuMinWidth,
    this.focusNode,
    this.selectedItemBuilder,
    this.underline,
    this.decoration,
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final VoidCallback? onEmptyTap;

  /// An optional picker that replaces the anchored menu for this field.
  final Future<void> Function()? onOpen;
  final Widget? hint, icon, underline;
  final TextStyle? style;
  final bool isExpanded, isDense;
  final bool hideDisabledIcon;
  final double? itemHeight, menuMaxHeight;

  /// Compact suffix selectors can open a menu wider than their trigger.
  final double? menuMinWidth;
  final FocusNode? focusNode;
  final DropdownButtonBuilder? selectedItemBuilder;
  final InputDecoration? decoration;

  @override
  State<AquaDropdownButton<T>> createState() => _AquaDropdownButtonState<T>();
}

class _Selection<T> {
  const _Selection(this.value);
  final T? value;
}

class _AquaDropdownButtonState<T> extends State<AquaDropdownButton<T>> {
  bool _open = false;
  bool _focused = false;
  bool get _enabled =>
      widget.onChanged != null &&
      (widget.items.isNotEmpty ||
          widget.onEmptyTap != null ||
          widget.onOpen != null);

  Future<void> _showOptions() async {
    if (!_enabled || _open) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.onOpen != null) {
      setState(() => _open = true);
      try {
        await widget.onOpen!();
      } finally {
        if (mounted) setState(() => _open = false);
      }
      return;
    }
    if (widget.items.isEmpty) {
      widget.onEmptyTap?.call();
      return;
    }
    final anchor = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final origin = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final media = MediaQuery.of(context);
    final top = origin.dy + anchor.size.height + 6;
    final available =
        overlay.size.height -
        math.max(media.padding.bottom, media.viewInsets.bottom) -
        top -
        8;
    final menuWidth = widget.menuMinWidth == null
        ? anchor.size.width
        : math.min(
            overlay.size.width - 16,
            math.max(anchor.size.width, widget.menuMinWidth!),
          );
    final textStyle = widget.style ?? Theme.of(context).textTheme.bodyLarge!;
    final entries = [
      for (final item in widget.items)
        PopupMenuItem<_Selection<T>>(
          value: _Selection(item.value),
          enabled: item.enabled,
          height: widget.itemHeight ?? kMinInteractiveDimension,
          onTap: item.onTap,
          child: DefaultTextStyle(
            style: textStyle.copyWith(
              color: item.enabled
                  ? textStyle.color
                  : Theme.of(context).disabledColor,
            ),
            child: Row(
              children: [
                Expanded(child: item.child),
                if (item.value == widget.value) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.check,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
    ];
    setState(() => _open = true);
    // Small screens and fields near the bottom use a sheet, keeping the full
    // list usable instead of covering the field with an upward-jumping menu.
    final _Selection<T>? selected;
    if (available < 144) {
      selected = await showModalBottomSheet<_Selection<T>>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: media.size.height * .6),
            child: Material(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  for (final item in widget.items)
                    ListTile(
                      enabled: item.enabled,
                      selected: item.value == widget.value,
                      title: DefaultTextStyle(
                        style: textStyle.copyWith(
                          color: item.enabled
                              ? textStyle.color
                              : Theme.of(sheetContext).disabledColor,
                        ),
                        child: item.child,
                      ),
                      trailing: item.value == widget.value
                          ? const Icon(Icons.check, size: 18)
                          : null,
                      onTap: item.enabled
                          ? () {
                              Navigator.of(
                                sheetContext,
                              ).pop(_Selection(item.value));
                              item.onTap?.call();
                            }
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    } else {
      selected = await showMenu<_Selection<T>>(
        context: context,
        // Deliberately omit initialValue: Material's selected-item alignment
        // otherwise moves the whole menu upwards when a late item is selected.
        position: RelativeRect.fromLTRB(
          origin.dx,
          top,
          overlay.size.width - origin.dx - anchor.size.width,
          overlay.size.height - top,
        ),
        constraints: BoxConstraints(
          minWidth: menuWidth,
          maxWidth: menuWidth,
          maxHeight: math.min(widget.menuMaxHeight ?? 320, available),
        ),
        items: entries,
        requestFocus: true,
      );
    }
    if (!mounted) return;
    setState(() => _open = false);
    if (selected != null && _enabled) widget.onChanged!(selected.value);
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.items.indexWhere((item) => item.value == widget.value);
    final selected = index < 0
        ? widget.hint ?? const SizedBox()
        : widget.selectedItemBuilder?.call(context)[index] ??
              widget.items[index].child;
    final style = widget.style ?? Theme.of(context).textTheme.bodyLarge!;
    Widget content = DefaultTextStyle(
      style: _enabled
          ? style
          : style.copyWith(color: Theme.of(context).disabledColor),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: widget.isDense ? 24 : kMinInteractiveDimension,
        ),
        child: Row(
          mainAxisSize: widget.isExpanded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (widget.isExpanded)
              Expanded(child: selected)
            else
              Flexible(child: selected),
            if (_enabled || !widget.hideDisabledIcon) ...[
              const SizedBox(width: 8),
              widget.icon ?? const Icon(Icons.keyboard_arrow_down, size: 20),
            ],
          ],
        ),
      ),
    );
    if (widget.decoration != null) {
      content = InputDecorator(
        decoration: widget.decoration!,
        baseStyle: style,
        isEmpty: index < 0 && widget.hint == null,
        isFocused: _focused || _open,
        child: content,
      );
    }
    return Semantics(
      button: _enabled || !widget.hideDisabledIcon,
      enabled: _enabled,
      expanded: _open,
      child: InkWell(
        focusNode: widget.focusNode,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onTap: _enabled ? _showOptions : null,
        child: content,
      ),
    );
  }
}
