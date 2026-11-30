import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../controllers/dashboard_controller.dart';
import '../services/api_service.dart';
import '../services/app_language.dart';

const _green = Color(0xff2d7a55);

/// Pick Starter / Standard / Custom and pay with Razorpay. Prices come from the server.
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, required this.controller});

  final DashboardController controller;

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  Razorpay? _razorpay; // null on web: razorpay_flutter has no web support
  String _tier = 'standard';
  bool _yearly = false;
  bool _weekly = false;
  bool _biweekly = false;
  bool _daily = false;
  bool _qr = false;
  late final TextEditingController _customers;
  Map<String, dynamic>? _quote;
  String? _quoteError;
  Timer? _debounce;

  ApiService get _api => widget.controller.api;

  @override
  void initState() {
    super.initState();
    final count = widget.controller.customers.length;
    _customers = TextEditingController(text: '${count > 0 ? count : 100}');
    if (!kIsWeb) {
      _razorpay = Razorpay()
        ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _onSuccess)
        ..on(Razorpay.EVENT_PAYMENT_ERROR, _onError)
        ..on(Razorpay.EVENT_EXTERNAL_WALLET, (_) {});
    }
    _refreshQuote();
  }

  @override
  void dispose() {
    _razorpay?.clear();
    _debounce?.cancel();
    _customers.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _selection => {
        'tier': _tier,
        'periodMonths': _yearly ? 12 : 1,
        'weekly': _weekly,
        if (_tier == 'custom') ...{
          'customers': int.tryParse(_customers.text.trim()),
          'biweekly': _biweekly,
          'daily': _daily,
          'qr': _qr,
        },
      };

  void _change(VoidCallback update) {
    setState(update);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refreshQuote);
  }

  Future<void> _refreshQuote() async {
    final asked = _selection;
    try {
      final quote = await _api.planQuote(asked);
      if (mounted && mapEquals(asked, _selection)) {
        setState(() {
          _quote = quote;
          _quoteError = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _quoteError = e.message);
    } catch (_) {
      if (mounted) setState(() => _quoteError = T.t('Could not load price. Check internet.'));
    }
  }

  void _snack(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _pay() async {
    if (_razorpay == null) {
      _snack(T.t('Plan payment works in the Android app. Contact us to upgrade.'));
      return;
    }
    try {
      final order = await _api.createPlanOrder(_selection);
      _razorpay!.open({
        'key': order['key_id'],
        'order_id': order['order_id'],
        'amount': order['amount'],
        'currency': order['currency'],
        'name': 'Dairy Desk',
        'description': '${T.t(_tierName(_tier))} - ${_yearly ? T.t('Yearly') : T.t('Monthly')}',
        'notes': {'dairy': '${order['dairy_name'] ?? ''}'},
        'theme': {'color': '#2d7a55'},
      });
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (e) {
      debugPrint('Razorpay open failed: $e');
      _snack(T.t('Could not start payment. Please try again.'));
    }
  }

  Future<void> _onSuccess(PaymentSuccessResponse r) async {
    try {
      await _api.verifyPlanPayment(
        paymentId: r.paymentId ?? '',
        orderId: r.orderId ?? '',
        signature: r.signature ?? '',
      );
      await widget.controller.loadSettings();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(T.t('Plan activated')),
          content: Text(T.t('Thank you! Your new plan is active now.')),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx), child: Text(T.t('OK'))),
          ],
        ),
      );
      if (mounted) Get.back();
    } catch (e) {
      debugPrint('Plan verify failed: $e');
      // Money may have been taken: give the user the id to quote to support.
      _snack(
          '${T.t('Payment received but plan not updated yet. Contact us with payment id')} ${r.paymentId}');
    }
  }

  void _onError(PaymentFailureResponse r) {
    debugPrint('Razorpay error ${r.code}: ${r.message}');
    switch (r.code) {
      case Razorpay.PAYMENT_CANCELLED:
        return; // user closed checkout: not an error
      case Razorpay.NETWORK_ERROR:
        _snack(T.t('No internet. Payment was not completed.'),
            action: SnackBarAction(label: T.t('Retry'), onPressed: _pay));
      case Razorpay.TLS_ERROR:
        _snack(T.t('This phone cannot open secure payments. Please update Android or use another phone.'));
      default:
        _snack(T.t('Payment failed. No money was taken. Please try again.'));
    }
  }

  static String _tierName(String tier) =>
      {'starter': 'Starter', 'standard': 'Standard'}[tier] ?? 'Custom';

  @override
  Widget build(BuildContext context) {
    final q = _quote;
    return Scaffold(
      appBar: AppBar(title: Text(T.t('Choose a plan'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(T.t('Monthly'))),
              ButtonSegment(value: true, label: Text(T.t('Yearly (save more)'))),
            ],
            selected: {_yearly},
            onSelectionChanged: (s) => _change(() => _yearly = s.first),
          ),
          const SizedBox(height: 12),
          _PlanCard(
            selected: _tier == 'starter',
            onTap: () => _change(() => _tier = 'starter'),
            title: T.t('Starter'),
            price: T.t('₹150 / month'),
            badge: _yearly ? T.t('10% off yearly') : null,
            points: [
              T.t('Up to 150 customers'),
              T.t('All app features'),
              T.t('Share PDF bills from your phone'),
              T.t('No automatic WhatsApp messages'),
            ],
          ),
          _PlanCard(
            selected: _tier == 'standard',
            onTap: () => _change(() => _tier = 'standard'),
            title: T.t('Standard'),
            price: _tier == 'standard' && _weekly
                ? T.t('₹399 / month')
                : T.t('₹299 / month'),
            badge: _yearly ? T.t('15% off yearly') : null,
            points: [
              T.t('Up to 300 customers'),
              T.t('Everything in Starter'),
              T.t('Monthly bill on WhatsApp to every customer'),
            ],
            extra: _tier == 'standard'
                ? SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _weekly,
                    onChanged: (v) => _change(() => _weekly = v),
                    title: Text(T.t('Weekly WhatsApp bills (+₹100 / month)')),
                  )
                : null,
          ),
          _PlanCard(
            selected: _tier == 'custom',
            onTap: () => _change(() => _tier = 'custom'),
            title: T.t('Custom'),
            price: T.t('From ₹99 per 100 customers'),
            badge: _yearly ? T.t('2 months free yearly') : null,
            points: [
              T.t('Any number of customers'),
              T.t('Pick which WhatsApp messages to send'),
              T.t('QR on the bill so customers pay you directly'),
            ],
            extra: _tier == 'custom' ? _customOptions() : null,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_quoteError != null)
                Text(_quoteError!,
                    style: TextStyle(color: Colors.red.shade700, fontSize: 12))
              else if (q != null && (q['periodSavings'] as num? ?? 0) > 0)
                Text('${T.t('You save')} ₹${q['periodSavings']}',
                    style: const TextStyle(color: _green, fontSize: 12)),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: q == null || _quoteError != null ? null : _pay,
                  style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  child: Text(q == null
                      ? T.t('Loading price...')
                      : '${T.t('Pay')} ₹${q['periodPrice']} ${_yearly ? T.t('for 1 year') : T.t('for 1 month')}'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customOptions() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          TextField(
            controller: _customers,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: T.t('Number of customers'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => _change(() {}),
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: true,
            onChanged: null,
            title: Text(T.t('Monthly bill (always included)')),
          ),
          for (final o in [
            ('Bi-weekly bill (15th)', _biweekly, (bool v) => _biweekly = v),
            ('Weekly bills', _weekly, (bool v) => _weekly = v),
            ('Daily milk message', _daily, (bool v) => _daily = v),
            ('QR on monthly bill to pay you directly', _qr, (bool v) => _qr = v),
          ])
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: o.$2,
              onChanged: (v) => _change(() => o.$3(v ?? false)),
              title: Text(T.t(o.$1)),
            ),
        ],
      );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.selected,
    required this.onTap,
    required this.title,
    required this.price,
    required this.points,
    this.badge,
    this.extra,
  });

  final bool selected;
  final VoidCallback onTap;
  final String title;
  final String price;
  final List<String> points;
  final String? badge;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 12),
        color: selected ? const Color(0xffe8f5e9) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: selected ? _green : const Color(0xffe2e8f0),
              width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: _green,
                        size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    Text(price,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: _green)),
                  ],
                ),
                if (badge != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 28, top: 2),
                    child: Text(badge!,
                        style: const TextStyle(
                            fontSize: 12,
                            color: _green,
                            fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 8),
                for (final p in points)
                  Padding(
                    padding: const EdgeInsets.only(left: 28, bottom: 3),
                    child: Text('• $p',
                        style: const TextStyle(
                            fontSize: 13, color: Color(0xff475569))),
                  ),
                ?extra,
              ],
            ),
          ),
        ),
      );
}
