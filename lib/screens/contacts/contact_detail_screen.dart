import 'package:flutter/material.dart';

import '../../data/languages.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import '../call/start_call.dart';

/// A contact carries its own communication settings (scope 18), so calls to
/// this person work without thinking about it every time.
class ContactDetailScreen extends StatelessWidget {
  const ContactDetailScreen({super.key, required this.contactId});

  final String contactId;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final contact = app.contactById(contactId);

    if (contact == null) {
      return Scaffold(
        body: AppBackground(
          child: SafeArea(
            child: EmptyNote(
              icon: Icons.person_off_rounded,
              title: 'Contact removed',
              blurb: 'This person is no longer in your contacts.',
              action: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ),
          ),
        ),
      );
    }

    final translates = contact.speaksLanguage != app.readingLanguage;

    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    const SoftBackButton(),
                    const Spacer(),
                    IconButton(
                      onPressed: () => app.updateContact(
                        contact.copyWith(favourite: !contact.favourite),
                      ),
                      icon: Icon(
                        contact.favourite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: contact.favourite ? p.sun : p.inkSoft,
                        size: 28,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, AppGap.md, 20, 24),
                  children: [
                    Center(
                      child: Column(
                        children: [
                          Monogram(
                            initials: contact.initials,
                            accent: contact.accent,
                            size: 96,
                          ),
                          const SizedBox(height: AppGap.lg),
                          Text(contact.name, style: context.type.displaySmall),
                          if (contact.role != null) ...[
                            const SizedBox(height: 2),
                            Text(contact.role!, style: context.type.bodyMedium),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            contact.phone,
                            style: context.type.bodyMedium?.copyWith(
                              color: p.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppGap.xl),
                    BigButton(
                      label: 'Call ${contact.name}',
                      icon: Icons.phone_rounded,
                      color: p.talk,
                      foreground: Colors.white,
                      onPressed: () => startCall(context, contact: contact),
                    ),
                    const SizedBox(height: AppGap.xxl),
                    if (translates) ...[
                      SoftCard(
                        color: p.talkSoft,
                        elevated: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CardHeading(
                              icon: Icons.translate_rounded,
                              label: 'Automatic translation',
                              color: p.talk,
                            ),
                            const SizedBox(height: AppGap.sm),
                            Text(
                              '${contact.name} speaks ${languageName(contact.speaksLanguage)}. '
                              'You read ${languageName(app.readingLanguage)}. '
                              'We handle the rest.',
                              style: context.type.bodyMedium?.copyWith(
                                color: p.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppGap.xl),
                    ],
                    const SectionLabel('They speak'),
                    Wrap(
                      spacing: AppGap.sm,
                      runSpacing: AppGap.sm,
                      children: [
                        for (final language in kLanguages)
                          SelectChip(
                            label: language.name,
                            tone: p.talk,
                            selected: contact.speaksLanguage == language.code,
                            onTap: () => app.updateContact(
                              contact.copyWith(speaksLanguage: language.code),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppGap.xl),
                    RowGroup(
                      children: [
                        SwitchRow(
                          title: 'Translate their calls',
                          blurb:
                              'Show me their words in ${languageName(app.readingLanguage)}',
                          icon: Icons.g_translate_rounded,
                          tone: p.talk,
                          value: contact.autoTranslate,
                          onChanged: (v) => app.updateContact(
                            contact.copyWith(autoTranslate: v),
                          ),
                        ),
                        AppRow(
                          title: 'Favourite',
                          blurb: 'Show at the top of your contacts',
                          icon: Icons.star_rounded,
                          tone: p.sun,
                          trailing: Switch.adaptive(
                            value: contact.favourite,
                            onChanged: (v) => app.updateContact(
                              contact.copyWith(favourite: v),
                            ),
                          ),
                        ),
                      ],
                    ),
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
