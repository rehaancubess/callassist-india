import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../data/film_script.dart';
import '../../data/languages.dart';
import '../../models/models.dart';
import '../../services/sip_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/cove.dart';
import '../../widgets/app_widgets.dart';
import 'call_ended_screen.dart';

/// The call itself (scope 5, 6, 7).
///
/// It should read like a friendly messaging thread, not like subtitles flying
/// past. The other person's words arrive live; the user answers by typing,
/// speaking or signing depending on [mode].
class LiveCallScreen extends StatefulWidget {
  const LiveCallScreen({
    super.key,
    required this.contact,
    required this.mode,
    this.incoming = false,
    this.autoDial = true,
  });

  final Contact contact;
  final CallMode mode;
  final bool incoming;

  /// Dials as soon as the screen appears. Tests turn this off so the layout
  /// can be checked without opening a socket to the PBX.
  final bool autoDial;

  @override
  State<LiveCallScreen> createState() => _LiveCallScreenState();
}

class _LiveCallScreenState extends State<LiveCallScreen> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// The reply box takes focus once, when the call connects, so replying
  /// is one step. Never again after that: a user who closed the keyboard
  /// to read the captions meant it.
  bool _focusedOnConnect = false;
  final _scroll = ScrollController();

  /// True while the newest words should stay in view. Scrolling up to re-read
  /// something turns it off, so a caption arriving does not snatch the page
  /// away; coming back to the bottom turns it on again.
  bool _followNewest = true;
  int _shownLines = 0;
  String _shownPending = '';
  double _shownInset = 0;

  /// Turns the user has contributed. The far end's words will land here once
  /// speech-to-text is connected; until then this only holds typed notes.
  final _lines = <TranscriptLine>[];

  final DateTime _startedAt = DateTime.now();
  bool _dialled = false;
  bool _leaving = false;
  bool _sending = false;
  String? _sendStatus;

  static const bool _captionsAvailable = true;
  static const bool _speechAvailable = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCall());
  }

  Future<void> _startCall() async {
    if (_dialled || !widget.autoDial) return;
    _dialled = true;

    final sip = SipScope.read(context);
    final app = AppScope.read(context);
    if (widget.incoming) {
      _nameLanguages(sip, app);
      await sip.answerIncoming();
      return;
    }
    final prepared =
        kFilmMode || (await app.prepareOutgoingCall?.call() ?? false);
    if (!mounted || _leaving) return;
    if (!prepared) {
      _couldNotStart(app.callingLineStatus);
      return;
    }
    final connected = await sip.waitUntilRegistered();
    if (!mounted || _leaving) return;
    if (!connected) {
      _couldNotStart(
        sip.lastError ?? 'Could not connect your call. Please retry.',
      );
      return;
    }
    _nameLanguages(sip, app);
    final placed = await sip.placeCall(widget.contact.phone);
    if (!mounted || _leaving) return;
    if (!placed) {
      _couldNotStart(
        sip.lastError ?? 'Could not start your call. Please retry.',
      );
    }
  }

  /// Tells the PBX what this person speaks and what the user reads, so it can
  /// translate between them. A contact with translation switched off is
  /// treated as speaking the user's own language, which turns it off.
  void _nameLanguages(SipService sip, AppState app) {
    sip.setCallLanguages(
      their: widget.contact.autoTranslate
          ? widget.contact.speaksLanguage
          : app.readingLanguage,
      reading: app.readingLanguage,
    );
  }

  /// Lets the user say what the other person actually speaks, for this call.
  ///
  /// The contact is left alone: whoever answered may not be who the contact
  /// says, and a wrong guess there would follow every later call.
  void _changeTheirLanguage() {
    final sip = SipScope.read(context);
    final app = AppScope.read(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _LanguageSheet(
        name: widget.contact.name,
        selected: sip.theirLanguage ?? app.readingLanguage,
        onPick: (code) {
          Navigator.of(sheetContext).pop();
          sip.setCallLanguages(their: code, reading: app.readingLanguage);
        },
      ),
    );
  }

  void _couldNotStart(String reason) {
    _leaving = true;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).maybePop();
    messenger.showSnackBar(SnackBar(content: Text(reason)));
  }

  void _end() {
    SipScope.read(context).hangUp();
    _leave();
  }

  void _leave() {
    if (_leaving || !mounted) return;
    _leaving = true;
    final sip = SipScope.read(context);
    final app = AppScope.read(context);
    final lines = app.retention == TranscriptRetention.afterCall
        ? const <TranscriptLine>[]
        : _thread(sip);
    final record = CallRecord.fromCall(
      contact: widget.contact,
      startedAt: _startedAt,
      duration: _durationOf(sip.elapsed),
      direction: widget.incoming
          ? CallDirection.incoming
          : CallDirection.outgoing,
      transcript: lines,
    );
    app.recordCall(record);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => CallEndedScreen(
          callId: record.id,
          contact: widget.contact,
          duration: record.duration,
          lines: lines,
        ),
      ),
    );
  }

  /// Speaks what the user typed into the call.
  ///
  /// The line only joins the transcript once the server has accepted it, so
  /// the thread never shows a sentence as said when it was not.
  Future<void> _say(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _sending) return;
    if (context.sip.callStatus != LiveCallStatus.connected) {
      setState(
        () => _sendStatus = "Wait until the call connects to send a reply.",
      );
      return;
    }
    setState(() {
      _sending = true;
      _sendStatus = "Sending your reply…";
    });

    final sip = SipScope.read(context);
    // Stamped before the round trip, not after: the line belongs where the
    // user sent it, not where the PBX happened to finish acknowledging it.
    final at = DateTime.now();
    var spoken = false;
    try {
      spoken = await sip.speak(trimmed, voice: context.app.voice.name);
    } catch (_) {
      // Keep the draft available for retry without exposing transport errors.
    }
    if (!mounted) return;

    setState(() {
      _sending = false;
      _sendStatus = spoken
          ? "Reply sent for playback."
          : "Reply not sent. Your text is saved below. Try again.";
      if (spoken) {
        _lines.add(
          TranscriptLine(
            speaker: 'You',
            text: trimmed,
            fromUser: true,
            spokenAloud: spoken,
            at: at,
          ),
        );
      }
      if (spoken && _input.text.trim() == trimmed) _input.clear();
      if (!spoken && _input.text.isEmpty) _input.text = trimmed;
    });
    // Replying is being at the end of the conversation, wherever they had
    // scrolled to before.
    _followNewest = true;
    _scrollDown();
  }

  /// Follows the newest line only while the user is already at the bottom.
  ///
  /// Only their own finger changes this. The screen scrolling itself to the
  /// newest line must not, or the first caption to arrive mid-animation would
  /// find the page "not at the bottom" and stop following.
  bool _noteWhereTheyAreReading(ScrollNotification note) {
    final dragged =
        note is ScrollUpdateNotification && note.dragDetails != null;
    if (dragged || note is ScrollEndNotification) {
      final metrics = note.metrics;
      final atBottom = metrics.maxScrollExtent - metrics.pixels < 80;
      if (dragged || atBottom) _followNewest = atBottom;
    }
    return false;
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: AppMotion.base,
        curve: AppMotion.curve,
      );
    });
  }

  /// The conversation as one list, in the order it happened.
  ///
  /// Interleaved rather than concatenated: appending the user's lines at the
  /// end put every sentence they typed below everything the other person said,
  /// however early in the call they typed it.
  List<TranscriptLine> _thread(SipService sip) {
    final heard = <TranscriptLine>[
      for (final caption in sip.captions)
        TranscriptLine(
          speaker: caption.speaker ?? widget.contact.name,
          text: caption.text,
          fromUser: false,
          originalLanguage: caption.translatedFrom,
          at: caption.at,
        ),
    ];

    return interleaveByTime(heard, _lines);
  }

  String _durationOf(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _statusLabel(LiveCallStatus status) => switch (status) {
    LiveCallStatus.idle || LiveCallStatus.dialling => 'Connecting…',
    LiveCallStatus.ringing => 'Ringing…',
    LiveCallStatus.connected => _durationOf(SipScope.of(context).elapsed),
    LiveCallStatus.ended => 'Call ended',
    LiveCallStatus.failed => 'Could not connect',
  };

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sip = context.sip;

    // The far end hung up, or the call never got off the ground.
    if (_dialled &&
        (sip.callStatus == LiveCallStatus.ended ||
            sip.callStatus == LiveCallStatus.failed)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave());
    }

    final connecting = sip.callStatus != LiveCallStatus.connected;
    if (!connecting &&
        !_focusedOnConnect &&
        widget.mode != CallMode.readAndSpeak) {
      _focusedOnConnect = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocus.requestFocus();
      });
    }
    // With the keyboard up, the captions are all that's left on screen unless
    // the extras step aside. Hanging up moves to the header meanwhile.
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final typing = inset > 0;

    // Someone reading a call cannot be asked to scroll for every sentence:
    // what was just said has to be on screen when it arrives. The keyboard
    // opening counts too, since it covers the bottom of the thread.
    final lines = _thread(sip).length;
    if (lines != _shownLines ||
        sip.pendingCaption != _shownPending ||
        inset != _shownInset) {
      _shownLines = lines;
      _shownPending = sip.pendingCaption;
      _shownInset = inset;
      if (_followNewest) _scrollDown();
    }

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: AppBackground(
          tint: p.talk,
          child: SafeArea(
            child: Column(
              children: [
                _Header(
                  contact: widget.contact,
                  duration: _statusLabel(sip.callStatus),
                  connecting: connecting,
                  showEnd: typing,
                  onEnd: _end,
                ),
                _ReadingBanner(
                  mode: widget.mode,
                  contact: widget.contact,
                  onChangeLanguage: _changeTheirLanguage,
                ),
                Expanded(
                  child: _thread(sip).isEmpty
                      ? _CallBody(
                          contact: widget.contact,
                          status: sip.callStatus,
                          hearing: sip.pendingCaption.isNotEmpty,
                          captionsAvailable: _captionsAvailable,
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            const pad = AppGap.lg;
                            return NotificationListener<ScrollNotification>(
                              onNotification: _noteWhereTheyAreReading,
                              child: SingleChildScrollView(
                                controller: _scroll,
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  pad,
                                  18,
                                  pad,
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: constraints.maxHeight - pad * 2,
                                  ),
                                  child: Builder(
                                    builder: (context) {
                                      final thread = _thread(sip);
                                      return Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (
                                            var i = 0;
                                            i < thread.length;
                                            i++
                                          ) ...[
                                            _Bubble(
                                              line: thread[i],
                                              contact: widget.contact,
                                            ),
                                            if (i != thread.length - 1)
                                              const SizedBox(height: AppGap.lg),
                                          ],
                                          if (sip
                                              .pendingCaption
                                              .isNotEmpty) ...[
                                            const SizedBox(height: AppGap.lg),
                                            _PendingCaption(
                                              text: sip.pendingCaption,
                                              contact: widget.contact,
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                _Composer(
                  mode: widget.mode,
                  controller: _input,
                  focusNode: _inputFocus,
                  muted: sip.muted,
                  speaker: sip.speaker,
                  spokenAloud: _speechAvailable,
                  onSend: _say,
                  sending: _sending,
                  status: _sendStatus,
                  connected: !connecting,
                  compact: typing,
                  // Fitted to what they just said once the PBX suggests some;
                  // the fixed presets only until then.
                  suggestions: sip.suggestedReplies.isEmpty
                      ? kSuggestedReplies
                      : sip.suggestedReplies,
                  onToggleMute: () => sip.setMuted(!sip.muted),
                  onToggleSpeaker: () => sip.setSpeaker(!sip.speaker),
                  onEnd: _end,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What fills the conversation area before anyone has said anything.
///
/// Honest about the fact that captions are not connected yet — an empty
/// transcript on a live call otherwise reads as a bug.
class _CallBody extends StatelessWidget {
  const _CallBody({
    required this.contact,
    required this.status,
    this.hearing = false,
    required this.captionsAvailable,
  });

  final Contact contact;
  final LiveCallStatus status;

  /// True once the other person's words are arriving.
  final bool hearing;
  final bool captionsAvailable;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final connecting = status != LiveCallStatus.connected;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Cove gives up room as the text grows. Someone who has turned
            // captions up to 160% needs the words, not the illustration.
            Cove(
              size: (132 / MediaQuery.textScalerOf(context).scale(1)).clamp(
                72,
                132,
              ),
              state: coveForCall(status, hearing: hearing),
            ),
            const SizedBox(height: AppGap.lg),
            Text(
              connecting
                  ? (status == LiveCallStatus.ringing
                        ? 'Ringing ${contact.name}…'
                        : 'Connecting your call…')
                  : 'You are connected to ${contact.name}',
              style: context.type.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppGap.sm),
            Text(
              connecting
                  ? 'Keep the app open while we connect you.'
                  : "Their words will appear here as they speak. You can type your reply below.",
              style: context.type.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (!captionsAvailable && !connecting) ...[
              const SizedBox(height: AppGap.xxl),
              SoftCard(
                color: p.surfaceSoft,
                elevated: false,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.hourglass_bottom_rounded,
                      size: 20,
                      color: p.inkSoft,
                    ),
                    const SizedBox(width: AppGap.md),
                    Expanded(
                      child: Text(
                        'Live captions are not connected for this call. '
                        'The call carries your own voice normally.',
                        style: context.type.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.contact,
    required this.duration,
    required this.connecting,
    required this.onEnd,
    this.showEnd = false,
  });

  final Contact contact;
  final String duration;
  final bool connecting;
  final VoidCallback onEnd;

  /// While typing, the composer's call controls are hidden, so hanging up
  /// has to stay reachable from here.
  final bool showEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: Row(
        children: [
          Monogram(
            initials: contact.initials,
            accent: contact.accent,
            size: 46,
          ),
          const SizedBox(width: AppGap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.name,
                  style: context.type.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Row(
                  children: [
                    if (!connecting) ...[
                      LivePulse(color: p.talk, size: 7),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        contact.role == null
                            ? duration
                            : '${contact.role} · $duration',
                        style: context.type.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (showEnd) ...[
            const SizedBox(width: AppGap.md),
            RoundControl(
              icon: Icons.call_end_rounded,
              semanticLabel: 'End call',
              size: 44,
              background: p.urgent,
              foreground: Colors.white,
              onPressed: onEnd,
            ),
          ],
        ],
      ),
    );
  }
}

/// Friendly microcopy instead of "TRANSCRIPTION ACTIVE" (scope 24).
class _ReadingBanner extends StatelessWidget {
  const _ReadingBanner({
    required this.mode,
    required this.contact,
    required this.onChangeLanguage,
  });

  final CallMode mode;
  final Contact contact;

  /// Opens the choice of what the other person speaks.
  final VoidCallback onChangeLanguage;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final sip = context.sip;
    final connected = sip.callStatus == LiveCallStatus.connected;
    // While captions are not flowing the banner says so, in the place the
    // user is already looking — an empty transcript alone reads as silence.
    final state = connected ? sip.captionState : CaptionState.live;
    final tone = state == CaptionState.live ? p.talk : p.sun;
    final soft = state == CaptionState.live ? p.talkSoft : p.sunSoft;

    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(18, 4, 18, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: soft,
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Row(
          children: [
            Icon(
              switch (state) {
                CaptionState.live => Icons.auto_awesome_rounded,
                CaptionState.reconnecting => Icons.sync_rounded,
                CaptionState.unavailable =>
                  Icons.closed_caption_disabled_rounded,
              },
              size: 16,
              color: tone,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (state) {
                _ when !connected =>
                  "Captions will appear in ${languageName(app.readingLanguage)}",
                CaptionState.live =>
                  "Live captions in ${languageName(app.readingLanguage)}",
                CaptionState.reconnecting => 'Captions paused — reconnecting…',
                CaptionState.unavailable =>
                  "Captions aren't connecting. Still trying — your typed "
                      'replies still work.',
              }, style: context.type.titleSmall?.copyWith(color: tone)),
            ),
            const SizedBox(width: 8),
            _TheirLanguageChip(
              language: sip.theirLanguage ?? contact.speaksLanguage,
              tone: tone,
              onTap: onChangeLanguage,
            ),
          ],
        ),
      ),
    );
  }
}

/// What the other person speaks, and the way to change it mid-call.
///
/// The app guesses from the contact, and the guess is wrong whenever someone
/// else picks up. Changing it here is what makes their words readable again.
class _TheirLanguageChip extends StatelessWidget {
  const _TheirLanguageChip({
    required this.language,
    required this.tone,
    required this.onTap,
  });

  final String language;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final name = languageName(language);
    return Semantics(
      button: true,
      label: 'They speak $name. Change',
      excludeSemantics: true,
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.translate_rounded, size: 14, color: tone),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.labelSmall?.copyWith(color: tone),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, size: 16, color: tone),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks the language the other person speaks, for this call.
class _LanguageSheet extends StatelessWidget {
  const _LanguageSheet({
    required this.name,
    required this.selected,
    required this.onPick,
  });

  final String name;
  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('What does $name speak?', style: context.type.headlineSmall),
              const SizedBox(height: 4),
              Text(
                'Their words and your replies are translated to match, for '
                'this call.',
                style: context.type.bodyMedium,
              ),
              const SizedBox(height: AppGap.xl),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: kLanguages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: AppGap.sm),
                  itemBuilder: (context, i) {
                    final language = kLanguages[i];
                    final chosen = language.code == selected;
                    return SoftCard(
                      elevated: false,
                      color: chosen ? p.talkSoft : p.surfaceSoft,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      onTap: () => onPick(language.code),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              language.nativeName == language.name
                                  ? language.name
                                  : '${language.name} · ${language.nativeName}',
                              style: context.type.bodyLarge,
                            ),
                          ),
                          if (language.isPreview) ...[
                            const SizedBox(width: AppGap.sm),
                            Text('beta', style: context.type.labelSmall),
                          ],
                          if (chosen) ...[
                            const SizedBox(width: AppGap.sm),
                            Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: p.talk,
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  const _Bubble({required this.line, required this.contact});

  final TranscriptLine line;
  final Contact contact;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _showOriginal = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final line = widget.line;
    final mine = line.fromUser;
    final tone = mine ? p.brand : accentFor(context, widget.contact.accent);

    return Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, right: 6, bottom: 5),
          child: Text(
            mine ? 'You' : line.speaker,
            style: context.type.labelSmall?.copyWith(color: tone),
          ),
        ),
        GestureDetector(
          onTap: line.isTranslated
              ? () => setState(() => _showOriginal = !_showOriginal)
              : null,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: mine ? p.brand : p.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(22),
                topRight: const Radius.circular(22),
                bottomLeft: Radius.circular(mine ? 22 : 7),
                bottomRight: Radius.circular(mine ? 7 : 22),
              ),
              boxShadow: [
                BoxShadow(
                  color: p.shadow,
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.text,
                  style: context.type.bodyLarge?.copyWith(
                    color: mine ? p.onBrand : p.ink,
                    fontSize: 18,
                  ),
                ),
                if (line.isTranslated) ...[
                  const SizedBox(height: AppGap.sm),
                  AnimatedCrossFade(
                    duration: AppMotion.quick,
                    crossFadeState: _showOriginal
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.translate_rounded,
                          size: 13,
                          color: p.inkFaint,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Translated from ${languageName(line.originalLanguage ?? 'hi')} · tap to see',
                          style: context.type.labelSmall?.copyWith(
                            color: p.inkFaint,
                          ),
                        ),
                      ],
                    ),
                    secondChild: Container(
                      padding: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: p.outline)),
                      ),
                      child: Text(
                        line.original ?? '',
                        style: context.type.bodyMedium?.copyWith(
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ),
                ],
                if (line.translationOnly) ...[
                  const SizedBox(height: AppGap.sm),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.translate_rounded,
                        size: 13,
                        color: p.inkFaint,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Translated from ${languageName(line.originalLanguage!)}',
                          style: context.type.labelSmall?.copyWith(
                            color: p.inkFaint,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (mine && line.spokenAloud) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.volume_up_rounded,
                        size: 12,
                        color: p.onBrand.withValues(alpha: 0.75),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Sent for playback',
                        style: context.type.labelSmall?.copyWith(
                          color: p.onBrand.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.mode,
    required this.controller,
    this.focusNode,
    required this.muted,
    required this.speaker,
    required this.spokenAloud,
    required this.onSend,
    required this.sending,
    required this.connected,
    this.compact = false,
    this.suggestions = kSuggestedReplies,
    this.status,
    required this.onToggleMute,
    required this.onToggleSpeaker,
    required this.onEnd,
  });

  final CallMode mode;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool muted;
  final bool speaker;

  /// False until text-to-speech exists. Typed lines are then notes, not speech,
  /// and the composer says so instead of implying the caller heard them.
  final bool spokenAloud;
  final ValueChanged<String> onSend;
  final bool sending;
  final bool connected;

  /// True while the keyboard is up: only the text field stays, so the
  /// captions keep the room. The header carries the End button meanwhile.
  final bool compact;

  /// The one-tap replies shown above the reply box.
  final List<String> suggestions;
  final String? status;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSpeaker;
  final VoidCallback onEnd;

  void _openPhrases(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _PhraseSheet(
        onPick: (text) {
          Navigator.of(sheetContext).pop();
          onSend(text);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final speaking = mode == CallMode.readAndSpeak;

    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        AppGap.md,
        16,
        AppGap.md + MediaQuery.of(context).padding.bottom * 0.2,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
        boxShadow: [
          BoxShadow(
            color: p.shadow,
            blurRadius: 30,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!speaking) ...[
            // Hidden while typing, but never removed: taking it out of the
            // column moved the reply box, Flutter rebuilt the box, it lost
            // focus and the keyboard shut again — typing became impossible.
            Visibility(
              visible: !compact,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppGap.md),
                child: SizedBox(
                  height: 52 * MediaQuery.textScalerOf(context).scale(1),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final reply in suggestions) ...[
                        _SuggestionChip(
                          text: reply,
                          onTap: () => onSend(reply),
                        ),
                        const SizedBox(width: AppGap.sm),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _CircleAction(
                  icon: Icons.bookmark_rounded,
                  tooltip: 'Saved phrases',
                  onTap: () => _openPhrases(context),
                ),
                const SizedBox(width: AppGap.sm),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: sending || !connected ? null : onSend,
                    style: context.type.bodyLarge,
                    decoration: InputDecoration(
                      hintText: spokenAloud
                          ? 'Type your reply'
                          : 'Type a note (not spoken yet)',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppGap.sm),
                RoundControl(
                  icon: Icons.send_rounded,
                  size: 52,
                  background: p.brand,
                  foreground: p.onBrand,
                  semanticLabel: sending ? 'Sending reply' : 'Send reply',
                  enabled: connected && !sending,
                  onPressed: () => onSend(controller.text),
                ),
              ],
            ),
          ] else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: p.talkSoft,
                borderRadius: BorderRadius.circular(AppRadius.field),
              ),
              child: Row(
                children: [
                  SpeakingBars(color: p.talk, bars: 5, height: 22),
                  const SizedBox(width: AppGap.lg),
                  Expanded(
                    child: Text(
                      'Speak normally — they hear your own voice',
                      style: context.type.titleSmall?.copyWith(color: p.talk),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openPhrases(context),
                    child: const Text('Phrases'),
                  ),
                ],
              ),
            ),
          if (status != null) ...[
            const SizedBox(height: AppGap.sm),
            Semantics(
              liveRegion: true,
              child: Text(status!, style: context.type.bodySmall),
            ),
          ],
          if (!compact) ...[
            const SizedBox(height: AppGap.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                RoundControl(
                  icon: muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  label: muted ? 'Unmute' : 'Mute',
                  active: muted,
                  size: 54,
                  background: muted ? p.ink : p.surfaceSoft,
                  onPressed: onToggleMute,
                ),
                RoundControl(
                  icon: speaker
                      ? Icons.volume_up_rounded
                      : Icons.hearing_rounded,
                  label: 'Speaker',
                  semanticLabel: speaker
                      ? 'Turn speaker off'
                      : 'Turn speaker on',
                  active: speaker,
                  size: 54,
                  background: speaker ? p.ink : p.surfaceSoft,
                  onPressed: onToggleSpeaker,
                ),
                RoundControl(
                  icon: Icons.call_end_rounded,
                  label: 'End',
                  size: 54,
                  background: p.urgent,
                  foreground: Colors.white,
                  onPressed: onEnd,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.brandSoft,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            text,
            style: context.type.titleSmall?.copyWith(color: p.brand),
          ),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({required this.icon, required this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = p.inkSoft;
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: c.withValues(alpha: context.isDark ? 0.2 : 0.11),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: c, size: 23),
          ),
        ),
      ),
    );
  }
}

/// Saved sentences, one tap to speak (scope 7).
class _PhraseSheet extends StatelessWidget {
  const _PhraseSheet({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final phrases = context.app.phrases;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your saved phrases', style: context.type.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'Tap one and we will say it aloud.',
              style: context.type.bodyMedium,
            ),
            const SizedBox(height: AppGap.xl),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: phrases.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppGap.sm),
                itemBuilder: (context, i) => SoftCard(
                  elevated: false,
                  color: context.palette.surfaceSoft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  onTap: () => onPick(phrases[i].text),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          phrases[i].text,
                          style: context.type.bodyLarge,
                        ),
                      ),
                      Icon(
                        Icons.volume_up_rounded,
                        size: 20,
                        color: context.palette.brand,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sentence being spoken right now, shown faded under the finished lines.
///
/// Without this the screen sits still while someone is mid-sentence, which
/// reads as a dropped call to the person relying on it.
class _PendingCaption extends StatelessWidget {
  const _PendingCaption({required this.text, required this.contact});

  final String text;
  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tone = accentFor(context, contact.accent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 5),
          child: Row(
            children: [
              Text(
                contact.name,
                style: context.type.labelSmall?.copyWith(color: tone),
              ),
              const SizedBox(width: 6),
              SpeakingBars(color: tone, bars: 3, height: 11),
            ],
          ),
        ),
        Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.82,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: p.surface.withValues(alpha: 0.6),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(7),
              bottomRight: Radius.circular(22),
            ),
          ),
          child: Text(
            text,
            style: context.type.bodyLarge?.copyWith(
              color: p.inkSoft,
              fontSize: 18,
            ),
          ),
        ),
      ],
    );
  }
}
