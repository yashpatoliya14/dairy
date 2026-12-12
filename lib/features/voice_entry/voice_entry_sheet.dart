// Voice milk entry: tap the mic, say a customer name or number in English, Gujarati or Hindi,
// then pick the customer from the list and tap Default entry or Edit. Nothing saves by itself.
// The mic listens once per tap (it starts by itself when the sheet opens): it never restarts on
// its own, because each start beeps on many phones. The sheet stays open, entry after entry,
// until the user taps Cancel or presses back.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/voice_entry/voice_entry_parser.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/saved_tick.dart';

/// Opens the voice entry sheet from the bottom bar.
Future<void> showVoiceEntrySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Only Cancel or back close it: a stray tap or swipe must not cut the mic off mid-entry.
    isDismissible: false,
    enableDrag: false,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => VoiceEntrySheet(parentContext: context),
  );
}

/// One speech locale at a time is all Android offers. Indian English writes Gujarati and Hindi
/// names in Latin letters, which the parser matches by sound; when nothing is found the next try
/// listens in Hindi, then Gujarati.
const _locales = ['en_IN', 'hi_IN', 'gu_IN'];

/// After the phone's recognizer stops with words heard but no final result yet, this long is
/// given for the final words to arrive before the sentence is taken as it is.
const _lateFinal = Duration(milliseconds: 600);

/// Errors that listening again cannot fix: show them and wait for the user.
const _fatalErrors = {
  'error_permission',
  'error_insufficient_permissions',
  'error_language_not_supported',
  'error_language_unavailable',
};

/// idle: waiting for a tap on the mic; listening: one recognizer session is running.
enum _Stage { starting, listening, idle, result, error }

class VoiceEntrySheet extends ConsumerStatefulWidget {
  const VoiceEntrySheet({super.key, required this.parentContext});

  /// Context under the sheet, for the saved tick after the sheet closes.
  final BuildContext parentContext;

  @override
  ConsumerState<VoiceEntrySheet> createState() => _VoiceEntrySheetState();
}

class _VoiceEntrySheetState extends ConsumerState<VoiceEntrySheet> {
  static final SpeechToText _speech = SpeechToText();
  static bool _ready = false;
  static int _locale = 0;

  _Stage _stage = _Stage.starting;
  String _error = '';
  VoiceEntry? _entry;
  String? _savingId;

  /// Final words of this try, the phone's other guesses for them, and the live (partial) words.
  String _said = '', _partial = '';
  List<String> _alternates = const [];
  Timer? _settle;

  /// Shown under the mic: the last saved entry, or why the last try found nothing.
  String _note = '';
  bool _noteIsSaved = false;

  String get _heard => _said.isNotEmpty ? _said : _partial.trim();

  List<Map<String, dynamic>> get _customers => ref.read(dashboardProvider).customers;

  @override
  void initState() {
    super.initState();
    _listen(); // opening the sheet is the first tap
  }

  @override
  void dispose() {
    _settle?.cancel();
    _speech.cancel();
    super.dispose();
  }

  /// One try: listens until the user stops talking (or taps the mic), then shows who was named.
  Future<void> _listen() async {
    _settle?.cancel();
    setState(() {
      _stage = _Stage.starting;
      _said = _partial = '';
      _alternates = const [];
      _entry = null;
    });
    // Initialized once: doing it again on every try is what made the mic flicker.
    if (!_ready) {
      _ready = await _speech.initialize(onError: _onError, onStatus: _onStatus);
    }
    // initialize() keeps the first caller's listeners once it has worked: point them at this sheet.
    _speech
      ..errorListener = _onError
      ..statusListener = _onStatus;
    if (!mounted) return;
    if (!_ready) {
      setState(() {
        _stage = _Stage.error;
        _error = T.t('Voice entry needs microphone permission and Google speech on this phone.');
      });
      return;
    }
    if (_speech.isListening) await _speech.cancel();
    if (!mounted) return;
    setState(() => _stage = _Stage.listening);
    await _speech.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        localeId: _locales[_locale],
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        // Customer names help the recognizer spell them the way they are saved.
        contextualPhrases: _customers.map((c) => '${c['name'] ?? ''}').where((n) => n.isNotEmpty).take(200).toList(),
      ),
    );
  }

  /// Mic tapped while listening: stop now and use what was heard.
  void _stopListening() {
    if (_stage != _Stage.listening) return;
    if (_heard.isEmpty) {
      _speech.cancel();
      _waitForTap(T.t('Did not hear anything. Tap the mic and speak again.'));
    } else {
      _finish();
    }
  }

  /// Mic off; the user taps it to try again. [note] says why, when there is a reason.
  void _waitForTap([String? note]) {
    _settle?.cancel();
    _settle = null;
    if (!mounted) return;
    setState(() {
      _stage = _Stage.idle;
      _said = _partial = ''; // the note says what happened; the hint asks for a tap
      if (note != null) {
        _note = note;
        _noteIsSaved = false;
      }
    });
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _stage != _Stage.listening) return;
    if (_fatalErrors.contains(e.errorMsg)) {
      _settle?.cancel();
      setState(() {
        _stage = _Stage.error;
        _error = T.t('Voice entry needs microphone permission and Google speech on this phone.');
      });
      return;
    }
    final silence = e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout';
    if (_heard.isNotEmpty) {
      _finish();
    } else {
      _waitForTap(T.t(silence
          ? 'Did not hear anything. Tap the mic and speak again.'
          : 'Could not hear clearly. Please try again.'));
    }
  }

  void _onStatus(String s) {
    if (s != SpeechToText.doneStatus || !mounted || _stage != _Stage.listening) return;
    if (_said.isNotEmpty) {
      _finish();
    } else if (_partial.isNotEmpty) {
      // Stopped without a final result (yet): wait a moment for it, then use the live words.
      _settle?.cancel();
      _settle = Timer(_lateFinal, _finish);
    } else if (_settle == null) {
      _waitForTap(T.t('Did not hear anything. Tap the mic and speak again.'));
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted || _stage != _Stage.listening) return;
    if (r.finalResult) {
      _said = r.recognizedWords.trim();
      _alternates = [for (final a in r.alternates) a.recognizedWords];
      _finish();
    } else {
      setState(() => _partial = r.recognizedWords);
    }
  }

  /// The sentence is complete: stop the mic and show who it names.
  void _finish() {
    _settle?.cancel();
    _settle = null;
    if (!mounted || _stage != _Stage.listening) return;
    final said = _heard;
    _speech.cancel();
    if (said.isEmpty) {
      _waitForTap(T.t('Did not hear anything. Tap the mic and speak again.'));
      return;
    }
    _handle([said, ..._alternates]);
  }

  /// Parses each alternative transcript and keeps the first that names customers.
  void _handle(List<String> transcripts) {
    final entries = [
      for (final t in transcripts.where((t) => t.trim().isNotEmpty)) parseVoiceEntry(t, _customers),
    ];
    if (entries.isEmpty) {
      _waitForTap(T.t('Did not hear anything. Tap the mic and speak again.'));
      return;
    }
    final entry = entries.firstWhere((e) => e.customer != null,
        orElse: () => entries.firstWhere((e) => e.matches.isNotEmpty, orElse: () => entries.first));
    if (entry.matches.isEmpty) {
      // Nothing to pick from: say why; the next tap listens in the next language.
      _locale = (_locale + 1) % _locales.length;
      _waitForTap(entry.spokenName.isEmpty
          ? '“${entry.transcript}”: ${T.t('Say the customer name or number.')}'
          : '${T.t('No customer found for')} "${entry.spokenName}".');
      return;
    }
    setState(() {
      _stage = _Stage.result;
      _entry = entry;
    });
  }

  /// The customer's usual liters and price.
  double _defaultLiters(Map<String, dynamic> c) =>
      double.tryParse('${c['defaultLiters'] ?? c['liters'] ?? ''}') ?? ref.read(dashboardProvider).defaultLiters;

  double _defaultPrice(Map<String, dynamic> c) =>
      double.tryParse('${c['defaultPrice'] ?? c['price'] ?? ''}') ?? ref.read(dashboardProvider).defaultPrice;

  Future<void> _save(Map<String, dynamic> customer, double liters, double price) async {
    if (_savingId != null) return;
    final id = '${customer['id'] ?? customer['cid'] ?? ''}';
    setState(() => _savingId = id);
    final replace = _entry?.replace == true;
    final ok = await ref.read(dashboardProvider.notifier).saveCustomerMilkEntry(
      id,
      liters,
      price,
      date: DateTime.now(),
      mode: replace ? 'replace' : null,
    );
    if (!mounted) return;
    setState(() => _savingId = null);
    if (ok) {
      if (widget.parentContext.mounted) showSavedTick(widget.parentContext);
      _note = '${T.t('Entry saved')}: ${customer['name']} ${replace ? '' : '+'}${_fmt(liters)} L';
      _noteIsSaved = true;
      _locale = 0;
      // Ready for the next customer: the sheet stays open until Cancel or back, and the mic
      // waits for a tap (no beep until the user is ready).
      _waitForTap();
    } else {
      // Stay on this list so the user can tap again.
      notSavedBuzz();
      showSnack(T.t('Entry not saved'), T.t('Please try again.'),
          top: true, backgroundColor: AppColors.dangerSoft, textColor: AppColors.danger);
    }
  }

  /// Small popup with liters and price filled in; Save saves the entry.
  Future<void> _edit(Map<String, dynamic> customer) async {
    final liters = TextEditingController(text: _fmt(_entry?.liters ?? _defaultLiters(customer)));
    final price = TextEditingController(text: _fmt(_defaultPrice(customer)));
    final formKey = GlobalKey<FormState>();
    final number = [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))];
    String? positive(String? v) => (double.tryParse((v ?? '').trim()) ?? 0) > 0 ? null : T.t('Enter a number above 0');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '${customer['name']}',
        icon: LucideIcons.pencil,
        content: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: liters,
              autofocus: true,
              textInputAction: TextInputAction.next,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: number,
              decoration: InputDecoration(labelText: T.t('Liters'), suffixText: 'L'),
              validator: positive,
            ),
            const SizedBox(height: AppSpace.sm),
            TextFormField(
              controller: price,
              textInputAction: TextInputAction.done,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: number,
              decoration: InputDecoration(labelText: T.t('Price per liter'), prefixText: '₹ '),
              validator: positive,
            ),
          ]),
        ),
        actions: [
          AppButton.outline(label: T.t('Cancel'), onPressed: () => Navigator.of(ctx).pop(false)),
          AppButton(
            label: T.t('Save'),
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(ctx).pop(true);
            },
          ),
        ],
      ),
    );
    if (saved == true && mounted) {
      await _save(customer, double.parse(liters.text.trim()), double.parse(price.text.trim()));
    }
    liters.dispose();
    price.dispose();
  }

  void _close() {
    _settle?.cancel();
    _stage = _Stage.error; // late recognizer callbacks change nothing
    _speech.cancel();
    Navigator.of(context).pop();
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg,
            AppSpace.lg + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Text(T.t('Voice entry'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: AppSpace.lg),
            ..._body(),
          ],
        ),
      ),
    );
  }

  List<Widget> _body() {
    switch (_stage) {
      case _Stage.starting:
      case _Stage.listening:
      case _Stage.idle:
        final listening = _stage == _Stage.listening;
        final idle = _stage == _Stage.idle;
        return [
          if (_note.isNotEmpty) ...[
            Row(children: [
              Icon(_noteIsSaved ? LucideIcons.circleCheck : LucideIcons.info,
                  size: 18, color: _noteIsSaved ? const Color(0xff16a34a) : AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(_note,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _noteIsSaved ? const Color(0xff166534) : AppColors.ink2)),
              ),
            ]),
            const SizedBox(height: AppSpace.md),
          ],
          _MicPulse(
            active: listening,
            busy: _stage == _Stage.starting,
            label: T.t(listening ? 'Tap to stop' : 'Tap to speak'),
            onTap: listening ? _stopListening : idle ? _listen : null,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            T.t(listening ? 'Listening...' : idle ? 'Tap to speak' : 'Voice entry'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: listening ? AppColors.brand : AppColors.muted,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Text(
              _heard.isNotEmpty
                  ? _heard
                  : listening
                      ? T.t('Speak now: customer name or number, e.g. "Rameshbhai" or "10"')
                      : T.t('Tap the mic and say the customer name or number'),
              key: ValueKey(_heard.isEmpty ? _stage : 'heard'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: _heard.isEmpty ? 14 : 18,
                fontWeight: _heard.isEmpty ? FontWeight.w500 : FontWeight.w700,
                color: _heard.isEmpty ? AppColors.muted : AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(child: AppButton.outline(label: T.t('Cancel'), onPressed: _close)),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: idle
                  ? AppButton(label: T.t('Speak again'), icon: LucideIcons.mic, onPressed: _listen)
                  : AppButton(
                      label: T.t('Done'),
                      icon: LucideIcons.check,
                      onPressed: listening && _heard.isNotEmpty ? _finish : null,
                    ),
            ),
          ]),
        ];
      case _Stage.error:
        return [
          const Icon(LucideIcons.micOff, size: 40, color: AppColors.muted),
          const SizedBox(height: AppSpace.md),
          Text(_error, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.ink2, height: 1.4)),
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(child: AppButton.outline(label: T.t('Cancel'), onPressed: _close)),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: AppButton(
                  label: T.t('Try again'),
                  icon: LucideIcons.mic,
                  onPressed: _listen),
            ),
          ]),
        ];
      case _Stage.result:
        return _resultBody();
    }
  }

  List<Widget> _resultBody() {
    final entry = _entry!;
    final said = entry.liters;
    return [
      Text('“${entry.transcript}”',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: AppColors.muted, fontStyle: FontStyle.italic)),
      const SizedBox(height: AppSpace.md),
      Text(T.t('Choose the customer'),
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink, fontSize: 15)),
      if (said != null)
        Text('${T.t('You said')} ${_fmt(said)} L: ${T.t('tap Edit to save it')}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
      const SizedBox(height: AppSpace.sm),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.45),
        child: ListView(
          shrinkWrap: true,
          children: [for (final c in entry.matches) _customerTile(c)],
        ),
      ),
      const SizedBox(height: AppSpace.md),
      Row(children: [
        Expanded(child: AppButton.outline(label: T.t('Cancel'), onPressed: _savingId != null ? null : _close)),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: AppButton.secondary(
            label: T.t('Speak again'),
            icon: LucideIcons.mic,
            onPressed: _savingId != null ? null : _listen,
          ),
        ),
      ]),
    ];
  }

  Widget _customerTile(Map<String, dynamic> c) {
    final id = '${c['id'] ?? c['cid'] ?? ''}';
    final liters = _defaultLiters(c), price = _defaultPrice(c);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.brandBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: Colors.white,
            child: Text('${c['uniqueNumber'] ?? ''}',
                style: const TextStyle(fontSize: 11, color: AppColors.brand, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text('${c['name']}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          Text('${_fmt(liters)} L × ₹${_fmt(price)}',
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.brand)),
        ]),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: AppButton(
              label: T.t('Default entry'),
              size: AppButtonSize.medium,
              loading: _savingId == id,
              onPressed: _savingId != null ? null : () => _save(c, liters, price),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: AppButton.outline(
              label: T.t('Edit'),
              icon: LucideIcons.pencil,
              size: AppButtonSize.medium,
              onPressed: _savingId != null ? null : () => _edit(c),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Big round mic. While listening it pulses (tap to stop); otherwise it is still (tap to speak).
/// The animation runs only while listening.
class _MicPulse extends StatefulWidget {
  const _MicPulse({required this.active, required this.label, this.busy = false, this.onTap});
  final bool active;
  final bool busy;
  final String label;
  final VoidCallback? onTap;

  @override
  State<_MicPulse> createState() => _MicPulseState();
}

class _MicPulseState extends State<_MicPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.active) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_MicPulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.active && _pulse.isAnimating) {
      _pulse.animateTo(0, duration: const Duration(milliseconds: 200));
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.active || widget.onTap != null ? AppColors.brand : AppColors.brand.withValues(alpha: 0.55);
    return Center(
      child: Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          onTap: widget.onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  widget.onTap!();
                },
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, child) => Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.brand.withValues(alpha: widget.active ? 0.35 : 0.18),
                      blurRadius: 8 + 18 * _pulse.value,
                      spreadRadius: 2 + 10 * _pulse.value,
                    ),
                  ],
                ),
                child: child,
              ),
              child: Icon(
                widget.busy ? LucideIcons.loader : widget.active ? LucideIcons.audioLines : LucideIcons.mic,
                color: Colors.white,
                size: 38,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
