import 'package:flutter/material.dart';

import '../../services/account_service.dart';
import 'legal_screen.dart';
import '../../data/languages.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';

/// Shared frame so every settings screen looks the same (scope 23).
class _SettingsScaffold extends StatelessWidget {
  const _SettingsScaffold({
    required this.title,
    required this.children,
    this.subtitle,
    this.tint,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppBackground(
        tint: tint,
        child: SafeArea(
          child: Column(
            children: [
              ScreenHeader(title: title),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, AppGap.xl, 20, 30),
                  children: [
                    if (subtitle != null) ...[
                      Text(
                        subtitle!,
                        style: context.type.bodyLarge?.copyWith(
                          color: context.palette.inkSoft,
                        ),
                      ),
                      const SizedBox(height: AppGap.xl),
                    ],
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Communication -----------------------------------------------------------

class CommunicationSettingsScreen extends StatelessWidget {
  const CommunicationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return _SettingsScaffold(
      title: 'Communication',
      tint: p.talk,
      subtitle: 'How you read calls, and how CallAssist speaks for you.',
      children: [
        const SectionLabel('How you communicate'),
        for (final skill in CommunicationSkill.values.where(
          (skill) => skill != CommunicationSkill.signs,
        )) ...[
          ChoiceTile(
            title: skill.label,
            blurb: skill.blurb,
            multi: true,
            selected: app.hasSkill(skill),
            onTap: () => app.toggleSkill(skill),
          ),
          const SizedBox(height: AppGap.sm),
        ],

        const SizedBox(height: AppGap.xl),
        const SectionLabel('I prefer to read'),
        Wrap(
          spacing: AppGap.sm,
          runSpacing: AppGap.sm,
          children: [
            for (final language in kLanguages)
              SelectChip(
                label: language.name,
                sublabel: language.nativeName == language.name
                    ? null
                    : language.nativeName,
                selected: app.readingLanguage == language.code,
                onTap: () => app.readingLanguage = language.code,
              ),
          ],
        ),

        const SizedBox(height: AppGap.xl),
        const SectionLabel('People I call usually speak'),
        Wrap(
          spacing: AppGap.sm,
          runSpacing: AppGap.sm,
          children: [
            for (final language in kLanguages)
              SelectChip(
                label: language.name,
                sublabel: language.isPreview ? 'beta' : null,
                tone: p.talk,
                selected: app.theirLanguages.contains(language.code),
                onTap: () => app.toggleTheirLanguage(language.code),
              ),
          ],
        ),

        const SizedBox(height: AppGap.xl),
        const SectionLabel('Your voice'),
        for (final voice in SpeakingVoice.values) ...[
          ChoiceTile(
            title: voice.label,
            blurb: voice.blurb,
            icon: voice == SpeakingVoice.custom
                ? Icons.mic_rounded
                : Icons.graphic_eq_rounded,
            selected: app.voice == voice,
            onTap: () => app.voice = voice,
          ),
          const SizedBox(height: AppGap.sm),
        ],
      ],
    );
  }
}

// --- Calling -----------------------------------------------------------------

class CallingSettingsScreen extends StatelessWidget {
  const CallingSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return _SettingsScaffold(
      title: 'Calling',
      tint: p.talk,
      subtitle: 'What happens by default when a call starts.',
      children: [
        const SectionLabel('Default call mode'),
        for (final mode in CallMode.values.where(
          (mode) => mode != CallMode.readAndSign,
        )) ...[
          ChoiceTile(
            title: mode.title,
            blurb: mode == CallMode.automatic
                ? 'Decide from your communication profile'
                : '${mode.them}. ${mode.you}.',
            accent: p.talk,
            selected: app.defaultCallMode == mode,
            onTap: () => app.defaultCallMode = mode,
          ),
          const SizedBox(height: AppGap.sm),
        ],

        const SizedBox(height: AppGap.xl),
        SectionLabel(app.path.hasAssistant ? 'Incoming calls' : 'During calls'),
        RowGroup(
          children: [
            if (app.path.hasAssistant)
              SwitchRow(
                title: 'Answer with CallAssist',
                blurb: 'Turn captions on as soon as you pick up',
                icon: Icons.phone_callback_rounded,
                tone: p.talk,
                value: app.autoAnswerWithCallCentral,
                onChanged: (v) => app.autoAnswerWithCallCentral = v,
              ),
            SwitchRow(
              title: 'Tell them the call is assisted',
              blurb:
                  'We say "this call is being assisted by CallAssist India" when the call connects, '
                  'so they speak normally',
              icon: Icons.campaign_rounded,
              tone: p.talk,
              value: app.announceAssistance,
              onChanged: (v) => app.announceAssistance = v,
            ),
            SwitchRow(
              title: 'Speaker on by default',
              icon: Icons.volume_up_rounded,
              tone: p.talk,
              value: app.speakerByDefault,
              onChanged: (v) => app.speakerByDefault = v,
            ),
          ],
        ),
      ],
    );
  }
}

// --- Assistant ---------------------------------------------------------------

class AssistantSettingsScreen extends StatelessWidget {
  const AssistantSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return _SettingsScaffold(
      title: 'Assistant',
      tint: p.assist,
      subtitle: 'How much your assistant can do without checking with you.',
      children: [
        const _YourNameCard(),
        const SizedBox(height: AppGap.xl),
        RowGroup(
          children: [
            SwitchRow(
              title: 'Decide small things for me',
              blurb:
                  'Accept a 8:30 table when 8:00 is full. Anything bigger, it asks.',
              icon: Icons.tune_rounded,
              tone: p.assist,
              value: app.assistantDecidesMinor,
              onChanged: (v) => app.assistantDecidesMinor = v,
            ),
          ],
        ),
        const SizedBox(height: AppGap.xl),
        SoftCard(
          color: p.surfaceSoft,
          elevated: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_rounded, size: 20, color: p.inkSoft),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: Text(
                  'Your assistant will never agree to a payment, share a one-time '
                  'password, or confirm a cancellation without asking you first.',
                  style: context.type.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What the assistant calls you when it introduces itself.
///
/// Editable here rather than only during sign-up, because the name is spoken to
/// a stranger on every call the assistant makes. Anyone who signed up before
/// this was asked for is carrying whatever the app happened to be seeded with,
/// and the only place they would ever find out is a real call.
class _YourNameCard extends StatefulWidget {
  const _YourNameCard();

  @override
  State<_YourNameCard> createState() => _YourNameCardState();
}

class _YourNameCardState extends State<_YourNameCard> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = AppScope.read(context).displayName;
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _name => _controller.text.trim();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeading(
            icon: Icons.badge_rounded,
            label: 'Your name',
            color: p.assist,
          ),
          const SizedBox(height: AppGap.sm),
          Text(
            _name.isEmpty
                ? 'Your assistant needs a name to introduce itself with.'
                : 'Your assistant says: "Hi, I\'m $_name\'s AI assistant."',
            style: context.type.bodyMedium?.copyWith(color: p.inkSoft),
          ),
          const SizedBox(height: AppGap.md),
          TextField(
            controller: _controller,
            textCapitalization: TextCapitalization.words,
            style: context.type.titleMedium,
            decoration: const InputDecoration(hintText: 'Your first name'),
            onSubmitted: (_) => _save(),
            onTapOutside: (_) {
              FocusScope.of(context).unfocus();
              _save();
            },
          ),
        ],
      ),
    );
  }

  void _save() {
    if (_name.isEmpty) return;
    AppScope.read(context).setDisplayName(_name);
  }
}

// --- Accessibility -----------------------------------------------------------

class AccessibilitySettingsScreen extends StatelessWidget {
  const AccessibilitySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return _SettingsScaffold(
      title: 'Accessibility',
      subtitle: 'Make CallAssist comfortable to read and use.',
      children: [
        const SectionLabel('Caption size'),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'I am outside the building.',
                style: context.type.bodyLarge?.copyWith(fontSize: 18),
              ),
              const SizedBox(height: AppGap.md),
              Row(
                children: [
                  Text('A', style: context.type.bodySmall),
                  Expanded(
                    child: Slider(
                      value: app.captionScale,
                      min: 0.85,
                      max: 1.6,
                      divisions: 5,
                      label: '${(app.captionScale * 100).round()}%',
                      onChanged: (v) => app.captionScale = v,
                    ),
                  ),
                  Text('A', style: context.type.headlineSmall),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppGap.xl),
        const SectionLabel('Display'),
        RowGroup(
          children: [
            SwitchRow(
              title: 'High contrast',
              blurb: 'Stronger borders and text',
              icon: Icons.contrast_rounded,
              value: app.highContrast,
              onChanged: (v) => app.highContrast = v,
            ),
            SwitchRow(
              title: 'Reduce motion',
              blurb: 'Turn off pulses and animated waveforms',
              icon: Icons.motion_photos_off_rounded,
              value: app.reduceMotion,
              onChanged: (v) => app.reduceMotion = v,
            ),
            SwitchRow(
              title: 'Haptics',
              blurb: 'Feel a small tap when something happens',
              icon: Icons.vibration_rounded,
              value: app.haptics,
              onChanged: (v) => app.haptics = v,
            ),
            SwitchRow(
              title: 'Flash for notifications',
              blurb: 'Use the camera light for incoming calls',
              icon: Icons.flashlight_on_rounded,
              tone: p.sun,
              value: app.flashNotifications,
              onChanged: (v) => app.flashNotifications = v,
            ),
          ],
        ),
        const SizedBox(height: AppGap.xl),
        const SectionLabel('Appearance'),
        RowGroup(
          children: [
            for (final mode in ThemeMode.values)
              AppRow(
                title: switch (mode) {
                  ThemeMode.system => 'Match my phone',
                  ThemeMode.light => 'Always light',
                  ThemeMode.dark => 'Always dark',
                },
                icon: switch (mode) {
                  ThemeMode.system => Icons.brightness_auto_rounded,
                  ThemeMode.light => Icons.light_mode_rounded,
                  ThemeMode.dark => Icons.dark_mode_rounded,
                },
                onTap: () => app.themeMode = mode,
                trailing: app.themeMode == mode
                    ? Icon(Icons.check_circle_rounded, color: p.brand)
                    : const SizedBox(width: 24),
              ),
          ],
        ),
      ],
    );
  }
}

// --- Privacy -----------------------------------------------------------------

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key, this.startDelete = false});

  /// Opens straight into the deletion flow. Both stores require account
  /// deletion to be easy to find, so You offers it as its own row rather than
  /// burying it two taps down inside a screen about transcripts.
  final bool startDelete;

  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  final _account = AccountService();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.startDelete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _deleteAccount();
      });
    }
  }

  @override
  void dispose() {
    _account.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function() operation, {
    String? success,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      if (mounted && success != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AccountFailure
              ? error.message
              : 'Could not complete this. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteAccount() async {
    final state = context.app;
    if (!await _confirm(
      'Delete your account?',
      'This permanently removes your account, contacts, saved requests and transcripts, '
          'and cancels scheduled assistant calls. End any active calls first. '
          'Deleting the account does not cancel an Apple or Google subscription. '
          'Cancel it in your store subscription settings to stop future charges. '
          'We will verify your phone number before deleting.',
    )) {
      return;
    }
    if (!mounted) return;
    await _run(() async {
      final id = await _account.sendDeletionCode();
      if (!mounted) return;
      String code = '';
      if (id.isNotEmpty) {
        final entered = await showDialog<String>(
          context: context,
          builder: (_) => const _DeletionCodeDialog(),
        );
        if (entered == null) return;
        code = entered;
      }
      await _account.deleteAccount(state, id, code);
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return _SettingsScaffold(
      title: 'Privacy',
      subtitle: 'Choose how long to keep transcripts and manage your data.',
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              _error!,
              style: TextStyle(color: context.palette.urgent),
            ),
          ),
        AbsorbPointer(
          absorbing: _busy,
          child: Column(
            children: [
              const SectionLabel('Delete transcripts automatically'),
              for (final option in TranscriptRetention.values) ...[
                ChoiceTile(
                  title: option.label,
                  selected: app.retention == option,
                  onTap: () => _run(
                    () => _account.setRetention(app, option),
                    success: 'Retention updated',
                  ),
                ),
                const SizedBox(height: AppGap.sm),
              ],
              const SizedBox(height: AppGap.lg),
              const Text(
                'This controls full transcripts. Call history, requests and summaries remain until you delete your account. Expired transcripts are normally cleared by the server within a minute.',
              ),
              const SizedBox(height: AppGap.xl),
              RowGroup(
                children: [
                  AppRow(
                    title: 'Download my data',
                    blurb: 'Save or share a JSON file',
                    icon: Icons.download_rounded,
                    onTap: () => _run(
                      () => _account.export(
                        app,
                        (context.findRenderObject() as RenderBox).localToGlobal(
                              Offset.zero,
                            ) &
                            (context.findRenderObject() as RenderBox).size,
                      ),
                    ),
                  ),
                  AppRow(
                    title: 'Delete all transcripts',
                    blurb: 'Keep requests and summaries',
                    icon: Icons.delete_sweep_rounded,
                    danger: true,
                    onTap: () async {
                      if (await _confirm(
                        'Delete all transcripts?',
                        'Saved conversations will be permanently removed. Requests, call history and summaries remain.',
                      )) {
                        await _run(
                          () => _account.deleteTranscripts(app),
                          success: 'Saved transcripts deleted',
                        );
                      }
                    },
                  ),
                  AppRow(
                    title: 'Manage subscription',
                    icon: Icons.receipt_long_outlined,
                    onTap: () =>
                        openSupportLink(context, subscriptionManagementUrl),
                  ),
                  AppRow(
                    title: 'Delete my account',
                    blurb: 'Permanently remove your account and data',
                    icon: Icons.person_remove_rounded,
                    danger: true,
                    onTap: _deleteAccount,
                  ),
                  AppRow(
                    title: 'Privacy policy',
                    icon: Icons.policy_outlined,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LegalScreen(
                          title: 'Privacy policy',
                          asset: 'assets/legal/privacy.txt',
                        ),
                      ),
                    ),
                  ),
                  AppRow(
                    title: 'Terms of use',
                    icon: Icons.description_outlined,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LegalScreen(
                          title: 'Terms of use',
                          asset: 'assets/legal/terms.txt',
                        ),
                      ),
                    ),
                  ),
                  AppRow(
                    title: 'Contact support',
                    blurb: 'rehaancubes@gmail.com',
                    icon: Icons.mail_outline,
                    onTap: () => openSupportLink(
                      context,
                      'mailto:rehaancubes@gmail.com?subject=CallAssist%20India%20support',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DeletionCodeDialog extends StatefulWidget {
  const _DeletionCodeDialog();
  @override
  State<_DeletionCodeDialog> createState() => _DeletionCodeDialogState();
}

class _DeletionCodeDialogState extends State<_DeletionCodeDialog> {
  final _input = TextEditingController();
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Verify your phone'),
    content: TextField(
      controller: _input,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      maxLength: 6,
      decoration: const InputDecoration(labelText: 'SMS verification code'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _input.text),
        child: const Text('Delete account'),
      ),
    ],
  );
}

// --- Saved phrases -----------------------------------------------------------

class PhrasesScreen extends StatefulWidget {
  const PhrasesScreen({super.key});

  @override
  State<PhrasesScreen> createState() => _PhrasesScreenState();
}

class _PhrasesScreenState extends State<PhrasesScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return _SettingsScaffold(
      title: 'Saved phrases',
      subtitle:
          'Sentences you use often. One tap on a call and we say them aloud.',
      children: [
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  style: context.type.bodyLarge,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (v) {
                    app.addPhrase(v);
                    _input.clear();
                  },
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: 'Add a phrase',
                    hintStyle: context.type.bodyLarge?.copyWith(
                      color: p.inkFaint,
                    ),
                  ),
                ),
              ),
              RoundControl(
                icon: Icons.add_rounded,
                semanticLabel: 'Save phrase',
                size: 48,
                background: p.brand,
                foreground: p.onBrand,
                onPressed: () {
                  app.addPhrase(_input.text);
                  _input.clear();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppGap.xl),
        const SectionLabel('Pinned to the call screen'),
        for (final phrase in app.phrases) ...[
          SoftCard(
            elevated: false,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => app.togglePhrasePin(phrase.id),
                  icon: Icon(
                    phrase.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    color: phrase.pinned ? p.sun : p.inkFaint,
                    size: 21,
                  ),
                ),
                Expanded(
                  child: Text(phrase.text, style: context.type.bodyLarge),
                ),
                IconButton(
                  onPressed: () => app.removePhrase(phrase.id),
                  icon: Icon(Icons.close_rounded, color: p.inkFaint, size: 20),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppGap.sm),
        ],
      ],
    );
  }
}
