import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../services/app_language.dart';
import '../views/plans_screen.dart';
import 'support_bottom_sheet.dart';

void _contactToUpgrade(BuildContext context) => SupportHelper.openWhatsApp(
      context: context,
      message: 'Hi, I want to upgrade my Dairy app plan.',
    );

/// Shows the upgrade dialog and returns true when the plan has no daily messages.
bool blockIfNoDailyPlan(BuildContext context) {
  if (!Get.isRegistered<DashboardController>() ||
      Get.find<DashboardController>().dailyMessagesAllowed) {
    return false;
  }
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(T.t('Daily messages not in your plan')),
      content: Text(T.t(
          'Your plan includes monthly bills only. Contact us to upgrade your plan for daily messages.')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(T.t('Close'))),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            _contactToUpgrade(context);
          },
          child: Text(T.t('Contact to upgrade')),
        ),
      ],
    ),
  );
  return true;
}

/// Settings card: current plan, included messages and quota used this month.
class PlanDetailsCard extends StatelessWidget {
  const PlanDetailsCard({super.key, required this.controller});

  final DashboardController controller;

  @override
  Widget build(BuildContext context) => Obx(() {
        final plan = controller.plan;
        if (plan.isEmpty) return const SizedBox.shrink();
        final status = '${plan['status']}';
        final features = Map<String, dynamic>.from(plan['features'] as Map? ?? {});
        final quota = (plan['quota'] as num?)?.toInt() ?? 0;
        final used = (plan['used'] as num?)?.toInt() ?? 0;
        final trialEnds = DateTime.tryParse('${plan['trialEndsAt']}')?.toLocal();
        final tier = {'starter': 'Starter', 'standard': 'Standard'}[plan['tier']] ?? 'Custom';
        final title = status == 'active'
            ? '${T.t(tier)} ${T.t('Plan')}: ${plan['customers']} ${T.t('customers')}'
            : status == 'trial'
                ? T.t('Free trial (all features)')
                : T.t('Free trial ended');
        final subtitle = status == 'trial' && trialEnds != null
            ? '${T.t('Free till')} ${trialEnds.day}/${trialEnds.month}/${trialEnds.year}'
            : status == 'expired'
                ? T.t('WhatsApp messages are paused. Contact us to choose a plan.')
                : null;
        const labels = {
          'monthly': 'Monthly bill',
          'biweekly': 'Bi-weekly bill',
          'weekly': 'Weekly bill',
          'daily': 'Daily message',
          'qr': 'QR on monthly statement',
        };

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Color(0xff1f2937))),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 12,
                          color: status == 'expired'
                              ? Colors.red.shade700
                              : const Color(0xff64748b))),
                ],
                const SizedBox(height: 12),
                Text(
                  '${T.t('WhatsApp messages this month')}: $used / $quota',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: quota == 0 ? 1 : (used / quota).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(6),
                  color: used >= quota
                      ? Colors.red.shade600
                      : const Color(0xff2d7a55),
                  backgroundColor: const Color(0xffe2e8f0),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: labels.entries.map((e) {
                    final on = features[e.key] == true;
                    return Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(on ? LucideIcons.check : LucideIcons.x,
                          size: 14,
                          color: on
                              ? const Color(0xff2d7a55)
                              : const Color(0xff94a3b8)),
                      label: Text(T.t(e.value),
                          style: TextStyle(
                              fontSize: 12,
                              color: on
                                  ? const Color(0xff1f2937)
                                  : const Color(0xff94a3b8))),
                      backgroundColor: on
                          ? const Color(0xffe8f5e9)
                          : const Color(0xfff1f5f9),
                      side: BorderSide.none,
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () =>
                        Get.to(() => PlansScreen(controller: controller)),
                    icon: const Icon(LucideIcons.creditCard, size: 18),
                    label: Text(T.t(status == 'active' ? 'Change plan' : 'Choose a plan')),
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff2d7a55)),
                  ),
                ),
              ],
            ),
          ),
        );
      });
}
