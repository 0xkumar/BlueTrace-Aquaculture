import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/form_control_design.dart';

class FeedProductOption {
  const FeedProductOption({required this.id, required this.name});
  final String id, name;
}

class FeedProductSelection {
  const FeedProductSelection(this.id);
  final String? id;
}

Future<FeedProductSelection?> showFeedProductPicker(
  BuildContext context, {
  required List<FeedProductOption> options,
  required String? selectedId,
}) => showModalBottomSheet<FeedProductSelection>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .8,
    child: _FeedProductSheet(options: options, selectedId: selectedId),
  ),
);

class _FeedProductSheet extends StatefulWidget {
  const _FeedProductSheet({required this.options, required this.selectedId});
  final List<FeedProductOption> options;
  final String? selectedId;
  @override
  State<_FeedProductSheet> createState() => _FeedProductSheetState();
}

class _FeedProductSheetState extends State<_FeedProductSheet>
    with SessionDraftMixin<_FeedProductSheet> {
  @override
  String get sessionDraftKey => 'picker/feed';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'search': search,
  };

  final search = TextEditingController();
  final scroll = ScrollController();
  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final options = widget.options
        .where(
          (p) =>
              p.id == '__manual_feed__' || p.name.toLowerCase().contains(query),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: AquaColors.inputLine,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Choose Feed Product',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: AquaColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(
                      context,
                      const FeedProductSelection(null),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AquaColors.danger,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'Reset',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      foregroundColor: AquaColors.brand,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'Close',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                key: const ValueKey('feed-product-search'),
                controller: search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: AquaColors.ink,
                ),
                decoration: FormControlDesign.search(
                  InputDecoration(
                    hintText: 'Search',
                    hintStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                    ),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AquaColors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AquaColors.brand),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: AquaColors.line),
            Expanded(
              child: options.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching feeds',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    )
                  : Scrollbar(
                      controller: scroll,
                      thumbVisibility: true,
                      child: ListView.builder(
                        controller: scroll,
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final option = options[index];
                          return ListTile(
                            key: ValueKey('feed-option-${option.id}'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            title: Text(
                              option.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: AquaColors.ink,
                              ),
                            ),
                            trailing: option.id == widget.selectedId
                                ? const Icon(
                                    Icons.check,
                                    color: AquaColors.brand,
                                    size: 20,
                                  )
                                : null,
                            onTap: () => Navigator.pop(
                              context,
                              FeedProductSelection(option.id),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
