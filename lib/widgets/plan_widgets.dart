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

String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';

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
          if (status == 'active') ...[
            '₹$price ${T.t('/ month')}${yearly ? ' · ${T.t('billed yearly')}' : ''}'
                ' · ${plan['customers']} ${T.t('customers')}',
            if (renews != null) '${T.t('Renews on')} ${_date(renews)}',
          ],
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

        return Card(
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: _line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: soft,
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.white,
                      child: Icon(icon, color: tone, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: _ink)),
                          for (final l in lines)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(l,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: status == 'expired'
                                          ? tone
                                          : _muted)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: tone,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(pill,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.messageCircle,
                            size: 16, color: _muted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(T.t('WhatsApp messages this month'),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        Text('$used / $quota',
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _ink)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      color: barColor,
                      backgroundColor: _line,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      left > 0
                          ? '$left ${T.t('messages left')}'
                          : T.t('Limit reached. Upgrade your plan to send more.'),
                      style: TextStyle(
                          fontSize: 12,
                          color: left > 0 ? _muted : Colors.red.shade700),
                    ),
                    const SizedBox(height: 14),
                    Text(T.t('Messages in your plan'),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      // Included first, so what the user has is read first.
                      children: [true, false]
                          .expand((wanted) => _labels.entries
                              .where((e) => (features[e.key] == true) == wanted)
                              .map((e) => _FeatureChip(T.t(e.value), on: wanted)))
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openPlans,
                        icon: Icon(
                            status == 'active'
                                ? LucideIcons.arrowUpDown
                                : LucideIcons.creditCard,
                            size: 18),
                        label: Text(T.t(status == 'active'
                            ? 'Change plan'
                            : hadPlan
                                ? 'Renew plan'
                                : 'Choose a plan')),
                        style: FilledButton.styleFrom(
                          backgroundColor: _green,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });

  static const _labels = {
    'monthly': 'Monthly bill',
    'biweekly': 'Bi-weekly bill',
    'weekly': 'Weekly bill',
    'daily': 'Daily message',
    'qr': 'QR on monthly statement',
  };
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip(this.label, {required this.on});

  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on ? const Color(0xffe8f5e9) : const Color(0xfff8fafc),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: on ? const Color(0xffbbdfc8) : const Color(0xffe2e8f0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(on ? LucideIcons.check : LucideIcons.x,
                size: 14, color: on ? _green : const Color(0xff94a3b8)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      color: on ? _ink : const Color(0xff94a3b8),
                      decoration: on ? null : TextDecoration.lineThrough)),
            ),
          ],
        ),
      );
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
