import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/store_record_dates_provider.dart';
import '../../core/widgets/store_record_date_picker.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/data/store_purchase_history_provider.dart';
import 'store_edit_screen.dart'
    show storeEditHistoryProvider, refreshStoreEdits;
import '../../core/domain/store_pl_purchase.dart';
import '../../core/domain/store_edit_entry.dart';
import 'compact_record_controls.dart';
import 'store_product_entry_choice.dart';
import 'store_record_category_field.dart';
import 'record_form_focus.dart';
import 'inventory_design.dart';

/// PL purchases are kept in Store; saving here does not stock an existing pond.
class StorePlPurchaseForm extends ConsumerStatefulWidget {
  const StorePlPurchaseForm({
    super.key,
    required this.farm,
    required this.onSaving,
    this.editingEntry,
    this.active = true,
    this.initialDate,
    this.onCategoryChanged,
  });

  final FarmChoice farm;
  final ValueChanged<bool> onSaving;
  final StoreEditEntry? editingEntry;
  final bool active;
  final DateTime? initialDate;
  final void Function(String category, DateTime date)? onCategoryChanged;

  @override
  ConsumerState<StorePlPurchaseForm> createState() =>
      _StorePlPurchaseFormState();
}

class _StorePlPurchaseFormState extends ConsumerState<StorePlPurchaseForm>
    with AutomaticKeepAliveClientMixin, SessionDraftMixin<StorePlPurchaseForm> {
  @override
  String get sessionDraftKey =>
      'store/pl/${widget.farm.id}/${widget.editingEntry?.id ?? 'new'}/${widget.editingEntry?.revision}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    '_purchased': _purchased,
    '_bonus': _bonus,
    '_total': _total,
    '_eachPrice': _eachPrice,
    '_totalPrice': _totalPrice,
    '_transport': _transport,
    '_landedCost': _landedCost,
    '_effectivePrice': _effectivePrice,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('_date', () => _date, (value) => _date = value),
    SessionDraftValue<bool>('_paise', () => _paise, (value) => _paise = value),
    SessionDraftValue<bool>(
      'eachEdited',
      () => _eachEdited,
      (value) => _eachEdited = value,
    ),
    SessionDraftValue<bool>(
      'transportEdited',
      () => _transportEdited,
      (value) => _transportEdited = value,
    ),
    SessionDraftValue<String?>(
      '_request',
      () => _request,
      (value) => _request = value,
    ),
    SessionDraftValue<String?>(
      '_savedPayload',
      () => _savedPayload,
      (value) => _savedPayload = value,
    ),
  ];

  final _form = GlobalKey<FormState>();
  final _purchased = TextEditingController();
  final _bonus = TextEditingController();
  final _total = TextEditingController(text: '0');
  final _eachPrice = TextEditingController();
  final _totalPrice = TextEditingController(text: '0.00');
  final _transport = TextEditingController();
  final _landedCost = TextEditingController(text: '0.00');
  final _effectivePrice = TextEditingController(text: '0');
  late DateTime _date = storePlToday();
  bool _paise = true;
  bool _busy = false;
  bool _showValidation = false;
  bool _updating = false;
  String? _error;
  String? _request;
  String? _savedPayload;
  int _unitVersion = 0;
  bool _eachEdited = false, _transportEdited = false;
  bool get _editing => widget.editingEntry != null;
  bool get _canViewPrice =>
      !_editing ||
      widget.editingEntry!.canEditPrice ||
      widget.editingEntry!.totalCost != null;
  bool get _canChangePrice => !_editing || widget.editingEntry!.canEditPrice;
  bool get _canChangePriceUnit => !_editing && _canChangePrice;
  bool _fixedEditField(String id) =>
      _editing && (id == 'bonus' || id == 'transport');

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? storePlToday();
    final entry = widget.editingEntry;
    if (entry != null) {
      // Saved purchase prices are in rupees, including older records.
      _paise = false;
      _date = entry.recordDate ?? storePlToday();
      _purchased.text = '${entry.purchasedPl}';
      _bonus.text = '${entry.bonusPl}';
      _eachPrice.text = entry.eachPrice ?? '';
      _totalPrice.text = entry.totalPrice ?? '';
      _transport.text = entry.transportationCharges ?? '';
    }
    _updateCalculated();
    for (final controller in [_purchased, _bonus]) {
      controller.addListener(_updateCalculated);
    }
  }

  @override
  void didUpdateWidget(StorePlPurchaseForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !_editing) {
      _date = widget.initialDate ?? _date;
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _purchased,
      _bonus,
      _total,
      _eachPrice,
      _totalPrice,
      _transport,
      _landedCost,
      _effectivePrice,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int _count(TextEditingController controller) =>
      int.tryParse(controller.text.trim()) ?? 0;

  String _scaledSavedAmount(String amount) {
    final entry = widget.editingEntry!;
    final original = entry.purchasedPl + entry.bonusPl;
    if (original <= 0) return '0.00';
    final numerator =
        plCostInMinorUnits(amount) *
        BigInt.from(_count(_purchased) + _count(_bonus));
    final denominator = BigInt.from(original);
    return plCostFromMinorUnits(
      (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two),
    );
  }

  void _updateCalculated() {
    if (_updating || !mounted) return;
    _updating = true;
    _total.text = '${_count(_purchased) + _count(_bonus)}';
    if (_editing && _canViewPrice && !_transportEdited) {
      _transport.text = _scaledSavedAmount(
        widget.editingEntry!.transportationCharges ?? '0',
      );
    }
    if (_editing && !_eachEdited) {
      final entry = widget.editingEntry!;
      final original = entry.purchasedPl + entry.bonusPl;
      if (_canViewPrice && original > 0) {
        final transport = _scaledSavedAmount(
          entry.transportationCharges ?? '0',
        );
        final rate = (entry.data['landed_unit_cost'] as num?)?.toDouble();
        final landed = rate == null
            ? _scaledSavedAmount(
                calculatedPlLandedCost(
                  entry.totalPrice ?? '0',
                  entry.transportationCharges ?? '0',
                ),
              )
            : (rate * (_count(_purchased) + _count(_bonus))).toStringAsFixed(2);
        _totalPrice.text = plCostFromMinorUnits(
          plCostInMinorUnits(landed) - plCostInMinorUnits(transport),
        );
      }
      _updateLandedCost();
      _updating = false;
      setState(() => _error = null);
      return;
    }
    try {
      _totalPrice.text = calculatedPlTotal(
        _count(_purchased),
        plPriceInRupees(
          _eachPrice.text.trim().isEmpty ? '0' : _eachPrice.text,
          _paise,
        ),
      );
    } on FormatException {
      _totalPrice.clear();
    }
    _updateLandedCost();
    _updating = false;
    setState(() => _error = null);
  }

  void _updateLandedCost() {
    try {
      _landedCost.text = calculatedPlLandedCost(
        _totalPrice.text,
        _transport.text.trim().isEmpty ? '0' : _transport.text,
      );
      final totalPl = _count(_purchased) + _count(_bonus);
      _effectivePrice.text = totalPl > 0
          ? calculatedPlEffectivePrice(totalPl, _landedCost.text)
          : '0';
    } on FormatException {
      _landedCost.clear();
      _effectivePrice.clear();
    }
  }

  void _changeUnit(bool paise) {
    if (_paise == paise || _busy || _editing) return;
    if (_eachPrice.text.trim().isNotEmpty) {
      try {
        final actual = plPriceInRupees(_eachPrice.text, _paise);
        _updating = true;
        _eachPrice.text = plPriceFromRupees(actual, paise: paise);
        _updating = false;
      } on FormatException catch (error) {
        setState(() {
          _error = error.message;
          _unitVersion++;
        });
        return;
      }
    }
    setState(() => _paise = paise);
    _updateCalculated();
  }

  Future<void> _chooseDate() async {
    FocusScope.of(context).unfocus();
    final date = await showStoreRecordDatePicker(
      context: context,
      farmId: widget.farm.id,
      category: 'PL Purchase',
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: storePlToday(),
    );
    if (date != null && mounted) {
      setState(() {
        _date = date;
        _error = null;
      });
    }
  }

  StorePlRecord _record() => StorePlRecord(
    farmId: widget.farm.id,
    date: _date,
    removing: false,
    purchasedPl: _count(_purchased),
    bonusPl: _count(_bonus),
    eachPrice: plPriceInRupees(_eachPrice.text, _paise),
    totalPrice: normalizePlMoney(_totalPrice.text),
    transportationCharges: normalizePlMoney(
      _transport.text.trim().isEmpty ? '0' : _transport.text,
    ),
  );

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_busy) return;
    setState(() => _showValidation = true);
    if (!_form.currentState!.validate()) return;
    final access = ref.read(storeAccessProvider(widget.farm.id)).asData?.value;
    final entry = widget.editingEntry;
    if (_editing
        ? entry!.canEdit != true ||
              entry.kind != 'pl_purchase' ||
              entry.data['crop_linked'] == true
        : access?.canAdd != true) {
      return;
    }
    StorePlRecord? record;
    String? each, total, transport;
    try {
      if (!_editing) {
        record = _record();
        record.validate();
      }
      each = _canChangePrice && _eachEdited
          ? plPriceInRupees(_eachPrice.text, _paise)
          : null;
      total = _canChangePrice && (_eachEdited || _transportEdited)
          ? normalizePlMoney(_totalPrice.text)
          : null;
      transport = _canChangePrice && _transportEdited
          ? normalizePlMoney(_transport.text.isEmpty ? '0' : _transport.text)
          : null;
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    // Retries of an unchanged form use the same request, including after a
    // network failure that may have followed a successful server commit.
    final payload = jsonEncode(
      _editing
          ? [
              entry!.id,
              entry.revision,
              seedDate(_date),
              _purchased.text,
              _bonus.text,
              each,
              total,
              transport,
            ]
          : record!.rpcParams(''),
    );
    if (_savedPayload != payload) {
      _request = const Uuid().v4();
      _savedPayload = payload;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    widget.onSaving(true);
    try {
      final repository = ref.read(storePlRepositoryProvider);
      await submitSessionDraft(() async {
        if (entry != null) {
          await repository.editRecord(
            farmId: widget.farm.id,
            recordId: entry.id,
            date: _date,
            purchasedPl: _count(_purchased),
            bonusPl: _count(_bonus),
            eachPrice: each,
            totalPrice: total,
            transportationCharges: transport,
            expectedRevision: entry.revision,
            request: _request!,
          );
        } else {
          await repository.save(record!, _request!);
        }
      });
      clearSessionDraft();
      if (_editing) refreshStoreEdits(ref, widget.farm.id);
      ref.invalidate(storePlBalanceProvider(widget.farm.id));
      ref.invalidate(storePlPurchaseHistoryProvider(widget.farm.id));
      ref.invalidate(storeEditHistoryProvider(widget.farm.id));
      ref.invalidate(
        storeRecordDatesProvider((
          farmId: widget.farm.id,
          category: 'PL Purchase',
        )),
      );
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        widget.onSaving(false);
        Navigator.of(context).pop(true);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              _editing ? 'Purchase updated.' : 'PL added to Store.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = _plError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onSaving(false);
      }
    }
  }

  String? _quantityError(String? text, {required bool bonus}) {
    final raw = text?.trim() ?? '';
    final value = raw.isEmpty ? 0 : int.tryParse(raw);
    if (value == null ||
        (raw.isNotEmpty && !RegExp(r'^\d+$').hasMatch(raw)) ||
        value < 0 ||
        value > storePlMaximumQuantity) {
      return 'Enter a whole PL count from 0 to $storePlMaximumQuantity.';
    }
    if (!bonus && value == 0) {
      return 'Enter Purchased PL greater than zero.';
    }
    return null;
  }

  String? _moneyError(
    String? text, {
    bool each = false,
    bool optional = false,
  }) {
    final raw = text?.trim() ?? '';
    if (raw.isEmpty) return optional ? null : 'Enter a price.';
    try {
      if (each) {
        plPriceInRupees(raw, _paise);
      } else {
        normalizePlMoney(raw);
      }
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  Widget _field(String label, Widget child, {bool calculated = false}) =>
      CompactRecordLabel(label, child, calculated: calculated);

  Widget _input(
    String label,
    String id,
    TextEditingController controller, {
    bool money = false,
    bool readOnly = false,
    String? prefix,
    FormFieldValidator<String>? validator,
  }) => _field(
    label,
    TextFormField(
      key: ValueKey('store-pl-$id'),
      autovalidateMode: _showValidation
          ? AutovalidateMode.always
          : AutovalidateMode.disabled,
      controller: controller,
      enabled:
          !_busy &&
          !_fixedEditField(id) &&
          (!money || _canChangePrice || readOnly),
      readOnly: readOnly,
      onChanged: money
          ? (_) {
              if (id == 'each-price') _eachEdited = true;
              if (id == 'transport') _transportEdited = true;
              _updateCalculated();
            }
          : null,
      enableInteractiveSelection: !readOnly,
      style: CompactRecordControls.storeValue(
        locked: _fixedEditField(id) || money && !_canChangePrice && !readOnly,
        calculated: readOnly,
      ),
      keyboardType: TextInputType.numberWithOptions(decimal: money),
      decoration:
          CompactRecordControls.storeInput(
            money ? '0.00' : '0',
            locked:
                _fixedEditField(id) || money && !_canChangePrice && !readOnly,
            calculated: readOnly,
          ).copyWith(
            prefixText: prefix,
            prefixStyle: CompactRecordControls.value.copyWith(
              color:
                  _fixedEditField(id) || money && !_canChangePrice && !readOnly
                  ? CompactRecordControls.storeLockedText
                  : readOnly
                  ? AquaColors.brandStrong
                  : InventoryPalette.muted,
            ),
            errorMaxLines: 3,
          ),
      validator: money && !_canChangePrice ? null : validator,
    ),
    calculated: readOnly,
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final access = ref.watch(storeAccessProvider(widget.farm.id));
    final equalPriceColumns =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(13) > 15.6;
    final canSave =
        !_busy &&
        (_editing
            ? widget.editingEntry!.canEdit
            : access.asData?.value.canAdd == true);
    return RecordFormFocus(
      child: PopScope(
        canPop: !_busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                  children: [
                    _field(
                      'Date',
                      OutlinedButton(
                        key: const ValueKey('store-pl-date'),
                        style: CompactRecordControls.storeDate,
                        onPressed: _busy ? null : _chooseDate,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                DateFormat('dd MMMM yyyy').format(_date),
                              ),
                            ),
                            const Icon(Icons.calendar_today_outlined, size: 18),
                          ],
                        ),
                      ),
                    ),
                    if (widget.onCategoryChanged != null) ...[
                      StoreRecordCategoryField(
                        key: ValueKey(widget.active),
                        category: 'PL Purchase',
                        enabled: !_busy && !_editing,
                        onChanged: (value) =>
                            widget.onCategoryChanged!(value, _date),
                      ),
                      if (!_editing)
                        StoreProductEntryChoice(
                          category: 'PL Purchase',
                          existing: false,
                          enabled: false,
                          onChanged: (_) {},
                        ),
                    ],
                    ...[
                      _input(
                        'Purchased PL',
                        'purchased',
                        _purchased,
                        validator: (value) =>
                            _quantityError(value, bonus: false),
                      ),
                      _input(
                        'Bonus PL',
                        'bonus',
                        _bonus,
                        validator: (value) =>
                            _quantityError(value, bonus: true),
                      ),
                      _input('Total PL', 'total', _total, readOnly: true),
                    ],
                    if (_canViewPrice) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: equalPriceColumns ? 1 : 3,
                            child: _input(
                              'Each PL Price',
                              'each-price',
                              _eachPrice,
                              money: true,
                              prefix: _paise ? null : '₹  ',
                              validator: (value) =>
                                  _moneyError(value, each: true),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: equalPriceColumns ? 1 : 2,
                            child: _field(
                              'Enter in',
                              AquaDropdownFormField<bool>(
                                hideDisabledIcon: true,
                                key: ValueKey(
                                  'store-pl-price-unit-$_paise-$_unitVersion',
                                ),
                                initialValue: _paise,
                                isExpanded: true,
                                style: CompactRecordControls.storeValue(
                                  locked: !_canChangePriceUnit,
                                ),
                                decoration: CompactRecordControls.storeInput(
                                  '',
                                  locked: !_canChangePriceUnit,
                                ),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 19,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: false,
                                    child: Text('Rupees'),
                                  ),
                                  DropdownMenuItem(
                                    value: true,
                                    child: Text('Paise'),
                                  ),
                                ],
                                onChanged: _busy || !_canChangePriceUnit
                                    ? null
                                    : (value) {
                                        if (value != null) _changeUnit(value);
                                      },
                              ),
                            ),
                          ),
                        ],
                      ),
                      _input(
                        'Total PL Price',
                        'total-price',
                        _totalPrice,
                        money: true,
                        readOnly: true,
                        prefix: '₹  ',
                        validator: (value) => _moneyError(value),
                      ),
                      ...[
                        _input(
                          'Transportation Charges',
                          'transport',
                          _transport,
                          money: true,
                          prefix: '₹  ',
                          validator: (value) =>
                              _moneyError(value, optional: true),
                        ),
                        _input(
                          'Total Cost',
                          'landed-cost',
                          _landedCost,
                          money: true,
                          readOnly: true,
                          prefix: '₹  ',
                        ),
                        _input(
                          'Cost per PL (Including Transportation)',
                          'effective-price',
                          _effectivePrice,
                          money: true,
                          readOnly: true,
                          prefix: '₹  ',
                        ),
                      ],
                    ],
                    if (!_canViewPrice)
                      Text(
                        'Purchase prices are visible to the farm owner.',
                        style: CompactRecordControls.value,
                      ),
                    if (!_editing && access.hasError)
                      _retry(
                        'Store access could not be loaded. Check your connection and try again.',
                        'Retry Store access',
                        () =>
                            ref.invalidate(storeAccessProvider(widget.farm.id)),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          key: const ValueKey('store-pl-error'),
                          style: CompactRecordControls.value.copyWith(
                            color: AquaColors.danger,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: InventoryPalette.line)),
              ),
              child: FilledButton(
                key: const ValueKey('store-pl-save'),
                style: CompactRecordControls.save,
                onPressed: canSave ? _save : null,
                child: Text(
                  _busy
                      ? 'Saving…'
                      : _editing
                      ? 'Save changes'
                      : 'Add To Store',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _retry(String message, String action, VoidCallback retry) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: CompactRecordControls.value),
        TextButton(onPressed: _busy ? null : retry, child: Text(action)),
      ],
    ),
  );
}

String _plError(Object error) => error is FormatException
    ? error.message
    : error is PostgrestException
    ? error.message
    : 'Could not save PL details. Please try again.';
