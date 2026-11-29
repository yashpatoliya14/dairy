import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'app_date_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../controllers/monthly_entries_controller.dart';
import '../services/api_service.dart';
import '../services/app_language.dart';
import '../services/milk_card_pdf.dart';
import '../services/milk_card_share.dart';
import 'balance_overview_card.dart';
import 'dairy_milk_loader.dart';
import 'milk_entry_dialog.dart';
import 'other_items_section.dart';
import 'payment_entry_sheet.dart';
import 'send_whatsapp_bill_sheet.dart';

/// Full-screen monthly milk entry table for a single customer.
class MonthlyEntriesScreen extends StatefulWidget {
  const MonthlyEntriesScreen({
    super.key,
    required this.api,
    required this.customer,
  });

  final ApiService api;
  final Map<String, dynamic> customer;

  @override
  State<MonthlyEntriesScreen> createState() => _MonthlyEntriesScreenState();
}

class _MonthlyEntriesScreenState extends State<MonthlyEntriesScreen> {
  late final MonthlyEntriesController controller;

  @override
  void initState() {
    super.initState();
    final tagId = widget.customer['id'] ?? widget.customer['cid'] ?? '';
    controller = Get.put(
      MonthlyEntriesController(widget.api),
      tag: 'monthly_$tagId',
    );
    controller.setCustomer(widget.customer);
  }

  @override
  void dispose() {
    final tagId = widget.customer['id'] ?? widget.customer['cid'] ?? '';
    Get.delete<MonthlyEntriesController>(
      tag: 'monthly_$tagId',
    );
    super.dispose();
  }

  bool _sendingPdf = false;

  Future<void> _sendMonthlyPdf() async {
    final c = controller;
    final phone = '${widget.customer['phoneNumber'] ?? ''}'.trim();
    final month = _monthLabel(c.selectedMonth.value, c.selectedYear.value);
    final liters = <int, double>{};
    final amounts = <int, double>{};
    for (var day = 1; day <= c.daysInMonth.value; day++) {
      final e = c.entryForDay(day);
      if (e == null) continue;
      liters[day] = double.tryParse('${e['liters']}') ?? 0;
      amounts[day] = double.tryParse('${e['total']}') ??
          liters[day]! * (double.tryParse('${e['price']}') ?? c.effectiveRate);
    }
    setState(() => _sendingPdf = true);
    try {
      await sendMilkCardToWhatsApp(
        MilkCardData(
          dairyName: c.dairyName.value,
          dairyPhone: c.distributorPhone.value,
          customerName: '${widget.customer['name'] ?? ''}',
          customerNumber: '${widget.customer['uniqueNumber'] ?? ''}',
          monthLabel: month,
          daysInMonth: c.daysInMonth.value,
          litersByDay: liters,
          amountByDay: amounts,
          rate: c.effectiveRate,
          milkAmount: c.milkBillAmount,
          otherItems: [
            for (final i in c.otherItems)
              ('${i['name']}', double.tryParse('${i['amount']}') ?? 0),
          ],
          openingDue: c.grossPastDue.value,
          openingAdvance: c.grossPastAdvance.value,
          monthBill: c.billTotalAmount,
          paid: c.paymentReceived.value,
          netDue: c.netBalanceDue.value,
          netAdvance: c.netAdvance.value,
        ),
        phone: phone,
        text: '${widget.customer['name'] ?? ''} - $month milk card',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${T.t('Could not create PDF')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingPdf = false);
    }
  }

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  String _monthLabel(int month, int year) {
    return '${T.t(_monthNames[month - 1])} $year';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xff1b4d36),
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        title: Obx(() => Text(
          _monthLabel(
            controller.selectedMonth.value,
            controller.selectedYear.value,
          ),
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        )),
        actions: [
          IconButton(
            tooltip: T.t('Refresh'),
            onPressed: controller.loadMonth,
            icon: const Icon(LucideIcons.refreshCw, color: Colors.white),
          ),
          IconButton(
            tooltip: T.t('Select month'),
            onPressed: () => _pickMonthYear(context),
            icon: const Icon(LucideIcons.calendarDays, color: Colors.white),
          ),
        ],
      ),
      body: Column(
        children: [
          // Customer header card
          _buildCustomerHeader(context),
          // Month navigation bar
          _buildMonthNav(context, cs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Obx(() => DateSwitchProgressLine(active: controller.loading.value)),
          ),
          // Bill, balance and month calendar
          Expanded(
            child: Obx(() {
              // First load: full loader. Month switch: keep the page, fade it, show the line.
              if (controller.loading.value && controller.entries.isEmpty) {
                return Center(
                  child: DairyMilkLoader(
                    size: 48,
                    message:
                        'Loading ${_monthLabel(controller.selectedMonth.value, controller.selectedYear.value)}...',
                  ),
                );
              }
              if (controller.error.isNotEmpty && controller.entries.isEmpty) {
                return _buildError(context);
              }
              return IgnorePointer(
                ignoring: controller.loading.value,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: controller.loading.value ? 0.35 : 1,
                  child: RefreshIndicator(
                    onRefresh: controller.loadMonth,
                    child: _buildTable(context, cs),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
      floatingActionButton: Obx(() {
        if (controller.loading.value && controller.entries.isEmpty) {
          return const SizedBox.shrink();
        }
        return FloatingActionButton.extended(
          onPressed: () => _openPaymentEntrySheet(context),
          icon: Icon(
            controller.hasPayment.value
                ? LucideIcons.circleCheck
                : LucideIcons.receipt,
            color: Colors.white,
          ),
          label: Text(
            controller.hasPayment.value
                ? '${T.t('Payment Entry')} (₹${controller.paymentReceived.value.toStringAsFixed(2)})'
                : T.t('Payment Entry'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          backgroundColor: const Color(0xff2d7a55),
        );
      }),
    );
  }

  Widget _buildCustomerHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xffdcefe3),
            child: Text(
              controller.customerNumber.isNotEmpty &&
                      controller.customerNumber != '—'
                  ? controller.customerNumber
                  : (controller.customerName.isEmpty
                      ? '?'
                      : controller.customerName[0].toUpperCase()),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xff2d7a55),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.customerName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${T.t('Customer no.')} ${controller.customerNumber}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthNav(BuildContext context, ColorScheme cs) {
    return Container(
      height: 36,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Obx(() => IconButton(
            tooltip: T.t('Previous month'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            iconSize: 18,
            onPressed: controller.loading.value ? null : controller.previousMonth,
            icon: const Icon(LucideIcons.chevronLeft),
          )),
          Obx(() => InkWell(
            onTap: controller.loading.value ? null : () => _pickMonthYear(context),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (controller.loading.value)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: DairyMilkLoader.mini(size: 14),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(LucideIcons.calendarDays, size: 14, color: Color(0xff2d7a55)),
                    ),
                  Text(
                    _monthLabel(
                      controller.selectedMonth.value,
                      controller.selectedYear.value,
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: Color(0xff1b4d36),
                    ),
                  ),
                ],
              ),
            ),
          )),
          Obx(() => IconButton(
            tooltip: T.t('Next month'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            iconSize: 18,
            onPressed: controller.loading.value ? null : controller.nextMonth,
            icon: const Icon(LucideIcons.chevronRight),
          )),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              controller.error.value,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: controller.loadMonth,
              icon: const Icon(LucideIcons.refreshCw),
              label: Text(T.t('Try again')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTable(BuildContext context, ColorScheme cs) {
    // Bill first, then the month as a calendar (tap a date to add/edit)
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
      children: [
        _buildSmallProfessionalBill(context, cs),
        if (controller.otherItems.isNotEmpty) ...[
          OtherItemsSection(controller: controller),
          const SizedBox(height: 8),
        ],
        BalanceOverviewCard(
          year: controller.selectedYear.value,
          month: controller.selectedMonth.value,
          openingDue: controller.grossPastDue.value,
          openingAdvance: controller.grossPastAdvance.value,
          monthBill: controller.billTotalAmount,
          paid: controller.paymentReceived.value,
          netDue: controller.netBalanceDue.value,
          netAdvance: controller.netAdvance.value,
        ),
        const SizedBox(height: 10),
        _buildCalendar(context),
      ],
    );
  }

  /// Month grid: liters per collected day, red dash for missed past days.
  Widget _buildCalendar(BuildContext context) {
    const brand = Color(0xff2d7a55);
    final year = controller.selectedYear.value;
    final month = controller.selectedMonth.value;
    final days = controller.daysInMonth.value;
    final now = DateTime.now();
    final leading = DateTime(year, month, 1).weekday % 7; // Sunday-first grid
    var collected = 0;
    var missed = 0;
    final cells = <Widget>[for (var i = 0; i < leading; i++) const SizedBox.shrink()];
    for (var day = 1; day <= days; day++) {
      final entry = controller.entryForDay(day);
      final liters = entry == null ? 0.0 : _asDouble(entry['liters']);
      final isPast = _isDayPast(day);
      final isToday = year == now.year && month == now.month && day == now.day;
      if (liters > 0) {
        collected++;
      } else if (isPast) {
        missed++;
      }
      cells.add(InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openDayEditor(context, day, entry),
        child: Container(
          decoration: BoxDecoration(
            color: isToday ? const Color(0xffecfdf5) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: isToday ? const BoxDecoration(color: brand, shape: BoxShape.circle) : null,
                child: Text(
                  '$day',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                    color: isToday ? Colors.white : const Color(0xff1f2937),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              if (liters > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xffdcefe3),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FittedBox(
                    child: Text(
                      '${_formatCalendarLiters(liters)}L',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xff14532d)),
                    ),
                  ),
                )
              else if (isPast)
                Container(width: 12, height: 2, color: const Color(0xffdc2626))
              else
                const SizedBox(height: 2),
            ],
          ),
        ),
      ));
    }

    const weekdays = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final w in weekdays)
                Expanded(
                  child: Text(
                    T.t(w),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.grey.shade600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.82,
            mainAxisSpacing: 4,
            crossAxisSpacing: 2,
            children: cells,
          ),
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.circle, size: 10, color: brand),
              const SizedBox(width: 6),
              Text('${T.t('Collected')}: $collected ${T.t('days')}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(width: 14),
              const Icon(Icons.circle, size: 10, color: Color(0xffdc2626)),
              const SizedBox(width: 6),
              Text('${T.t('Missed')}: $missed ${T.t('days')}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            T.t('Tap any date to add/edit entry'),
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  static String _formatCalendarLiters(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

  Widget _buildSmallProfessionalBill(BuildContext context, ColorScheme cs) {
    final monthName = _monthLabel(
      controller.selectedMonth.value,
      controller.selectedYear.value,
    );
    final daysInMonth = controller.daysInMonth.value;
    final totalLiters = controller.totalLiters.value;
    final totalAmount = controller.billTotalAmount;
    final activeDays = controller.activeDeliveryDays;
    final effectiveRate = controller.effectiveRate;

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xff2d7a55).withValues(alpha: 0.3),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Accent Line
            Container(
              height: 4,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xff15803d),
                    Color(0xff22c55e),
                    Color(0xff16a34a),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 4-Column Professional Metric Chips (Responsive 2x2 or 4x1)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final totalLitersChip = _CompactMetric(
                        icon: Icons.local_drink_outlined,
                        label: T.t('Total Liters'),
                        value: '${totalLiters.toStringAsFixed(2)} L',
                        color: const Color(0xff2d7a55),
                        bgColor: const Color(0xffdcefe3),
                      );
                      final rateChip = _CompactMetric(
                        icon: Icons.payments_outlined,
                        label: T.t('Rate per Liter'),
                        value: '₹${effectiveRate.toStringAsFixed(2)}/L',
                        color: const Color(0xff0284c7),
                        bgColor: const Color(0xffe0f2fe),
                      );
                      final daysChip = _CompactMetric(
                        icon: LucideIcons.calendarCheck,
                        label: T.t('Delivery Days'),
                        value: '$activeDays/$daysInMonth',
                        color: const Color(0xff7c3aed),
                        bgColor: const Color(0xffede9fe),
                      );
                      final amountChip = _CompactMetric(
                        icon: LucideIcons.receipt,
                        label: T.t('Total Amount'),
                        value: '₹${totalAmount.toStringAsFixed(2)}',
                        color: const Color(0xff166534),
                        bgColor: const Color(0xffbbf7d0),
                        isHighlight: true,
                      );

                      if (constraints.maxWidth < 340) {
                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: totalLitersChip),
                                const SizedBox(width: 6),
                                Expanded(child: rateChip),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(child: daysChip),
                                const SizedBox(width: 6),
                                Expanded(child: amountChip),
                              ],
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: totalLitersChip),
                          const SizedBox(width: 6),
                          Expanded(child: rateChip),
                          const SizedBox(width: 6),
                          Expanded(child: daysChip),
                          const SizedBox(width: 6),
                          Expanded(child: amountChip),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 10),

                  // Quick Action Row 2: (WhatsApp Bill & Copy Bill)
                  Row(
                    children: [
                      // Send WhatsApp Bill
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            SendWhatsAppBillSheet.show(
                              context,
                              api: widget.api,
                              customer: widget.customer,
                              initialBillType: BillType.monthly,
                              initialMonthName: monthName,
                              initialTotalDays: daysInMonth,
                              initialMonthlyLiters: totalLiters,
                              initialRate: effectiveRate,
                              initialMonthlyAmount: totalAmount,
                              initialPaidAmount: controller.hasPayment.value
                                  ? controller.paymentReceived.value
                                  : 0.0,
                              initialPreviousDue: controller.pastMonthsDue.value,
                              initialAdvanceCredit: controller.netAdvance.value,
                              initialMonthToDateBill: totalAmount,
                            );
                          },
                          icon: const Icon(LucideIcons.messageCircle, size: 15),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              T.t('WhatsApp'),
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xff25D366),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            minimumSize: const Size.fromHeight(36),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      // Send the month as a milk-card PDF (needs Android's share intent).
                      if (!kIsWeb) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _sendingPdf ? null : _sendMonthlyPdf,
                            icon: _sendingPdf
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(LucideIcons.fileText, size: 15),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                T.t('Send PDF'),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xff1b4d36),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              minimumSize: const Size.fromHeight(36),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isDayPast(int day) {
    final now = DateTime.now();
    final entryDate = DateTime(
      controller.selectedYear.value,
      controller.selectedMonth.value,
      day,
    );
    return !entryDate.isAfter(now);
  }


  /// Calendar day tap: same entry sheet as the rest of the app, for that date.
  Future<void> _openDayEditor(
    BuildContext context,
    int day,
    Map<String, dynamic>? existingEntry,
  ) async {
    final liters = existingEntry != null ? _asDouble(existingEntry['liters']) : 0.0;
    final price = controller.customerDefaultPrice > 0
        ? controller.customerDefaultPrice
        : (existingEntry != null ? _asDouble(existingEntry['price']) : controller.customerDefaultPrice);
    await showMilkEntryDialog(
      context,
      controller: Get.find<DashboardController>(),
      date: DateTime(controller.selectedYear.value, controller.selectedMonth.value, day),
      customerId: controller.customerId,
      name: controller.customerName,
      number: controller.customerNumber,
      defaultLiters: controller.customerDefaultLiters > 0 ? controller.customerDefaultLiters : 1.0,
      defaultPrice: price,
      existingEntry: liters > 0
          ? {'liters': liters, 'price': price, 'total': _asDouble(existingEntry!['total'], liters * price)}
          : null,
    );
    if (mounted) await controller.loadMonth();
  }

  Future<void> _pickMonthYear(BuildContext context) async {
    final now = DateTime.now();
    final result = await showAppDatePicker(
      context: context,
      initialDate: DateTime(
        controller.selectedYear.value,
        controller.selectedMonth.value,
      ),
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (result != null) {
      controller.setMonthYear(result.year, result.month);
    }
  }

  Future<void> _openPaymentEntrySheet(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final monthName = _monthLabel(
      controller.selectedMonth.value,
      controller.selectedYear.value,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PaymentEntrySheet(
        customerName: controller.customerName,
        customerNumber: controller.customerNumber,
        month: controller.selectedMonth.value,
        year: controller.selectedYear.value,
        monthName: monthName,
        totalLiters: controller.totalLiters.value,
        effectiveRate: controller.effectiveRate,
        totalAmount: controller.billTotalAmount,
        previousDue: controller.grossPastDue.value,
        previousAdvance: controller.grossPastAdvance.value,
        pastMonthsBreakdown: controller.pastMonthsBreakdown,
        daysInMonth: controller.daysInMonth.value,
        activeDeliveryDays: controller.activeDeliveryDays,
        initialReceived: controller.hasPayment.value
            ? controller.paymentReceived.value
            : null,
        initialNote: controller.paymentNote.value,
        initialDate: controller.paymentDate.value,
        hasExistingPayment: controller.hasPayment.value,
        onSave: ({
          required double receivedAmount,
          String? note,
          DateTime? receivedDate,
        }) async {
          final success = await controller.savePayment(
            receivedAmount: receivedAmount,
            note: note,
            receivedDate: receivedDate,
          );
          await controller.loadPayment();
          await controller.loadMonth();
          if (!mounted) return;
          if (success) {
            messenger.clearSnackBars();
            messenger.showSnackBar(
              SnackBar(
                content: Text(T.t('Payment saved successfully')),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 3),
              ),
            );
          } else {
            messenger.showSnackBar(
              SnackBar(
                content: Text(T.t('Could not save payment')),
                backgroundColor: Colors.red.shade700,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        onDelete: controller.hasPayment.value
            ? () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            T.t('Delete Payment?'),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          tooltip: T.t('Close'),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => Navigator.of(dCtx).pop(false),
                        ),
                      ],
                    ),
                    content: Text(
                      T.t('This will remove the payment record for this month.'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dCtx).pop(false),
                        child: Text(T.t('Cancel')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dCtx).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                        ),
                        child: Text(T.t('Delete')),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  final success = await controller.deletePayment();
                  await controller.loadPayment();
                  await controller.loadMonth();
                  if (!mounted) return;
                  if (success) {
                    messenger.clearSnackBars();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(T.t('Payment deleted')),
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 3),
                      ),
                    );
                  }
                }
              }
            : null,
      ),
    );
  }

  static double _asDouble(dynamic value, [double fallback = 0]) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? fallback;
  }
}


// ─── Compact Metric Widget ───────────────────────────────────────────────────

class _CompactMetric extends StatelessWidget {
  const _CompactMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.bgColor,
    this.isHighlight = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final Color bgColor;
  final bool isHighlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withValues(alpha: isHighlight ? 0.4 : 0.2),
          width: isHighlight ? 1.2 : 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 11,
                color: color,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}
