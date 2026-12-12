import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/customers/customer_search.dart';
import 'package:dairy/features/entries/widgets/milk_entry_dialog.dart';
import 'package:dairy/ui/paged_list_view.dart';

class DailyCollectionScreen extends StatefulWidget {
  const DailyCollectionScreen({
    super.key,
    required this.api,
    required this.controller,
  });

  final ApiService api;
  final DashboardController controller;

  @override
  State<DailyCollectionScreen> createState() => _DailyCollectionScreenState();
}

class _DailyCollectionScreenState extends State<DailyCollectionScreen> {
  final TextEditingController _searchController = TextEditingController();
  final RxString _searchQuery = ''.obs;

  @override
  void initState() {
    super.initState();
    // Default to 'all' so distributors see all customers
    widget.controller.setDailyFilter('all');
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatDateTitle(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final weekday = weekdays[date.weekday - 1];
    return '$weekday, ${date.day} ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return Obx(() {
      final completedCount = controller.todayEntriesDone.value;

      final allItems = controller.dailyCustomerItems;
      final filter = controller.dailyFilter.value;

      final filteredByTab = allItems.where((item) {
        final hasEntry = item['hasEntry'] == true || item['entry'] != null;
        if (filter == 'completed') return hasEntry;
        // 'all' includes all customers
        return true;
      }).toList();

      String normalizeDigits(String s) {
        const gujToEng = {
          '૦': '0',
          '૧': '1',
          '૨': '2',
          '૩': '3',
          '૪': '4',
          '૫': '5',
          '૬': '6',
          '૭': '7',
          '૮': '8',
          '૯': '9',
          '०': '0',
          '१': '1',
          '२': '2',
          '३': '3',
          '४': '4',
          '५': '5',
          '६': '6',
          '७': '7',
          '८': '8',
          '९': '9',
        };
        var res = s;
        gujToEng.forEach((guj, eng) {
          res = res.replaceAll(guj, eng);
        });
        return res;
      }

      final displayedItems = filteredByTab
          .where(
            (item) => matchesCustomerSearch(
              item['customer'] as Map? ?? {},
              _searchQuery.value,
            ),
          )
          .toList();

      displayedItems.sort((a, b) {
        final custA = a['customer'] as Map? ?? {};
        final custB = b['customer'] as Map? ?? {};
        final rawNumA = normalizeDigits(
          '${custA['uniqueNumber'] ?? custA['customerNumber'] ?? ''}'.trim(),
        );
        final rawNumB = normalizeDigits(
          '${custB['uniqueNumber'] ?? custB['customerNumber'] ?? ''}'.trim(),
        );
        final numA =
            int.tryParse(rawNumA.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        final numB =
            int.tryParse(rawNumB.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        if (numA != numB) return numA.compareTo(numB);
        return '${custA['name']}'.compareTo('${custB['name']}');
      });

      return Scaffold(
        backgroundColor: const Color(0xfff1f5f9),
        appBar: AppBar(
          elevation: 0,
          backgroundColor: const Color(0xff1b4d36),
          leading: IconButton(
            tooltip: T.t('Back'),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => closePage(),
          ),
          title: AppHeaderTitle(icon: LucideIcons.clipboardCheck, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                T.t('Collection Progress'),
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              Text(
                _formatDateTitle(controller.selectedDate.value),
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xffdcefe3),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          )),
        ),
        body: RefreshIndicator(
          onRefresh: controller.loadTodaySummary,
          child: PagedListView<Map<String, dynamic>>(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
            items: displayedItems,
            itemBuilder: _buildCustomerCard,
            header: [
              // Filter Chips: Strictly 2 tabs (All, Completed)
              Row(
                children: [
                  Expanded(
                    child: _buildFilterChip(
                      label: '${T.t("All")} (${allItems.length})',
                      selected: filter == 'all',
                      onSelected: () => controller.setDailyFilter('all'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildFilterChip(
                      label: '✓ ${T.t("Completed")} ($completedCount)',
                      selected: filter == 'completed',
                      onSelected: () => controller.setDailyFilter('completed'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Search Bar
              Container(
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xffe2e8f0)),
                ),
                child: TextField(textInputAction: TextInputAction.search, 
                  controller: _searchController,
                  onChanged: (val) => _searchQuery.value = val,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: T.t('Search (Name, Number)'),
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade400,
                    ),
                    prefixIcon: const Icon(
                      LucideIcons.search,
                      size: 16,
                      color: Color(0xff64748b),
                    ),
                    suffixIcon: _searchQuery.value.isNotEmpty
                        ? IconButton(
                          tooltip: T.t('Clear search'),
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              _searchQuery.value = '';
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Customer List
              if (controller.loading.value && allItems.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(color: Color(0xff2d7a55)),
                  ),
                )
              else if (displayedItems.isEmpty)
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xffe3ebe6)),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        filter == 'completed'
                            ? LucideIcons.inbox
                            : LucideIcons.users,
                        size: 40,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        filter == 'completed'
                            ? T.t('No entries recorded for this date')
                            : T.t('No customers found'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xff374151),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
    bool highlight = false,
  }) {
    final bgColor = selected
        ? (highlight ? const Color(0xfffef3c7) : const Color(0xffdcefe3))
        : Colors.white;
    final borderColor = selected
        ? (highlight ? const Color(0xfff59e0b) : const Color(0xff2d7a55))
        : const Color(0xffe3ebe6);
    final textColor = selected
        ? (highlight ? const Color(0xffb45309) : const Color(0xff2d7a55))
        : Colors.grey.shade700;

    return InkWell(
      onTap: onSelected,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: selected ? 1.5 : 1.0),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerCard(BuildContext context, Map<String, dynamic> item) {
    final customer = item['customer'] as Map? ?? {};
    final entry = item['entry'] as Map?;
    final hasEntry = item['hasEntry'] == true || entry != null;

    final customerId = '${customer['id'] ?? ''}';
    final name = '${customer['name'] ?? 'Customer'}'.trim();
    final number = '${customer['uniqueNumber'] ?? ''}';
    final defaultLiters =
        (customer['defaultLiters'] as num?)?.toDouble() ?? 1.0;
    final defaultPrice = (customer['defaultPrice'] as num?)?.toDouble() ?? 0.0;

    final recordedLiters =
        (entry?['liters'] as num?)?.toDouble() ?? defaultLiters;
    final recordedPrice = (entry?['price'] as num?)?.toDouble() ?? defaultPrice;
    final recordedTotal =
        (entry?['total'] as num?)?.toDouble() ??
        (recordedLiters * recordedPrice);

    final phone = '${customer['phoneNumber'] ?? ''}'.trim();

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showMilkEntryDialog(
        context,
        controller: widget.controller,
        customerId: customerId,
        name: name,
        number: number,
        defaultLiters: defaultLiters,
        defaultPrice: hasEntry ? recordedPrice : defaultPrice,
        existingEntry: hasEntry ? entry : null,
        phoneNumber: phone,
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasEntry ? const Color(0xffe3ebe6) : const Color(0xfffde68a),
            width: hasEntry ? 1 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.015),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // Unique customer number badge
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: hasEntry
                    ? const Color(0xfff0fdf4)
                    : const Color(0xfffffbeb),
                shape: BoxShape.circle,
                border: Border.all(
                  color: hasEntry
                      ? const Color(0xffbbf7d0)
                      : const Color(0xfffde68a),
                ),
              ),
              child: Text(
                number,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: hasEntry
                      ? const Color(0xff166534)
                      : const Color(0xff92400e),
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Name and stats
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xff1f2937),
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (hasEntry)
                    Row(
                      children: [
                        Text(
                          '${recordedLiters.toStringAsFixed(2)} L • ₹${recordedTotal.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff2d7a55),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xffdcfce7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            T.t('Recorded'),
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff16a34a),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      '${T.t("Expected")}: ${defaultLiters.toStringAsFixed(2)} L @ ₹${defaultPrice.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.amber.shade900,
                      ),
                    ),
                ],
              ),
            ),

            // Action Button
            if (!hasEntry)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff2d7a55),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 0,
                  ),
                  minimumSize: const Size(72, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () => showMilkEntryDialog(
                  context,
                  controller: widget.controller,
                  customerId: customerId,
                  name: name,
                  number: number,
                  defaultLiters: defaultLiters,
                  defaultPrice: defaultPrice,
                  existingEntry: null,
                  phoneNumber: phone,
                ),
                child: Text(
                  '+ ${T.t("Record")}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              IconButton(
                icon: const Icon(
                  LucideIcons.pencil,
                  size: 18,
                  color: Color(0xff2d7a55),
                ),
                tooltip: T.t('Edit / Re-enter'),
                onPressed: () => showMilkEntryDialog(
                  context,
                  controller: widget.controller,
                  customerId: customerId,
                  name: name,
                  number: number,
                  defaultLiters: defaultLiters,
                  defaultPrice: recordedPrice,
                  existingEntry: entry,
                  phoneNumber: phone,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
