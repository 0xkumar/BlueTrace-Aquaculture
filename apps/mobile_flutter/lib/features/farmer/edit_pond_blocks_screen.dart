import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/data/pond_organization_repository.dart';
import '../../core/data/ponds_provider.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/page_navigation.dart';
import 'compact_record_controls.dart';
import 'create_pond_block_screen.dart';
import 'pond_block_success_dialog.dart';
import '../../core/widgets/form_control_design.dart';

class EditPondBlocksScreen extends ConsumerStatefulWidget {
  const EditPondBlocksScreen({super.key});
  @override
  ConsumerState<EditPondBlocksScreen> createState() =>
      _EditPondBlocksScreenState();
}

class _EditPondBlocksScreenState extends ConsumerState<EditPondBlocksScreen>
    with SessionDraftMixin<EditPondBlocksScreen> {
  @override
  String get sessionDraftKey => 'pond/blocks/search';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    '_search': _search,
  };

  final _search = TextEditingController();
  bool _opening = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(String blockId) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final ponds = await ref.read(pondsProvider.future);
      final organization = await ref.read(pondOrganizationProvider.future);
      final block = organization.blocks
          .where((block) => block.id == blockId)
          .firstOrNull;
      if (block == null) {
        throw const FormatException('This block is no longer available.');
      }
      if (!mounted) return;
      final edited = await openEditPondBlockPage(
        context,
        ponds: ponds,
        blocks: organization.blocks,
        block: block,
        onSave: (name, pondIds) async {
          await ref
              .read(pondOrganizationRepositoryProvider)
              .updateBlock(blockId: block.id, name: name, pondIds: pondIds);
          ref.invalidate(pondOrganizationProvider);
        },
      );
      if (edited == true && mounted) {
        await showPondBlockSuccessDialog(context, edited: true);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is FormatException
                ? error.message
                : 'Could not load this block. Try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final organization = ref.watch(pondOrganizationProvider);
    final query = _search.text.trim().toLowerCase();
    return Scaffold(
      key: const ValueKey('edit-blocks-screen'),
      appBar: AppBar(
        leading:
            pageBackButton(context) ??
            BackButton(
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/farmer/ponds');
                }
              },
            ),
        titleSpacing: 0,
        title: const Text(
          'Edit Block',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                key: const ValueKey('edit-block-search'),
                controller: _search,
                style: CompactRecordControls.value,
                decoration: FormControlDesign.search(
                  CompactRecordControls.input(
                    'Search blocks',
                  ).copyWith(prefixIcon: const Icon(Icons.search, size: 20)),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: organization.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => EmptyState(
                  title: 'Could not load blocks',
                  detail: 'Check your connection and try again.',
                  action: TextButton(
                    onPressed: () => ref.invalidate(pondOrganizationProvider),
                    child: const Text('Retry'),
                  ),
                ),
                data: (saved) {
                  final blocks = saved.blocks
                      .where(
                        (block) => block.name.toLowerCase().contains(query),
                      )
                      .toList();
                  if (blocks.isEmpty) {
                    return EmptyState(
                      title: query.isEmpty
                          ? 'No blocks yet'
                          : 'No matching blocks',
                      detail: query.isEmpty
                          ? 'Create a block from Your Ponds to start organizing your ponds.'
                          : 'Try another block name.',
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: blocks.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final block = blocks[index];
                      return Material(
                        color: Colors.white,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: const BorderSide(color: AquaColors.line),
                        ),
                        child: ListTile(
                          key: ValueKey('edit-block-${block.id}'),
                          enabled: !_opening,
                          title: Text(
                            block.name,
                            style: CompactRecordControls.label,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _edit(block.id),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
