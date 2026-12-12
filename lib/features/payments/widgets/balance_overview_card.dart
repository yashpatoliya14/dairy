import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/core/l10n/app_language.dart';

/// "Balance Overview" shown on the customer page and the bill page.
/// Plain amounts, no minus signs: carried in from last month, this month's bill,
/// what was paid, then the resulting due or advance. The backend ledger already
/// applies payments to the oldest due first and turns extra into advance.
class BalanceOverviewCard extends StatelessWidget {
  const BalanceOverviewCard({
    super.key,
    required this.year,
    required this.month,
    required this.openingDue,
    required this.openingAdvance,
    required this.monthBill,
    required this.paid,
    required this.netDue,
    required this.netAdvance,
  });

  /// Builds from a bill-summary map (customer list item or /bill-summary response).
  factory BalanceOverviewCard.fromSummary(Map summary, {required int year, required int month}) {
    double v(String key) => double.tryParse('${summary[key]}') ?? 0.0;
    return BalanceOverviewCard(
      year: year,
      month: month,
      openingDue: v('grossPastDue'),
      openingAdvance: v('grossPastAdvance'),
      monthBill: v('thisMonthBill'),
      paid: v('thisMonthPaid'),
      netDue: v('netBalanceDue'),
      netAdvance: v('netAdvance'),
    );
  }

  final int year;
  final int month;
  final double openingDue;
  final double openingAdvance;
  final double monthBill;
  final double paid;
  final double netDue;
  final double netAdvance;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final prevMonth = _months[(month + 10) % 12];
    final nextMonth = _months[month % 12];
    const red = Color(0xffdc2626);
    const green = Color(0xff16a34a);
    final isDue = netDue > 0;
    final isAdvance = !isDue && netAdvance > 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.wallet, size: 16, color: Color(0xff2d7a55)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  T.t('Balance Overview'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xff1e293b),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (openingDue > 0)
            _row('${T.t('Previous Due')} ($prevMonth)', openingDue, red)
          else if (openingAdvance > 0)
            _row('${T.t('Advance from')} $prevMonth', openingAdvance, green),
          _row(T.t('This Month Bill'), monthBill, const Color(0xff1e293b)),
          if (paid > 0) _row(T.t('Paid This Month'), paid, const Color(0xff2563eb)),
          const Divider(height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDue ? T.t('Due') : (isAdvance ? T.t('Advance') : T.t('Settled')),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: isDue ? red : green,
                      ),
                    ),
                    if (isDue || isAdvance)
                      Text(
                        isDue
                            ? '${T.t('added to')} $nextMonth ${T.t('bill')}'
                            : '${T.t('used in')} $nextMonth ${T.t('bill')}',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                      ),
                  ],
                ),
              ),
              Text(
                '₹${(isDue ? netDue : (isAdvance ? netAdvance : 0.0)).toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: isDue ? red : green,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, double amount, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontSize: 12.5, color: Color(0xff475569), fontWeight: FontWeight.w500),
              ),
            ),
            Text(
              '₹${amount.toStringAsFixed(2)}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      );
}
