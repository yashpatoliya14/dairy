import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
const _ink2 = Color(0xff334155);
const _page = Color(0xfff3f6f4);
const _tint = Color(0xfff4faf6);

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

  static const _rank = {'starter': 1, 'standard': 2, 'custom': 3};

  /// On an active paid plan, plans only go up: lower tiers are hidden (the server blocks them too).
  bool _tierShown(String tier) {
    final cur = _currentTier;
    return cur == null || (_rank[tier] ?? 3) >= (_rank[cur] ?? 0);
  }

  /// On an active yearly plan, monthly is hidden until it ends.
  bool get _onYearly => _currentTier != null && widget.controller.plan['periodMonths'] == 12;

  /// Active plan's tier, so its card can say "Current plan".
  String? get _currentTier => widget.controller.plan['status'] == 'active'
      ? '${widget.controller.plan['tier']}'
      : null;

  bool _paying = false; // order being created: blocks a second tap
  bool _waitOpen = false; // the payment "please wait" dialog is on screen

  /// Blocking "please wait" card while checkout opens or the payment is being confirmed,
  /// so the user knows the plan is not active yet.
  void _showWait(String title, {bool paid = false}) {
    if (_waitOpen || !mounted) return;
    _waitOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => _PaymentWaitDialog(title: title, paid: paid),
    );
  }

  void _hideWait() {
    if (!_waitOpen || !mounted) return;
    _waitOpen = false;
    Navigator.of(context, rootNavigator: true).pop();
  }

  @override
  void initState() {
    super.initState();
    final count = widget.controller.customers.length;
    _customers = TextEditingController(text: '${count > _customMin ? count : _customMin}');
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
    if (_invalidReason != null) return; // shown in the pay bar; nothing to price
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
    _showWait(T.t('Opening secure payment...'));
    try {
      final order = await _api.createPlanOrder(_selection);
      _hideWait();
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
      _hideWait();
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _onSuccess(PaymentSuccessResponse r) async {
    if (!_handledPayments.add(r.paymentId ?? '')) return;
    // One "please wait" card from "payment done" until the new plan is on screen.
    _showWait(T.t('Activating your plan...'), paid: true);
    try {
      // The money is already taken; only our confirmation call can fail (bad network).
      // Retry it; if it still fails, the server's Razorpay webhook turns the plan on.
      for (var attempt = 1;; attempt++) {
        try {
          _api.clearPlanQuotes(); // the new plan changes every upgrade credit
          await _api.verifyPlanPayment(
            paymentId: r.paymentId ?? '',
            orderId: r.orderId ?? '',
            signature: r.signature ?? '',
          );
          break;
        } catch (e) {
          debugPrint('Plan verify failed (try $attempt): $e');
          if (attempt >= 3) {
            _hideWait();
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
      _hideWait();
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

  /// Custom plans are for dairies above Standard's 300 customers.
  static const _customMin = 301;

  String? _customError(int? n) => n == null
      ? T.t('Enter number of customers')
      : n < _customMin
          ? T.t('Custom plans start at 301 customers. For up to 300, choose Standard.')
          : null;

  /// Why the current selection cannot be priced or paid, or null.
  String? get _invalidReason =>
      _tier == 'custom' ? _customError(int.tryParse(_customers.text.trim())) : null;

  @override
  Widget build(BuildContext context) {
    // Only trust a quote priced for what is on screen now (fresh, or cached earlier).
    final q = _invalidReason != null
        ? null
        : mapEquals(_quotedFor, _selection)
            ? _quote
            : _api.cachedPlanQuote(_selection);
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(title: Text(T.t('Choose a plan'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(T.t('Pick the plan that fits your dairy'),
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w800, color: _ink, height: 1.25)),
          const SizedBox(height: 4),
          Text(T.t('All plans include every app feature. Plans differ in customers and WhatsApp messages.'),
              style: const TextStyle(fontSize: 13, color: _muted, height: 1.35)),
          const SizedBox(height: 16),
          if (!_onYearly) ...[
            _billingToggle(),
            const SizedBox(height: 16),
          ],
          if (_tierShown('starter')) _planCard(
            tier: 'starter',
            subtitle: T.t('Up to 150 customers'),
            // Yearly: the per-month yearly price, with the monthly price struck through.
            price: _yearly ? '₹135' : '₹149',
            strikePrice: _yearly ? '₹149' : null,
            unit: T.t('/ month'),
            yearlyNote: T.t('10% off yearly'),
            points: [
              (T.t('All app features'), true),
              (T.t('Share PDF bills from your phone'), true),
              (T.t('No automatic WhatsApp messages'), false),
            ],
          ),
          if (_tierShown('standard')) _planCard(
            tier: 'standard',
            subtitle: T.t('Up to 300 customers'),
            price: '₹${_yearly ? (_standardPrice * 0.85).round() : _standardPrice}',
            strikePrice: _yearly ? '₹$_standardPrice' : null,
            unit: T.t('/ month'),
            tag: T.t('Most popular'),
            yearlyNote: T.t('15% off yearly'),
            points: [
              (T.t('Everything in Starter'), true),
              (T.t('Monthly bill on WhatsApp to every customer'), true),
            ],
            extra: _tier == 'standard'
                ? _addonBox([
                    _option(T.t('Weekly WhatsApp bills (+₹100 / month)'), _weekly,
                        (v) => _weekly = v),
                  ])
                : null,
          ),
          _planCard(
            tier: 'custom',
            subtitle: T.t('301 customers or more'),
            pricePrefix: T.t('From'),
            price: '₹99',
            unit: T.t('per 100 customers'),
            yearlyNote: T.t('2 months free yearly'),
            points: [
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

  /// Monthly / Yearly pill switch.
  Widget _billingToggle() {
    Widget segment(bool yearly, String label, {String? badge}) {
      final on = _yearly == yearly;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _change(() => _yearly = yearly),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                color: on ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: on
                    ? const [BoxShadow(color: Color(0x1a000000), blurRadius: 6, offset: Offset(0, 2))]
                    : null,
              ),
              // Scales down a little on narrow phones with large text instead of cutting the badge.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        maxLines: 1,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                            color: on ? _ink : _muted)),
                    if (badge != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(20)),
                        child: Text(badge,
                            maxLines: 1,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xffe4ebe6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        segment(false, T.t('Monthly')),
        segment(true, T.t('Yearly'), badge: T.t('Save more')),
      ]),
    );
  }

  Widget _payBar(Map<String, dynamic>? q) {
    final invalid = _invalidReason;
    final blocked = q?['blocked'] as String?;
    final error = invalid ?? _quoteError ?? (blocked == null ? null : T.t(blocked));
    final savings = (q?['periodSavings'] as num?)?.round() ?? 0;
    // Unused value of the current plan, already taken off what is paid now.
    final credit = (q?['credit'] as num?) ?? 0;
    final quota = (q?['quota'] as num?)?.toInt() ?? 0;
    final loading = q == null && error == null;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(color: Color(0x1a000000), blurRadius: 16, offset: Offset(0, -4))
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${T.t(_tierName(_tier))} · ${_yearly ? T.t('Yearly') : T.t('Monthly')}',
                            style: const TextStyle(fontSize: 12, color: _muted)),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(error,
                                style: TextStyle(
                                    color: Colors.red.shade700,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600)),
                          )
                        else if (loading)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: PlanSkeleton(lines: [0.9, 0.6]),
                          )
                        else ...[
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text.rich(TextSpan(children: [
                              if (credit > 0)
                                TextSpan(
                                    text: '${_inr(q!['periodPrice'])} ',
                                    style: const TextStyle(
                                        fontSize: 14,
                                        color: _muted,
                                        decoration: TextDecoration.lineThrough,
                                        decorationColor: _muted)),
                              TextSpan(
                                  text: _inr(q!['payNow'] ?? q['periodPrice']),
                                  style: const TextStyle(
                                      fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                              TextSpan(
                                  text: '  ${_yearly ? T.t('for 1 year') : T.t('for 1 month')}',
                                  style: const TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w600, color: _muted)),
                            ])),
                          ),
                          if (_yearly && q['price'] != null)
                            Text('${_inr(q['price'])} ${T.t('/ month')}',
                                style: const TextStyle(
                                    fontSize: 13, color: _ink2, fontWeight: FontWeight.w600)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (_quoteError != null && invalid == null)
                    TextButton(onPressed: _refreshQuote, child: Text(T.t('Retry')))
                  else
                    FilledButton.icon(
                      onPressed: q == null || blocked != null || _paying ? null : _pay,
                      icon: _paying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(LucideIcons.lock, size: 16),
                      label: Text(T.t(_paying ? 'Starting...' : 'Pay now')),
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        // The app theme's minimumSize is full width (Size.fromHeight); inside this
                        // Row that is infinite and breaks layout, which release builds show as a blank page.
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                ],
              ),
              if (error == null && !loading && (savings > 0 || quota > 0 || credit > 0)) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (credit > 0)
                      _payChip(LucideIcons.wallet, '${T.t('Current plan credit')} −${_inr(credit)}',
                          bg: const Color(0xfffff4e0), fg: const Color(0xff92400e)),
                    if (savings > 0)
                      _payChip(LucideIcons.badgePercent, '${T.t('You save')} ${_inr(savings)}',
                          bg: const Color(0xffdcf3e5), fg: const Color(0xff17603d)),
                    if (quota > 0)
                      _payChip(LucideIcons.messageCircle,
                          '${_inr(quota, symbol: false)} ${T.t('messages / month')}',
                          bg: const Color(0xffeef2f7), fg: _ink2),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _payChip(IconData icon, String text, {required Color bg, required Color fg}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
        ]),
      );

  /// Indian digit grouping: 123600 -> ₹1,23,600.
  static String _inr(Object? v, {bool symbol = true}) {
    final n = (v is num ? v : num.tryParse('$v') ?? 0).round();
    var s = n.abs().toString();
    if (s.length > 3) {
      final last3 = s.substring(s.length - 3);
      var rest = s.substring(0, s.length - 3);
      final parts = <String>[];
      while (rest.length > 2) {
        parts.insert(0, rest.substring(rest.length - 2));
        rest = rest.substring(0, rest.length - 2);
      }
      if (rest.isNotEmpty) parts.insert(0, rest);
      s = '${parts.join(',')},$last3';
    }
    return '${n < 0 ? '-' : ''}${symbol ? '₹' : ''}$s';
  }

  Widget _option(String label, bool value, void Function(bool) set, {bool locked = false}) =>
      CheckboxListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        activeColor: _green,
        value: value,
        onChanged: locked ? null : (v) => _change(() => set(v ?? false)),
        title: Text(label, style: const TextStyle(fontSize: 13.5, color: _ink2)),
      );

  /// Tinted box for a selected plan's options (a Material, so the checkbox rows' ripples show).
  Widget _addonBox(List<Widget> children) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: _tint,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffd3e8da)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
      );

  Widget _customOptions() {
    final n = int.tryParse(_customers.text.trim());
    final error = _customError(n);
    void setCount(int v) {
      _customers.text = '$v';
      _customers.selection = TextSelection.collapsed(offset: _customers.text.length);
      _change(() {});
    }

    Widget step(IconData icon, String tooltip, VoidCallback? onTap) => SizedBox(
          width: 44,
          height: 44,
          child: IconButton.outlined(
            tooltip: tooltip,
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            style: IconButton.styleFrom(
              foregroundColor: _green,
              side: const BorderSide(color: Color(0xffb7d8c3)),
              backgroundColor: Colors.white,
            ),
          ),
        );

    return _addonBox([
      const SizedBox(height: 4),
      Text(T.t('Number of customers'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
      const SizedBox(height: 8),
      Row(children: [
        step(LucideIcons.minus, T.t('Fewer'),
            n != null && n > _customMin ? () => setCount(n - 50 < _customMin ? _customMin : n - 50) : null),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _customers,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: error != null ? Colors.red.shade400 : const Color(0xffb7d8c3)),
              ),
            ),
            onChanged: (_) => _change(() {}),
          ),
        ),
        const SizedBox(width: 8),
        step(LucideIcons.plus, T.t('More'),
            () => setCount(n == null || n < _customMin ? _customMin : n + 50)),
      ]),
      const SizedBox(height: 6),
      Text(error ?? T.t('Custom plans start at 301 customers.'),
          style: TextStyle(
              fontSize: 12,
              color: error != null ? Colors.red.shade700 : _muted,
              fontWeight: error != null ? FontWeight.w600 : FontWeight.w400)),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final v in const [400, 500, 750, 1000])
          ChoiceChip(
            label: Text('$v'),
            selected: n == v,
            showCheckmark: false,
            selectedColor: const Color(0xffcfe9d8),
            backgroundColor: Colors.white,
            side: const BorderSide(color: Color(0xffd3e8da)),
            labelStyle: TextStyle(
                fontWeight: n == v ? FontWeight.w800 : FontWeight.w600,
                color: n == v ? _green : _ink2),
            onSelected: (_) => setCount(v),
          ),
      ]),
      const Divider(height: 24),
      Text(T.t('WhatsApp messages to send'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
      _option(T.t('Monthly bill (always included)'), true, (_) {}, locked: true),
      _option(T.t('Bi-weekly bill (15th)'), _biweekly, (v) => _biweekly = v),
      _option(T.t('Weekly bills'), _weekly, (v) => _weekly = v),
      _option(T.t('Daily milk message'), _daily, (v) => _daily = v),
      _option(T.t('QR on monthly bill to pay you directly'), _qr, (v) => _qr = v),
    ]);
  }

  int get _standardPrice => _tier == 'standard' && _weekly ? 399 : 299;

  Widget _planCard({
    required String tier,
    required String subtitle,
    required String price,
    required String unit,
    required List<(String, bool)> points,
    String? strikePrice,
    String? pricePrefix,
    String? tag,
    String? yearlyNote,
    Widget? extra,
  }) {
    final selected = _tier == tier;
    final current = _currentTier == tier;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? _green : _line, width: selected ? 2 : 1),
          boxShadow: [
            selected
                ? const BoxShadow(color: Color(0x262d7a55), blurRadius: 18, offset: Offset(0, 6))
                : const BoxShadow(color: Color(0x0d000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _change(() => _tier = tier),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 2), child: _RadioDot(on: selected)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(T.t(_tierName(tier)),
                                    style: const TextStyle(
                                        fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                                if (current) _Tag(T.t('Current plan'), filled: false, icon: LucideIcons.badgeCheck),
                                if (tag != null && !current) _Tag(tag, icon: LucideIcons.star),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(subtitle, style: const TextStyle(fontSize: 13, color: _muted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 112),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (pricePrefix != null)
                              Text(pricePrefix, style: const TextStyle(fontSize: 11, color: _muted)),
                            if (strikePrice != null)
                              Text(strikePrice,
                                  style: const TextStyle(
                                      fontSize: 13,
                                      color: _muted,
                                      decoration: TextDecoration.lineThrough,
                                      decorationColor: _muted)),
                            Text(price,
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w800, color: _green, height: 1.1)),
                            Text(unit,
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontSize: 11, color: _muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_yearly && yearlyNote != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10, left: 34),
                      child: _Tag(yearlyNote, filled: false, icon: LucideIcons.tag),
                    ),
                  const SizedBox(height: 12),
                  for (final (text, on) in points)
                    Padding(
                      padding: const EdgeInsets.only(left: 34, bottom: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(
                              color: on ? const Color(0xffe3f2e8) : const Color(0xfff1f5f9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(on ? LucideIcons.check : LucideIcons.x,
                                size: 12, color: on ? _green : const Color(0xff94a3b8)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(text,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.3,
                                    color: on ? _ink2 : const Color(0xff94a3b8))),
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
      ),
    );
  }
}

/// Plan card selector: filled green with a tick when chosen.
class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? _green : Colors.white,
          border: Border.all(color: on ? _green : const Color(0xffcbd5e1), width: 2),
        ),
        child: on ? const Icon(LucideIcons.check, size: 13, color: Colors.white) : null,
      );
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

/// "Please wait" card shown while checkout opens and while a payment is being confirmed.
class _PaymentWaitDialog extends StatelessWidget {
  const _PaymentWaitDialog({required this.title, this.paid = false});

  final String title;

  /// True once Razorpay reported the payment: shows a "Payment received" tick.
  final bool paid;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (paid) ...[
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.check_circle, color: _green, size: 20),
                    const SizedBox(width: 6),
                    Text(T.t('Payment received'),
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _green)),
                  ]),
                  const SizedBox(height: 18),
                ],
                const DairyMilkLoader(size: 64, showText: false),
                const SizedBox(height: 16),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff7e6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xfffcd9a0)),
                  ),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(LucideIcons.hourglass, size: 18, color: Color(0xffb45309)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        T.t('Your plan is not active yet. Please wait and do not close the app.'),
                        style: const TextStyle(fontSize: 13, color: Color(0xff92400e), height: 1.35),
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Shown once the server has turned the new plan on: an animated tick, what they bought and until when.
class _ActivatedDialog extends StatefulWidget {
  const _ActivatedDialog({required this.plan});

  final Map<String, dynamic> plan;

  @override
  State<_ActivatedDialog> createState() => _ActivatedDialogState();
}

class _ActivatedDialogState extends State<_ActivatedDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();

  // Staged: the badge pops in, the tick and rings follow, then the details slide up.
  late final _badge = CurvedAnimation(parent: _c, curve: const Interval(0, 0.45, curve: Curves.elasticOut));
  late final _tick = CurvedAnimation(parent: _c, curve: const Interval(0.25, 0.6, curve: Curves.easeOut));
  late final _rings = CurvedAnimation(parent: _c, curve: const Interval(0.25, 1, curve: Curves.easeOut));
  late final _details = CurvedAnimation(parent: _c, curve: const Interval(0.5, 1, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final tier = {'starter': 'Starter', 'standard': 'Standard'}[plan['tier']] ?? 'Custom';
    final renews = DateTime.tryParse('${plan['renewsAt']}')?.toLocal();
    final quota = (plan['quota'] as num?)?.toInt() ?? 0;
    final yearly = plan['periodMonths'] == 12;
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 120,
              height: 120,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Stack(alignment: Alignment.center, children: [
                  // Two rings ripple out once behind the badge.
                  for (final delay in const [0.0, 0.3])
                    Builder(builder: (context) {
                      // 0 → 1 over this ring's share of the animation, then gone.
                      final p = ((_rings.value - delay) / (1 - delay)).clamp(0.0, 1.0);
                      return Opacity(
                      opacity: p > 0 ? 1 - p : 0,
                      child: Container(
                        width: 70 + 50 * p,
                        height: 70 + 50 * p,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: _green.withValues(alpha: 0.35), width: 2),
                        ),
                      ),
                    );
                    }),
                  Transform.scale(
                    scale: _badge.value,
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xff3fa36f), _green],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [BoxShadow(color: Color(0x552d7a55), blurRadius: 18, offset: Offset(0, 6))],
                      ),
                      child: CustomPaint(painter: _TickPainter(_tick.value)),
                    ),
                  ),
                ]),
              ),
            ),
            FadeTransition(
              opacity: _details,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(_details),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(height: 6),
                  Text(T.t('Payment successful!'),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
                  const SizedBox(height: 4),
                  Text(T.t('Plan activated'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                  const SizedBox(height: 6),
                  Text(T.t('Thank you! Your new plan is active now.'),
                      textAlign: TextAlign.center, style: const TextStyle(color: _muted, height: 1.35)),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xfff0f9f3),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xffcfe8da)),
                    ),
                    child: Column(children: [
                      Row(children: [
                        const Icon(LucideIcons.crown, size: 20, color: _green),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${T.t(tier)} ${T.t('Plan')}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _ink)),
                        ),
                        _Tag(T.t(yearly ? 'Yearly' : 'Monthly'), filled: false),
                      ]),
                      const Divider(height: 20, color: Color(0xffcfe8da)),
                      if (plan['customers'] != null)
                        _row(LucideIcons.users, '${plan['customers']} ${T.t('customers')}'),
                      if (quota > 0) _row(LucideIcons.messageCircle, '$quota ${T.t('messages / month')}'),
                      if (renews != null)
                        _row(LucideIcons.calendarCheck,
                            '${T.t('Renews on')} ${_two(renews.day)}/${_two(renews.month)}/${renews.year}',
                            bold: true),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(T.t('Done'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  Widget _row(IconData icon, String text, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(icon, size: 16, color: _muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14,
                    color: bold ? _ink : _ink2,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
          ),
        ]),
      );
}

/// White tick drawn stroke by stroke as [progress] goes 0 → 1.
class _TickPainter extends CustomPainter {
  _TickPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = Path()
      ..moveTo(w * 0.28, w * 0.52)
      ..lineTo(w * 0.44, w * 0.67)
      ..lineTo(w * 0.73, w * 0.36);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0)),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.085
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.progress != progress;
}
