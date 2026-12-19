import 'package:aqualedger_mobile/core/domain/pond_activity.dart';

Map<String, dynamic> pondActivityJson(
  String key, {
  String type = 'Add',
  int day = 15,
  String category = 'Feed',
  String pond = 'Pond 2',
  String product = 'Feed 3',
  num? quantity = 8,
  int? sessionNumber,
  String? sessionLabel,
}) {
  final value = <String, dynamic>{
    'category': category,
    'product': product,
    'session_number': ?sessionNumber,
    'session_label': ?sessionLabel,
    'quantity': ?quantity,
    if (quantity != null) 'unit': 'kg',
    'record_date': '2026-12-14',
    'pond_name': pond,
  };
  return {
    'event_key': key,
    'activity_type': type,
    'category': category,
    'pond_name': pond,
    'actor_name': 'Ravi Kumar',
    'occurred_at': DateTime.utc(2026, 12, day, 8, 32).toIso8601String(),
    'activity_date': '2026-12-${day.toString().padLeft(2, '0')}',
    'activity_time': '14:02',
    'before_value': type == 'Add'
        ? null
        : {...value, if (type == 'Edit' && quantity != null) 'quantity': 23},
    'after_value': type == 'Delete' ? null : value,
  };
}

PondActivity pondActivity(
  String key, {
  String type = 'Add',
  int day = 15,
  String category = 'Feed',
  String pond = 'Pond 2',
  String product = 'Feed 3',
  num? quantity = 8,
  int? sessionNumber,
  String? sessionLabel,
}) => PondActivity.fromJson(
  pondActivityJson(
    key,
    type: type,
    day: day,
    category: category,
    pond: pond,
    product: product,
    quantity: quantity,
    sessionNumber: sessionNumber,
    sessionLabel: sessionLabel,
  ),
);
