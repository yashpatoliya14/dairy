import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/features/payments/widgets/balance_overview_card.dart';
import 'package:dairy/features/entries/screens/monthly_entries_screen.dart';
import 'package:dairy/features/messages/widgets/send_whatsapp_bill_sheet.dart';

import 'package:dairy/core/utils/phone.dart';
import 'package:dairy/core/utils/format.dart';
import 'package:dairy/features/customers/screens/customer_form_page.dart';
import 'package:dairy/ui/layout.dart';

class CustomerDetailsPage extends StatefulWidget {
  const CustomerDetailsPage({
    super.key,
    required this.api,
    required this.customer,
  });
  final ApiService api;
  final Map<String, dynamic> customer;

  @override
  State<CustomerDetailsPage> createState() => _CustomerDetailsPageState();
}

class _CustomerDetailsPageState extends State<CustomerDetailsPage>
    with ResumeRefreshMixin {
  late Map<String, dynamic> _customer;

  @override
  void onAppResumed() {
    _refreshCustomerDetails();
    _loadBalanceSummary();
  }

  Map<String, dynamic>? _billSummary;
  bool _summaryLoaded = false;

  @override
  void initState() {
    super.initState();
    _customer = Map<String, dynamic>.from(widget.customer);
    _loadBalanceSummary();
  }

  Future<void> _refreshCustomerDetails() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isNotEmpty) {
      try {
        final list = await widget.api.getCustomers();
        for (final c in list) {
          if ('${c['id'] ?? c['cid']}'.trim() == customerId) {
            if (mounted) {
              setState(() => _customer = Map<String, dynamic>.from(c));
            }
            break;
          }
        }
      } catch (_) {}
    }
    await _loadBalanceSummary();
  }

  Future<void> _loadBalanceSummary() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    try {
      final now = DateTime.now();
      final summary = await widget.api.getCustomerBillSummary(
        customerId: customerId,
        year: now.year,
        month: now.month,
      );
      if (mounted && summary.isNotEmpty) {
        setState(() {
          _billSummary = summary;
          _summaryLoaded = true;
        });
      } else if (mounted) {
        setState(() => _summaryLoaded = true);
      }
    } catch (_) {
      if (mounted) setState(() => _summaryLoaded = true);
    }
  }

  Future<void> _editCustomer() async {
    final updated = await openPage<bool>(
      () => EditCustomerPage(api: widget.api, customer: _customer),
    );
    if (updated == true && mounted) {
      closePage(true);
    }
  }

  Future<void> _deleteCustomer() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    final name = '${_customer['name'] ?? _customer['fullName'] ?? 'Customer'}'
        .trim();
    final number =
        '${_customer['uniqueNumber'] ?? _customer['customerNumber'] ?? ''}'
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
        await widget.api.deleteCustomer(customerId);
        closePage(true);
        showSnack(
          T.t('Customer Deleted'),
          '$name ($number) ${T.t('has been removed')}',
          backgroundColor: const Color(0xff1e293b),
          textColor: Colors.white,
          margin: const EdgeInsets.all(12),
        );
      } catch (e) {
        showSnack(
          T.t('Error'),
          '${T.t('Failed to delete customer')}: $e',
          backgroundColor: const Color(0xffdc2626),
          textColor: Colors.white,
          margin: const EdgeInsets.all(12),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _customer;
    final name = '${customer['name'] ?? customer['fullName'] ?? 'Customer'}';
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? '—'}';
    final liters = asDouble(customer['liters']);
    final price = asDouble(customer['price']);
    final phone = '${customer['phoneNumber'] ?? ''}'.trim();
    final hasPhone =
        phone.isNotEmpty && phone != 'null' && phone != 'Not provided';

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: const Color(0xfff1f5f9),
      appBar: AppBar(
        title: AppHeaderTitle(child: Text(
            T.t('Customer details'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        backgroundColor: const Color(0xff1b4d36),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshCustomerDetails,
        color: const Color(0xff1b4d36),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: pagePadding(context).horizontal / 2,
            vertical: 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // FIRST TILE: COMPACT CUSTOMER PROFILE & CONTACT
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark
                        ? Colors.grey.shade800
                        : const Color(0xffE2E8F0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: const Color(0xffdcefe3),
                        child: Text(
                          number == '—' ? '1' : number,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xff2d7a55),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                InkWell(
                                  onTap: hasPhone
                                      ? () => launchUrl(Uri.parse('tel:$phone'))
                                      : null,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.phone_outlined,
                                        size: 13.5,
                                        color: hasPhone
                                            ? const Color(0xff2d7a55)
                                            : Colors.grey.shade500,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        hasPhone
                                            ? formatDisplayPhoneNumber(phone)
                                            : T.t('Not provided'),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: hasPhone
                                              ? (isDark
                                                    ? Colors.grey.shade300
                                                    : const Color(0xff334155))
                                              : Colors.grey.shade500,
                                          decoration: hasPhone
                                              ? TextDecoration.underline
                                              : TextDecoration.none,
                                          decorationColor: const Color(
                                            0xff2d7a55,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xfff0fdf4),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xffbbf7d0),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.messageCircle,
                                        size: 11.5,
                                        color: Color(0xff16a34a),
                                      ),
                                      SizedBox(width: 3.5),
                                      Text(
                                        'WhatsApp',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xff15803d),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: Color(0xff2d7a55),
                        ),
                        tooltip: T.t('Edit customer'),
                        onPressed: _editCustomer,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // SECOND TILE: COMPACT & PROFESSIONAL MILK DEFAULTS
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark
                        ? Colors.grey.shade800
                        : const Color(0xffE2E8F0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.milk,
                            size: 16,
                            color: Color(0xff2d7a55),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            T.t('Milk defaults'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.grey.shade300
                                  : const Color(0xff334155),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.grey.shade900
                                    : const Color(0xfff8fafc),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey.shade800
                                      : const Color(0xffe2e8f0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    T.t('Daily liters'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey.shade600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${liters.toStringAsFixed(2)} L',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.grey.shade900
                                    : const Color(0xfff8fafc),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey.shade800
                                      : const Color(0xffe2e8f0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    T.t('Price per liter'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey.shade600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '₹${price.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // THIRD TILE: BILL & ENTRIES
              Card(
                color: const Color(0xfff0fdf4),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xff86efac)),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xff2d7a55),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.receiptText,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    T.t('Bill & Entries'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xff166534),
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 13,
                    color: Color(0xff166534),
                  ),
                  onTap: () => openPage(
                    () => MonthlyEntriesScreen(
                      api: widget.api,
                      customer: _customer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // QUICK ACTION: SEND WHATSAPP BILL
              Card(
                color: const Color(0xfff0fdf4),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xffbbf7d0)),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xff25D366),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.messageCircle,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    T.t('WhatsApp Message'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xff166534),
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 13,
                    color: Color(0xff166534),
                  ),
                  onTap: () => SendWhatsAppBillSheet.show(
                    context,
                    api: widget.api,
                    customer: _customer,
                  ),
                ),
              ),
              const SizedBox(height: 8),

              Card(
                color: const Color(0xfffef2f2),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xfffecaca)),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xffdc2626),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.trash2,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    T.t('Delete customer'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xffb91c1c),
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 13,
                    color: Color(0xffb91c1c),
                  ),
                  onTap: _deleteCustomer,
                ),
              ),
              const SizedBox(height: 12),

              // BALANCE OVERVIEW (last): carried in, this month bill, paid, resulting due/advance
              if (!_summaryLoaded && _billSummary == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: DairyMilkLoader(
                      size: 32,
                      message: 'Loading balance...',
                    ),
                  ),
                )
              else
                BalanceOverviewCard.fromSummary(
                  _billSummary ?? customer,
                  year: DateTime.now().year,
                  month: DateTime.now().month,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
