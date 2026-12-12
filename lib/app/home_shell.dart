import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:dairy/app/nav_order.dart';
import 'package:dairy/features/app_update/app_update_provider.dart';
import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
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

// Bottom bar tabs indexed by page id; navOrderProvider holds the user's order.
const navTabIcons = [
  LucideIcons.layoutDashboard,
  LucideIcons.users,
  LucideIcons.messageCircle,
  LucideIcons.settings,
];
const navTabLabels = ['Home', 'Customers', 'Messages', 'Settings'];

/// Bottom bar label size: 12, or smaller when a label would not fit its slot on one line (long
/// Gujarati or Hindi words, a narrow phone, or a large phone font). The bar never wraps or clips.
double navLabelSize(BuildContext context, List<String> labels, int slots) {
  const base = 12.0;
  final slot = MediaQuery.sizeOf(context).width / slots - 8; // a little side room per slot
  // The bar shows labels at most 1.3x, whatever the phone's font size.
  final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
  var size = base;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: const TextStyle(fontSize: base, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (painter.width > slot) size = math.min(size, base * slot / painter.width);
    painter.dispose();
  }
  return size.clamp(9.0, base);
}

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

class Dashboard extends ConsumerStatefulWidget {
  const Dashboard({super.key, required this.api});
  final ApiService api;

  @override
  ConsumerState<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<Dashboard> {
  // Page id of the open tab; null opens the first tab of the user's bottom bar order.
  int? _currentTab;

  /// Back in the app after a while: reload the visible tab (the dashboard itself reloads in AppSession).
  void _onAppResumed() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final order = ref.read(navOrderProvider);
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

  DashboardNotifier get controller => ref.read(dashboardProvider.notifier);
  final GlobalKey<WhatsAppMessagingScreenState> _messagesKey =
      GlobalKey<WhatsAppMessagingScreenState>();

  // Tabs are built the first time they are opened, then kept (the IndexedStack keeps their state).
  final _opened = <int>{};
  // The same tab widgets on every rebuild, so switching tabs does not rebuild the other tabs.
  // A language change drops them, so every tab is built again in the new language.
  final _tabs = List<Widget?>.filled(navTabLabels.length, null);
  String? _tabsLanguage;

  Widget _tab(int page) => _tabs[page] ??= switch (page) {
        0 => DashboardScreen(
            api: widget.api,
            onNavigateTab: (tabIndex) {
              if (tabIndex == 2) {
                _messagesKey.currentState?.reload();
              }
              setState(() => _currentTab = tabIndex);
            },
            onOpenAddCustomer: () => _openAddCustomer(context),
            onOpenBulkAdd: () => openPage(
              () => BulkAddCustomersScreen(
                api: widget.api,
                initialDefaultLiters: ref.read(dashboardProvider).defaultLiters,
                initialDefaultPrice: ref.read(dashboardProvider).defaultPrice,
                existingCustomers: ref.read(dashboardProvider).customers,
                onSuccess: () async {
                  await controller.loadCustomers();
                  await controller.loadTodaySummary();
                },
              ),
            ),
          ),
        1 => _CustomersTab(
            api: widget.api,
            onAddCustomer: () => _openAddCustomer(context),
          ),
        2 => WhatsAppMessagingScreen(key: _messagesKey, api: widget.api),
        _ => SettingsPage(api: widget.api),
      };

  @override
  void initState() {
    super.initState();
    unawaited(controller.start());
    ResumeRefresh.ticks.addListener(_onAppResumed);
    ApiService.dataChanged.addListener(_onDataChanged);

    final updateService = ref.read(appUpdateServiceProvider);
    final latest = updateService.latestInfo.value;
    if (updateService.hasUpdate.value && latest != null) {
      updateService.navigateToUpdateScreen(latest);
      return;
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

  Future<void> _openAddCustomer(BuildContext context) async {
    // Fire background settings load without blocking UI navigation
    controller.loadSettings().catchError((_) {});
    final added = await openPage<bool>(
      () => CreateCustomerPage(
        api: widget.api,
        defaultLiters: ref.read(dashboardProvider).defaultLiters,
        defaultPrice: ref.read(dashboardProvider).defaultPrice,
      ),
    );
    if (added == true) {
      await controller.loadCustomers();
      await controller.loadTodaySummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(navOrderProvider);
    final updateService = ref.watch(appUpdateServiceProvider);
    final language = ref.watch(languageProvider);
    if (language != _tabsLanguage) {
      _tabsLanguage = language;
      _tabs.fillRange(0, _tabs.length, null);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([updateService.latestInfo, updateService.hasUpdate]),
      builder: (context, _) {
      final updateInfo = updateService.latestInfo.value;
      if (updateService.hasUpdate.value && updateInfo != null) {
        return AppUpdateScreen(
          info: updateInfo,
          updateService: updateService,
        );
      }
      final currentTab = _currentTab ?? order.first;
      _opened.add(currentTab);
      // Bottom bar slots: the tabs with the voice entry mic (null) in the middle.
      final List<int?> slots = [...order.take(2), null, ...order.skip(2)];
      // Back on Home asks before leaving the app (another tab goes Home first). Sheets, dialogs and inner screens are
      // routes above this one, so Back closes them first as usual.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          // Back on another tab goes Home first; only Back on Home asks to leave.
          if (currentTab != 0) {
            setState(() => _currentTab = 0);
            return;
          }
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
              for (var page = 0; page < navTabLabels.length; page++)
                _opened.contains(page) ? _tab(page) : const SizedBox.shrink(),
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
            child: Builder(builder: (context) {
              final theme = NavigationBarTheme.of(context);
              final labelSize = navLabelSize(
                context,
                [for (final page in order) T.t(navTabLabels[page])],
                slots.length,
              );
              return NavigationBarTheme(
                data: theme.copyWith(
                  labelTextStyle: WidgetStateProperty.resolveWith(
                    (states) => (theme.labelTextStyle?.resolve(states) ?? const TextStyle())
                        .copyWith(fontSize: labelSize),
                  ),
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
                      onTap: () => showVoiceEntrySheet(context),
                    )
                  else
                    NavigationDestination(
                      icon: Icon(navTabIcons[page]),
                      label: T.t(navTabLabels[page]),
                    ),
              ],
                ),
              );
            }),
          ),
        ),
      );
    });
  }
}

/// Customers tab. The search text lives here, so typing rebuilds only this tab.
class _CustomersTab extends ConsumerStatefulWidget {
  const _CustomersTab({required this.api, required this.onAddCustomer});

  final ApiService api;
  final VoidCallback onAddCustomer;

  @override
  ConsumerState<_CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends ConsumerState<_CustomersTab> {
  final _search = TextEditingController();
  String _query = '';

  // Customers sorted by number, worked out again only when the list itself changes (not per letter typed).
  List<Map<String, dynamic>>? _sortedFrom;
  List<Map<String, dynamic>> _sorted = const [];

  List<Map<String, dynamic>> _sortedCustomers(List<Map<String, dynamic>> customers) {
    if (!identical(customers, _sortedFrom)) {
      _sortedFrom = customers;
      _sorted = sortCustomersByNumber(customers);
    }
    return _sorted;
  }

  DashboardNotifier get controller => ref.read(dashboardProvider.notifier);

  void _setQuery(String value) =>
      setState(() => _query = value.trim().toLowerCase());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dash = ref.watch(dashboardProvider.select((s) => (
          customers: s.customers,
          loading: s.loading,
          error: s.error,
        )));
    final query = _query;
    final matches = customerSearch(query);
    final visible = query.isEmpty
        ? _sortedCustomers(dash.customers)
        : _sortedCustomers(dash.customers).where(matches).toList();

    return Scaffold(
      backgroundColor: const Color(0xfff1f5f9),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: const Color(0xff1b4d36),
        title: AppHeaderTitle(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                T.t('Customers'),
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
          // Icon only, so the dairy name keeps the header; its name is the tooltip and screen reader label.
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filled(
              onPressed: widget.onAddCustomer,
              tooltip: T.t('Add customer'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xff1b4d36),
                fixedSize: const Size(42, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(LucideIcons.userPlus, size: 20),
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
                controller: _search,
                onChanged: _setQuery,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 0,
                  ),
                  hintText: T.t('Search by name or customer number'),
                  hintStyle: const TextStyle(fontSize: 13),
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: T.t('Clear search'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: const Icon(LucideIcons.x, size: 14),
                          onPressed: () {
                            _search.clear();
                            _setQuery('');
                          },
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
            if (dash.loading && dash.customers.isEmpty)
              Center(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: DairyMilkLoader(
                    size: 48,
                    message: 'Loading customers...',
                  ),
                ),
              )
            else if (dash.error.isNotEmpty && dash.customers.isEmpty)
              ErrorState(
                message: dash.error,
                onRetry: controller.load,
              )
            else if (visible.isEmpty)
              EmptyState(hasSearch: query.isNotEmpty),
          ],
        ),
      ),
    );
  }
}
