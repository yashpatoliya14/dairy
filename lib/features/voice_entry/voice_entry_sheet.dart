// Voice milk entry: say a customer name or number in English, Gujarati or Hindi, then pick the
// customer from the list and tap Default entry or Edit. Nothing saves by itself. The mic keeps
// listening, entry after entry, until the user taps Cancel or presses back.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/voice_entry/voice_entry_parser.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/saved_tick.dart';

/// Opens the voice entry sheet from the bottom bar.
Future<void> showVoiceEntrySheet(BuildContext context, DashboardController controller) {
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
    builder: (_) => VoiceEntrySheet(controller: controller, parentContext: context),
  );
}

/// One speech locale at a time is all Android offers. Indian English writes Gujarati and Hindi
/// names in Latin letters, which the parser matches by sound; when nothing is found the next try
/// listens in Hindi, then Gujarati.
const _locales = ['en_IN', 'hi_IN', 'gu_IN'];

/// Android ends a session at the first short pause; a sentence can span several sessions.
/// This long without new words after one ends, the sentence is taken as finished.
const _sentenceEnd = Duration(milliseconds: 1500);

/// Silent sessions in a row before the mic stops (each restart beeps on many phones).
const _maxSilentSessions = 4;

/// Errors that listening again cannot fix: show them and wait for the user.
const _fatalErrors = {
  'error_permission',
  'error_insufficient_permissions',
  'error_language_not_supported',
  'error_language_unavailable',
};

/// Other errors in a row (network, busy) before giving up, so a broken recognizer does not loop.
const _maxErrorStreak = 3;

enum _Stage { starting, listening, result, error }

class VoiceEntrySheet extends StatefulWidget {
  const VoiceEntrySheet({super.key, required this.controller, required this.parentContext});

  final DashboardController controller;

  /// Context under the sheet, for the saved tick after the sheet closes.
  final BuildContext parentContext;

  @override
  State<VoiceEntrySheet> createState() => _VoiceEntrySheetState();
}

class _VoiceEntrySheetState extends State<VoiceEntrySheet> {
  static final SpeechToText _speech = SpeechToText();
  static bool _ready = false;
  static int _locale = 0;

  _Stage _stage = _Stage.starting;
  String _error = '';
  VoiceEntry? _entry;
  String? _savingId;
  int _errorStreak = 0;
  int _silentSessions = 0;

  /// Words of finished sessions in this sentence, the words before the last one, and the live words.
  String _said = '', _saidBefore = '', _partial = '';
  List<String> _lastAlternates = const [];
  Timer? _settle;
  bool _restarting = false;

  /// The last words were kept from a partial result; a late final result replaces them.
  bool _keptPartial = false;

  /// Shown under the mic while listening: the last saved entry, or why the last try found nothing.
  String _note = '';
  bool _noteIsSaved = false;

  String get _heard => '$_said $_partial'.trim();

  List<Map<String, dynamic>> get _customers => widget.controller.customers.toList();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _settle?.cancel();
    _speech.cancel();
    super.dispose();
  }

  /// Starts a new sentence.
  Future<void> _listen() async {
    _settle?.cancel();
    setState(() {
      _stage = _stage == _Stage.listening ? _Stage.listening : _Stage.starting;
      _said = _saidBefore = _partial = '';
      _lastAlternates = const [];
      _entry = null;
    });
    // Initialized once: doing it again on every restart is what made the mic flicker.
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
    setState(() => _stage = _Stage.listening);
    await _startSession();
  }

  /// One recognizer session; the sentence (and the screen) carries on across sessions.
  Future<void> _startSession() async {
    if (_speech.isListening) return;
    await _speech.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        localeId: _locales[_locale],
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        // Customer names help the recognizer spell them the way they are saved.
        contextualPhrases: _customers.map((c) => '${c['name'] ?? ''}').where((n) => n.isNotEmpty).take(200).toList(),
      ),
    );
  }

  /// Listens again right after the phone's recognizer stops, keeping what was heard.
  void _restart() {
    if (_restarting || !mounted) return;
    _restarting = true;
    Future.delayed(const Duration(milliseconds: 250), () async {
      _restarting = false;
      if (mounted && _stage == _Stage.listening) await _startSession();
    });
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _stage != _Stage.listening) return;
    final silence = e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout';
    if (!silence && (_fatalErrors.contains(e.errorMsg) || ++_errorStreak >= _maxErrorStreak)) {
      _settle?.cancel();
      setState(() {
        _stage = _Stage.error;
        _error = _fatalErrors.contains(e.errorMsg)
            ? T.t('Voice entry needs microphone permission and Google speech on this phone.')
            : T.t('Could not hear clearly. Please try again.');
      });
      return;
    }
    _sessionEnded();
  }

  void _onStatus(String s) {
    if (s != SpeechToText.doneStatus || !mounted || _stage != _Stage.listening) return;
    _sessionEnded();
  }

  /// A session ended. Keep its words, wait a moment for more, and listen on.
  void _sessionEnded() {
    if (_partial.isNotEmpty) {
      _commit(_partial, const []); // ended without a final result (yet)
      _keptPartial = true;
    }
    if (_heard.isEmpty && _settle == null && ++_silentSessions >= _maxSilentSessions) {
      setState(() {
        _stage = _Stage.error;
        _error = T.t('Tap Try again and say the customer name or number.');
      });
      return;
    }
    _restart();
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted || _stage != _Stage.listening) return;
    _errorStreak = 0;
    _silentSessions = 0;
    _settle?.cancel(); // still speaking
    _settle = null;
    if (r.finalResult) {
      if (_keptPartial) _said = _saidBefore;
      _keptPartial = false;
      _commit(r.recognizedWords, [for (final a in r.alternates) a.recognizedWords]);
    } else {
      _keptPartial = false;
      setState(() => _partial = r.recognizedWords);
    }
  }

  /// Adds a finished session's words to the sentence and waits [_sentenceEnd] for more.
  void _commit(String words, List<String> alternates) {
    setState(() {
      _saidBefore = _said;
      _said = '$_said $words'.trim();
      _partial = '';
      _lastAlternates = alternates;
    });
    _settle?.cancel();
    _settle = Timer(_sentenceEnd, _finish);
  }

  /// The sentence is complete: stop the mic and show who it names.
  void _finish() {
    _settle?.cancel();
    _settle = null;
    if (!mounted || _stage != _Stage.listening) return;
    if (_partial.isNotEmpty) _commit(_partial, const []);
    _settle?.cancel();
    _settle = null;
    _speech.cancel();
    _handle([_said, for (final a in _lastAlternates) '$_saidBefore $a'.trim()]);
  }

  /// Parses each alternative transcript and keeps the first that names customers.
  void _handle(List<String> transcripts) {
    final entries = [
      for (final t in transcripts.where((t) => t.trim().isNotEmpty)) parseVoiceEntry(t, _customers),
    ];
    if (entries.isEmpty) {
      _listen();
      return;
    }
    final entry = entries.firstWhere((e) => e.customer != null,
        orElse: () => entries.firstWhere((e) => e.matches.isNotEmpty, orElse: () => entries.first));
    if (entry.matches.isEmpty) {
      // Nothing to pick from: say why, try the next language, and keep listening.
      _locale = (_locale + 1) % _locales.length;
      _note = entry.spokenName.isEmpty
          ? '“${entry.transcript}”: ${T.t('Say the customer name or number.')}'
          : '${T.t('No customer found for')} "${entry.spokenName}".';
      _noteIsSaved = false;
      _listen();
      return;
    }
    setState(() {
      _stage = _Stage.result;
      _entry = entry;
    });
  }

  /// The customer's usual liters and price.
  double _defaultLiters(Map<String, dynamic> c) =>
      double.tryParse('${c['defaultLiters'] ?? c['liters'] ?? ''}') ?? widget.controller.defaultLiters.value;

  double _defaultPrice(Map<String, dynamic> c) =>
      double.tryParse('${c['defaultPrice'] ?? c['price'] ?? ''}') ?? widget.controller.defaultPrice.value;

  Future<void> _save(Map<String, dynamic> customer, double liters, double price) async {
    if (_savingId != null) return;
    final id = '${customer['id'] ?? customer['cid'] ?? ''}';
    setState(() => _savingId = id);
    final replace = _entry?.replace == true;
    final ok = await widget.controller.saveCustomerMilkEntry(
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
      // Ready for the next customer: the sheet stays open until Cancel or back.
      _listen();
    } else {
      // Stay on this list so the user can tap again.
      notSavedBuzz();
      Get.snackbar(T.t('Entry not saved'), T.t('Please try again.'),
          snackPosition: SnackPosition.TOP, backgroundColor: AppColors.dangerSoft, colorText: AppColors.danger);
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
    _stage = _Stage.error; // no more restarts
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
          _MicPulse(active: _stage == _Stage.listening),
          const SizedBox(height: AppSpace.md),
          Text(
            _heard.isEmpty ? T.t('Speak now: customer name or number, e.g. "Rameshbhai" or "10"') : _heard,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: _heard.isEmpty ? 14 : 18,
              fontWeight: _heard.isEmpty ? FontWeight.w500 : FontWeight.w700,
              color: _heard.isEmpty ? AppColors.muted : AppColors.ink,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(child: AppButton.outline(label: T.t('Cancel'), onPressed: _close)),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: AppButton(
                label: T.t('Done'),
                icon: LucideIcons.check,
                onPressed: _heard.isEmpty ? null : _finish,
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
                  onPressed: () {
                    _errorStreak = 0;
                    _silentSessions = 0;
                    _listen();
                  }),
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

/// Big mic that pulses while listening.
class _MicPulse extends StatefulWidget {
  const _MicPulse({required this.active});
  final bool active;

  @override
  State<_MicPulse> createState() => _MicPulseState();
}

class _MicPulseState extends State<_MicPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, child) => Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.brand,
            boxShadow: [
              if (widget.active)
                BoxShadow(
                  color: AppColors.brand.withValues(alpha: 0.35),
                  blurRadius: 8 + 18 * _pulse.value,
                  spreadRadius: 2 + 10 * _pulse.value,
                ),
            ],
          ),
          child: child,
        ),
        child: Icon(widget.active ? LucideIcons.mic : LucideIcons.loader, color: Colors.white, size: 38),
      ),
    );
  }
}
