import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../services/app_language.dart';
import 'dairy_milk_loader.dart';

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
  final name = TextEditingController();
  final amount = TextEditingController();
  double get value => double.tryParse(amount.text.trim()) ?? 0;
  bool get isBlank => name.text.trim().isEmpty && amount.text.trim().isEmpty;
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
        c.saveCustomerMilkEntry(widget.customerId, _liters, _price, mode: _mode, date: widget.date),
      for (final i in items)
        c.saveOtherItem(widget.customerId, i.name.text.trim(), i.value, date: widget.date),
    ]);
    if (!mounted) return;

    final milkOk = itemsOnly || results.first;
    final itemResults = itemsOnly ? results : results.skip(1).toList();
    final failedItems = itemResults.where((ok) => !ok).length;
    final savedItems = items.length - failedItems;

    if (!milkOk && savedItems == 0) {
      setState(() => _saving = null);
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

  @override
  Widget build(BuildContext context) {
    final hasExisting = widget.existingLiters > 0;
    final previewLiters = _mode == 'add' ? widget.existingLiters + _liters : _liters;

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
                decoration: BoxDecoration(
                  color: const Color(0xffcbd5e1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xffdcefe3),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(LucideIcons.milk, size: 18, color: _brand),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: T.t('Close'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Add vs Replace: only meaningful when today already has milk
                      if (hasExisting) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _modeOption(
                                selected: _mode == 'add',
                                icon: Icons.add_circle_outline,
                                title: T.t('Add Entry'),
                                detail: '${widget.existingLiters.toStringAsFixed(2)} L + ${T.t('new')}',
                                color: _brand,
                                onTap: () {
                                  _mode = 'add';
                                  _setLiters(widget.defaultLiters);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _modeOption(
                                selected: _mode == 'replace',
                                icon: Icons.swap_horiz_rounded,
                                title: T.t('Replace Entry'),
                                detail: T.t('Set new total'),
                                color: const Color(0xffc2410c),
                                onTap: () {
                                  _mode = 'replace';
                                  _setLiters(widget.existingLiters);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      Row(
                        children: [
                          _stepButton(Icons.remove, Colors.red.shade50, Colors.red.shade400,
                              _liters > 0 ? () => _setLiters(_liters - 0.25) : null),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _litersCtrl,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: _mode == 'add' ? T.t('Liters to add (+)') : T.t('Total Liters (Replace)'),
                                suffixText: 'L',
                              ),
                              onChanged: (val) {
                                final parsed = double.tryParse(val.trim());
                                if (parsed != null && parsed >= 0) setState(() => _liters = parsed);
                              },
                              validator: (val) => _itemsOnly ? null : _numberError(val),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _stepButton(Icons.add, const Color(0xffdcefe3), _brand, () => _setLiters(_liters + 0.25)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: T.t('Price per liter'), prefixText: '₹ '),
                        onChanged: (val) {
                          final parsed = double.tryParse(val.trim());
                          if (parsed != null && parsed >= 0) setState(() => _price = parsed);
                        },
                        validator: (val) => _itemsOnly ? null : _numberError(val),
                      ),
                      const SizedBox(height: 12),
                      _previewBanner(previewLiters),
                      if (_showItems) _itemsSection(),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Row(
                    children: [
                      if (_showItems) ...[
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xffb45309),
                              side: const BorderSide(color: Color(0xfffcd34d)),
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _saving != null ? null : () => _save(itemsOnly: true),
                            child: _saving == 'items'
                                ? DairyMilkLoader.mini(color: const Color(0xffb45309), size: 20)
                                : Text(
                                    T.t('Save Items'),
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _brand,
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _saving != null ? null : () => _save(itemsOnly: false),
                          child: _saving == 'entry'
                              ? DairyMilkLoader.mini(color: Colors.white, size: 20)
                              : Text(T.t('Save Entry'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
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

  Widget _previewBanner(double previewLiters) {
    final color = _mode == 'add' ? const Color(0xff065f46) : Colors.orange.shade900;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _mode == 'add' ? const Color(0xffecfdf5) : Colors.orange.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _mode == 'add' ? const Color(0xffa7f3d0) : Colors.orange.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '${T.t("Final Today")}: ${previewLiters.toStringAsFixed(2)} L',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
          ),
          Text(
            '₹${(previewLiters * _price).toStringAsFixed(2)}',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: color),
          ),
        ],
      ),
    );
  }

  Widget _itemsSection() {
    const amber = Color(0xff92400e);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0xfffffbeb),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xfffde68a)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.shoppingBag, size: 15, color: Color(0xffb45309)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  T.t('Other Items Purchased'),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: amber),
                ),
              ),
              if (_itemsTotal > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    '₹${_itemsTotal.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: amber),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in _items)
            Padding(
              key: ObjectKey(item),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: item.name,
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 120,
                      decoration: InputDecoration(
                        labelText: T.t('Item name'),
                        hintText: T.t('e.g. Ghee'),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                      ),
                      validator: (val) =>
                          item.amount.text.trim().isNotEmpty && (val == null || val.trim().isEmpty)
                              ? T.t('Required')
                              : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: item.amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: T.t('Price'),
                        prefixText: '₹ ',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (val) {
                        final text = val?.trim() ?? '';
                        if (text.isEmpty) return item.name.text.trim().isNotEmpty ? T.t('Required') : null;
                        final parsed = double.tryParse(text);
                        return parsed == null || parsed <= 0 ? T.t('Invalid number') : null;
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: T.t('Delete'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close, size: 18, color: Colors.grey.shade500),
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
              style: TextButton.styleFrom(foregroundColor: const Color(0xffb45309)),
              onPressed: () => setState(() => _items.add(_ItemRow())),
              icon: const Icon(Icons.add, size: 18),
              label: Text(T.t('Add item'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton(IconData icon, Color bg, Color fg, VoidCallback? onTap) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, color: fg)),
        ),
      );

  /// Medium-size Add / Replace option.
  Widget _modeOption({
    required bool selected,
    required IconData icon,
    required String title,
    required String detail,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? color : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(onTap),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? color : const Color(0xffcbd5e1), width: selected ? 1.6 : 1),
          ),
          child: Row(
            children: [
              Icon(selected ? Icons.check_circle : icon, size: 18, color: selected ? Colors.white : color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : const Color(0xff1f2937),
                      ),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white.withValues(alpha: 0.9) : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
