import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/entries/widgets/milk_entry_dialog.dart';
import 'package:dairy/features/entries/screens/monthly_entries_screen.dart';
import 'package:dairy/features/messages/widgets/send_whatsapp_bill_sheet.dart';

import 'package:dairy/core/utils/phone.dart';
import 'package:dairy/core/utils/format.dart';
import 'package:dairy/features/customers/screens/customer_details_page.dart';
import 'package:dairy/features/customers/screens/customer_form_page.dart';

class CustomerTile extends StatelessWidget {
  const CustomerTile({
    super.key,
    required this.customer,
    required this.api,
    required this.onChanged,
  });
  final Map<String, dynamic> customer;
  final ApiService api;
  final Future<void> Function() onChanged;

  Future<void> _addMilk(BuildContext context) async {
    final customerId = '${customer['id'] ?? customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty || customerId == 'null') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(T.t('Cannot save entry: customer ID is missing.')),
        ),
      );
      return;
    }
    final hasToday =
        customer['hasTodayEntry'] == true && customer['todayLiters'] != null;
    final defaultPrice = asDouble(
      customer['defaultPrice'] ?? customer['price'],
    );
    // Same dialog as the daily collection screen; the customer page records today's milk
    await showMilkEntryDialog(
      context,
      controller: Get.find<DashboardController>(),
      date: DateTime.now(),
      customerId: customerId,
      name: '${customer['name'] ?? customer['fullName'] ?? 'Customer'}'.trim(),
      number: '${customer['uniqueNumber'] ?? ''}',
      defaultLiters: asDouble(
        customer['defaultLiters'] ?? customer['liters'],
        fallback: 1,
      ),
      defaultPrice: hasToday
          ? asDouble(customer['todayPrice'], fallback: defaultPrice)
          : defaultPrice,
      existingEntry: hasToday
          ? {
              'liters': asDouble(customer['todayLiters']),
              'price': asDouble(
                customer['todayPrice'],
                fallback: defaultPrice,
              ),
              'total': asDouble(customer['todayTotal']),
            }
          : null,
      phoneNumber: '${customer['phoneNumber'] ?? ''}',
    );
    await onChanged();
  }

  Future<void> _edit(BuildContext context) async {
    final updated = await openPage<bool>(
      () => EditCustomerPage(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  Future<void> _openBillAndEntries() async {
    final updated = await openPage<bool>(
      () => MonthlyEntriesScreen(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  Future<void> _deleteCustomer(BuildContext context) async {
    final customerId = '${customer['id'] ?? customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    final name = '${customer['name'] ?? customer['fullName'] ?? 'Customer'}'
        .trim();
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? ''}'
            .trim();

    final confirm = await showAppConfirm(
      context,
      title: T.t('Delete Customer'),
      message:
          '${T.t('Are you sure you want to delete customer')} $number ($name)?\n\n'
          '${T.t('All milk entries and payment history for this customer will be removed.')}\n\n'
          '${T.t('Note: Customer numbers for other customers (e.g. 1, 2, 3, 5) will remain unchanged.')}',
      icon: LucideIcons.trash2,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Delete'),
    );

    if (confirm == true) {
      try {
        await api.deleteCustomer(customerId);
        await onChanged();
        Get.snackbar(
          T.t('Customer Deleted'),
          '$name ($number) ${T.t('has been removed')}',
          backgroundColor: const Color(0xff1e293b),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      } catch (e) {
        Get.snackbar(
          T.t('Error'),
          '${T.t('Failed to delete customer')}: $e',
          backgroundColor: const Color(0xffdc2626),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      }
    }
  }

  Future<void> _openDetails() async {
    final updated = await openPage<bool>(
      () => CustomerDetailsPage(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final name =
        '${customer['name'] ?? customer['fullName'] ?? 'Unnamed customer'}'
            .trim();
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? customer['number'] ?? ''}'
            .trim();
    final phone =
        '${customer['phoneNumber'] ?? customer['mobileNumber'] ?? customer['phone'] ?? ''}'
            .trim();
    final channel = '${customer['notificationChannel'] ?? 'whatsapp'}'
        .toLowerCase();
    final isWhatsApp = channel == 'whatsapp';
    final hasToday =
        customer['hasTodayEntry'] == true && customer['todayLiters'] != null;
    final todayLiters = asDouble(customer['todayLiters']);

    final double netDue =
        double.tryParse('${customer['netBalanceDue'] ?? 0}') ?? 0.0;
    final double netAdv =
        double.tryParse('${customer['netAdvance'] ?? 0}') ?? 0.0;

    Widget buildBalanceTag() {
      if (netDue > 0) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfffef2f2),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xfffecaca), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.circleAlert,
                size: 11,
                color: Color(0xffdc2626),
              ),
              const SizedBox(width: 3.5),
              Text(
                '${T.t("Due")}: ₹${netDue.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xffdc2626),
                ),
              ),
            ],
          ),
        );
      } else if (netAdv > 0) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfff0fdf4),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xffbbf7d0), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.checkCircle2,
                size: 11,
                color: Color(0xff16a34a),
              ),
              const SizedBox(width: 3.5),
              Text(
                '${T.t("Advance")}: ₹${netAdv.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xff16a34a),
                ),
              ),
            ],
          ),
        );
      } else {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfff8fafc),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xffe2e8f0), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.check, size: 11, color: Color(0xff059669)),
              const SizedBox(width: 3.5),
              Text(
                T.t('Settled'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xff059669),
                ),
              ),
            ],
          ),
        );
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff1e293b).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          // Distributors are in a hurry: anywhere on the row records today's milk. Details has its own button.
          onTap: () => _addMilk(context),
          child: Padding(
            // Less bottom padding: the footer buttons' padded touch area adds the rest.
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Avatar + Customer Details (Name & Phone) + 3-Dot Menu
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Avatar with sequential number & optional WhatsApp badge
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xffdcefe3), Color(0xffc2e7cf)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            number,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xff2d7a55),
                            ),
                          ),
                        ),
                        if (isWhatsApp)
                          Positioned(
                            right: -3,
                            bottom: -3,
                            child: Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Color(0xff25D366),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.messageCircle,
                                  size: 10,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),

                    // Customer info: Name and Phone with generous width
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff111827),
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (phone.isNotEmpty && phone != 'null') ...[
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.phone,
                                  size: 11,
                                  color: Colors.grey.shade500,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    formatDisplayPhoneNumber(phone),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Three-dot popup menu
                    PopupMenuButton<String>(
                      tooltip: T.t('More options'),
                      icon: Icon(
                        LucideIcons.moreVertical,
                        size: 20,
                        color: Colors.grey.shade600,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 170),
                      onSelected: (value) {
                        if (value == 'bill_entries' ||
                            value == 'milk_card' ||
                            value == 'monthly') {
                          _openBillAndEntries();
                        }
                        if (value == 'whatsapp') {
                          SendWhatsAppBillSheet.show(
                            context,
                            api: api,
                            customer: customer,
                          );
                        }
                        if (value == 'edit') _edit(context);
                        if (value == 'details') _openDetails();
                        if (value == 'delete') _deleteCustomer(context);
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'bill_entries',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.receiptText,
                              color: Color(0xff2d7a55),
                              size: 18,
                            ),
                            title: Text(
                              T.t('Bill & Entries'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'whatsapp',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.messageCircle,
                              color: Color(0xff25D366),
                              size: 18,
                            ),
                            title: Text(
                              T.t('WhatsApp Message'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.edit_outlined, size: 18),
                            title: Text(
                              T.t('Edit customer'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'details',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.person_outline, size: 18),
                            title: Text(
                              T.t('View customer details'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.trash2,
                              color: Color(0xffdc2626),
                              size: 18,
                            ),
                            title: Text(
                              T.t('Delete customer'),
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xffdc2626),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xfff1f5f9),
                ),

                // Footer: balance on the left, compact actions on the right (own line when narrow).
                // Buttons look 34 dp tall but keep a 48 dp touch area (tapTargetSize.padded).
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    buildBalanceTag(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Small phones: icon only (with its name as tooltip), so the Entry button keeps its room.
                        if (MediaQuery.sizeOf(context).width < 360)
                          IconButton(
                            onPressed: _openDetails,
                            tooltip: T.t('Details'),
                            style: IconButton.styleFrom(
                              foregroundColor: const Color(0xff475569),
                              minimumSize: const Size(34, 34),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.padded,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: const Icon(LucideIcons.user, size: 16),
                          )
                        else
                          TextButton.icon(
                            onPressed: _openDetails,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xff475569),
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              tapTargetSize: MaterialTapTargetSize.padded,
                              visualDensity: VisualDensity.standard,
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: const Icon(LucideIcons.user, size: 15),
                            label: Text(T.t('Details')),
                          ),
                        const SizedBox(width: 4),
                        // Today's milk: a quiet "✓ 2.5 L" once saved, otherwise the primary Entry action.
                        FilledButton.icon(
                          onPressed: () => _addMilk(context),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            tapTargetSize: MaterialTapTargetSize.padded,
                            visualDensity: VisualDensity.standard,
                            elevation: 0,
                            backgroundColor: hasToday
                                ? const Color(0xffe8f3ec)
                                : const Color(0xff2d7a55),
                            foregroundColor: hasToday
                                ? const Color(0xff1b4d36)
                                : Colors.white,
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: Icon(
                            hasToday ? LucideIcons.check : LucideIcons.plus,
                            size: 15,
                          ),
                          label: Text(
                            hasToday ? '${formatLiters(todayLiters)} L' : T.t('Entry'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
