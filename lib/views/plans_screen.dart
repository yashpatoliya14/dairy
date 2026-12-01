import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../controllers/dashboard_controller.dart';
import '../services/api_service.dart';
import '../services/app_language.dart';
import '../widgets/dairy_milk_loader.dart';
import '../widgets/plan_widgets.dart';

const _green = Color(0xff2d7a55);
const _ink = Color(0xff1f2937);
const _muted = Color(0xff64748b);
const _line = Color(0xffe2e8f0);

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
  Map<String, dynamic>? _quotedFor; // selection _quote was priced for
  String? _quoteError;
  Timer? _debounce;

  ApiService get _api => widget.controller.api;

  /// Active plan's tier, so its card can say "Current plan".
  String? get _currentTier => widget.controller.plan['status'] == 'active'
      ? '${widget.controller.plan['tier']}'
      : null;

  bool _paying = false; // order being created: blocks a second tap

  @override
  void initState() {
    super.initState();
    final count = widget.controller.customers.length;
    _customers = TextEditingController(text: '${count > 0 ? count : 100}');
    // Open on the user's own plan, so "Change plan" starts from what they have
    // and its price (fetched at app start) is on screen at once.
    final start = widget.controller.currentPlanSelection;
    _tier = '${start['tier']}';
    _yearly = start['periodMonths'] == 12;
    _weekly = start['weekly'] == true;
    if (_tier == 'custom') {
      _customers.text = '${start['customers']}';
      _biweekly = start['biweekly'] == true;
      _daily = start['daily'] == true;
      _qr = start['qr'] == true;
    }
    // Payment setup must never stop the plans from showing: without it, Pay shows a message.
    if (!kIsWeb) {
      try {
        _razorpay = Razorpay()
          ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _onSuccess)
          ..on(Razorpay.EVENT_PAYMENT_ERROR, _onError)
          ..on(Razorpay.EVENT_EXTERNAL_WALLET, (_) {});
      } catch (e) {
        debugPrint('Razorpay setup failed: $e');
        _razorpay = null;
      }
    }
    _refreshQuote();
    // Warm the prices one tap away, so switching plan or period shows a price at once.
    try {
      for (final s in [
        for (final t in ['starter', 'standard'])
          if (t != _tier) {'tier': t, 'periodMonths': _yearly ? 12 : 1, 'weekly': false},
        {..._selection, 'periodMonths': _yearly ? 1 : 12},
      ]) {
        if (_api.cachedPlanQuote(s) == null) {
          unawaited(_api.planQuote(s).then((_) {}, onError: (_) {}));
        }
      }
    } catch (e) {
      debugPrint('Plan price warm-up failed: $e');
    }
  }

  final _handledPayments = <String>{}; // Razorpay can deliver one result twice (resync)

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
          _quotedFor = asked;
          _quoteError = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted && mapEquals(asked, _selection)) {
        setState(() => _quoteError = e.message);
      }
    } catch (_) {
      if (mounted && mapEquals(asked, _selection)) {
        setState(() => _quoteError = T.t('Could not load price. Check internet.'));
      }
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
    if (_paying) return;
    setState(() => _paying = true);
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
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _onSuccess(PaymentSuccessResponse r) async {
    if (!_handledPayments.add(r.paymentId ?? '')) return;
    // One loader from "payment done" until the new plan is on screen; no gap between steps.
    DairyMilkLoadingService.show(message: 'Activating your plan...');
    try {
      // The money is already taken; only our confirmation call can fail (bad network).
      // Retry it; if it still fails, the server's Razorpay webhook turns the plan on.
      for (var attempt = 1;; attempt++) {
        try {
          await _api.verifyPlanPayment(
            paymentId: r.paymentId ?? '',
            orderId: r.orderId ?? '',
            signature: r.signature ?? '',
          );
          break;
        } catch (e) {
          debugPrint('Plan verify failed (try $attempt): $e');
          if (attempt >= 3) {
            if (mounted) {
              _snack(
                  '${T.t('Payment received. Your plan will turn on in a few minutes. If not, contact us with payment id')} ${r.paymentId}');
            }
            return;
          }
          await Future<void>.delayed(Duration(seconds: 2 * attempt));
        }
      }
      try {
        await widget.controller.loadSettings();
      } catch (e) {
        debugPrint('Settings refresh after payment failed: $e');
      }
    } finally {
      DairyMilkLoadingService.hide();
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ActivatedDialog(plan: widget.controller.plan),
    );
    if (mounted) Get.back();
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
        _snack(T.t('Payment failed. If money was deducted, it will be refunded automatically.'));
    }
  }

  static String _tierName(String tier) =>
      {'starter': 'Starter', 'standard': 'Standard'}[tier] ?? 'Custom';

  @override
  Widget build(BuildContext context) {
    // Only trust a quote priced for what is on screen now (fresh, or cached earlier).
    final q = mapEquals(_quotedFor, _selection)
        ? _quote
        : _api.cachedPlanQuote(_selection);
    return Scaffold(
      backgroundColor: const Color(0xfff8fafc),
      appBar: AppBar(title: Text(T.t('Choose a plan'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(T.t('Pick the plan that fits your dairy'),
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 4),
          Text(T.t('All plans include every app feature. Plans differ in customers and WhatsApp messages.'),
              style: const TextStyle(fontSize: 13, color: _muted)),
          const SizedBox(height: 14),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: _green,
              selectedForegroundColor: Colors.white,
            ),
            segments: [
              ButtonSegment(value: false, label: Text(T.t('Monthly'))),
              ButtonSegment(value: true, label: Text(T.t('Yearly (save more)'))),
            ],
            selected: {_yearly},
            onSelectionChanged: (s) => _change(() => _yearly = s.first),
          ),
          const SizedBox(height: 14),
          _planCard(
            tier: 'starter',
            price: '₹150',
            unit: T.t('/ month'),
            badge: _yearly ? T.t('10% off yearly') : null,
            points: [
              (T.t('Up to 150 customers'), true),
              (T.t('All app features'), true),
              (T.t('Share PDF bills from your phone'), true),
              (T.t('No automatic WhatsApp messages'), false),
            ],
          ),
          _planCard(
            tier: 'standard',
            price: _tier == 'standard' && _weekly ? '₹399' : '₹299',
            unit: T.t('/ month'),
            tag: T.t('Most popular'),
            badge: _yearly ? T.t('15% off yearly') : null,
            points: [
              (T.t('Up to 300 customers'), true),
              (T.t('Everything in Starter'), true),
              (T.t('Monthly bill on WhatsApp to every customer'), true),
            ],
            extra: _tier == 'standard'
                ? _option(T.t('Weekly WhatsApp bills (+₹100 / month)'), _weekly,
                    (v) => _weekly = v)
                : null,
          ),
          _planCard(
            tier: 'custom',
            price: '₹99',
            unit: T.t('per 100 customers'),
            pricePrefix: T.t('From'),
            badge: _yearly ? T.t('2 months free yearly') : null,
            points: [
              (T.t('Any number of customers'), true),
              (T.t('Pick which WhatsApp messages to send'), true),
              (T.t('QR on the bill so customers pay you directly'), true),
            ],
            extra: _tier == 'custom' ? _customOptions() : null,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.shieldCheck, size: 14, color: _muted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(T.t('Secure payment by Razorpay: UPI, cards, net banking'),
                    style: const TextStyle(fontSize: 12, color: _muted)),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _payBar(q),
    );
  }

  Widget _payBar(Map<String, dynamic>? q) {
    final savings = (q?['periodSavings'] as num?)?.round() ?? 0;
    final quota = (q?['quota'] as num?)?.toInt() ?? 0;
    final loading = q == null && _quoteError == null;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _line)),
        boxShadow: [
          BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: _quoteError != null
              ? Row(
                  children: [
                    Icon(LucideIcons.circleAlert,
                        size: 18, color: Colors.red.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_quoteError!,
                          style: TextStyle(
                              color: Colors.red.shade700, fontSize: 13)),
                    ),
                    TextButton(
                        onPressed: _refreshQuote, child: Text(T.t('Retry'))),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${T.t(_tierName(_tier))} · ${_yearly ? T.t('Yearly') : T.t('Monthly')}',
                              style: const TextStyle(
                                  fontSize: 12, color: _muted)),
                          if (loading)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: PlanSkeleton(lines: [0.9, 0.6]),
                            )
                          else ...[
                            Text(
                                '₹${q!['periodPrice']} ${_yearly ? T.t('for 1 year') : T.t('for 1 month')}',
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: _ink)),
                            Text(
                                [
                                  if (_yearly)
                                    '₹${(q['price'] as num?)?.round()} ${T.t('/ month')}',
                                  if (savings > 0) '${T.t('You save')} ₹$savings',
                                  if (quota > 0)
                                    '$quota ${T.t('messages / month')}',
                                ].join(' · '),
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: _green,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: q == null || _paying ? null : _pay,
                      icon: _paying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(LucideIcons.lock, size: 16),
                      label: Text(T.t(_paying ? 'Starting...' : 'Pay now')),
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        // The app theme's minimumSize is full width (Size.fromHeight); inside this
                        // Row that is infinite and breaks layout, which release builds show as a blank page.
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _option(String label, bool value, void Function(bool) set,
          {bool locked = false}) =>
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        activeColor: _green,
        value: value,
        onChanged: locked ? null : (v) => _change(() => set(v ?? false)),
        title: Text(label, style: const TextStyle(fontSize: 13.5)),
      );

  Widget _customOptions() {
    final n = int.tryParse(_customers.text.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 20),
        TextField(
          controller: _customers,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: T.t('Number of customers'),
            prefixIcon: const Icon(LucideIcons.users, size: 18),
            errorText: n == null || n < 1 ? T.t('Enter number of customers') : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
          onChanged: (_) => _change(() {}),
        ),
        const SizedBox(height: 8),
        Text(T.t('WhatsApp messages to send'),
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: _muted)),
        _option(T.t('Monthly bill (always included)'), true, (_) {}, locked: true),
        _option(T.t('Bi-weekly bill (15th)'), _biweekly, (v) => _biweekly = v),
        _option(T.t('Weekly bills'), _weekly, (v) => _weekly = v),
        _option(T.t('Daily milk message'), _daily, (v) => _daily = v),
        _option(T.t('QR on monthly bill to pay you directly'), _qr, (v) => _qr = v),
      ],
    );
  }

  Widget _planCard({
    required String tier,
    required String price,
    required String unit,
    required List<(String, bool)> points,
    String? pricePrefix,
    String? tag,
    String? badge,
    Widget? extra,
  }) {
    final selected = _tier == tier;
    final current = _currentTier == tier;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: selected ? const Color(0xfff0f9f3) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? _green : _line, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _change(() => _tier = tier),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(T.t(_tierName(tier)),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                    ),
                    const SizedBox(width: 8),
                    if (current) Flexible(child: _Tag(T.t('Current plan'), filled: false)),
                    if (tag != null && !current) Flexible(child: _Tag(tag)),
                    const Spacer(),
                    Icon(
                        selected ? LucideIcons.circleCheck : LucideIcons.circle,
                        color: selected ? _green : const Color(0xffcbd5e1),
                        size: 22),
                  ],
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(children: [
                    if (pricePrefix != null)
                      TextSpan(
                          text: '$pricePrefix ',
                          style: const TextStyle(fontSize: 13, color: _muted)),
                    TextSpan(
                        text: price,
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800, color: _green)),
                    TextSpan(
                        text: ' $unit',
                        style: const TextStyle(fontSize: 13, color: _muted)),
                  ]),
                ),
                if (badge != null) ...[
                  const SizedBox(height: 6),
                  _Tag(badge, filled: false, icon: LucideIcons.tag),
                ],
                const SizedBox(height: 10),
                for (final (text, on) in points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(on ? LucideIcons.check : LucideIcons.x,
                            size: 16,
                            color: on ? _green : const Color(0xff94a3b8)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(text,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  color: on ? const Color(0xff334155) : const Color(0xff94a3b8))),
                        ),
                      ],
                    ),
                  ),
                ?extra,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.filled = true, this.icon});

  final String text;
  final bool filled;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: filled ? _green : const Color(0xffe8f5e9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: filled ? Colors.white : _green),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(text,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: filled ? Colors.white : _green)),
            ),
          ],
        ),
      );
}

/// Shown once the server has turned the new plan on: what they bought and until when.
class _ActivatedDialog extends StatelessWidget {
  const _ActivatedDialog({required this.plan});

  final Map<String, dynamic> plan;

  @override
  Widget build(BuildContext context) {
    final tier = {'starter': 'Starter', 'standard': 'Standard'}[plan['tier']] ?? 'Custom';
    final renews = DateTime.tryParse('${plan['renewsAt']}')?.toLocal();
    final quota = (plan['quota'] as num?)?.toInt() ?? 0;
    const detail = TextStyle(fontSize: 13, color: _muted);
    return AlertDialog(
      icon: const CircleAvatar(
        radius: 30,
        backgroundColor: Color(0xffe8f5e9),
        child: Icon(LucideIcons.partyPopper, color: _green, size: 30),
      ),
      title: Text(T.t('Plan activated')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(T.t('Thank you! Your new plan is active now.'),
              textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xfff0f9f3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${T.t(tier)} ${T.t('Plan')}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15, color: _ink)),
                if (plan['customers'] != null)
                  Text('${plan['customers']} ${T.t('customers')}', style: detail),
                if (quota > 0) Text('$quota ${T.t('messages / month')}', style: detail),
                if (renews != null)
                  Text('${T.t('Renews on')} ${renews.day}/${renews.month}/${renews.year}',
                      style: detail),
              ],
            ),
          ),
        ],
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: _green, padding: const EdgeInsets.symmetric(vertical: 12)),
            onPressed: () => Navigator.pop(context),
            child: Text(T.t('Done')),
          ),
        ),
      ],
    );
  }
}
