import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

const _green = Color(0xff2d7a55);
const _ink = Color(0xff1f2937);
const _muted = Color(0xff64748b);
const _line = Color(0xffe2e8f0);
const _ink2 = Color(0xff334155);
const _page = Color(0xfff3f6f4);
const _tint = Color(0xfff4faf6);

/// Pick Starter / Standard / Custom and pay with Razorpay. Prices come from the server.
class PlansScreen extends ConsumerStatefulWidget {
  const PlansScreen({super.key}) : messagesOnly = false;

  /// Settings > Need more messages?: the balance and the extra message packs. It shares this
  /// screen's payment flow (checkout, confirmation, success card).
  const PlansScreen.messages({super.key}) : messagesOnly = true;

  final bool messagesOnly;

  @override
  ConsumerState<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends ConsumerState<PlansScreen> with ResumeRefreshMixin {
  DashboardNotifier get _dash => ref.read(dashboardProvider.notifier);
  Map<String, dynamic> get _plan => ref.read(dashboardProvider).plan;

  /// Prices and credit may have changed (plan bought on another phone): fetch them again.
  @override
  void onAppResumed() {
    _dash.loadSettings();
    if (widget.messagesOnly) return;
    _api.clearPlanQuotes();
    _refreshQuote();
  }

  Razorpay? _razorpay; // null on web: razorpay_flutter has no web support
  String _tier = 'standard';
  bool _yearly = false;
  int _customCount = _customMin; // Custom plan: 300, 400, 500...
  int? _pendingTopup; // extra messages being paid for, until Razorpay answers
  Map<String, dynamic>? _quote;
  Map<String, dynamic>? _quotedFor; // selection _quote was priced for
  String? _quoteError;
  Timer? _debounce;

  ApiService get _api => _dash.api;

  static const _rank = {'starter': 1, 'standard': 2, 'custom': 3};

  /// On an active paid plan, plans only go up: lower tiers are hidden (the server blocks them too).
  bool _tierShown(String tier) {
    final cur = _currentTier;
    return cur == null || (_rank[tier] ?? 3) >= (_rank[cur] ?? 0);
  }

  /// On an active yearly plan, monthly is hidden until it ends.
  bool get _onYearly => _currentTier != null && _plan['periodMonths'] == 12;

  /// Active plan's tier, so its card can say "Current plan".
  String? get _currentTier => _plan['status'] == 'active'
      ? '${_plan['tier']}'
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
    final count = ref.read(dashboardProvider).customers.length;
    _customCount = count > _customMin ? ((count + 99) ~/ 100) * 100 : _customMin;
    // Open on the user's own plan, so "Change plan" starts from what they have
    // and its price (fetched at app start) is on screen at once.
    final start = ref.read(dashboardProvider).currentPlanSelection;
    _tier = '${start['tier']}';
    _yearly = start['periodMonths'] == 12;
    if (_tier == 'custom') _customCount = (start['customers'] as num?)?.toInt() ?? _customCount;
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
    if (widget.messagesOnly) return; // no plan prices on the messages page
    _refreshQuote();
    // Warm the prices one tap away, so switching plan or period shows a price at once.
    try {
      for (final s in [
        for (final t in ['starter', 'standard'])
          if (t != _tier) {'tier': t, 'periodMonths': _yearly ? 12 : 1},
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
    ResumeRefresh.paymentInProgress = false;
    _razorpay?.clear();
    _debounce?.cancel();
    super.dispose();
  }

  Map<String, dynamic> get _selection => {
        'tier': _tier,
        'periodMonths': _yearly ? 12 : 1,
        if (_tier == 'custom') 'customers': _customCount,
      };

  void _change(VoidCallback update) {
    HapticFeedback.selectionClick();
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
      _pendingTopup = null;
      ResumeRefresh.paymentInProgress = true; // Razorpay puts the app in the background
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
    ResumeRefresh.paymentInProgress = false;
    if (!_handledPayments.add(r.paymentId ?? '')) return;
    // One "please wait" card from "payment done" until the new plan is on screen.
    final topup = _pendingTopup;
    _showWait(T.t(topup != null ? 'Adding your messages...' : 'Activating your plan...'), paid: true);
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
        await _dash.loadSettings();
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
      builder: (ctx) => _ActivatedDialog(plan: _plan, topupMessages: topup),
    );
    // A top-up keeps the plans screen open; a new plan returns to Settings.
    if (topup != null) {
      _pendingTopup = null;
      if (mounted) setState(() {});
    } else if (mounted) {
      closePage();
    }
  }

  void _onError(PaymentFailureResponse r) {
    ResumeRefresh.paymentInProgress = false;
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

  /// Custom monthly price, as on the server: ₹1 a customer less ₹1 (300 -> ₹299, 400 -> ₹399).
  int get _customMonthly => _customCount - 1;

  /// Full amount for the billing period: the monthly price, or 12 months less 10% (as the server rounds it).
  int _periodAmount(int monthly) => _yearly ? (monthly * 12 * 0.9).round() : monthly;

  /// Custom plans are 300, 400, 500... customers at ₹1 and 1 WhatsApp message each.
  static const _customMin = 300;
  static final _customChoices = [for (var n = 300; n <= 5000; n += 100) n];

  /// Why the current selection cannot be priced or paid, or null (the dropdown only offers valid counts).
  String? get _invalidReason => null;

  @override
  Widget build(BuildContext context) {
    ref.watch(dashboardProvider.select((s) => s.plan)); // current-plan badge follows reloads
    if (widget.messagesOnly) return _messagesPage();
    // Only trust a quote priced for what is on screen now (fresh, or cached earlier).
    final q = _invalidReason != null
        ? null
        : mapEquals(_quotedFor, _selection)
            ? _quote
            : _api.cachedPlanQuote(_selection);
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(title: AppHeaderTitle(icon: LucideIcons.crown, child: Text(T.t('Choose a plan')))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (!_onYearly) ...[
            _billingToggle(),
            const SizedBox(height: 16),
          ],
          if (_tierShown('starter')) _planCard(
            tier: 'starter',
            subtitle: T.t('Up to 100 customers'),
            // Yearly: the per-month yearly price, with the monthly price struck through.
            price: _inr(_periodAmount(99)),
            strikePrice: _yearly ? _inr(99 * 12) : null,
            unit: T.t(_yearly ? '/ year' : '/ month'),
            points: [
              (T.t('100 WhatsApp messages / month'), true),
              (T.t('Daily, weekly, bi-weekly or monthly: send any message'), true),
              (T.t('All app features'), true),
            ],
          ),
          if (_tierShown('standard')) _planCard(
            tier: 'standard',
            subtitle: T.t('Up to 200 customers'),
            price: _inr(_periodAmount(199)),
            strikePrice: _yearly ? _inr(199 * 12) : null,
            unit: T.t(_yearly ? '/ year' : '/ month'),
            tag: T.t('Most popular'),
            points: [
              (T.t('200 WhatsApp messages / month'), true),
              (T.t('Daily, weekly, bi-weekly or monthly: send any message'), true),
              (T.t('All app features'), true),
            ],
          ),
          _planCard(
            tier: 'custom',
            subtitle: T.t('300 customers or more'),
            // ₹1 per customer less ₹1 (300 -> ₹299): the full amount for the chosen customers.
            price: _inr(_periodAmount(_customMonthly)),
            strikePrice: _yearly ? _inr(_customMonthly * 12) : null,
            unit: '${_inr(_customCount, symbol: false)} ${T.t('customers')} ${T.t(_yearly ? '/ year' : '/ month')}',
            points: [
              (T.t('1 WhatsApp message per customer / month'), true),
              (T.t('Daily, weekly, bi-weekly or monthly: send any message'), true),
            ],
            extra: _tier == 'custom' ? _customOptions() : null,
          ),
          if (_isDevBuild) _resetForTesting(),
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

  /// Bottom bar: just the Pay now button (amount on it). A short line above only for credit or errors.
  Widget _payBar(Map<String, dynamic>? q) {
    final invalid = _invalidReason;
    final blocked = q?['blocked'] as String?;
    final error = invalid ?? _quoteError ?? (blocked == null ? null : T.t(blocked));
    // Unused value of the current plan, already taken off what is paid now.
    final credit = (q?['credit'] as num?) ?? 0;
    final payNow = q?['payNow'] ?? q?['periodPrice'];
    // Same plan as now: a renewal at full price, added after the current period ends.
    final renewFrom = q?['renewal'] == true
        ? DateTime.tryParse('${q?['startsAt']}')?.toLocal()
        : null;
    final loading = q == null && error == null;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [BoxShadow(color: Color(0x1a000000), blurRadius: 16, offset: Offset(0, -4))],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(error,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.red.shade700, fontSize: 12.5, fontWeight: FontWeight.w600)),
                )
              else if (renewFrom != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                      '${T.t('Renewal: starts after your current plan, on')} ${renewFrom.day.toString().padLeft(2, '0')}/${renewFrom.month.toString().padLeft(2, '0')}/${renewFrom.year}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xff166534), fontSize: 12.5, fontWeight: FontWeight.w600)),
                )
              else if (credit > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${T.t('Current plan credit')} −${_inr(credit)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xff92400e), fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              if (_quoteError != null && invalid == null)
                AppButton.outline(label: T.t('Retry'), icon: LucideIcons.refreshCw, onPressed: _refreshQuote)
              else
                AppButton(
                  label: _paying
                      ? T.t('Starting...')
                      : payNow == null
                          ? T.t('Pay now')
                          : '${T.t('Pay now')} · ${_inr(payNow)}',
                  icon: LucideIcons.lock,
                  loading: _paying || loading,
                  onPressed: q == null || blocked != null ? null : _pay,
                ),
            ],
          ),
        ),
      ),
    );
  }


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

  /// Custom plan size: a dropdown of 300, 400, 500... customers; messages follow the count.
  Widget _customOptions() {
    final choices = {..._customChoices, _customCount}.toList()..sort();
    return _addonBox([
      const SizedBox(height: 4),
      Text(T.t('Number of customers'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
      const SizedBox(height: 8),
      DropdownButtonFormField<int>(
        initialValue: _customCount,
        isExpanded: true,
        menuMaxHeight: 320,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xffb7d8c3)),
          ),
        ),
        items: [
          for (final n in choices)
            DropdownMenuItem(
              value: n,
              child: Text('${_inr(n, symbol: false)} ${T.t('customers')}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
            ),
        ],
        onChanged: (v) {
          if (v != null) _change(() => _customCount = v);
        },
      ),
      const SizedBox(height: 8),
      Text(
          '${_inr(_customMonthly)} ${T.t('/ month')}  ·  ${_inr(_customCount, symbol: false)} ${T.t('WhatsApp messages / month')}',
          style: const TextStyle(fontSize: 12.5, color: _muted)),
    ]);
  }

  // ---- Extra messages (top-up) ----

  static const _topupPacks = [100, 500, 1000, 2000];
  static const _topupRate = 0.25; // ₹ per message; the server prices the order the same way
  int _topupPick = 500;

  /// Extra messages can be bought while a plan or the free trial is running.
  bool get _canTopUp => const ['active', 'trial'].contains(_plan['status']);

/// Settings > Need more messages?: what is left this month, the packs, and a Buy bar.
  Widget _messagesPage() {
    final plan = _plan;
    final quota = (plan['quota'] as num?)?.toInt() ?? 0;
    final used = (plan['used'] as num?)?.toInt() ?? 0;
    final left = (quota - used).clamp(0, quota);
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(
        title: AppHeaderTitle(icon: LucideIcons.messageSquarePlus, child: Text(T.t('WhatsApp messages'))),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _Entrance(order: 0, child: _balanceCard(left: left, used: used, quota: quota)),
          const SizedBox(height: 22),
          if (_canTopUp) ...[
            _Entrance(
              order: 1,
              child: Text(T.t('Choose a pack'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
            ),
            const SizedBox(height: 10),
            _Entrance(
              order: 2,
              child: Column(children: [
                for (var row = 0; row < _topupPacks.length; row += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Expanded(child: _packTile(_topupPacks[row])),
                        const SizedBox(width: 10),
                        Expanded(child: _packTile(_topupPacks[row + 1])),
                      ]),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            _Entrance(
              order: 3,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(LucideIcons.info, size: 16, color: _muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      T.t('Buy extra WhatsApp messages at ₹0.25 each. Unused messages carry over to the next month.'),
                      style: const TextStyle(fontSize: 12.5, color: _muted, height: 1.35)),
                ),
              ]),
            ),
          ] else
            _Entrance(
              order: 1,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _line),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(T.t('Your plan has ended. Renew it first, then buy extra messages.'),
                      style: const TextStyle(fontSize: 14, color: _ink2, height: 1.4)),
                  const SizedBox(height: 12),
                  AppButton(
                    label: T.t('Choose a plan'),
                    icon: LucideIcons.creditCard,
                    size: AppButtonSize.medium,
                    onPressed: () => openPage(() => const PlansScreen()),
                  ),
                ]),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _canTopUp ? _topupBar() : null,
    );
  }

  /// Green card: messages left this month, and how many of the month's messages are used.
  Widget _balanceCard({required int left, required int used, required int quota}) {
    final ratio = quota == 0 ? 0.0 : (used / quota).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff1b4d36), _green],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x332d7a55), blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(LucideIcons.messageCircle, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(T.t('Messages this month'),
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          ),
        ]),
        const SizedBox(height: 14),
        // The number counts up when the page opens and again after a purchase.
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: left.toDouble()),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Text.rich(TextSpan(children: [
            TextSpan(
                text: _inr(v, symbol: false),
                style: const TextStyle(
                    fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1)),
            TextSpan(
                text: '  ${T.t('messages left')}',
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          ])),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            color: Colors.white,
            backgroundColor: Colors.white.withValues(alpha: 0.2),
          ),
        ),
        const SizedBox(height: 8),
        Text('${T.t('WhatsApp messages used')}: $used / $quota',
            style: TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.8))),
      ]),
    );
  }

  /// One pack: the message count and its price; the chosen one is tinted with a tick.
  Widget _packTile(int messages) {
    final on = _topupPick == messages;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _topupPick = messages);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            decoration: BoxDecoration(
              color: on ? _tint : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: on ? _green : _line, width: on ? 2 : 1),
              boxShadow: on
                  ? const [BoxShadow(color: Color(0x1f2d7a55), blurRadius: 12, offset: Offset(0, 4))]
                  : null,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_inr(messages, symbol: false),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                  Text(T.t('messages'), style: const TextStyle(fontSize: 12.5, color: _muted)),
                  const SizedBox(height: 10),
                  Text(_inr(messages * _topupRate),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _green)),
                ]),
              ),
              _RadioDot(on: on),
            ]),
          ),
        ),
      ),
    );
  }

  /// Bottom bar of the messages page: Buy the chosen pack.
  Widget _topupBar() => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: [BoxShadow(color: Color(0x1a000000), blurRadius: 16, offset: Offset(0, -4))],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppButton(
                  label: _paying
                      ? T.t('Starting...')
                      : '${T.t('Buy')} ${_inr(_topupPick, symbol: false)} ${T.t('messages')} · ${_inr(_topupPick * _topupRate)}',
                  icon: LucideIcons.lock,
                  loading: _paying,
                  onPressed: _paying ? null : () => _buyTopup(_topupPick),
                ),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(LucideIcons.shieldCheck, size: 13, color: _muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(T.t('Secure payment by Razorpay: UPI, cards, net banking'),
                        style: const TextStyle(fontSize: 11.5, color: _muted)),
                  ),
                ]),
              ],
            ),
          ),
        ),
      );

  /// Dev (test) builds only: the server also refuses the reset outside the test server.
  static const _isDevBuild = bool.hasEnvironment('API_BASE_URL');

  Widget _resetForTesting() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppButton.danger(
          label: T.t('Reset plan (testing)'),
          icon: LucideIcons.rotateCcw,
          size: AppButtonSize.small,
          onPressed: _paying ? null : _confirmReset,
        ),
      );

  Future<void> _confirmReset() async {
    final ok = await showAppConfirm(
      context,
      title: T.t('Reset plan (testing)'),
      message: T.t(
          'This removes your plan and extra messages and starts a new 30-day free trial, so you can test buying again. Only works on the test server.'),
      icon: LucideIcons.rotateCcw,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Reset'),
    );
    if (!ok || !mounted) return;
    setState(() => _paying = true);
    try {
      await _api.resetPlanForTesting();
      _api.clearPlanQuotes();
      await _dash.loadSettings();
      if (!mounted) return;
      setState(() {
        _tier = 'standard';
        _yearly = false;
        _quote = null;
        _quotedFor = null;
      });
      _refreshQuote();
      _snack(T.t('Plan reset. Free trial started again.'));
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _buyTopup(int messages) async {
    if (_razorpay == null) {
      _snack(T.t('Plan payment works in the Android app. Contact us to upgrade.'));
      return;
    }
    if (_paying) return;
    setState(() => _paying = true);
    _showWait(T.t('Opening secure payment...'));
    try {
      final order = await _api.createTopupOrder(messages);
      _hideWait();
      _pendingTopup = messages;
      ResumeRefresh.paymentInProgress = true; // Razorpay puts the app in the background
      _razorpay!.open({
        'key': order['key_id'],
        'order_id': order['order_id'],
        'amount': order['amount'],
        'currency': order['currency'],
        'name': 'Dairy Desk',
        'description': '$messages ${T.t('extra WhatsApp messages')}',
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

  Widget _planCard({
    required String tier,
    required String subtitle,
    required String price,
    required String unit,
    required List<(String, bool)> points,
    String? strikePrice,
    String? pricePrefix,
    String? tag,
    Widget? extra,
  }) {
    final selected = _tier == tier;
    // Current only on the billing period the plan was bought for: a monthly Starter is not the yearly one.
    final current = _currentTier == tier && (_plan['periodMonths'] == 12) == _yearly;
    final (icon, colors) = switch (tier) {
      'starter' => (LucideIcons.sprout, const [Color(0xff34d399), Color(0xff059669)]),
      'standard' => (LucideIcons.rocket, const [Color(0xff2d7a55), Color(0xff0f766e)]),
      _ => (LucideIcons.building2, const [Color(0xff6366f1), Color(0xff4338ca)]),
    };
    return _Entrance(
      order: const {'starter': 0, 'standard': 1, 'custom': 2}[tier] ?? 0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        // The picked plan lifts slightly; the others settle back.
        child: AnimatedScale(
          scale: selected ? 1.0 : 0.98,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          // Gradient ring when picked: the outer box is the border, the inner one the card.
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: EdgeInsets.all(selected ? 2 : 1),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: selected ? [colors[0], colors[1]] : const [_line, _line],
              ),
              boxShadow: [
                selected
                    ? BoxShadow(color: colors[1].withValues(alpha: 0.22), blurRadius: 22, offset: const Offset(0, 8))
                    : const BoxShadow(color: Color(0x0a000000), blurRadius: 8, offset: Offset(0, 2)),
              ],
            ),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(selected ? 20 : 21),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _change(() => _tier = tier),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: colors,
                              ),
                              boxShadow: [
                                BoxShadow(color: colors[1].withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4)),
                              ],
                            ),
                            child: Icon(icon, size: 21, color: Colors.white),
                          ),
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
                                            fontSize: 17, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.2)),
                                    if (current) _Tag(T.t('Current plan'), filled: false, icon: LucideIcons.badgeCheck),
                                    if (tag != null && !current) _Tag(tag, icon: LucideIcons.sparkles),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(subtitle, style: const TextStyle(fontSize: 13, color: _muted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _RadioDot(on: selected),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Price panel: amount and period on the left, yearly saving on the right.
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: selected ? _tint : const Color(0xfff8fafc),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (pricePrefix != null)
                                    Text(pricePrefix, style: const TextStyle(fontSize: 11, color: _muted)),
                                  // Monthly <-> yearly prices slide and fade instead of jumping.
                                  _Swap(
                                    child: Text(price,
                                        key: ValueKey('price$price'),
                                        style: TextStyle(
                                            fontSize: 26,
                                            fontWeight: FontWeight.w800,
                                            color: selected ? colors[1] : _ink,
                                            letterSpacing: -0.5,
                                            height: 1.1)),
                                  ),
                                  Text(unit, style: const TextStyle(fontSize: 12, color: _muted)),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                // Yearly: a "10% off" badge over the struck yearly list price.
                                _Swap(
                                  child: strikePrice == null
                                      ? const SizedBox.shrink(key: ValueKey('no-badge'))
                                      : Container(
                                          key: const ValueKey('badge'),
                                          margin: const EdgeInsets.only(bottom: 3),
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(colors: [Color(0xfff59e0b), Color(0xffea580c)]),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(T.t('10% off'),
                                              style: const TextStyle(
                                                  color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800)),
                                        ),
                                ),
                                _Swap(
                                  child: strikePrice == null
                                      ? const SizedBox.shrink(key: ValueKey('no-strike'))
                                      : Text(strikePrice,
                                          key: ValueKey('strike$strikePrice'),
                                          style: const TextStyle(
                                              fontSize: 13,
                                              color: _muted,
                                              decoration: TextDecoration.lineThrough,
                                              decorationColor: _muted)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (final (text, on) in points)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(on ? LucideIcons.circleCheck : LucideIcons.circleX,
                                  size: 17, color: on ? colors[1] : const Color(0xff94a3b8)),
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
                      // Options of the selected plan open and close smoothly.
                      AnimatedSize(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: extra ?? const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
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
          color: filled ? null : const Color(0xffe8f5e9),
          gradient: filled ? const LinearGradient(colors: [Color(0xff2d7a55), Color(0xff0f766e)]) : null,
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
  const _ActivatedDialog({required this.plan, this.topupMessages});

  final Map<String, dynamic> plan;

  /// Set after buying extra messages: the dialog confirms them instead of a new plan.
  final int? topupMessages;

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
                  Text(T.t(widget.topupMessages != null ? 'Messages added' : 'Plan activated'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                  const SizedBox(height: 6),
                  Text(
                      widget.topupMessages != null
                          ? '${widget.topupMessages} ${T.t('extra WhatsApp messages added to your balance.')}'
                          : T.t('Thank you! Your new plan is active now.'),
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
                      if (quota > 0)
                        _row(LucideIcons.messageCircle,
                            '${plan['left'] ?? quota} ${T.t('messages left')}'),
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

/// Fades and slides between old and new [child] (give each a distinct key), e.g. prices.
class _Swap extends StatelessWidget {
  const _Swap({required this.child});

  final Widget child;
  static const alignment = Alignment.centerRight;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) =>
            Stack(alignment: alignment, children: [...previous, ?current]),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        child: child,
      );
}

/// Plays once when the screen opens: fades [child] in and lifts it, later for a higher [order].
class _Entrance extends StatelessWidget {
  const _Entrance({required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const step = 70, run = 320;
    final total = run + step * order;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(step * order / total, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
