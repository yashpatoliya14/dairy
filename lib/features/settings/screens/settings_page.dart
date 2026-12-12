import 'package:flutter/foundation.dart'
    show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/app/nav_order.dart';
import 'package:dairy/features/app_update/app_update_provider.dart';
import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/services/whatsapp_app.dart';
import 'package:dairy/features/app_update/app_update_service.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/services/notification_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/plans/widgets/plan_widgets.dart';
import 'package:dairy/features/plans/screens/plans_screen.dart';
import 'package:dairy/features/settings/widgets/reminder_settings_sheet.dart';
import 'package:dairy/features/payments/widgets/payment_qr_tile.dart';
import 'package:dairy/features/settings/widgets/support_bottom_sheet.dart';

import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/app/home_shell.dart';
import 'package:dairy/core/utils/format.dart';
import 'package:dairy/features/settings/screens/default_milk_price_page.dart';
import 'package:dairy/ui/settings_tile.dart';
import 'package:dairy/features/settings/screens/profile_page.dart';
import 'package:dairy/features/settings/screens/change_password_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.api});
  final ApiService api;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late String language;
  String _reminderSubtitle = 'Daily at 02:00 PM & 10:00 PM';

  @override
  void initState() {
    super.initState();
    language = T.current;
    _refreshReminderSummary();
    if (ref.read(dashboardProvider.exists)) {
      ref.read(dashboardProvider.notifier).loadSettings().catchError((_) {});
    }
  }

  Future<void> _refreshReminderSummary() async {
    final slots = await NotificationService.instance.getSavedSlots();
    final active = slots.where((s) => s.isEnabled).toList();
    if (mounted) {
      setState(() {
        if (active.isEmpty) {
          _reminderSubtitle = T.t('Reminders Disabled');
        } else {
          final times = active.map((s) => s.formattedTime).join(', ');
          _reminderSubtitle =
              '${active.length} ${T.t("reminders active")} • $times';
        }
      });
    }
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showAppConfirm(
      context,
      title: T.t('Log out?'),
      message: T.t('Are you sure you want to log out?'),
      icon: LucideIcons.logOut,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Log out'),
    );
    if (shouldLogout != true) return;

    await widget.api.logout();
    await DashboardNotifier.clearCache();
    ref.invalidate(dashboardProvider);
    replaceAllPages(() => AuthPage(api: widget.api));
  }

  void _showNavOrderSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Consumer(builder: (context, ref, _) {
          final order = [...ref.watch(navOrderProvider)];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  T.t('Bottom bar order'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) {
                  order.insert(to, order.removeAt(from));
                  ref.read(navOrderProvider.notifier).set(order);
                },
                children: [
                  for (var i = 0; i < order.length; i++)
                    ListTile(
                      key: ValueKey(order[i]),
                      leading: Icon(
                        navTabIcons[order[i]],
                        color: const Color(0xff2d7a55),
                      ),
                      title: Text(T.t(navTabLabels[order[i]])),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_handle),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _checkForUpdates(BuildContext context) async {
    final updateService = ref.read(appUpdateServiceProvider);
    showSnack(
      T.t('App Updates'),
      T.t('Checking for latest version...'),
      duration: const Duration(seconds: 2),
      margin: const EdgeInsets.all(16),
    );
    // Web always loads the newest deployed build, so there is nothing to check.
    final info = kIsWeb
        ? null
        : await updateService.checkForUpdate(silent: false);
    if (kIsWeb || (info != null && !info.isUpdateAvailable)) {
      showSnack(
        T.t('Up to Date'),
        '${T.t("You are using the latest version")} (v${AppUpdateService.currentVersion})',
        backgroundColor: const Color(0xff1b4d36),
        textColor: Colors.white,
        margin: const EdgeInsets.all(16),
      );
    } else if (info != null) {
      updateService.navigateToUpdateScreen(info);
    } else {
      showSnack(
        T.t('App Updates'),
        T.t('Unable to reach update server. Please check internet.'),
        margin: const EdgeInsets.all(16),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: const Color(0xff1b4d36),
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.settings,
        child: Text(
          T.t('Settings'),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        // 1. Dairy Configuration
        SettingsSectionTitle(
          title: T.t('Dairy configuration'),
          icon: LucideIcons.milk,
        ),
        Consumer(builder: (context, ref, _) {
          final dash = ref.watch(dashboardProvider.select((s) => (
                liters: s.defaultLiters,
                price: s.defaultPrice,
                otherItems: s.otherItemsEnabled,
              )));
          final dashCtrl = ref.read(dashboardProvider.notifier);
          final currentLiters = dash.liters;
          final currentPrice = dash.price;
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xffe2e8f0)),
            ),
            color: Colors.white,
            child: Column(
              children: [
                SettingsListTile(
                  icon: LucideIcons.milk,
                  iconBg: const Color(0xffe8f5e9),
                  iconColor: const Color(0xff2d7a55),
                  title: T.t('Default milk & price'),
                  subtitle:
                      '${formatNumber(currentLiters)} L • ₹${formatNumber(currentPrice)} / L',
                  onTap: () async {
                    await openPage<bool>(
                      () => DefaultMilkPricePage(
                        api: widget.api,
                        defaultLiters: currentLiters,
                        defaultPrice: currentPrice,
                      ),
                    );
                    await dashCtrl.loadSettings();
                  },
                ),
                ...[
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    secondary: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xfffef3c7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.shoppingBag,
                        color: Color(0xffb45309),
                        size: 18,
                      ),
                    ),
                    title: Text(
                      T.t('Other items purchase'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xff1f2937),
                      ),
                    ),
                    activeThumbColor: const Color(0xff2d7a55),
                    value: dash.otherItems,
                    onChanged: (enabled) async {
                      final ok = await dashCtrl.setOtherItemsEnabled(enabled);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(T.t('Could not save setting.')),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 18),

        SettingsSectionTitle(
          title: T.t('Plan details'),
          icon: LucideIcons.creditCard,
        ),
        const PlanDetailsCard(),
        const SizedBox(height: 10),
        // Extra WhatsApp messages have their own page (they used to sit under the plans).
        Consumer(builder: (context, ref, _) {
          final plan = ref.watch(dashboardProvider.select((s) => s.plan));
          final quota = (plan['quota'] as num?)?.toInt();
          final used = (plan['used'] as num?)?.toInt() ?? 0;
          return Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xffe2e8f0)),
            ),
            color: Colors.white,
            child: SettingsListTile(
              icon: LucideIcons.messageSquarePlus,
              iconBg: const Color(0xffdcfce7),
              iconColor: const Color(0xff16a34a),
              title: T.t('Need more messages?'),
              subtitle: quota == null ? null : '${(quota - used).clamp(0, quota)} ${T.t('messages left')}',
              onTap: () => openPage(() => const PlansScreen.messages()),
            ),
          );
        }),
        const SizedBox(height: 18),

        SettingsSectionTitle(
          title: T.t('Payment QR'),
          icon: LucideIcons.qrCode,
        ),
        const PaymentQrTile(),
        const SizedBox(height: 18),

        // 2. Language & Localization
        SettingsSectionTitle(
          title: T.t('Language & localization'),
          icon: LucideIcons.languages,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xffe0f2fe),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        LucideIcons.globe,
                        color: Color(0xff0284c7),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      T.t('Language'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xff1f2937),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildLanguageChip(
                      code: 'en',
                      label: 'English',
                      subLabel: 'English',
                    ),
                    const SizedBox(width: 8),
                    _buildLanguageChip(
                      code: 'gu',
                      label: 'ગુજરાતી',
                      subLabel: 'Gujarati',
                    ),
                    const SizedBox(width: 8),
                    _buildLanguageChip(
                      code: 'hi',
                      label: 'हिन्दी',
                      subLabel: 'Hindi',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 3. Account & Security
        SettingsSectionTitle(
          title: T.t('Account & security'),
          icon: LucideIcons.shieldCheck,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              SettingsListTile(
                icon: LucideIcons.user,
                iconBg: const Color(0xffede9fe),
                iconColor: const Color(0xff7c3aed),
                title: T.t('View profile'),
                onTap: () => openPage(() => ProfilePage(api: widget.api)),
              ),
              const Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: Color(0xfff1f5f9),
              ),
              SettingsListTile(
                icon: LucideIcons.keyRound,
                iconBg: const Color(0xfffef3c7),
                iconColor: const Color(0xffd97706),
                title: T.t('Change password'),
                onTap: () =>
                    openPage(() => ChangePasswordPage(api: widget.api)),
              ),
              const Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: Color(0xfff1f5f9),
              ),
              SettingsListTile(
                icon: LucideIcons.messageCircle,
                iconBg: const Color(0xffdcfce7),
                iconColor: const Color(0xff16a34a),
                title: T.t('WhatsApp app'),
                subtitle: T.t(
                  'WhatsApp or WhatsApp Business, for Open in WhatsApp',
                ),
                onTap: () async {
                  final apps = await installedWhatsApps();
                  if (!context.mounted) return;
                  if (apps.length < 2) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          apps.isEmpty
                              ? T.t('WhatsApp is not installed on this phone.')
                              : '${T.t('Only this app is installed')}: ${whatsAppNames[apps.first]}',
                        ),
                      ),
                    );
                    return;
                  }
                  await chooseWhatsApp(context, apps);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 4. Help & Support
        SettingsSectionTitle(
          title: T.t('Help & support'),
          icon: LucideIcons.lifeBuoy,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              SettingsListTile(
                icon: LucideIcons.headphones,
                iconBg: const Color(0xffccfbf1),
                iconColor: const Color(0xff0f766e),
                title: T.t('Contact support'),
                onTap: () => SupportHelper.showSupportSheet(context),
              ),
              if (AppUpdateService.otaEnabled) ...[
                const Divider(
                  height: 1,
                  indent: 54,
                  endIndent: 14,
                  color: Color(0xfff1f5f9),
                ),
                SettingsListTile(
                  icon: LucideIcons.downloadCloud,
                  iconBg: const Color(0xffe0f2fe),
                  iconColor: const Color(0xff0284c7),
                  title: T.t('Check for updates'),
                  subtitle:
                      'v${AppUpdateService.currentVersion} • ${T.t("Tap to check")}',
                  onTap: () => _checkForUpdates(context),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Daily Reminder & AI Settings
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              SettingsListTile(
                icon: LucideIcons.bellRing,
                iconBg: const Color(0xffdcfce7),
                iconColor: const Color(0xff16a34a),
                title: T.t('Daily Reminders'),
                subtitle: _reminderSubtitle,
                onTap: () async {
                  await ReminderSettingsSheet.show(
                    context,
                    onSaved: _refreshReminderSummary,
                  );
                },
              ),
              const Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: Color(0xfff1f5f9),
              ),
              SettingsListTile(
                icon: LucideIcons.arrowUpDown,
                iconBg: const Color(0xffe0e7ff),
                iconColor: const Color(0xff4f46e5),
                title: T.t('Bottom bar order'),
                onTap: _showNavOrderSheet,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 5. Log Out Action
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xfffee2e2)),
          ),
          color: Colors.white,
          child: SettingsListTile(
            icon: LucideIcons.logOut,
            iconBg: const Color(0xfffee2e2),
            iconColor: const Color(0xffdc2626),
            title: T.t('Log out'),
            titleColor: const Color(0xffdc2626),
            onTap: _confirmLogout,
          ),
        ),
        const SizedBox(height: 28),

        // App Footer & Dynamic Version Info
        Center(
          child: InkWell(
            onLongPress: () {
              // Allows owner to preview and test the update screen lockout
              ref.read(appUpdateServiceProvider).navigateToUpdateScreen(
                AppVersionInfo(
                  latestVersion: '1.0.2',
                  buildNumber: 3,
                  minSupportedVersion: '1.0.2',
                  forceUpdate: true,
                  title: 'New Version Available! 🚀',
                  releaseNotes: '• Dynamic version tracking in Settings\n• Full-screen update lockout preview\n• Direct OTA update installation',
                  downloadUrl: '/app/download-latest',
                  apkSize: '59.7 MB',
                  publishedAt: DateTime.now().toIso8601String(),
                  isUpdateAvailable: true,
                  mustForceUpdate: true,
                ),
              );
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  Text(
                    'Dairy Desk • v${AppUpdateService.currentVersion} (Build ${AppUpdateService.currentBuildNumber})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Smart Dairy Management Solution',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildLanguageChip({
    required String code,
    required String label,
    required String subLabel,
  }) {
    final isSelected = language == code;
    return Expanded(
      child: InkWell(
        onTap: () async {
          setState(() => language = code);
          await ref.read(languageProvider.notifier).setLanguage(code);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xff1b4d36)
                : const Color(0xfff8fafc),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? const Color(0xff1b4d36)
                  : const Color(0xffe2e8f0),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: isSelected ? Colors.white : const Color(0xff1f2937),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subLabel,
                style: TextStyle(
                  fontSize: 10,
                  color: isSelected
                      ? const Color(0xffc2e7cf)
                      : Colors.grey.shade500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
