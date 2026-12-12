import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/ui/ui.dart';
import 'package:dairy/core/l10n/app_language.dart';

/// Other purchases (ghee, paneer...) for the month, listed by name and kept
/// visibly apart from the milk amount. Each row can be deleted.
class OtherItemsSection extends StatelessWidget {
  const OtherItemsSection({
    super.key,
    required this.items,
    required this.total,
    required this.onDelete,
  });

  final List<Map<String, dynamic>> items;
  final double total;

  /// Deletes the item with this id; false when it could not be deleted.
  final Future<bool> Function(String itemId) onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: const Color(0xfffffbeb),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xfffde68a)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.shoppingBag, size: 15, color: Color(0xffb45309)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  T.t('Other Items Purchased'),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xff92400e)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(
                  '₹${total.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xff92400e)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final item in items)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${item['name']}  •  ${_shortDate('${item['entryDate']}')}',
                    style: const TextStyle(fontSize: 12.5, color: Color(0xff475569)),
                  ),
                ),
                Text(
                  '₹${(double.tryParse('${item['amount']}') ?? 0).toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xff0f172a)),
                ),
                IconButton(
                  tooltip: T.t('Delete'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 16, color: Colors.grey.shade500),
                  onPressed: () => _confirmDelete(context, item),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static String _shortDate(String isoDate) {
    final parts = isoDate.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}' : isoDate;
  }

  Future<void> _confirmDelete(BuildContext context, Map<String, dynamic> item) async {
    final confirmed = await showAppConfirm(
      context,
      title: T.t('Delete item?'),
      message: '${item['name']} • ₹${item['amount']}',
      icon: LucideIcons.trash2,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Delete'),
    );
    if (confirmed != true) return;
    final ok = await onDelete('${item['id']}');
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(T.t('Could not delete item.'))));
    }
  }
}
