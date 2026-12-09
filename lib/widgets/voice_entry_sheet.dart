// Voice milk entry: listen in English, Gujarati or Hindi, find the customer and liters,
// then save after a short countdown the user can cancel. The mic keeps listening, entry after
// entry, until the user taps Cancel or presses back.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/dashboard_controller.dart';
import '../services/app_language.dart';
import '../services/voice_entry_parser.dart';
import '../ui/ui.dart';
import 'saved_tick.dart';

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

/// Speech locale for each app language.
const _locales = {'en': 'en_IN', 'gu': 'gu_IN', 'hi': 'hi_IN'};
const _langLabels = {'en': 'English', 'gu': 'ગુજરાતી', 'hi': 'हिंदी'};

/// How long a clear match waits before it saves by itself.
const _autoSaveDelay = Duration(seconds: 3);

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

class _VoiceEntrySheetState extends State<VoiceEntrySheet> with SingleTickerProviderStateMixin {
  static final SpeechToText _speech = SpeechToText();

  late String _lang = Get.isRegistered<AppLanguageController>()
      ? Get.find<AppLanguageController>().language.value
      : 'en';
  _Stage _stage = _Stage.starting;
  String _heard = '';
  String _error = '';
  VoiceEntry? _entry;
  Map<String, dynamic>? _customer; // chosen customer (from the match or a tap)
  bool _saving = false;
  bool _relistenQueued = false;
  int _errorStreak = 0;

  /// Shown under the mic while listening: the last saved entry, or why the last try found nothing.
  String _note = '';
  bool _noteIsSaved = false;
  late final AnimationController _countdown =
      AnimationController(vsync: this, duration: _autoSaveDelay)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _save();
        });

  List<Map<String, dynamic>> get _customers => widget.controller.customers.toList();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _countdown.dispose();
    _speech.cancel();
    super.dispose();
  }

  Future<void> _listen() async {
    _relistenQueued = false;
    _countdown.stop();
    setState(() {
      _stage = _Stage.starting;
      _heard = '';
      _entry = null;
      _customer = null;
    });
    final ready = await _speech.initialize(onError: _onError, onStatus: _onStatus);
    // initialize() keeps the first caller's listeners once it has worked: point them at this sheet.
    _speech
      ..errorListener = _onError
      ..statusListener = _onStatus;
    if (!mounted) return;
    if (!ready) {
      setState(() {
        _stage = _Stage.error;
        _error = T.t('Voice entry needs microphone permission and Google speech on this phone.');
      });
      return;
    }
    setState(() => _stage = _Stage.listening);
    await _speech.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        localeId: _locales[_lang],
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        cancelOnError: true,
        // Customer names help the recognizer spell them the way they are saved.
        contextualPhrases: _customers.map((c) => '${c['name'] ?? ''}').where((n) => n.isNotEmpty).take(200).toList(),
      ),
    );
  }

  /// Starts listening again shortly after the phone's recognizer stops (it ends every session).
  void _relisten() {
    if (_relistenQueued || !mounted) return;
    _relistenQueued = true;
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted && _relistenQueued && _stage == _Stage.listening) _listen();
    });
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _stage != _Stage.listening) return;
    final silence = e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout';
    if (!silence && (_fatalErrors.contains(e.errorMsg) || ++_errorStreak >= _maxErrorStreak)) {
      setState(() {
        _stage = _Stage.error;
        _error = _fatalErrors.contains(e.errorMsg)
            ? T.t('Voice entry needs microphone permission and Google speech on this phone.')
            : T.t('Could not hear clearly. Please try again.');
      });
      return;
    }
    // Silence or a passing hiccup: keep the mic open.
    if (_heard.isNotEmpty) {
      _handle([_heard]);
    } else {
      _relisten();
    }
  }

  void _onStatus(String s) {
    if (s != SpeechToText.doneStatus || !mounted || _stage != _Stage.listening) return;
    // Stopped without a final result: use what was heard so far, or keep listening after silence.
    if (_heard.isNotEmpty) {
      _handle([_heard]);
    } else {
      _relisten();
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted || _stage != _Stage.listening) return;
    _errorStreak = 0;
    setState(() => _heard = r.recognizedWords);
    if (r.finalResult) {
      _handle([for (final a in r.alternates) a.recognizedWords]);
    }
  }

  /// Parses each alternative transcript and keeps the first that names a customer.
  void _handle(List<String> transcripts) {
    if (_stage == _Stage.result) return;
    final entries = [
      for (final t in transcripts.where((t) => t.trim().isNotEmpty)) parseVoiceEntry(t, _customers),
    ];
    if (entries.isEmpty) return;
    final entry = entries.firstWhere((e) => e.customer != null,
        orElse: () => entries.firstWhere((e) => e.candidates.isNotEmpty, orElse: () => entries.first));
    if (entry.customer == null && entry.candidates.isEmpty) {
      // Nothing to pick from: say why and keep listening instead of stopping the mic.
      setState(() {
        _note = entry.spokenName.isEmpty
            ? '“${entry.transcript}”: ${T.t('Say the customer name and liters.')}'
            : '${T.t('No customer found for')} "${entry.spokenName}".';
        _noteIsSaved = false;
        _heard = '';
      });
      _relisten();
      return;
    }
    setState(() {
      _stage = _Stage.result;
      _heard = entry.transcript;
      _entry = entry;
      _customer = entry.customer;
    });
    if (_customer != null && _liters != null) _countdown.forward(from: 0);
  }

  /// Liters to save: what was said, else the customer's usual liters.
  double? get _liters {
    final said = _entry?.liters;
    if (said != null) return said;
    final usual = double.tryParse('${_customer?['liters'] ?? ''}');
    return usual != null && usual > 0 ? usual : null;
  }

  double get _price =>
      double.tryParse('${_customer?['price'] ?? ''}') ?? widget.controller.defaultPrice.value;

  Future<void> _save() async {
    final customer = _customer;
    final liters = _liters;
    if (customer == null || liters == null || _saving) return;
    _countdown.stop();
    setState(() => _saving = true);
    final id = '${customer['id'] ?? customer['cid'] ?? ''}';
    final ok = await widget.controller.saveCustomerMilkEntry(
      id,
      liters,
      _price,
      date: DateTime.now(),
      mode: _entry?.replace == true ? 'replace' : null,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      if (widget.parentContext.mounted) showSavedTick(widget.parentContext);
      _note = '${T.t('Entry saved')}: ${customer['name']} '
          '${_entry?.replace == true ? '' : '+'}${_fmt(liters)} L';
      _noteIsSaved = true;
      // Ready for the next customer: the sheet stays open until Cancel or back.
      _listen();
    } else {
      // Stay on this entry so Save now can retry it.
      notSavedBuzz();
      Get.snackbar(T.t('Entry not saved'), T.t('Please try again.'),
          snackPosition: SnackPosition.TOP, backgroundColor: AppColors.dangerSoft, colorText: AppColors.danger);
    }
  }

  void _close() {
    _countdown.stop();
    _relistenQueued = false;
    Navigator.of(context).pop();
  }

  void _choose(Map<String, dynamic> c) {
    setState(() => _customer = c);
    if (_liters != null) _countdown.forward(from: 0);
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
            Row(children: [
              Text(T.t('Voice entry'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const Spacer(),
              // Speech language; changing it listens again.
              for (final l in _locales.keys)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: Text(_langLabels[l]!, style: const TextStyle(fontSize: 12)),
                    selected: _lang == l,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      if (_lang == l) return;
                      setState(() => _lang = l);
                      _speech.cancel().then((_) => _listen());
                    },
                  ),
                ),
            ]),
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
            _heard.isEmpty ? T.t('Speak now, e.g. "Rameshbhai nu 1 liter add karo"') : _heard,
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
                onPressed: _heard.isEmpty ? null : () => _speech.stop().then((_) => _handle([_heard])),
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
    final heard = Text('“${entry.transcript}”',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, color: AppColors.muted, fontStyle: FontStyle.italic));
    final retry = AppButton.outline(label: T.t('Speak again'), icon: LucideIcons.mic, onPressed: _listen);

    final customer = _customer;
    if (customer == null && entry.candidates.isNotEmpty) {
      return [
        heard,
        const SizedBox(height: AppSpace.md),
        Text(T.t('Which customer?'),
            style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink, fontSize: 15)),
        const SizedBox(height: AppSpace.sm),
        for (final c in entry.candidates)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.brandSoft,
                child: Text('${c['uniqueNumber'] ?? ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.brand, fontWeight: FontWeight.w800)),
              ),
              title: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: () => _choose(c),
            ),
          ),
        const SizedBox(height: AppSpace.sm),
        retry,
      ];
    }
    if (customer == null) {
      return [
        heard,
        const SizedBox(height: AppSpace.md),
        Text(
          entry.spokenName.isEmpty
              ? T.t('Say the customer name and liters.')
              : '${T.t('No customer found for')} "${entry.spokenName}".',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        const SizedBox(height: AppSpace.lg),
        retry,
      ];
    }

    final liters = _liters;
    final add = entry.replace ? '' : '+';
    return [
      heard,
      const SizedBox(height: AppSpace.md),
      Container(
        padding: const EdgeInsets.all(AppSpace.lg),
        decoration: BoxDecoration(
          color: AppColors.brandSoft,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.brandBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${customer['name']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
          Text('#${customer['uniqueNumber'] ?? ''} · ${T.t('Today')}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: AppSpace.sm),
          Text(
            liters == null
                ? T.t('Say the liters too.')
                : '$add${_fmt(liters)} L × ₹${_fmt(_price)}'
                    '${entry.replace ? '  (${T.t('replaces today')})' : ''}'
                    '${entry.liters == null ? '  (${T.t('usual liters')})' : ''}',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: liters == null ? AppColors.danger : AppColors.brand),
          ),
          if (liters != null) ...[
            const SizedBox(height: AppSpace.md),
            AnimatedBuilder(
              animation: _countdown,
              builder: (_, _) => LinearProgressIndicator(
                value: _countdown.value,
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                color: AppColors.brand,
                backgroundColor: Colors.white,
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(height: AppSpace.lg),
      Row(children: [
        Expanded(
          child: AppButton.outline(
            label: T.t('Cancel'),
            onPressed: _saving ? null : _close,
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: liters == null
              ? retry
              : AppButton(label: T.t('Save now'), loading: _saving, onPressed: _save),
        ),
      ]),
    ];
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
