import '../../core/widgets/session_draft.dart';
import '../../core/data/session_drafts.dart'
    show SessionDraftSnapshot, draftValuesEqual;
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/app_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/models/models.dart';
import 'farmer_screens.dart';
import '../../core/widgets/form_control_design.dart';

/// Edits feed days that contain more than four explicit sessions or multiple
/// products. Each session is saved independently so other products and extra
/// sessions are never overwritten by the four-session daily feed RPC.
class AdvancedFeedEditor extends ConsumerStatefulWidget {
  const AdvancedFeedEditor({
    super.key,
    required this.pond,
    required this.date,
    required this.day,
    required this.products,
    required this.onSaved,
  });

  final QuickPond pond;
  final DateTime date;
  final QuickFeedDay day;
  final List<FeedProductInfo> products;
  final Future<void> Function() onSaved;

  @override
  ConsumerState<AdvancedFeedEditor> createState() => _AdvancedFeedEditorState();
}

class _AdvancedFeedEditorState extends ConsumerState<AdvancedFeedEditor>
    with SessionDraftMixin<AdvancedFeedEditor> {
  @override
  String get sessionDraftKey =>
      'feed/sessions/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}/${widget.date}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<List<Map<String, Object?>>>(
      'rows',
      () => [
        for (final session in quantities.keys)
          if (_sessionChanged(session))
            {
              'session': session,
              'quantity': quantities[session]!.text,
              'product': productIds[session],
              'retry': retryKeys[session],
            },
      ],
      (value) {
        for (final row in value) {
          final n = row['session'] as int;
          quantities.putIfAbsent(n, () => TextEditingController()).text =
              row['quantity'] as String;
          productIds[n] = row['product'] as String?;
          if (row['retry'] != null) retryKeys[n] = row['retry'] as String;
        }
      },
    ),
  ];

  final committed = <int, Map<String, dynamic>>{};
  bool _sessionChanged(int session) {
    final row = _savedRow(session);
    final text = quantities[session]!.text;
    if (row == null) return text.isNotEmpty || productIds[session] != null;
    return double.tryParse(text) != (row['quantity_kg'] as num?)?.toDouble() ||
        productIds[session] != row['feed_product_id'];
  }

  @override
  bool get sessionDraftPending => quantities.keys.any(_sessionChanged);

  final quantities = <int, TextEditingController>{};
  final productIds = <int, String?>{};
  final errors = <int, String>{};
  final retryKeys = <int, String>{};
  int? busySession;

  @override
  void initState() {
    super.initState();
    _loadDrafts();
  }

  @override
  void didUpdateWidget(covariant AdvancedFeedEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day ||
        oldWidget.date != widget.date ||
        oldWidget.pond.id != widget.pond.id) {
      saveSessionDraft();
      committed.clear();
      _loadDrafts();
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      loadedSessionDraft();
    }
  }

  void _loadDrafts() {
    for (final controller in quantities.values) {
      controller.dispose();
    }
    quantities.clear();
    productIds.clear();
    errors.clear();
    retryKeys.clear();
    for (final row in widget.day.rows) {
      final number = (row['session_number'] as num?)?.toInt();
      if (number == null || number < 1) continue;
      final amount = (row['quantity_kg'] as num?)?.toDouble();
      quantities[number] = TextEditingController(
        text: amount == null ? '' : _quantity(amount),
      );
      productIds[number] = row['feed_product_id'] as String?;
    }
  }

  @override
  void dispose() {
    for (final controller in quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  static String _quantity(double value) =>
      value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

  Map<String, dynamic>? _savedRow(int session) =>
      committed[session] ??
      widget.day.rows
          .where((row) => row['session_number'] == session)
          .firstOrNull;

  void _addSession() {
    var next = 1;
    while (quantities.containsKey(next)) {
      next++;
    }
    setState(() {
      quantities[next] = TextEditingController();
      productIds[next] = null;
    });
  }

  Future<void> _save(int session) async {
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final amount = double.tryParse(quantities[session]!.text.trim());
    final productId = productIds[session];
    final originalProductId = _savedRow(session)?['feed_product_id'] as String?;
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > 999999999 ||
        (amount * 1000 - (amount * 1000).round()).abs() > 0.000001) {
      setState(
        () => errors[session] =
            'Enter a positive kg amount with at most three decimal places.',
      );
      return;
    }
    if (productId == null ||
        (productId != originalProductId &&
            !widget.products.any((product) => product.id == productId))) {
      setState(() => errors[session] = 'Choose an active feed product.');
      return;
    }
    setState(() {
      busySession = session;
      errors.remove(session);
    });
    try {
      retryKeys.putIfAbsent(session, () => const Uuid().v4());
      final submittedRow =
          (sessionDraftValues['rows'] as List<Map<String, Object?>>)
              .where((row) => row['session'] == session)
              .firstOrNull;
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .saveFeed(
              pondId: widget.pond.id,
              date: widget.date,
              session: session,
              feedProductId: productId,
              quantityKg: amount,
              idempotencyKey: retryKeys.putIfAbsent(
                session,
                () => const Uuid().v4(),
              ),
            ),
        retain: (snapshot) => SessionDraftSnapshot(
          text: snapshot.text,
          values: {
            ...snapshot.values,
            'rows': [
              for (final row
                  in snapshot.values['rows'] as List<Map<String, Object?>>)
                if (row['session'] != session ||
                    !draftValuesEqual(row, submittedRow))
                  row,
            ],
          },
        ),
      );
      committed[session] = {
        'session_number': session,
        'quantity_kg': amount,
        'feed_product_id': productId,
      };
      retryKeys.remove(session);
      clearSessionDraft(keepOtherDrafts: sessionDraftPending);
      consumption.changed();
      if (!mounted) return;
      _refreshSummaries();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Feed $session saved')));
      await widget.onSaved();
    } catch (error) {
      if (mounted) setState(() => errors[session] = _message(error));
    } finally {
      if (mounted) setState(() => busySession = null);
    }
  }

  Future<void> _remove(int session) async {
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    if (_savedRow(session) == null) {
      setState(() {
        quantities.remove(session)?.dispose();
        productIds.remove(session);
        errors.remove(session);
        retryKeys.remove(session);
      });
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove Feed $session?'),
        content: const Text('This feeding will be removed from this date.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busySession = session;
      errors.remove(session);
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .deleteFeed(
            pondId: widget.pond.id,
            date: widget.date,
            session: session,
          );
      consumption.changed();
      if (!mounted) return;
      _refreshSummaries();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Feed $session removed')));
      await widget.onSaved();
    } catch (error) {
      if (mounted) setState(() => errors[session] = _message(error));
    } finally {
      if (mounted) setState(() => busySession = null);
    }
  }

  void _refreshSummaries() {
    ref.invalidate(pondsProvider);
    ref.invalidate(farmOverviewProvider);
    ref.invalidate(pondHistoryProvider(widget.pond.id));
    ref.invalidate(pondInsightsProvider(widget.pond.id));
  }

  String _message(Object error) => switch (error) {
    FormatException() => error.message,
    PostgrestException(code: 'PGRST202') =>
      'Feed service needs an update. Your change was not saved; please contact support.',
    PostgrestException() => error.message,
    _ => 'Could not change this feed. Check your connection and try again.',
  };

  @override
  Widget build(BuildContext context) {
    final ordered = quantities.keys.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Feed sessions',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Edit a feeding below and save it. Existing feedings keep their own products.',
          ),
        ),
        for (final session in ordered) ...[
          if (_savedRow(session)?['feed_product_id'] != null &&
              !widget.products.any(
                (product) =>
                    product.id == _savedRow(session)?['feed_product_id'],
              ))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Feed $session uses a product that is now inactive. You can still correct this feeding.',
              ),
            ),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Feed $session',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  AquaDropdownFormField<String>(
                    key: ValueKey(
                      'advanced-feed-product-$session-${productIds[session]}',
                    ),
                    initialValue:
                        widget.products.any(
                              (p) => p.id == productIds[session],
                            ) ||
                            productIds[session] ==
                                _savedRow(session)?['feed_product_id']
                        ? productIds[session]
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Feed product',
                    ),
                    items: [
                      if (_savedRow(session)?['feed_product_id'] != null &&
                          !widget.products.any(
                            (product) =>
                                product.id ==
                                _savedRow(session)?['feed_product_id'],
                          ))
                        DropdownMenuItem(
                          value:
                              _savedRow(session)!['feed_product_id'] as String,
                          child: Text(
                            '${widget.day.productLabel(session)?.isNotEmpty == true ? widget.day.productLabel(session) : 'Saved feed product'} (inactive)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      for (final product in widget.products)
                        DropdownMenuItem(
                          value: product.id,
                          child: Text(
                            product.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busySession != null
                        ? null
                        : (value) => setState(() {
                            productIds[session] = value;
                            retryKeys.remove(session);
                          }),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    style: FormControlDesign.value,
                    controller: quantities[session],
                    enabled: busySession == null,
                    onChanged: (_) => retryKeys.remove(session),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Quantity (kg)',
                    ),
                  ),
                  if (errors[session] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        errors[session]!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: busySession == null
                            ? () => _remove(session)
                            : null,
                        child: const Text('Remove'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: busySession == null
                            ? () => _save(session)
                            : null,
                        child: Text(
                          busySession == session
                              ? 'Saving…'
                              : 'Save Feed $session',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        OutlinedButton.icon(
          onPressed: busySession == null ? _addSession : null,
          icon: const Icon(Icons.add),
          label: const Text('Add another feeding'),
        ),
      ],
    );
  }
}
