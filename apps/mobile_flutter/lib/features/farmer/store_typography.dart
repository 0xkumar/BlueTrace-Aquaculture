import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/grouped_records_style.dart';

/// Text roles shared by Purchase history and Warehouse stock.
abstract final class StoreTypography {
  static const pageTitle = TextStyle(
    fontSize: 20,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: AquaColors.ink,
  );
  static const pageSubtitle = TextStyle(
    fontSize: 13,
    height: 1.3,
    fontWeight: FontWeight.w500,
    color: AquaColors.muted,
  );
  static const groupTitle = GroupedRecordsStyle.heading;
  static const productName = TextStyle(
    fontSize: 13,
    height: 1.5,
    fontWeight: FontWeight.w700,
    color: AquaColors.ink,
  );
  static const detail = TextStyle(
    fontSize: 10.5,
    height: 1.5,
    color: AquaColors.muted,
  );
  static const quantity = TextStyle(
    fontSize: 11,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: AquaColors.muted,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const amount = TextStyle(
    fontSize: 12,
    height: 1.5,
    fontWeight: FontWeight.w700,
    color: AquaColors.ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const total = TextStyle(
    fontSize: 13,
    height: 1.5,
    fontWeight: FontWeight.w700,
    color: AquaColors.brand,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const columnLabel = TextStyle(
    fontSize: 10,
    height: 1.5,
    fontWeight: FontWeight.w600,
    color: AquaColors.muted,
  );
  static const filterLabel = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: AquaColors.ink,
  );
}
