import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../domain/mobile_number.dart';
import '../models/models.dart';

class HatcheryJoinRequest {
  const HatcheryJoinRequest(this.data);
  final Map<String, dynamic> data;

  String get id => data['id'] as String;
  String get hatcheryName => data['hatchery_name'] as String? ?? 'Hatchery';
  String get contactPerson => data['contact_person'] as String? ?? '';
  String get mobile => data['mobile'] as String? ?? '';
  String get location => data['location'] as String? ?? '';
  String get status => data['status'] as String? ?? 'PENDING';
  String? get reviewNote => data['review_note'] as String?;
  bool get approved => status == 'APPROVED';
  bool get rejected => status == 'REJECTED';
}

final hatcheryJoinRepositoryProvider = Provider(
  (ref) => HatcheryJoinRepository(),
);
final myHatcheryJoinRequestProvider = FutureProvider(
  (ref) => ref.watch(hatcheryJoinRepositoryProvider).current(),
);

class HatcheryJoinRepository {
  HatcheryJoinRepository({bool? demo}) : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  static const demoKey = 'aqualedger.demo.hatchery.application.v1';

  Future<HatcheryJoinRequest?> current() async {
    if (demo) {
      final value = (await SharedPreferences.getInstance()).getString(demoKey);
      return value == null
          ? null
          : HatcheryJoinRequest(
              Map<String, dynamic>.from(jsonDecode(value) as Map),
            );
    }
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return null;
    final row = await Supabase.instance.client
        .from('hatchery_join_requests')
        .select()
        .eq('applicant_user_id', user.id)
        .maybeSingle();
    return row == null ? null : HatcheryJoinRequest(row);
  }

  Future<String> submit({
    required String hatcheryName,
    required String contactPerson,
    required String mobile,
    required String location,
    required String fullAddress,
    required String registrationNumber,
    required bool vannamei,
    required bool tiger,
    required String notes,
  }) async {
    if (!vannamei || tiger) {
      SpeciesPolicy.requireEnabled(Species.tiger);
    }
    final name = hatcheryName.trim();
    final contact = contactPerson.trim();
    final phone = normalizeMobile(mobile);
    final place = location.trim();
    if (name.isEmpty ||
        contact.isEmpty ||
        phone.length < 8 ||
        place.isEmpty ||
        (!vannamei && !tiger)) {
      throw const FormatException(
        'Enter the hatchery name, contact person, mobile, location and at least one species.',
      );
    }
    if (!demo) {
      return await Supabase.instance.client.rpc(
            'submit_hatchery_join_request',
            params: {
              'p_hatchery_name': name,
              'p_contact_person': contact,
              'p_mobile': phone,
              'p_location': place,
              'p_full_address': fullAddress.trim(),
              'p_registration_number': registrationNumber.trim(),
              'p_supports_vannamei': vannamei,
              'p_supports_tiger': tiger,
              'p_notes': notes.trim(),
            },
          )
          as String;
    }
    final id = const Uuid().v4();
    final row = <String, dynamic>{
      'id': id,
      'hatchery_name': name,
      'contact_person': contact,
      'mobile': phone,
      'location': place,
      'full_address': fullAddress.trim(),
      'registration_number': registrationNumber.trim(),
      'supports_vannamei': vannamei,
      'supports_tiger': tiger,
      'applicant_notes': notes.trim(),
      'status': 'PENDING',
      'submitted_at': DateTime.now().toIso8601String(),
    };
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(demoKey, jsonEncode(row))) {
      throw const FormatException('Could not save the application. Retry.');
    }
    return id;
  }

  Future<void> demoReview(bool approve, {String? note}) async {
    if (!demo) {
      throw const FormatException('Only the platform admin can review this.');
    }
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(demoKey);
    if (value == null) throw const FormatException('Application not found.');
    final row = Map<String, dynamic>.from(jsonDecode(value) as Map);
    row['status'] = approve ? 'APPROVED' : 'REJECTED';
    row['review_note'] = approve
        ? null
        : (note ?? 'Please verify the details.');
    row['reviewed_at'] = DateTime.now().toIso8601String();
    await prefs.setString(demoKey, jsonEncode(row));
  }
}
