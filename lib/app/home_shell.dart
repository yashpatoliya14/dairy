import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/app/app_controller.dart';
import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/customers/customer_search.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/core/services/notification_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/app_update/screens/app_update_screen.dart';
import 'package:dairy/features/customers/screens/bulk_add_customers_screen.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/features/dashboard/screens/dashboard_screen.dart';
import 'package:dairy/ui/paged_list_view.dart';
import 'package:dairy/features/voice_entry/voice_entry_sheet.dart';
import 'package:dairy/features/messages/screens/whatsapp_messaging_screen.dart';

import 'package:dairy/features/customers/widgets/customer_tile.dart';
import 'package:dairy/ui/states.dart';
import 'package:dairy/features/settings/screens/settings_page.dart';
import 'package:dairy/features/customers/screens/customer_form_page.dart';
import 'package:dairy/ui/layout.dart';

// Bottom bar tabs indexed by page id; AppController.navOrder holds the user's order.
const navTabIcons = [
  LucideIcons.layoutDashboard,
  LucideIcons.users,
  LucideIcons.messageCircle,
  LucideIcons.settings,
];
const navTabLabels = ['Home', 'Customers', 'Messages', 'Settings'];

/// Round mic in the middle of the bottom bar: opens voice milk entry.
class _VoiceNavButton extends StatelessWidget {
  const _VoiceNavButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        button: true,
        label: T.t('Voice entry'),
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          elevation: 3,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const SizedBox(
              width: 52,
              height: 52,
              child: Icon(
                LucideIcons.mic,
                color: AppColors.brandDark,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, required this.api});
  final ApiService api;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  // Page id of the open tab; null opens the first tab of the user's bottom bar order.
  int? _currentTab;

  /// Back in the app after a while: reload the visible tab (the dashboard itself reloads in AppController).
  void _onAppResumed() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final order = Get.isRegistered<AppController>()
        ? Get.find<AppController>().navOrder.toList()
        : const [0, 1, 2, 3];
    switch (_currentTab ?? order.first) {
      case 1:
        controller.loadCustomers();
      case 2:
        _messagesKey.currentState
            ?.reload(); // quiet: the list stays while it reloads
      case 3:
        controller.loadSettings();
    }
  }

  @override
  void dispose() {
    ResumeRefresh.ticks.removeListener(_onAppResumed);
    ApiService.dataChanged.removeListener(_onDataChanged);
    _dataChangedDebounce?.cancel();
    super.dispose();
  }

  Timer? _dataChangedDebounce;

  /// Something was added, edited, deleted or paid: reload every panel quietly (several saves in a row reload once).
  void _onDataChanged() {
    _dataChangedDebounce?.cancel();
    _dataChangedDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final path = ApiService.lastChangedPath;
      controller.loadCustomers();
      controller.loadTodaySummary();
      if (path.startsWith('/settings') || path.startsWith('/api/')) {
        controller.loadSettings();
      }
      _messagesKey.currentState?.reload();
    });
  }

  late final DashboardController controller;
  final GlobalKey<WhatsAppMessagingScreenState> _messagesKey =
      GlobalKey<WhatsAppMessagingScreenState>();

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(widget.api));
    ResumeRefresh.ticks.addListener(_onAppResumed);
    ApiService.dataChanged.addListener(_onDataChanged);

    if (Get.isRegistered<AppController>()) {
      final appCtrl = Get.find<AppController>();
      final latest = appCtrl.updateService.latestInfo.value;
      if (appCtrl.updateService.hasUpdate.value && latest != null) {
        appCtrl.updateService.navigateToUpdateScreen(latest);
        return;
      }
    }

    NotificationService.instance.initialize(
      onNotificationTap: (payload) {
        if (!mounted) return;
        if (payload == 'whatsapp_messages') {
          setState(() => _currentTab = 2);
          _messagesKey.currentState?.reload();
        } else if (payload == 'check_ledger') {
          setState(() => _currentTab = 0);
        } else if (payload == 'morning_delivery' ||
            payload == 'evening_delivery') {
          setState(() => _currentTab = 1);
        }
      },
    );
  }

  Future<void> _openAddCustomer(
    BuildContext context,
    DashboardController controller,
  ) async {
    // Fire background settings load without blocking UI navigation
    controller.loadSettings().catchError((_) {});
    final added = await openPage<bool>(
      () => CreateCustomerPage(
        api: widget.api,
        defaultLiters: controller.defaultLiters.value,
        defaultPrice: controller.defaultPrice.value,
      ),
    );
    if (added == true) {
      await controller.loadCustomers();
      await controller.loadTodaySummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (Get.isRegistered<AppController>()) {
        final appCtrl = Get.find<AppController>();
        final updateInfo = appCtrl.updateService.latestInfo.value;
        if (appCtrl.updateService.hasUpdate.value && updateInfo != null) {
          return AppUpdateScreen(
            info: updateInfo,
            updateService: appCtrl.updateService,
          );
        }
      }
      final List<int> order = Get.isRegistered<AppController>()
          ? Get.find<AppController>().navOrder.toList()
          : const [0, 1, 2, 3];
      final currentTab = _currentTab ?? order.first;
      // Bottom bar slots: the tabs with the voice entry mic (null) in the middle.
      final List<int?> slots = [...order.take(2), null, ...order.skip(2)];
      // Back on any main tab asks before leaving the app. Sheets, dialogs and inner screens are
      // routes above this one, so Back closes them first as usual.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final exit = await showAppConfirm(
            context,
            title: T.t('Exit Dairy Desk?'),
            message: T.t(
              'Your entries are saved. You can open the app again any time.',
            ),
            icon: LucideIcons.logOut,
            cancelLabel: T.t('Stay'),
            confirmLabel: T.t('Exit'),
          );
          if (exit) await SystemNavigator.pop();
        },
        child: Scaffold(
          body: IndexedStack(
            index: currentTab,
            children: [
              DashboardScreen(
                api: widget.api,
                controller: controller,
                onNavigateTab: (tabIndex) {
                  if (tabIndex == 2) {
                    _messagesKey.currentState?.reload();
                  }
                  setState(() => _currentTab = tabIndex);
                },
                onOpenAddCustomer: () => _openAddCustomer(context, controller),
                onOpenBulkAdd: () => openPage(
                  () => BulkAddCustomersScreen(
                    api: widget.api,
                    initialDefaultLiters: controller.defaultLiters.value,
                    initialDefaultPrice: controller.defaultPrice.value,
                    existingCustomers: controller.customers.toList(),
                    onSuccess: () async {
                      await controller.loadCustomers();
                      await controller.loadTodaySummary();
                    },
                  ),
                ),
              ),
              _buildCustomersView(context, controller),
              WhatsAppMessagingScreen(key: _messagesKey, api: widget.api),
              SettingsPage(
                api: widget.api,
                defaultLiters: controller.defaultLiters.value,
                defaultPrice: controller.defaultPrice.value,
              ),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: Color(0xff1b4d36),
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 10,
                  offset: Offset(0, -3),
                ),
              ],
            ),
            child: NavigationBar(
              backgroundColor: const Color(0xff1b4d36),
              selectedIndex: slots.indexOf(currentTab),
              onDestinationSelected: (index) {
                final page = slots[index];
                if (page == null) return; // the mic handles its own tap
                if (page == 2) {
                  _messagesKey.currentState?.reload();
                } else if (page == 0) {
                  controller.loadTodaySummary(); // pick up messages sent from other tabs
                }
                setState(() => _currentTab = page);
              },
              destinations: [
                for (final page in slots)
                  if (page == null)
                    _VoiceNavButton(
                      onTap: () => showVoiceEntrySheet(context, controller),
                    )
                  else
                    NavigationDestination(
                      icon: Icon(navTabIcons[page]),
                      label: T.t(navTabLabels[page]),
                    ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildCustomersView(
    BuildContext context,
    DashboardController controller,
  ) {
    return Obx(() {
      final query = controller.searchQuery.value;
      final visible = controller.customers
          .where((customer) => matchesCustomerSearch(customer, query))
          .toList();

      visible.sort((a, b) {
        final rawNumA =
            '${a['uniqueNumber'] ?? a['customerNumber'] ?? a['number'] ?? ''}'
                .trim();
        final rawNumB =
            '${b['uniqueNumber'] ?? b['customerNumber'] ?? b['number'] ?? ''}'
                .trim();
        final numA =
            int.tryParse(rawNumA.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        final numB =
            int.tryParse(rawNumB.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        if (numA != numB) return numA.compareTo(numB);
        return '${a['name']}'.compareTo('${b['name']}');
      });

      return Scaffold(
        backgroundColor: const Color(0xfff1f5f9),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: const Color(0xff1b4d36),
          title: AppHeaderTitle(
            icon: LucideIcons.users,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.dairyName.value.isEmpty
                      ? T.t('Dairy Desk')
                      : controller.dairyName.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.2,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          // In the header, not floating over the list, and never disabled by a background refresh.
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: () => _openAddCustomer(context, controller),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xff1b4d36),
                  minimumSize: const Size(48, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(LucideIcons.userPlus, size: 18),
                // Small phones: the short label keeps the screen title readable.
                label: Text(
                  T.t(
                    MediaQuery.sizeOf(context).width < 360
                        ? 'Add'
                        : 'Add customer',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: controller.load,
          child: PagedListView<Map<String, dynamic>>(
            items: visible,
            itemBuilder: (context, customer) => CustomerTile(
              customer: customer,
              api: widget.api,
              onChanged: () async {
                await controller.loadCustomers();
                await controller.loadTodaySummary();
              },
            ),
            padding: EdgeInsets.fromLTRB(
              pagePadding(context).horizontal / 2,
              10,
              pagePadding(context).horizontal / 2,
              100,
            ),
            header: [
              Container(
                height: 44,
                margin: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  textInputAction: TextInputAction.search,
                  onChanged: controller.setSearch,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 0,
                    ),
                    hintText: T.t('Search by name or customer number'),
                    hintStyle: const TextStyle(fontSize: 13),
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: controller.searchQuery.value.isNotEmpty
                        ? IconButton(
                            tooltip: T.t('Clear search'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: const Icon(LucideIcons.x, size: 14),
                            onPressed: () => controller.setSearch(''),
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xff2d7a55)),
                    ),
                    fillColor: Colors.white,
                    filled: true,
                  ),
                ),
              ),
              // shortcut: Bulk Add banner moved to Dashboard Quick Actions
              if (controller.loading.value && controller.customers.isEmpty)
                Center(
                  child: Padding(
                    padding: EdgeInsets.all(30),
                    child: DairyMilkLoader(
                      size: 48,
                      message: 'Loading customers...',
                    ),
                  ),
                )
              else if (controller.error.isNotEmpty &&
                  controller.customers.isEmpty)
                ErrorState(
                  message: controller.error.value,
                  onRetry: controller.load,
                )
              else if (visible.isEmpty)
                EmptyState(hasSearch: query.isNotEmpty),
            ],
          ),
        ),
      );
    });
  }
}
