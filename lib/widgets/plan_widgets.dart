import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../services/app_language.dart';
import '../views/plans_screen.dart';

const _green = Color(0xff2d7a55);
const _ink = Color(0xff1f2937);
const _muted = Color(0xff64748b);
const _line = Color(0xffe2e8f0);

void _openPlans() =>
    Get.to(() => PlansScreen(controller: Get.find<DashboardController>()));

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Bill kinds ('daily', 'weekly', 'biweekly', 'monthly') the plan sends through the WhatsApp
/// API, in display order. Empty means no API bills (Starter or ended trial).
List<String> apiBillKinds() {
  final f = Get.isRegistered<DashboardController>()
      ? Get.find<DashboardController>().plan['features'] as Map?
      : null;
  if (f == null) return const ['daily', 'monthly']; // plan not loaded yet; the server enforces it
  if (f['monthly'] != true) return const [];
  return [
    for (final k in const ['daily', 'weekly', 'biweekly', 'monthly'])
      if (f[k] == true) k,
  ];
}

/// Shows the upgrade dialog and returns true when the plan has no daily messages.
bool blockIfNoDailyPlan(BuildContext context) {
  if (!Get.isRegistered<DashboardController>() ||
      Get.find<DashboardController>().dailyMessagesAllowed) {
    return false;
  }
  showUpgradePlanDialog(
    context,
    title: T.t('Daily messages not in your plan'),
    body: T.t('Your plan includes monthly bills only. Upgrade your plan to send daily messages.'),
  );
  return true;
}

/// "Not in your plan" dialog whose main button opens Settings > Choose a plan.
void showUpgradePlanDialog(BuildContext context, {required String title, required String body}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(LucideIcons.messageSquareOff, color: _green),
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(T.t('Close'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _green),
          onPressed: () {
            Navigator.pop(ctx);
            _openPlans();
          },
          child: Text(T.t('See plans')),
        ),
      ],
    ),
  );
}

/// Settings card: current plan, price, renewal, included messages and quota used this month.
class PlanDetailsCard extends StatelessWidget {
  const PlanDetailsCard({super.key, required this.controller});

  final DashboardController controller;

  @override
  Widget build(BuildContext context) => Obx(() {
        final plan = controller.plan;
        // First start with no saved plan yet: a placeholder of the card, not a gap.
        if (plan.isEmpty) return const _PlanCardSkeleton();
        final status = '${plan['status']}';
        final features =
            Map<String, dynamic>.from(plan['features'] as Map? ?? {});
        final quota = (plan['quota'] as num?)?.toInt() ?? 0;
        final used = (plan['used'] as num?)?.toInt() ?? 0;
        final trialEnds =
            DateTime.tryParse('${plan['trialEndsAt']}')?.toLocal();
        final renews = DateTime.tryParse('${plan['renewsAt']}')?.toLocal();
        final price = (plan['price'] as num?)?.round() ?? 0;
        final yearly = plan['periodMonths'] == 12;
        final tier = {'starter': 'Starter', 'standard': 'Standard'}[plan['tier']] ??
            'Custom';
        // Expired with a tier = a paid plan that ran out (not the free trial).
        final hadPlan = plan['tier'] != null;

        final (Color tone, Color soft, IconData icon, String title, String pill) =
            switch (status) {
          'active' => (
              _green,
              const Color(0xffe8f5e9),
              LucideIcons.crown,
              '${T.t(tier)} ${T.t('Plan')}',
              T.t('Active'),
            ),
          'trial' => (
              const Color(0xffb45309),
              const Color(0xfffef3c7),
              LucideIcons.sparkles,
              T.t('Free trial: Starter plan'),
              T.t('Trial'),
            ),
          _ => (
              Colors.red.shade700,
              const Color(0xfffee2e2),
              LucideIcons.circleAlert,
              hadPlan ? '${T.t(tier)} ${T.t('Plan')}' : T.t('Free trial ended'),
              T.t('Expired'),
            ),
        };

        final daysLeft = trialEnds == null
            ? null
            : (trialEnds.difference(DateTime.now()).inHours / 24).ceil();
        final lines = <String>[
          if (status == 'active')
            '${plan['customers']} ${T.t('customers')}'
                '${renews != null ? ' · ${T.t('Renews on')} ${_date(renews)}' : ''}',
          if (status == 'trial') '100 ${T.t('customers')} · 100 ${T.t('messages / month')}',
          if (status == 'trial' && trialEnds != null)
            '${daysLeft! <= 1 ? T.t('Last day') : '$daysLeft ${T.t('days left')}'}'
                ' · ${T.t('Free till')} ${_date(trialEnds)}',
          if (status == 'expired' && hadPlan && renews != null)
            '${T.t('Plan ended on')} ${_date(renews)}. ${T.t('Renew to start WhatsApp messages again.')}'
          else if (status == 'expired')
            T.t('WhatsApp messages are paused. Choose a plan to start again.'),
        ];

        final ratio = quota == 0 ? 1.0 : (used / quota).clamp(0, 1).toDouble();
        final barColor = used >= quota
            ? Colors.red.shade600
            : ratio >= 0.8
                ? const Color(0xffd97706)
                : _green;

        final left = quota - used;
        final topup = (plan['topup'] as num?)?.toInt() ?? 0;
        // Full amount for the billing period: ₹199 / month, or ₹2,149 / year.
        final periodPrice = (plan['periodPrice'] as num?)?.round() ?? price * (yearly ? 12 : 1);
        final action = status == 'active'
            ? 'Change plan'
            : hadPlan
                ? 'Renew plan'
                : 'Choose a plan';

        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _line),
            boxShadow: const [BoxShadow(color: Color(0x0f000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: plan, status and (for a paid plan) its price.
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [soft, Colors.white],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: tone.withValues(alpha: 0.25)),
                      ),
                      child: Icon(icon, color: tone, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Flexible(
                              child: Text(title,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: _ink)),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(20)),
                              child: Text(pill,
                                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                            ),
                          ]),
                          if (status == 'active') ...[
                            const SizedBox(height: 6),
                            Text.rich(TextSpan(children: [
                              TextSpan(
                                  text: _inr(periodPrice),
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                              TextSpan(
                                  text: ' ${T.t(yearly ? '/ year' : '/ month')}',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _muted)),
                            ])),
                          ],
                          for (final l in lines)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(l,
                                  style: TextStyle(fontSize: 12.5, height: 1.3, color: status == 'expired' ? tone : _muted)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: _line),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(T.t('WhatsApp messages this month'),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
                        ),
                        Text('$used / $quota',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      color: barColor,
                      backgroundColor: const Color(0xffeef2f6),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      left > 0
                          ? '$left ${T.t('messages left')}${topup > 0 ? ' · ${T.t('includes')} $topup ${T.t('extra')}' : ''}'
                          : T.t('Limit reached. Upgrade your plan to send more.'),
                      style: TextStyle(fontSize: 12, color: left > 0 ? _muted : Colors.red.shade700),
                    ),
                    const SizedBox(height: 12),
                    // Every plan sends every kind of message; one line instead of a chip per kind.
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(LucideIcons.circleCheck, size: 16, color: features['daily'] == true ? _green : _muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(T.t('Send any message: daily, weekly, bi-weekly or monthly'),
                            style: const TextStyle(fontSize: 12.5, color: Color(0xff334155), height: 1.3)),
                      ),
                    ]),
                    const SizedBox(height: 14),
                    _PlanAction(
                      label: T.t(action),
                      // Choosing or renewing is the main thing to do; changing an active plan is not.
                      primary: status != 'active',
                      icon: status == 'active' ? LucideIcons.arrowUpRight : LucideIcons.creditCard,
                      onTap: _openPlans,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });

}

String _inr(num v) {
  final n = v.round();
  var s = n.abs().toString();
  if (s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    s = '${parts.join(',')},$last3';
  }
  return '${n < 0 ? '-' : ''}₹$s';
}

/// The card's action: solid green when it is what the user should do next (choose / renew),
/// a light green row with an arrow when it is optional (change an active plan).
class _PlanAction extends StatelessWidget {
  const _PlanAction({required this.label, required this.primary, required this.icon, required this.onTap});

  final String label;
  final bool primary;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? Colors.white : _green;
    return Material(
      color: primary ? _green : const Color(0xffeaf5ee),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: primary ? null : Border.all(color: const Color(0xffcfe8da)),
          ),
          child: Row(children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Icon(LucideIcons.chevronRight, size: 18, color: fg),
          ]),
        ),
      ),
    );
  }
}


/// Grey bars that gently pulse while plan details load; [lines] are bar widths as a
/// share of the space (0-1), so they fit any phone.
class PlanSkeleton extends StatefulWidget {
  const PlanSkeleton({super.key, required this.lines, this.height = 12});

  final List<double> lines;
  final double height;

  @override
  State<PlanSkeleton> createState() => _PlanSkeletonState();
}

class _PlanSkeletonState extends State<PlanSkeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: T.t('Loading'),
        child: FadeTransition(
          opacity: Tween(begin: 0.45, end: 1.0).animate(_pulse),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final w in widget.lines)
                FractionallySizedBox(
                  widthFactor: w,
                  child: Container(
                    height: widget.height,
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: _line,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}

class _PlanCardSkeleton extends StatelessWidget {
  const _PlanCardSkeleton();

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _line),
        ),
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(radius: 20, backgroundColor: Color(0xfff1f5f9)),
              SizedBox(width: 12),
              Expanded(child: PlanSkeleton(lines: [0.5, 0.8, 0.35, 0.95, 0.7])),
            ],
          ),
        ),
      );
}
