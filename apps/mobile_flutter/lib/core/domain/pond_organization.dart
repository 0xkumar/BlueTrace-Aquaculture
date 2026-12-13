class PondBlock {
  const PondBlock({
    required this.id,
    required this.name,
    this.pondIds = const {},
  });

  factory PondBlock.fromJson(Map<String, dynamic> data) => PondBlock(
    id: data['id'] as String,
    name: data['name'] as String,
    pondIds: Set.unmodifiable((data['pond_ids'] as List? ?? []).cast<String>()),
  );

  final String id, name;
  final Set<String> pondIds;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pond_ids': pondIds.toList(),
  };
}

class PondOrganization {
  const PondOrganization({
    this.blocks = const [],
    this.starredPondIds = const {},
    this.starredSharedCodes = const {},
  });

  const PondOrganization.empty()
    : blocks = const [],
      starredPondIds = const {},
      starredSharedCodes = const {};

  factory PondOrganization.fromJson(Map<String, dynamic> data) =>
      PondOrganization(
        blocks: List.unmodifiable(
          (data['blocks'] as List? ?? []).map(
            (value) => PondBlock.fromJson(Map<String, dynamic>.from(value)),
          ),
        ),
        starredPondIds: Set.unmodifiable(
          (data['starred_pond_ids'] as List? ?? []).cast<String>(),
        ),
        starredSharedCodes: Set.unmodifiable(
          (data['starred_shared_codes'] as List? ?? []).cast<String>(),
        ),
      );

  final List<PondBlock> blocks;
  final Set<String> starredPondIds, starredSharedCodes;

  Map<String, dynamic> toJson() => {
    'blocks': blocks.map((block) => block.toJson()).toList(),
    'starred_pond_ids': starredPondIds.toList(),
    'starred_shared_codes': starredSharedCodes.toList(),
  };
}
