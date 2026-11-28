import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../services/app_language.dart';

/// Milk entry dialog shared by the daily collection screen and the customer page:
/// clear Add / Replace choice, liters and price, optional other item.
Widget _buildModeOption({
  required bool selected,
  required IconData icon,
  required String title,
  required String detail,
  required Color color,
  required VoidCallback onTap,
}) {
  return Material(
    color: selected ? color : Colors.white,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : const Color(0xffcbd5e1),
            width: selected ? 2 : 1.2,
          ),
        ),
        child: Column(
          children: [
            Icon(
              selected ? Icons.check_circle : icon,
              size: 22,
              color: selected ? Colors.white : color,
            ),
            const SizedBox(height: 4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : const Color(0xff1f2937),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              detail,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white.withValues(alpha: 0.9) : Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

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
  final double existingLiters =
      (existingEntry?['liters'] as num?)?.toDouble() ?? 0.0;
  final double existingPrice =
      (existingEntry?['price'] as num?)?.toDouble() ?? defaultPrice;
  final double existingTotal = (existingEntry?['total'] as num?)?.toDouble() ??
      (existingLiters * existingPrice);

  String mode = 'add'; // 'add' (accumulate with last entry) or 'replace'

  final initialLiters = (existingEntry != null)
      ? defaultLiters
      : defaultLiters;
  final litersCtrl = TextEditingController(
    text: initialLiters.toStringAsFixed(2),
  );
  final priceCtrl = TextEditingController(
    text: existingPrice.toStringAsFixed(2),
  );
  final formKey = GlobalKey<FormState>();
  double curLiters = initialLiters;
  double curPrice = existingPrice;
  // Optional extra purchase (ghee, paneer...) billed separately from milk
  final showOtherItem = controller.otherItemsEnabled.value;
  final itemNameCtrl = TextEditingController();
  final itemAmountCtrl = TextEditingController();
  double curItemAmount = 0;

  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final double previewLiters = (mode == 'add')
            ? (existingLiters + curLiters)
            : curLiters;
        final double previewTotal = previewLiters * curPrice;

        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(16, 16, 12, 0),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xffdcefe3),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  LucideIcons.milk,
                  size: 18,
                  color: Color(0xff2d7a55),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: T.t('Close'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => Navigator.of(dialogCtx).pop(false),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Add vs Replace: only meaningful when today already has milk
                  if (existingLiters > 0) ...[
                    Text(
                      '${T.t('Earlier Today')}: ${existingLiters.toStringAsFixed(2)} L • ₹${existingTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xff475569),
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _buildModeOption(
                            selected: mode == 'add',
                            icon: Icons.add_circle_outline,
                            title: T.t('Add Entry'),
                            detail: '${existingLiters.toStringAsFixed(2)} L + ${T.t('new')}',
                            color: const Color(0xff2d7a55),
                            onTap: () => setDialogState(() {
                              mode = 'add';
                              curLiters = defaultLiters;
                              litersCtrl.text = defaultLiters.toStringAsFixed(2);
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildModeOption(
                            selected: mode == 'replace',
                            icon: Icons.swap_horiz_rounded,
                            title: T.t('Replace Entry'),
                            detail: T.t('Set new total'),
                            color: const Color(0xffc2410c),
                            onTap: () => setDialogState(() {
                              mode = 'replace';
                              curLiters = existingLiters;
                              litersCtrl.text = curLiters.toStringAsFixed(2);
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],

                  Row(
                    children: [
                      Material(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: curLiters > 0
                              ? () {
                                  setDialogState(() {
                                    curLiters = (curLiters - 0.25).clamp(0.0, 999.0);
                                    curLiters = double.parse(curLiters.toStringAsFixed(2));
                                    litersCtrl.text = curLiters.toStringAsFixed(2);
                                  });
                                }
                              : null,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(Icons.remove, color: Colors.red.shade400),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: litersCtrl,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: mode == 'add'
                                ? T.t('Liters to add (+)')
                                : T.t('Total Liters (Replace)'),
                            suffixText: 'L',
                          ),
                          onChanged: (val) {
                            final parsed = double.tryParse(val.trim());
                            if (parsed != null && parsed >= 0) {
                              setDialogState(() => curLiters = parsed);
                            }
                          },
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return T.t('Required');
                            }
                            if (double.tryParse(val.trim()) == null) {
                              return T.t('Invalid number');
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: const Color(0xffdcefe3),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            setDialogState(() {
                              curLiters = curLiters + 0.25;
                              curLiters = double.parse(curLiters.toStringAsFixed(2));
                              litersCtrl.text = curLiters.toStringAsFixed(2);
                            });
                          },
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(Icons.add, color: Color(0xff2d7a55)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  const SizedBox(height: 12),
                  TextFormField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: T.t('Price per liter'),
                      prefixText: '₹ ',
                    ),
                    onChanged: (val) {
                      final parsed = double.tryParse(val.trim());
                      if (parsed != null && parsed >= 0) {
                        setDialogState(() => curPrice = parsed);
                      }
                    },
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return T.t('Required');
                      }
                      if (double.tryParse(val.trim()) == null) {
                        return T.t('Invalid number');
                      }
                      return null;
                    },
                  ),

                  if (showOtherItem) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(LucideIcons.shoppingBag, size: 15, color: Color(0xffb45309)),
                        const SizedBox(width: 6),
                        Text(
                          '${T.t('Other item')} (${T.t('optional')})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff92400e),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: itemNameCtrl,
                            textCapitalization: TextCapitalization.sentences,
                            maxLength: 120,
                            decoration: InputDecoration(
                              labelText: T.t('Item name'),
                              hintText: T.t('e.g. Ghee'),
                              counterText: '',
                            ),
                            validator: (val) {
                              final hasAmount = itemAmountCtrl.text.trim().isNotEmpty;
                              if (hasAmount && (val == null || val.trim().isEmpty)) {
                                return T.t('Required');
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: itemAmountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: T.t('Price'),
                              prefixText: '₹ ',
                            ),
                            onChanged: (val) => setDialogState(
                              () => curItemAmount = double.tryParse(val.trim()) ?? 0,
                            ),
                            validator: (val) {
                              final text = val?.trim() ?? '';
                              if (text.isEmpty) {
                                return itemNameCtrl.text.trim().isNotEmpty
                                    ? T.t('Required')
                                    : null;
                              }
                              final parsed = double.tryParse(text);
                              if (parsed == null || parsed <= 0) {
                                return T.t('Invalid number');
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                  ],

                  // Final Total Preview Banner
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: mode == 'add' ? const Color(0xffecfdf5) : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: mode == 'add' ? const Color(0xffa7f3d0) : Colors.orange.shade200,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${T.t("Final Today")}: ${previewLiters.toStringAsFixed(2)} L',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: mode == 'add' ? const Color(0xff065f46) : Colors.orange.shade900,
                          ),
                        ),
                        Text(
                          '₹${previewTotal.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: mode == 'add' ? const Color(0xff065f46) : Colors.orange.shade900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (showOtherItem && curItemAmount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '+ ${T.t('Other item')}: ₹${curItemAmount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xff92400e),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff2d7a55),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                if (formKey.currentState?.validate() != true) return;
                Navigator.of(dialogCtx).pop(true);
              },
              child: Text(
                T.t('Save Entry'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    ),
  );

  if (saved == true) {
    final inputLiters = double.tryParse(litersCtrl.text.trim()) ?? defaultLiters;
    final inputPrice = double.tryParse(priceCtrl.text.trim()) ?? defaultPrice;

    final itemName = itemNameCtrl.text.trim();
    final itemAmount = double.tryParse(itemAmountCtrl.text.trim()) ?? 0;
    final hasItem = showOtherItem && itemName.isNotEmpty && itemAmount > 0;

    // Milk and item save in parallel: one round trip of waiting, not two
    final results = await Future.wait([
      controller.saveCustomerMilkEntry(
        customerId,
        inputLiters,
        inputPrice,
        mode: mode,
        date: date,
      ),
      if (hasItem) controller.saveOtherItem(customerId, itemName, itemAmount, date: date),
    ]);
    final success = results.first;
    final itemSaved = hasItem && results.length > 1 && results[1];

    final double finalLiters = (mode == 'add')
        ? (existingLiters + inputLiters)
        : inputLiters;
    final double finalTotal = finalLiters * inputPrice;

    if (context.mounted && hasItem && !itemSaved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${T.t('Could not save other item.')} ($itemName)'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }

    if (context.mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$name: ${finalLiters.toStringAsFixed(2)} L • ₹${finalTotal.toStringAsFixed(2)}'
              '${itemSaved ? '  +  $itemName ₹${itemAmount.toStringAsFixed(2)}' : ''}',
            ),
            backgroundColor: const Color(0xff2d7a55),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(T.t('Could not save milk entry.')),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  litersCtrl.dispose();
  priceCtrl.dispose();
  itemNameCtrl.dispose();
  itemAmountCtrl.dispose();
}
