import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/widgets/page_navigation.dart';
import '../../app/theme.dart';
import '../../core/widgets/form_control_design.dart';
import 'store_typography.dart';

abstract final class InventoryPalette {
  static const blue = AquaColors.brand;
  static const deepBlue = AquaColors.brandStrong;
  static const softBlue = AquaColors.brandSoft;
  static const background = AquaColors.background;
  static const ink = AquaColors.ink;
  static const muted = AquaColors.muted;
  static const line = AquaColors.line;
  static const inputLine = AquaColors.inputLine;
}

class InventoryPage extends StatelessWidget {
  const InventoryPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.showInventoryIcon = false,
    this.warehouseHeader = false,
    this.backgroundColor = InventoryPalette.background,
    this.actions = const [],
    this.bottomNavigationBar,
    this.toolbarHeight,
  });
  final String title;
  final String? subtitle;
  final bool showInventoryIcon;
  final bool warehouseHeader;
  final Color backgroundColor;
  final List<Widget> actions;
  final Widget? bottomNavigationBar;
  final double? toolbarHeight;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final back =
        pageBackButton(context) ??
        (Navigator.of(context).canPop() ? const BackButton() : null);
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: backgroundColor,
        colorScheme: base.colorScheme.copyWith(
          primary: InventoryPalette.blue,
          onPrimary: Colors.white,
          primaryContainer: InventoryPalette.softBlue,
          onPrimaryContainer: InventoryPalette.deepBlue,
          surface: Colors.white,
          onSurface: InventoryPalette.ink,
          onSurfaceVariant: InventoryPalette.muted,
          outline: InventoryPalette.inputLine,
          outlineVariant: InventoryPalette.line,
        ),
        textTheme: base.textTheme.apply(
          bodyColor: InventoryPalette.ink,
          displayColor: InventoryPalette.ink,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          contentPadding: FormControlDesign.padding,
          constraints: FormControlDesign.constraints,
          prefixIconConstraints: FormControlDesign.iconConstraints,
          suffixIconConstraints: FormControlDesign.iconConstraints,
          hintStyle: const TextStyle(
            fontSize: 13,
            color: InventoryPalette.muted,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: InventoryPalette.inputLine),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: InventoryPalette.inputLine),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(
              color: InventoryPalette.blue,
              width: 1.4,
            ),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: base.colorScheme.error),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: InventoryPalette.blue,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: warehouseHeader
                ? const StadiumBorder()
                : RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
            tapTargetSize: warehouseHeader
                ? MaterialTapTargetSize.padded
                : null,
            visualDensity: warehouseHeader ? VisualDensity.standard : null,
            textStyle: base.textTheme.labelLarge?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: InventoryPalette.line),
          ),
        ),
      ),
      child: Scaffold(
        bottomNavigationBar: bottomNavigationBar,
        appBar: AppBar(
          backgroundColor: backgroundColor,
          surfaceTintColor: Colors.transparent,
          foregroundColor: InventoryPalette.ink,
          systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: backgroundColor,
            systemNavigationBarColor: Colors.white,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          elevation: 0,
          toolbarHeight:
              toolbarHeight ??
              (warehouseHeader
                  ? (MediaQuery.textScalerOf(context).scale(20) * 1.3 +
                            MediaQuery.textScalerOf(context).scale(13) * 1.3 +
                            24)
                        .clamp(80.0, double.infinity)
                  : 74),
          leadingWidth: warehouseHeader ? 64 : null,
          leading: warehouseHeader && back != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 17, 0, 17),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: InventoryPalette.line),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: back,
                  ),
                )
              : pageBackButton(context),
          titleSpacing: warehouseHeader ? (back == null ? 20 : 8) : 18,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: StoreTypography.pageTitle,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: StoreTypography.pageSubtitle,
                ),
              ],
            ],
          ),
          actions: [
            ...actions,
            if (warehouseHeader)
              const Padding(
                padding: EdgeInsets.only(left: 8, right: 20),
                child: Icon(
                  Icons.warehouse_outlined,
                  size: 26,
                  color: InventoryPalette.blue,
                ),
              ),
            if (showInventoryIcon)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: InventoryPalette.line),
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    size: 20,
                    color: InventoryPalette.muted,
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(child: child),
      ),
    );
  }
}

/// Consistent bottom action sizing on Store home and Warehouse stock.
class StoreRecordAction extends StatelessWidget {
  const StoreRecordAction({
    super.key,
    required this.onPressed,
    this.buttonKey,
    this.label = 'Add a Store Record',
  });

  final VoidCallback onPressed;
  final Key? buttonKey;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: InventoryPalette.line)),
    ),
    child: FilledButton(
      key: buttonKey,
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.add, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    ),
  );
}

class InventoryTabs extends StatelessWidget {
  const InventoryTabs({super.key, required this.labels});
  final List<String> labels;
  @override
  Widget build(BuildContext context) => Container(
    height: 48,
    margin: const EdgeInsets.fromLTRB(16, 20, 16, 10),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: InventoryPalette.inputLine),
      borderRadius: BorderRadius.circular(10),
    ),
    child: TabBar(
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      labelColor: Colors.white,
      unselectedLabelColor: InventoryPalette.muted,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      indicator: BoxDecoration(
        color: InventoryPalette.blue,
        borderRadius: BorderRadius.circular(7),
      ),
      tabs: [for (final label in labels) Tab(text: label)],
    ),
  );
}
