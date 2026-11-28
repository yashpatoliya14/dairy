import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../services/api_service.dart';
import '../services/app_language.dart';
import 'daily_collection_screen.dart';
import 'dairy_milk_loader.dart';
import 'support_bottom_sheet.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.api,
    required this.controller,
    required this.onNavigateTab,
    required this.onOpenAddCustomer,
    required this.onOpenBulkAdd,
  });

  final ApiService api;
  final DashboardController controller;
  final void Function(int tabIndex) onNavigateTab;
  final VoidCallback onOpenAddCustomer;
  final VoidCallback onOpenBulkAdd;

  String _formatDateTitle(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final weekday = weekdays[date.weekday - 1];
    return '$weekday, ${date.day} ${months[date.month - 1]} ${date.year}';
  }

  /// Calendar dialog styled in the app's green palette.
  Future<DateTime?> _pickDate(BuildContext context) {
    const brand = Color(0xff2d7a55);
    const brandDark = Color(0xff1b4d36);
    final base = Theme.of(context);
    return showDatePicker(
      context: context,
      initialDate: controller.selectedDate.value,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      helpText: T.t('Select date'),
      cancelText: T.t('Cancel'),
      confirmText: T.t('Select'),
      builder: (context, child) => Theme(
        data: base.copyWith(
          colorScheme: base.colorScheme.copyWith(
            primary: brand,
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: const Color(0xff1f2937),
          ),
          datePickerTheme: DatePickerThemeData(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            headerBackgroundColor: brandDark,
            headerForegroundColor: Colors.white,
            headerHelpStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: .4,
            ),
            headerHeadlineStyle: GoogleFonts.spaceGrotesk(
              fontSize: 28,
              fontWeight: FontWeight.w700,
            ),
            weekdayStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.grey.shade500,
            ),
            dayStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            dayShape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            todayBorder: const BorderSide(color: brand, width: 1.5),
            todayForegroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected) ? Colors.white : brand,
            ),
            yearShape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            dividerColor: const Color(0xffe2e8f0),
            cancelButtonStyle: TextButton.styleFrom(
              foregroundColor: Colors.grey.shade700,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
            confirmButtonStyle: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: brand,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        child: child!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final totalCustomers = controller.todayTotalCustomers.value > 0
          ? controller.todayTotalCustomers.value
          : controller.customers.length;
      final completedCount = controller.todayEntriesDone.value;
      final missingCount = controller.todayMissingCount.value;
      final totalLiters = controller.todayLiters.value;
      final totalAmount = controller.todayTotalAmount.value;
      final completionPct = totalCustomers > 0
          ? (completedCount / totalCustomers).clamp(0.0, 1.0)
          : 0.0;

      return Scaffold(
        backgroundColor: const Color(0xfff1f5f9),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          elevation: 0,
          backgroundColor: const Color(0xff1b4d36),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  LucideIcons.milk,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      controller.dairyName.value.isEmpty
                          ? T.t('Dairy Desk')
                          : controller.dairyName.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.3,
                        color: Colors.white,
                      ),
                    ),
                    if (controller.ownerName.value.isNotEmpty)
                      Text(
                        '${T.t("Welcome back")}, ${controller.ownerName.value}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xffdcefe3),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        body: RefreshIndicator(
          onRefresh: controller.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              // Date Navigator Bar
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xffe2e8f0)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(LucideIcons.chevronLeft, size: 18),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      onPressed: controller.previousDay,
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () async {
                          final picked = await _pickDate(context);
                          if (picked != null) {
                            await controller.setSelectedDate(picked);
                          }
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              LucideIcons.calendar,
                              size: 14,
                              color: Color(0xff2d7a55),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _formatDateTitle(controller.selectedDate.value),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: Color(0xff1b4d36),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (controller.isSelectedDateToday)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xffdcefe3),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          T.t('Today'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff2d7a55),
                          ),
                        ),
                      )
                    else
                      IconButton(
                        icon: const Icon(LucideIcons.calendarCheck, size: 18, color: Color(0xff2d7a55)),
                        tooltip: T.t('Today'),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        onPressed: controller.goToToday,
                      ),
                    IconButton(
                      icon: const Icon(LucideIcons.chevronRight, size: 20),
                      visualDensity: VisualDensity.compact,
                      onPressed: controller.nextDay,
                    ),
                  ],
                ),
              ),
              // Thin progress line while another day's figures load
              SizedBox(
                height: 3,
                child: controller.dateLoading.value
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: const LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: Color(0xffdcefe3),
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xff2d7a55)),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 13),

              // Figures fade and show a spinner so old numbers aren't mistaken for the new day
              Stack(
                alignment: Alignment.center,
                children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: controller.dateLoading.value ? 0.35 : 1,
                child: Column(
                  children: [
              // KPI Cards Grid (2x2)
              Row(
                children: [
                  // Milk Collected
                  Expanded(
                    child: _buildMetricCard(
                      icon: LucideIcons.milk,
                      iconBg: const Color(0xffdcefe3),
                      iconColor: const Color(0xff2d7a55),
                      title: T.t('Total Milk'),
                      value: '${totalLiters.toStringAsFixed(2)} L',
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Total Revenue
                  Expanded(
                    child: _buildMetricCard(
                      icon: LucideIcons.indianRupee,
                      iconBg: const Color(0xfffef3c7),
                      iconColor: const Color(0xffb45309),
                      title: T.t('Total Amount'),
                      value: '₹ ${totalAmount.toStringAsFixed(0)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  // Collection Progress
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Get.to(
                        () => DailyCollectionScreen(
                          api: api,
                          controller: controller,
                        ),
                      ),
                      child: _buildMetricCard(
                        icon: LucideIcons.clipboardCheck,
                        iconBg: const Color(0xffe0f2fe),
                        iconColor: const Color(0xff0369a1),
                        title: T.t('Collection Progress'),
                        value: '$completedCount / $totalCustomers',
                        showTapArrow: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // WhatsApp Broadcast Status
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => onNavigateTab(2), // Jump to messages
                      child: _buildMetricCard(
                        icon: LucideIcons.messageCircle,
                        iconBg: controller.todayFailedCount.value > 0 &&
                                (controller.todaySentCount.value + controller.todayOpenedCount.value == 0)
                            ? const Color(0xfffee2e2)
                            : const Color(0xffdcfce7),
                        iconColor: controller.todayFailedCount.value > 0 &&
                                (controller.todaySentCount.value + controller.todayOpenedCount.value == 0)
                            ? const Color(0xffdc2626)
                            : const Color(0xff16a34a),
                        title: T.t('Messages'),
                        value: '${controller.todaySentCount.value + controller.todayOpenedCount.value} ${T.t("Notified")}',
                        showTapArrow: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Progress Bar Card (Clickable to Collection Page)
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Get.to(
                  () => DailyCollectionScreen(
                    api: api,
                    controller: controller,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xffe3ebe6)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          T.t('Collection Progress'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff1f2937),
                          ),
                        ),
                        Text(
                          '${(completionPct * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xff2d7a55),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: completionPct,
                        minHeight: 8,
                        backgroundColor: const Color(0xffe5e7eb),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xff2d7a55)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _buildStatusBadge(
                          label: '$completedCount ${T.t("Recorded")}',
                          color: const Color(0xff15803d),
                          bg: const Color(0xffdcfce7),
                        ),
                        const SizedBox(width: 8),
                        _buildStatusBadge(
                          label: '$missingCount ${T.t("Missing")}',
                          color: const Color(0xffb45309),
                          bg: const Color(0xfffef3c7),
                        ),
                        const Spacer(),
                        Text(
                          '$totalCustomers ${T.t("Customers")}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),
                  ],
                ),
              ),
                  if (controller.dateLoading.value)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DairyMilkLoader.mini(color: const Color(0xff2d7a55), size: 18),
                          const SizedBox(width: 10),
                          Text(
                            _formatDateTitle(controller.selectedDate.value),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff1b4d36),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),

              // Quick Actions Bar (Exactly 4 actions)
              Text(
                T.t('Quick Actions'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xff1f2937),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildActionTile(
                      icon: LucideIcons.images,
                      label: T.t('Bulk Add'),
                      color: const Color(0xff2d7a55),
                      onTap: onOpenBulkAdd,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildActionTile(
                      icon: LucideIcons.send,
                      label: T.t('Broadcast Messages'),
                      color: const Color(0xff25D366),
                      onTap: () => onNavigateTab(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildActionTile(
                      icon: LucideIcons.users,
                      label: T.t('Customer Directory'),
                      color: const Color(0xff0284c7),
                      onTap: () => onNavigateTab(1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildActionTile(
                      icon: LucideIcons.headphones,
                      label: T.t('Support'),
                      color: const Color(0xff059669),
                      onTap: () => SupportHelper.showSupportSheet(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildMetricCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String value,
    bool showTapArrow = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe3ebe6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              if (showTapArrow)
                Icon(
                  LucideIcons.arrowUpRight,
                  size: 16,
                  color: Colors.grey.shade400,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.spaceGrotesk(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: const Color(0xff111827),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge({
    required String label,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 84,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xffe3ebe6)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff374151),
                    height: 1.15,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
