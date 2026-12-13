import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../domain/pond_organization.dart';
import 'pond_sharing_repository.dart';
import 'seed_repository.dart';
import 'session_provider.dart';

final pondOrganizationRepositoryProvider = Provider.autoDispose((ref) {
  final accountId = ref.watch(authUserIdProvider);
  return PondOrganizationRepository(accountId: accountId);
});

final pondOrganizationProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(pondOrganizationRepositoryProvider).load();
}, retry: (_, _) => null);

final starredSharedPondProvider = FutureProvider.autoDispose
    .family<SharedPondCycle?, String>(
      (ref, code) =>
          ref.watch(pondOrganizationRepositoryProvider).loadStarredShared(code),
      retry: (_, _) => null,
    );

/// Personal organization is stored on the account in production. Demo data is
/// device-local and isolated by account; shared farming records are never saved.
class PondOrganizationRepository {
  PondOrganizationRepository({
    bool? demo,
    this.accountId,
    this.client,
    this.sharingRepository,
  }) : demo = demo ?? AppConfig.demoMode;

  final bool demo;
  final String? accountId;
  String? _resolvedAccountId;
  final SupabaseClient? client;
  final PondSharingRepository? sharingRepository;
  Future<void> _writes = Future.value();
  SupabaseClient get _db => client ?? Supabase.instance.client;

  String _storageKey(SharedPreferences prefs) {
    _resolvedAccountId ??=
        accountId ??
        prefs.getString('aqualedger.demo.account-phone.v1') ??
        'demo';
    return 'aqualedger.pond-organization.v1:$_resolvedAccountId';
  }

  Future<PondOrganization> load() async {
    if (!demo) {
      final data = await _db.rpc('get_pond_organization');
      return PondOrganization.fromJson(Map<String, dynamic>.from(data as Map));
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey(prefs));
    if (raw == null) return const PondOrganization.empty();
    return PondOrganization.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  }

  Future<PondBlock> createBlock({
    required String name,
    required Set<String> pondIds,
  }) {
    final selected = Set<String>.of(pondIds);
    return _serialize(() async {
      final cleanName = name.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (cleanName.isEmpty || cleanName.runes.length > 60) {
        throw const FormatException('Enter a block name, up to 60 characters.');
      }
      if (!demo) {
        try {
          final data = await _db.rpc(
            'create_pond_block',
            params: {'p_name': cleanName, 'p_pond_ids': selected.toList()},
          );
          return PondBlock.fromJson(Map<String, dynamic>.from(data as Map));
        } on PostgrestException catch (error) {
          throw FormatException(error.message);
        }
      }
      final current = await load();
      if (current.blocks.any(
        (block) => block.name.toLowerCase() == cleanName.toLowerCase(),
      )) {
        throw const FormatException('A block with this name already exists.');
      }
      if (!selected.every((await _demoPondIds()).contains)) {
        throw const FormatException('Choose ponds you can access.');
      }
      if (current.blocks.any(
        (block) => block.pondIds.intersection(selected).isNotEmpty,
      )) {
        throw const FormatException(
          'A selected pond already belongs to a block.',
        );
      }
      final block = PondBlock(
        id: const Uuid().v4(),
        name: cleanName,
        pondIds: Set.unmodifiable(selected),
      );
      await _save(
        PondOrganization(
          blocks: [...current.blocks, block],
          starredPondIds: current.starredPondIds,
          starredSharedCodes: current.starredSharedCodes,
        ),
      );
      return block;
    });
  }

  Future<PondBlock> updateBlock({
    required String blockId,
    required String name,
    required Set<String> pondIds,
  }) {
    final selected = Set<String>.of(pondIds);
    return _serialize(() async {
      final cleanName = name.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (cleanName.isEmpty || cleanName.runes.length > 60) {
        throw const FormatException('Enter a block name, up to 60 characters.');
      }
      if (!demo) {
        try {
          final data = await _db.rpc(
            'update_pond_block',
            params: {
              'p_block': blockId,
              'p_name': cleanName,
              'p_pond_ids': selected.toList(),
            },
          );
          return PondBlock.fromJson(Map<String, dynamic>.from(data as Map));
        } on PostgrestException catch (error) {
          throw FormatException(error.message);
        }
      }
      final current = await load();
      if (!current.blocks.any((block) => block.id == blockId)) {
        throw const FormatException('This block is no longer available.');
      }
      if (current.blocks.any(
        (block) =>
            block.id != blockId &&
            block.name.toLowerCase() == cleanName.toLowerCase(),
      )) {
        throw const FormatException('A block with this name already exists.');
      }
      if (!selected.every((await _demoPondIds()).contains)) {
        throw const FormatException('Choose ponds you can access.');
      }
      if (current.blocks.any(
        (block) =>
            block.id != blockId &&
            block.pondIds.intersection(selected).isNotEmpty,
      )) {
        throw const FormatException(
          'A selected pond already belongs to another block.',
        );
      }
      final updated = PondBlock(
        id: blockId,
        name: cleanName,
        pondIds: Set.unmodifiable(selected),
      );
      await _save(
        PondOrganization(
          blocks: [
            for (final block in current.blocks)
              block.id == blockId ? updated : block,
          ],
          starredPondIds: current.starredPondIds,
          starredSharedCodes: current.starredSharedCodes,
        ),
      );
      return updated;
    });
  }

  Future<void> setStarred({
    String? pondId,
    String? sharedCode,
    required bool starred,
  }) => _serialize(() async {
    final code = sharedCode?.trim().toLowerCase();
    if ((pondId == null) == (code == null) ||
        pondId?.trim().isEmpty == true ||
        (code != null && !isPondShareCode(code))) {
      throw const FormatException(
        'Choose one pond or a valid shared cycle ID.',
      );
    }
    if (!demo) {
      try {
        await _db.rpc(
          'set_pond_starred',
          params: {
            'p_pond': pondId,
            'p_shared_code': code,
            'p_starred': starred,
          },
        );
      } on PostgrestException catch (error) {
        throw FormatException(error.message);
      }
      return;
    }
    if (starred) {
      if (pondId != null && !(await _demoPondIds()).contains(pondId)) {
        throw const FormatException('Choose a pond you can access.');
      }
      if (code != null &&
          await (sharingRepository ?? PondSharingRepository(demo: true)).search(
                code,
              ) ==
              null) {
        throw const FormatException(
          'This shared cycle is no longer available.',
        );
      }
    }
    final current = await load();
    final ponds = {...current.starredPondIds};
    final codes = {...current.starredSharedCodes};
    if (pondId != null) {
      starred ? ponds.add(pondId) : ponds.remove(pondId);
    } else {
      starred ? codes.add(code!) : codes.remove(code);
    }
    await _save(
      PondOrganization(
        blocks: current.blocks,
        starredPondIds: ponds,
        starredSharedCodes: codes,
      ),
    );
  });

  Future<SharedPondCycle?> loadStarredShared(String sharedCode) async {
    final code = sharedCode.trim().toLowerCase();
    if (!isPondShareCode(code)) return null;
    if (demo) {
      if (!(await load()).starredSharedCodes.contains(code)) return null;
      return (sharingRepository ?? PondSharingRepository(demo: true)).search(
        code,
      );
    }
    final data = await _db.rpc(
      'get_starred_shared_pond',
      params: {'p_code': code},
    );
    if (data is Map && data['error'] == 'RATE_LIMITED') {
      throw const FormatException(
        'Too many refreshes. Please try again later.',
      );
    }
    return data == null
        ? null
        : SharedPondCycle.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<Set<String>> _demoPondIds() async {
    final rows = (await SharedPreferences.getInstance()).getStringList(
      SeedRepository.pondsKey,
    );
    return {
      for (final raw in rows ?? <String>[])
        if ((jsonDecode(raw) as Map)['deleted'] != true)
          (jsonDecode(raw) as Map)['id'] as String,
    };
  }

  Future<void> _save(PondOrganization organization) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _storageKey(prefs),
      jsonEncode(organization.toJson()),
    )) {
      throw const FormatException('Could not save your pond organization.');
    }
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
