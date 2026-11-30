import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../data/film_script.dart';
import '../../data/languages.dart';
import '../../models/models.dart';
import '../../services/account_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import '../shell.dart';

/// A short name for a request in lists: its first few words, as typed.
String requestTitle(String request) {
  final words = request.trim().split(RegExp(r'\s+'));
  if (words.length <= 6) return request.trim();
  return '${words.take(6).join(' ')}…';
}

/// How a retry gap reads on its chip.
String retryLabel(int minutes) => switch (minutes) {
  0 => "Don't retry",
  60 => '1 hour',
  _ => '$minutes min',
};

/// Ask for something, pick who, and send it.
///
/// What the user typed or said is exactly what the assistant is told. Nothing
/// is read back, and nothing is inferred from the sentence: not who to ring,
/// not when. "Call him at 7" once dialled a guessed contact at a guessed time;
/// the person and the time are chosen here, on purpose, instead.
class NewRequestScreen extends StatefulWidget {
  const NewRequestScreen({
    super.key,
    this.seed = '',
    this.contact,
    this.dictate = false,
  });

  final String seed;

  /// Who this request is about, when it started from their contact card or a
  /// call in the list.
  final Contact? contact;

  /// Starts listening straight away — the mic on the Assistant tab.
  final bool dictate;

  @override
  State<NewRequestScreen> createState() => _NewRequestScreenState();
}

class _NewRequestScreenState extends State<NewRequestScreen> {
  /// Assistant requests go to the server over HTTPS, not down the handset's
  /// SIP registration. Nothing here needs the phone to be registered: the
  /// call is placed by the PBX either way.
  final _account = AccountService();

  late final TextEditingController _input = TextEditingController(
    text: widget.seed,
  );
  final _phone = TextEditingController();
  bool _placing = false;

  /// The number carried over from the most recent call. Kept so the screen
  /// can say where a number it filled in came from.
  String _fromLastCall = '';

  /// Null means now. Only ever set by the user picking a time.
  DateTime? _sendAt;

  /// Minutes between tries when the call does not connect; 0 is "don't".
  int _retryMinutes = 0;

  // --- Dictation -----------------------------------------------------------

  final _speech = SpeechToText();
  bool _listening = false;

  /// What was in the box before this round of dictation, so words heard so
  /// far are added to it rather than replacing it.
  String _beforeDictation = '';

  Future<void> _toggleDictation() async {
    if (_listening) {
      await _stopDictation();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    var ready = false;
    try {
      ready = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == SpeechToText.doneStatus ||
              status == SpeechToText.notListeningStatus) {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
        // Bluetooth routing is not needed to hear a request, and asking for
        // the permission would put a second prompt in front of the first use.
        options: [SpeechToText.androidNoBluetooth],
      );
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    if (!ready) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Speaking needs the microphone and speech recognition. Allow '
            'them in Settings, or type your request instead.',
          ),
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    _beforeDictation = _input.text.trimRight();
    setState(() => _listening = true);
    try {
      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          final heard = result.recognizedWords.trim();
          final text = [
            if (_beforeDictation.isNotEmpty) _beforeDictation,
            if (heard.isNotEmpty) heard,
          ].join(' ');
          _input.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
        },
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(minutes: 1),
          pauseFor: const Duration(seconds: 4),
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _listening = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not start listening. Type your request instead.',
          ),
        ),
      );
    }
  }

  Future<void> _stopDictation() async {
    try {
      await _speech.stop();
    } catch (_) {
      // Already stopped.
    }
    if (mounted) setState(() => _listening = false);
  }

  // --- Choosing ------------------------------------------------------------

  String get _whenLabel {
    final at = _sendAt;
    if (at == null) return 'Now';
    return _describe(at);
  }

  static String _describe(DateTime at) {
    final now = DateTime.now();
    final days = DateTime(
      at.year,
      at.month,
      at.day,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
    final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final minute = at.minute.toString().padLeft(2, '0');
    final part = at.hour < 12 ? 'AM' : 'PM';
    final day = switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'on ${at.day}/${at.month}',
    };
    return '$hour:$minute $part $day';
  }

  /// Chooses someone from the user's own contacts.
  Future<void> _pickContact() async {
    final people = AppScope.read(context).contacts;
    if (people.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No contacts yet — add or import them first.'),
        ),
      );
      return;
    }

    final chosen = await showModalBottomSheet<Contact>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, AppGap.xl),
            itemCount: people.length,
            itemBuilder: (context, i) {
              final person = people[i];
              return ListTile(
                leading: Monogram(
                  initials: initialsOf(person.name),
                  accent: person.accent,
                ),
                title: Text(person.name),
                subtitle: Text(person.phone),
                onTap: () => Navigator.of(sheetContext).pop(person),
              );
            },
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;
    setState(() => _phone.text = chosen.phone);
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final start = _sendAt ?? now.add(const Duration(hours: 1));
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
      helpText: 'Which day should I call?',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
      helpText: 'What time should I call?',
    );
    if (time == null || !mounted) return;

    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!at.isAfter(now)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a time in the future.')),
      );
      return;
    }
    setState(() => _sendAt = at);
  }

  @override
  void initState() {
    super.initState();
    // We already know who was last on this phone — outgoing or incoming — so
    // that number is offered. It stays editable, and picking a contact
    // replaces it.
    final chosen = widget.contact;
    if (chosen != null && chosen.phone.trim().isNotEmpty) {
      _phone.text = chosen.phone.trim();
    } else {
      final recent = AppScope.read(context).calls;
      if (recent.isNotEmpty && recent.first.phone.trim().isNotEmpty) {
        _fromLastCall = recent.first.phone.trim();
        _phone.text = _fromLastCall;
      }
    }
    _input.addListener(() => setState(() {}));
    _phone.addListener(() => setState(() {}));
    if (widget.dictate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_toggleDictation());
      });
    }
  }

  @override
  void dispose() {
    if (_listening) unawaited(_speech.cancel());
    _account.dispose();
    _input.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_listening) await _stopDictation();
    if (!mounted) return;
    final request = _input.text.trim();
    final number = _phone.text.trim();
    if (request.isEmpty || number.isEmpty) return;
    final app = AppScope.read(context);
    final who = app.nameForPhone(number);
    final sendAt = _sendAt;

    final task = AssistantTask(
      id: 't${DateTime.now().microsecondsSinceEpoch}',
      title: requestTitle(request),
      target: who,
      phone: number,
      request: request,
      status: sendAt != null
          ? AssistantTaskStatus.scheduled
          : AssistantTaskStatus.calling,
      whenLabel: _whenLabel,
      accent: 2,
      // How much the assistant may settle on its own is an account-wide
      // choice, in You → Assistant, rather than a decision to re-make on
      // every request.
      autoDecideMinor: app.assistantDecidesMinor,
      retryMinutes: _retryMinutes,
    );

    setState(() => _placing = true);
    String? placedId;
    String? failure;
    try {
      placedId = await _account.placeCall(
        phone: number,
        request: request,
        target: who,
        caller: app.displayName,
        when: sendAt == null
            ? 'now'
            : sendAt.toIso8601String().split('.').first,
        autoDecideMinor: app.assistantDecidesMinor,
        language: languageName(app.readingLanguage),
        retryMinutes: _retryMinutes,
      );
    } on AccountFailure catch (error) {
      failure = error.message;
    }
    if (!mounted) return;
    setState(() => _placing = false);

    // A job that was never accepted must not sit there saying "calling". The
    // id comes from the server, so the card matches the job the PBX is
    // actually running rather than one this phone invented.
    context.app.upsertTask(
      placedId != null
          ? task.copyWith(id: placedId)
          : task.copyWith(
              status: AssistantTaskStatus.failed,
              endReason: 'failed',
              result: CallSummary(
                outcome:
                    failure ??
                    'We could not start that call. Check the number and '
                        'that your assistant plan is active, then try again.',
              ),
            ),
    );
    // Filming: the assistant's answer arrives on the card a few seconds
    // later, the way a real one does when the call is over.
    if (kFilmMode && placedId != null) {
      final placed = task.copyWith(id: placedId);
      final answer = filmResultFor(request);
      Timer(kFilmAssistantTakes, () {
        app.upsertTask(
          placed.copyWith(
            status: AssistantTaskStatus.done,
            endReason: 'done',
            result: CallSummary(
              outcome: answer.outcome,
              facts: [(label: 'They said', value: answer.fact)],
            ),
          ),
        );
      });
    }
    if (!mounted) return;
    // Handed over, not supervised: the whole point of asking the assistant is
    // that you put the phone down.
    final shell = ShellController.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).popUntil((route) => route.isFirst);
    shell?.goTo(AppTab.assistant);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          placedId == null
              ? failure ?? 'That call could not be started. It is in your list.'
              : sendAt == null
              ? 'Calling $who now. I will tell you how it went.'
              : 'Booked for ${_describe(sendAt)}. I will tell you how it went.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final app = context.app;
    final number = _phone.text.trim();
    final contact = number.isEmpty ? null : app.contactForPhone(number);
    final hasRequest = _input.text.trim().length >= 3;
    final dialable = number.replaceAll(RegExp(r'\D'), '').length >= 10;

    return Scaffold(
      body: AppBackground(
        tint: p.assist,
        child: SafeArea(
          child: Column(
            children: [
              ScreenHeader(title: 'New request'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, AppGap.xl, 20, 20),
                  children: [
                    Text(
                      'What should I call about?',
                      style: context.type.headlineMedium,
                    ),
                    const SizedBox(height: AppGap.lg),
                    SoftCard(
                      padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
                      border: _listening ? p.assist : null,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _input,
                              autofocus: widget.seed.isEmpty && !widget.dictate,
                              minLines: 3,
                              maxLines: 8,
                              textCapitalization: TextCapitalization.sentences,
                              style: context.type.bodyLarge?.copyWith(
                                fontSize: 18,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                hintText: _listening
                                    ? 'Listening…'
                                    : 'Ask if they have a table for 4 at 8 '
                                          'tonight.',
                                hintStyle: context.type.bodyLarge?.copyWith(
                                  color: p.inkFaint,
                                  fontSize: 18,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: IconButton.filled(
                              tooltip: _listening
                                  ? 'Stop listening'
                                  : 'Speak your request',
                              onPressed: _toggleDictation,
                              style: IconButton.styleFrom(
                                backgroundColor: _listening
                                    ? p.assist
                                    : p.assistSoft,
                                foregroundColor: _listening
                                    ? Colors.white
                                    : p.assist,
                                minimumSize: const Size(48, 48),
                              ),
                              icon: Icon(
                                _listening
                                    ? Icons.stop_rounded
                                    : Icons.mic_rounded,
                                size: 26,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_listening) ...[
                      const SizedBox(height: AppGap.sm),
                      Text(
                        'Listening — tap stop when you are done, then check '
                        'the words before calling.',
                        style: context.type.bodySmall?.copyWith(
                          color: p.assist,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppGap.lg),
                    Text(
                      contact != null
                          ? 'Calling ${contact.name}'
                          : number.isNotEmpty && number == _fromLastCall
                          ? 'Using the number from your last call'
                          : 'Who should I call?',
                      style: context.type.titleSmall?.copyWith(
                        color: p.inkSoft,
                      ),
                    ),
                    const SizedBox(height: AppGap.sm),
                    SoftCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.phone_rounded, color: p.assist, size: 22),
                          const SizedBox(width: AppGap.md),
                          Expanded(
                            child: TextField(
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              style: context.type.bodyLarge?.copyWith(
                                fontSize: 18,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                hintText: '98765 43210',
                                hintStyle: context.type.bodyLarge?.copyWith(
                                  color: p.inkFaint,
                                  fontSize: 18,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                              ),
                            ),
                          ),
                          // Picking beats typing: a number typed from memory is
                          // a number that can be wrong, and a wrong one here
                          // means an assistant calling a stranger.
                          TextButton.icon(
                            onPressed: _pickContact,
                            icon: const Icon(
                              Icons.people_alt_rounded,
                              size: 18,
                            ),
                            label: const Text('Contacts'),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: AppGap.lg),
                    Text(
                      'When should I call?',
                      style: context.type.titleSmall?.copyWith(
                        color: p.inkSoft,
                      ),
                    ),
                    const SizedBox(height: AppGap.sm),
                    SoftCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            color: p.assist,
                            size: 22,
                          ),
                          const SizedBox(width: AppGap.md),
                          Expanded(
                            child: Text(
                              _whenLabel,
                              style: context.type.bodyLarge?.copyWith(
                                fontSize: 18,
                              ),
                            ),
                          ),
                          if (_sendAt != null)
                            TextButton(
                              onPressed: () => setState(() => _sendAt = null),
                              child: const Text('Now'),
                            ),
                          TextButton(
                            onPressed: _pickTime,
                            child: Text(_sendAt == null ? 'Later' : 'Change'),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: AppGap.lg),
                    Text(
                      "If they don't pick up, try again after",
                      style: context.type.titleSmall?.copyWith(
                        color: p.inkSoft,
                      ),
                    ),
                    const SizedBox(height: AppGap.sm),
                    Wrap(
                      spacing: AppGap.sm,
                      runSpacing: AppGap.sm,
                      children: [
                        for (final minutes in AssistantTask.retryChoices)
                          ChoiceChip(
                            label: Text(retryLabel(minutes)),
                            selected: _retryMinutes == minutes,
                            onSelected: (_) =>
                                setState(() => _retryMinutes = minutes),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppGap.sm),
                    Text(
                      _retryMinutes == 0
                          ? 'If nobody answers, it is busy, or it cannot '
                                'connect, I will tell you and stop.'
                          : 'Up to ${AssistantTask.maxRetries} more tries if '
                                'nobody answers, it is busy, or it cannot '
                                'connect.',
                      style: context.type.bodySmall,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
                child: BigButton(
                  label: _placing
                      ? 'Starting…'
                      : _sendAt != null
                      ? 'Call $_whenLabel'
                      : 'Call now',
                  icon: _sendAt != null
                      ? Icons.schedule_rounded
                      : Icons.phone_rounded,
                  color: p.assist,
                  foreground: Colors.white,
                  // Needs words and a number, and stays down while the call is
                  // being placed so a second tap cannot ring twice.
                  enabled: hasRequest && dialable && !_placing,
                  onPressed: _send,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
