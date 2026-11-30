import 'package:flutter/material.dart';

import '../../data/languages.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'live_call_screen.dart';

/// Choose who to call and how to talk to them (scope 4).
///
/// The mode picker remembers the last choice, so for most people this screen is
/// pick-a-name then one tap on Call.
class CallSetupScreen extends StatefulWidget {
  const CallSetupScreen({super.key, this.contact});

  final Contact? contact;

  @override
  State<CallSetupScreen> createState() => _CallSetupScreenState();
}

class _CallSetupScreenState extends State<CallSetupScreen> {
  Contact? _selected;
  CallMode? _mode;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = widget.contact;
  }

  CallMode get _effectiveMode => _mode ?? context.app.defaultCallMode;

  List<Contact> _results() {
    final all = context.app.contacts;
    if (_query.trim().isEmpty) return all;
    final q = _query.toLowerCase();
    return all
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              (c.role ?? '').toLowerCase().contains(q) ||
              c.phone.replaceAll(' ', '').contains(q.replaceAll(' ', '')),
        )
        .toList();
  }

  void _start() {
    final contact = _selected;
    if (contact == null) return;
    // Resolved here, not inside the route builder: the builder runs once this
    // screen has been replaced, and reading state through its dead context is
    // what put a red screen in front of the call.
    final app = context.app;
    app.defaultCallMode = _effectiveMode;
    final mode = app.resolveMode(_effectiveMode);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LiveCallScreen(contact: contact, mode: mode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final selected = _selected;

    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              ScreenHeader(title: 'Call someone'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, AppGap.xl, 20, 20),
                  children: [
                    if (selected == null) ...[
                      TextField(
                        autofocus: true,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: const InputDecoration(
                          hintText: 'Search a name or number',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                      const SizedBox(height: AppGap.xl),
                      const SectionLabel('Your people'),
                      for (final contact in _results()) ...[
                        _ContactRow(
                          contact: contact,
                          onTap: () => setState(() => _selected = contact),
                        ),
                        const SizedBox(height: AppGap.sm),
                      ],
                      if (_results().isEmpty)
                        EmptyNote(
                          icon: Icons.person_search_rounded,
                          title: 'Nobody by that name',
                          blurb:
                              'Try a different spelling, or use Quick call to dial a number.',
                        ),
                    ] else ...[
                      _SelectedContact(
                        contact: selected,
                        onChange: () => setState(() => _selected = null),
                      ),
                      const SizedBox(height: AppGap.xxl),
                      if (context.app.path.hasAccess) ...[
                        const SectionLabel('How do you want to communicate?'),
                        for (final mode in CallMode.values.where(
                          (mode) => mode != CallMode.readAndSign,
                        )) ...[
                          ChoiceTile(
                            title: mode.title,
                            blurb: mode == CallMode.automatic
                                ? 'Uses your saved preferences — ${context.app.resolveMode(CallMode.automatic).title}'
                                : '${mode.them}. ${mode.you}.',
                            icon: switch (mode) {
                              CallMode.readAndType => Icons.keyboard_rounded,
                              CallMode.readAndSpeak => Icons.mic_rounded,
                              CallMode.readAndSign =>
                                Icons.sign_language_rounded,
                              CallMode.automatic => Icons.auto_mode_rounded,
                            },
                            accent: p.talk,
                            selected: _effectiveMode == mode,
                            onTap: () => setState(() => _mode = mode),
                          ),
                          const SizedBox(height: AppGap.md),
                        ],
                      ],
                      const SizedBox(height: AppGap.sm),
                      _LanguageNote(contact: selected),
                    ],
                  ],
                ),
              ),
              if (selected != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: BigButton(
                    label: 'Call ${selected.name}',
                    icon: Icons.phone_rounded,
                    color: p.talk,
                    foreground: Colors.white,
                    onPressed: _start,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({required this.contact, required this.onTap});

  final Contact contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Monogram(initials: contact.initials, accent: contact.accent),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(contact.name, style: context.type.titleMedium),
                const SizedBox(height: 2),
                Text(
                  contact.role ?? contact.phone,
                  style: context.type.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Flexible(
            child: Pill(languageName(contact.speaksLanguage), dense: true),
          ),
        ],
      ),
    );
  }
}

class _SelectedContact extends StatelessWidget {
  const _SelectedContact({required this.contact, required this.onChange});

  final Contact contact;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Monogram(initials: contact.initials, accent: contact.accent, size: 88),
        const SizedBox(height: AppGap.lg),
        Text(contact.name, style: context.type.displaySmall),
        const SizedBox(height: 2),
        Text(
          contact.role == null
              ? contact.phone
              : '${contact.role} · ${contact.phone}',
          style: context.type.bodyMedium,
        ),
        const SizedBox(height: AppGap.md),
        TextButton.icon(
          onPressed: onChange,
          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
          label: const Text('Call someone else'),
        ),
      ],
    );
  }
}

class _LanguageNote extends StatelessWidget {
  const _LanguageNote({required this.contact});

  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final same = contact.speaksLanguage == app.readingLanguage;

    return SoftCard(
      color: p.talkSoft,
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(
            same ? Icons.check_circle_rounded : Icons.translate_rounded,
            size: 20,
            color: p.talk,
          ),
          const SizedBox(width: AppGap.md),
          Expanded(
            child: Text(
              same
                  ? 'You both use ${languageName(contact.speaksLanguage)}.'
                  : '${contact.name} speaks ${languageName(contact.speaksLanguage)}. '
                        "You'll read it in ${languageName(app.readingLanguage)}.",
              style: context.type.bodyMedium?.copyWith(color: p.ink),
            ),
          ),
        ],
      ),
    );
  }
}
