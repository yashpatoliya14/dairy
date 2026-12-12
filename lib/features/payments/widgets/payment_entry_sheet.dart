import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/payments/widgets/balance_overview_card.dart';

/// Add a payment or edit this month's total paid, with the same Balance Overview as the bills page.
class PaymentEntrySheet extends StatefulWidget {
  const PaymentEntrySheet({
    super.key,
    required this.customerName,
    required this.month,
    required this.year,
    required this.monthName,
    required this.totalAmount,
    this.previousDue = 0.0,
    this.previousAdvance = 0.0,
    required this.initialReceived,
    required this.initialNote,
    required this.initialDate,
    required this.hasExistingPayment,
    required this.onSave,
  });

  final String customerName;
  final int month;
  final int year;
  final String monthName;
  final double totalAmount;
  final double previousDue;
  final double previousAdvance;
  final double? initialReceived;
  final String initialNote;
  final DateTime? initialDate;
  final bool hasExistingPayment;
  final Future<void> Function({
    required double receivedAmount,
    String? note,
    DateTime? receivedDate,
  }) onSave;

  @override
  State<PaymentEntrySheet> createState() => _PaymentEntrySheetState();
}

class _PaymentEntrySheetState extends State<PaymentEntrySheet> {
  static const _brand = Color(0xff1b4d36);
  static const _red = Color(0xffdc2626);
  static const _green = Color(0xff16a34a);

  late final TextEditingController _amount;
  final _formKey = GlobalKey<FormState>();
  late bool _editing; // false = add on top of existing payment, true = replace total paid
  bool _saving = false;

  double get _paid => widget.hasExistingPayment ? (widget.initialReceived ?? 0) : 0;

  /// Positive = due, negative = advance.
  double _balanceAfter(double paid) =>
      widget.previousDue - widget.previousAdvance + widget.totalAmount - paid;

  double get _entered => double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  double get _newTotalPaid => _round(_editing ? _entered : _paid + _entered);

  static double _round(double v) => double.parse(v.toStringAsFixed(2));
  static String _fmt(double v) => v == v.truncateToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _editing = false;
    final due = _balanceAfter(_paid);
    _amount = TextEditingController(text: due > 0 ? _fmt(due) : '');
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _setMode(bool editing) {
    setState(() {
      _editing = editing;
      final due = _balanceAfter(_paid);
      _amount.text = editing ? _fmt(_paid) : (due > 0 ? _fmt(due) : '');
    });
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(
        receivedAmount: _newTotalPaid,
        note: widget.initialNote,
        receivedDate: widget.initialDate ?? DateTime.now(),
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final after = _balanceAfter(_newTotalPaid);
    final opening = widget.previousDue - widget.previousAdvance + widget.totalAmount - _paid;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xfff8fafc),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xffcbd5e1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: const Color(0xffe8f5e9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(LucideIcons.indianRupee, size: 18, color: _brand),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              T.t('Payment'),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xff0f172a)),
                            ),
                            Text(
                              '${widget.customerName} · ${widget.monthName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, color: Color(0xff64748b)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: T.t('Close'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(LucideIcons.x, size: 20, color: Color(0xff64748b)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  BalanceOverviewCard(
                    year: widget.year,
                    month: widget.month,
                    openingDue: widget.previousDue,
                    openingAdvance: widget.previousAdvance,
                    monthBill: widget.totalAmount,
                    paid: _paid,
                    netDue: opening > 0 ? opening : 0,
                    netAdvance: opening < 0 ? -opening : 0,
                  ),
                  const SizedBox(height: 16),
                  if (widget.hasExistingPayment && _paid > 0) ...[
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: false,
                          icon: const Icon(LucideIcons.plus, size: 16),
                          label: Text(T.t('Add Payment')),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: const Icon(LucideIcons.pencil, size: 16),
                          label: Text(T.t('Edit Payment')),
                        ),
                      ],
                      selected: {_editing},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => _setMode(s.first),
                      style: SegmentedButton.styleFrom(
                        selectedBackgroundColor: _brand,
                        selectedForegroundColor: Colors.white,
                        foregroundColor: const Color(0xff334155),
                        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Text(
                    _editing ? T.t('Total paid this month') : T.t('Amount received'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xff334155)),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(textInputAction: TextInputAction.done, 
                    controller: _amount,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      final n = double.tryParse((v ?? '').replaceAll(',', '').trim());
                      if (n == null || n < 0) return T.t('Enter a valid amount');
                      if (!_editing && n == 0) return T.t('Enter a valid amount');
                      return null;
                    },
                    decoration: InputDecoration(
                      prefixText: '₹ ',
                      prefixStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xff0f172a)),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _brand, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: after > 0 ? const Color(0xfffef2f2) : const Color(0xfff0fdf4),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            T.t('After saving'),
                            style: const TextStyle(fontSize: 13.5, color: Color(0xff475569), fontWeight: FontWeight.w500),
                          ),
                        ),
                        Text(
                          after > 0
                              ? '${T.t('Due')} ₹${after.toStringAsFixed(2)}'
                              : after < 0
                                  ? '${T.t('Advance')} ₹${(-after).toStringAsFixed(2)}'
                                  : T.t('Settled'),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: after > 0 ? _red : _green,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: _brand,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(
                            _editing ? T.t('Update Payment') : T.t('Save Payment'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
