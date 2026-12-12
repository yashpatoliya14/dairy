import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/ui/ui.dart';

/// The dairy's own purchases (plans and extra messages), newest first.
class PaymentHistoryScreen extends StatefulWidget {
  const PaymentHistoryScreen({super.key, required this.api});

  final ApiService api;

  @override
  State<PaymentHistoryScreen> createState() => _PaymentHistoryScreenState();
}

class _PaymentHistoryScreenState extends State<PaymentHistoryScreen> with ResumeRefreshMixin {
  final _items = <Map<String, dynamic>>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void onAppResumed() => _reload();

  Future<void> _reload() async {
    _page = 0;
    _hasMore = true;
    await _loadMore(reset: true);
  }

  Future<void> _loadMore({bool reset = false}) async {
    if (_loading || (!_hasMore && !reset)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getPaymentHistory(page: _page + 1);
      final items = (res['items'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e));
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(items);
        _page++;
        _hasMore = res['hasMore'] == true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: AppHeaderTitle(icon: LucideIcons.receipt, title: T.t('Payment history')),
    ),
    body: RefreshIndicator(color: AppColors.brand, onRefresh: _reload, child: _body()),
  );

  Widget _body() {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.brand));
    }
    if (_items.isEmpty) {
      // Scrollable so pull-to-refresh still works on the empty and error states.
      return ListView(
        padding: const EdgeInsets.all(AppSpace.xl),
        children: [
          const SizedBox(height: 60),
          Icon(_error != null ? LucideIcons.wifiOff : LucideIcons.receipt, size: 48, color: AppColors.muted),
          const SizedBox(height: AppSpace.md),
          Text(
            _error != null ? T.t('Could not load payments.') : T.t('No payments yet'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            _error != null
                ? T.t('Check your internet and try again.')
                : T.t('Plans and extra messages you buy will show here.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.lg),
            AppButton.outline(label: T.t('Retry'), icon: LucideIcons.refreshCw, onPressed: _reload),
          ],
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpace.lg),
      itemCount: _items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.md),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          if (!_hasMore) return const SizedBox(height: AppSpace.xl);
          return AppButton.text(label: T.t('Load more'), expand: true, loading: _loading, onPressed: _loadMore);
        }
        return _PaymentCard(payment: _items[i], onTap: () => _showDetails(_items[i]));
      },
    );
  }

  void _showDetails(Map<String, dynamic> p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          // Scrolls on short screens and with large text instead of overflowing.
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                paymentLabel(p),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
              const SizedBox(height: AppSpace.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: _StatusPill(status: '${p['status']}'),
              ),
              const Divider(height: 28),
              _detail(T.t('Amount'), formatRupees(p['amount'])),
              _detail(T.t('Date'), formatDate(p['paidAt'] ?? p['createdAt'])),
              if (p['renewsAt'] != null) _detail(T.t('Renews on'), formatDate(p['renewsAt'])),
              _detail(T.t('Order ID'), '${p['orderId']}', copy: true),
              if (p['paymentId'] != null) _detail(T.t('Payment ID'), '${p['paymentId']}', copy: true),
              const SizedBox(height: AppSpace.md),
              if (p['status'] == 'failed')
                Text(
                  T.t('This payment was not completed. If money was deducted, it is refunded automatically.'),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detail(String label, String value, {bool copy = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
        ),
        if (copy)
          IconButton(
            tooltip: T.t('Copy'),
            icon: const Icon(LucideIcons.copy, size: 18, color: AppColors.brand),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(T.t('Copied'))));
            },
          ),
      ],
    ),
  );
}

/// "Standard · Yearly · 200 customers" or "500 extra messages", in the app language.
String paymentLabel(Map<String, dynamic> p) {
  if (p['type'] == 'topup') return '${p['messages']} ${T.t('extra WhatsApp messages')}';
  final tier = {'starter': 'Starter', 'standard': 'Standard'}[p['tier']] ?? 'Custom';
  return '${T.t(tier)} · ${T.t(p['periodMonths'] == 12 ? 'Yearly' : 'Monthly')} · ${p['customers']} ${T.t('customers')}';
}

String formatRupees(Object? v) {
  final n = (v is num ? v : num.tryParse('$v') ?? 0);
  return n == n.roundToDouble() ? '₹${n.round()}' : '₹${n.toStringAsFixed(2)}';
}

String formatDate(Object? iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '-';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.payment, required this.onTap});

  final Map<String, dynamic> payment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final topup = payment['type'] == 'topup';
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: topup ? AppColors.infoSoft : AppColors.brandSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              topup ? LucideIcons.messageSquarePlus : LucideIcons.crown,
              color: topup ? AppColors.info : AppColors.brand,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  paymentLabel(payment),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  formatDate(payment['paidAt'] ?? payment['createdAt']),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatRupees(payment['amount']),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
              const SizedBox(height: 4),
              _StatusPill(status: '${payment['status']}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (tone, label) = switch (status) {
      'paid' => (AppTone.success, 'Paid'),
      'pending' => (AppTone.warning, 'Pending'),
      _ => (AppTone.danger, 'Failed'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: tone.soft, borderRadius: BorderRadius.circular(20)),
      child: Text(
        T.t(label),
        style: TextStyle(color: tone.color, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}
