import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/ui/saved_tick.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

/// Milk entry sheet shared by the daily collection screen and the customer page.
/// Opens from the bottom and scrolls, so any number of other items fit.
Future<void> showMilkEntryDialog(
  BuildContext context, {
  required DashboardController controller,
  DateTime? date,
  required String customerId,
  required String name,
  required String number,
  required double defaultLiters,
  required double defaultPrice,
  Map? existingEntry,
  String? phoneNumber,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showModalBottomSheet<_SaveResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MilkEntrySheet(
      controller: controller,
      date: date,
      customerId: customerId,
      name: name,
      defaultLiters: defaultLiters,
      defaultPrice: defaultPrice,
      existingLiters: (existingEntry?['liters'] as num?)?.toDouble() ?? 0.0,
      existingPrice: (existingEntry?['price'] as num?)?.toDouble() ?? defaultPrice,
    ),
  );
  if (result == null) return;
  // No popup on success, it would slow down the next entry; just a buzz and a quick tick.
  if (result.ok) {
    if (context.mounted) showSavedTick(context);
    return;
  }
  notSavedBuzz();
  messenger.showSnackBar(
    SnackBar(
      content: Text(result.message),
      backgroundColor: result.ok ? const Color(0xff2d7a55) : Colors.red.shade700,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ),
  );
}

class _SaveResult {
  const _SaveResult(this.message, {this.ok = true});
  final String message;
  final bool ok;
}

class _ItemRow {
  // Starts as "Other" so a price alone is enough; tapping selects it so typing replaces it.
  final name = TextEditingController(text: T.t('Other'));
  final amount = TextEditingController();
  double get value => double.tryParse(amount.text.trim()) ?? 0;
  bool get hasDefaultName => name.text.trim().isEmpty || name.text.trim() == T.t('Other');
  bool get isBlank => hasDefaultName && amount.text.trim().isEmpty;
  String get itemName => name.text.trim().isEmpty ? T.t('Other') : name.text.trim();
  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class _MilkEntrySheet extends StatefulWidget {
  const _MilkEntrySheet({
    required this.controller,
    required this.date,
    required this.customerId,
    required this.name,
    required this.defaultLiters,
    required this.defaultPrice,
    required this.existingLiters,
    required this.existingPrice,
  });

  final DashboardController controller;
  final DateTime? date;
  final String customerId;
  final String name;
  final double defaultLiters;
  final double defaultPrice;
  final double existingLiters;
  final double existingPrice;

  @override
  State<_MilkEntrySheet> createState() => _MilkEntrySheetState();
}

class _MilkEntrySheetState extends State<_MilkEntrySheet> {
  static const _brand = Color(0xff2d7a55);
  final _formKey = GlobalKey<FormState>();
  late final _litersCtrl = TextEditingController(text: widget.defaultLiters.toStringAsFixed(2));
  late final _priceCtrl = TextEditingController(text: widget.existingPrice.toStringAsFixed(2));
  late double _liters = widget.defaultLiters;
  late double _price = widget.existingPrice;
  String _mode = 'add'; // 'add' sums with today's earlier entry, 'replace' overwrites it
  final _items = <_ItemRow>[_ItemRow()];
  bool _itemsOnly = false; // skips milk validation for "Save Items"
  String? _itemsError;
  String? _saving; // 'entry' | 'items'

  bool get _showItems => widget.controller.otherItemsEnabled.value;
  double get _itemsTotal => _items.fold(0, (sum, i) => sum + i.value);

  @override
  void dispose() {
    _litersCtrl.dispose();
    _priceCtrl.dispose();
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  void _setLiters(double v) => setState(() {
        _liters = double.parse(v.clamp(0.0, 999.0).toStringAsFixed(2));
        _litersCtrl.text = _liters.toStringAsFixed(2);
      });

  List<_ItemRow> get _filledItems => _items.where((i) => !i.isBlank).toList();

  Future<void> _save({required bool itemsOnly}) async {
    setState(() {
      _itemsOnly = itemsOnly;
      _itemsError = null;
    });
    if (_formKey.currentState?.validate() != true) return;
    final items = _filledItems;
    if (itemsOnly && items.isEmpty) {
      setState(() => _itemsError = T.t('Add at least one item'));
      return;
    }

    setState(() => _saving = itemsOnly ? 'items' : 'entry');
    final c = widget.controller;
    // Milk and every item save in parallel: one wait instead of one per row
    final results = await Future.wait([
      if (!itemsOnly)
        c.saveCustomerMilkEntry(widget.customerId, _liters, _price,
            // No entry seen here: replace, so a retry or another phone's same-day entry can't double the liters.
            mode: widget.existingLiters > 0 ? _mode : 'replace',
            date: widget.date),
      for (final i in items)
        c.saveOtherItem(widget.customerId, i.itemName, i.value, date: widget.date),
    ]);
    if (!mounted) return;

    final milkOk = itemsOnly || results.first;
    final itemResults = itemsOnly ? results : results.skip(1).toList();
    final failedItems = itemResults.where((ok) => !ok).length;
    final savedItems = items.length - failedItems;

    if (!milkOk && savedItems == 0) {
      setState(() => _saving = null);
      notSavedBuzz();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.t('Could not save milk entry.')), backgroundColor: Colors.red.shade700),
      );
      return;
    }

    final finalLiters = _mode == 'add' ? widget.existingLiters + _liters : _liters;
    final parts = <String>[
      if (!itemsOnly && milkOk) '${finalLiters.toStringAsFixed(2)} L • ₹${(finalLiters * _price).toStringAsFixed(2)}',
      if (savedItems > 0) '$savedItems ${T.t('item(s)')} ₹${_itemsTotal.toStringAsFixed(2)}',
    ];
    final failed = !milkOk || failedItems > 0;
    Navigator.of(context).pop(_SaveResult(
      failed
          ? '${widget.name}: ${parts.join('  +  ')}  •  ${T.t('Some items could not be saved.')}'
          : '${widget.name}: ${parts.join('  +  ')}',
      ok: !failed,
    ));
  }

  static const _ink = Color(0xff0f172a);
  static const _muted = Color(0xff64748b);
  static const _line = Color(0xffe2e8f0);
  static const _surface = Color(0xfff8fafc);
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  String get _dateLabel {
    final d = widget.date ?? DateTime.now();
    return '${d.day} ${T.t(_months[d.month - 1])} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final hasExisting = widget.existingLiters > 0;
    final previewLiters = _mode == 'add' ? widget.existingLiters + _liters : _liters;
    final hasItemsToSave = _showItems && _filledItems.isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xffcbd5e1), borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: const Color(0xffdcefe3), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(LucideIcons.milk, size: 20, color: _brand),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(LucideIcons.calendar, size: 12, color: _muted),
                              const SizedBox(width: 4),
                              Text(_dateLabel, style: const TextStyle(fontSize: 12, color: _muted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20, color: _muted),
                      tooltip: T.t('Close'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: _line),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Add vs Replace: only meaningful when this day already has milk
                      if (hasExisting) ...[
                        Text(
                          '${T.t('Already recorded')}: ${widget.existingLiters.toStringAsFixed(2)} L',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink),
                        ),
                        const SizedBox(height: 8),
                        _modeToggle(),
                        const SizedBox(height: 16),
                      ],
                      _sectionLabel(_mode == 'add' ? T.t('Liters to add') : T.t('New total liters')),
                      Row(
                        children: [
                          _stepButton(Icons.remove, _liters > 0 ? () => _setLiters(_liters - 0.5) : null),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(textInputAction: TextInputAction.next, 
                              controller: _litersCtrl,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _ink),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _boxDecoration().copyWith(suffixText: 'L'),
                              onChanged: (val) {
                                final parsed = double.tryParse(val.trim());
                                if (parsed != null && parsed >= 0) setState(() => _liters = parsed);
                              },
                              validator: (val) => _itemsOnly ? null : _numberError(val),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _stepButton(Icons.add, () => _setLiters(_liters + 0.5)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _sectionLabel(T.t('Price per liter')),
                      TextFormField(textInputAction: TextInputAction.next, 
                        controller: _priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _ink),
                        decoration: _boxDecoration().copyWith(prefixText: '₹ ', suffixText: '/ L'),
                        onChanged: (val) {
                          final parsed = double.tryParse(val.trim());
                          if (parsed != null && parsed >= 0) setState(() => _price = parsed);
                        },
                        validator: (val) => _itemsOnly ? null : _numberError(val),
                      ),
                      if (_showItems) _itemsSection(),
                      const SizedBox(height: 16),
                      _summary(previewLiters),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: _line),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _brand,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _saving != null ? null : () => _save(itemsOnly: false),
                        child: _saving == 'entry'
                            ? DairyMilkLoader.mini(color: Colors.white, size: 20)
                            : Text(T.t('Save'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      // Items without touching milk: only offered once an item is typed
                      if (hasItemsToSave)
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: _muted),
                          onPressed: _saving != null ? null : () => _save(itemsOnly: true),
                          child: _saving == 'items'
                              ? DairyMilkLoader.mini(color: _muted, size: 18)
                              : Text(T.t('Save items only (no milk)'), style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _numberError(String? val) {
    if (val == null || val.trim().isEmpty) return T.t('Required');
    if (double.tryParse(val.trim()) == null) return T.t('Invalid number');
    return null;
  }

  InputDecoration _boxDecoration({String? hint}) => InputDecoration(
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        focusedBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _brand, width: 1.6)),
      );

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _muted)),
      );

  /// Bill-style breakdown so the user sees exactly what will be saved.
  Widget _summary(double previewLiters) {
    final milkAmount = previewLiters * _price;
    final items = _showItems ? _itemsTotal : 0.0;
    Widget row(String label, String value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: bold ? 14 : 13,
                        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                        color: bold ? _ink : _muted)),
              ),
              Text(value,
                  style: TextStyle(fontSize: bold ? 16 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: _ink)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          row('${T.t('Milk')} · ${previewLiters.toStringAsFixed(2)} L × ₹${_price.toStringAsFixed(2)}',
              '₹${milkAmount.toStringAsFixed(2)}'),
          if (items > 0) row(T.t('Other Items Purchased'), '₹${items.toStringAsFixed(2)}'),
          const Divider(height: 14, color: _line),
          row(T.t('Day total'), '₹${(milkAmount + items).toStringAsFixed(2)}', bold: true),
        ],
      ),
    );
  }

  Widget _itemsSection() {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionLabel('${T.t('Other Items Purchased')} (${T.t('optional')})'),
          for (final item in _items)
            Padding(
              key: ObjectKey(item),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(textInputAction: TextInputAction.next, 
                      controller: item.name,
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 120,
                      decoration: _boxDecoration(hint: T.t('e.g. Ghee')),
                      onTap: () {
                        if (item.name.text == T.t('Other')) {
                          item.name.selection = TextSelection(baseOffset: 0, extentOffset: item.name.text.length);
                        }
                      },
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(textInputAction: TextInputAction.next, 
                      controller: item.amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _boxDecoration(hint: T.t('Price')).copyWith(prefixText: '₹ '),
                      onChanged: (_) => setState(() {}),
                      validator: (val) {
                        final text = val?.trim() ?? '';
                        if (text.isEmpty) return item.hasDefaultName ? null : T.t('Required');
                        final parsed = double.tryParse(text);
                        return parsed == null || parsed <= 0 ? T.t('Invalid number') : null;
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: T.t('Delete'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.trash2, size: 18, color: _muted),
                    onPressed: () => setState(() {
                      _items.remove(item);
                      item.dispose();
                      if (_items.isEmpty) _items.add(_ItemRow());
                    }),
                  ),
                ],
              ),
            ),
          if (_itemsError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(_itemsError!, style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: _brand, padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: () => setState(() => _items.add(_ItemRow())),
              icon: const Icon(Icons.add, size: 18),
              label: Text(T.t('Add item'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton(IconData icon, VoidCallback? onTap) => Material(
        color: _surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(width: 52, height: 52, child: Icon(icon, color: onTap == null ? _line : _ink)),
        ),
      );

  /// Segmented "Add more" / "Change total" switch.
  Widget _modeToggle() {
    Widget option(String mode, String label, VoidCallback onTap) {
      final selected = _mode == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              HapticFeedback.selectionClick();
              _mode = mode;
              onTap();
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                boxShadow: selected
                    ? const [BoxShadow(color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 1))]
                    : null,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? _ink : _muted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: const Color(0xfff1f5f9), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          option('add', T.t('Add more'), () => _setLiters(widget.defaultLiters)),
          option('replace', T.t('Change total'), () => _setLiters(widget.existingLiters)),
        ],
      ),
    );
  }
}
