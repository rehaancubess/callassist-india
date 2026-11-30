import 'package:flutter/material.dart';

import '../../data/languages.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'impact_screen.dart';
import 'legal_screen.dart';
import 'paywall_screen.dart';
import 'settings_screens.dart';

/// Languages, communication preferences, subscription and settings (scope 25).
class YouTab extends StatelessWidget {
  const YouTab({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return AppBackground(
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 130),
          children: [
            Text('You', style: context.type.displaySmall),
            const SizedBox(height: AppGap.xl),

            SoftCard(
              child: Row(
                children: [
                  Monogram(
                    initials: initialsOf(app.displayName),
                    accent: 2,
                    size: 62,
                  ),
                  const SizedBox(width: AppGap.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(app.displayName, style: context.type.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                          app.phone.isEmpty ? 'Signed in' : app.phone,
                          style: context.type.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Pill(
                      app.plan.label,
                      color: app.isSubscribed ? p.assist : p.talk,
                      dense: true,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: AppGap.xl),
            // Access accounts never see assistant marketing — the assistant
            // is a different account type, not an upgrade they are missing.
            if (!app.path.hasAssistant)
              const _AccessPlanCard()
            else if (app.isSubscribed)
              const _ImpactTeaser()
            else
              const _UpgradeCard(),

            const SizedBox(height: AppGap.xxl),
            const SectionLabel('Communication'),
            RowGroup(
              children: [
                AppRow(
                  title: 'Languages',
                  value: languageName(app.readingLanguage),
                  blurb: 'Reading and translation',
                  icon: Icons.translate_rounded,
                  tone: p.talk,
                  onTap: () =>
                      _open(context, const CommunicationSettingsScreen()),
                ),
                if (app.path.hasAccess)
                  AppRow(
                    title: 'Your voice',
                    value: app.voice.label,
                    blurb: 'How we sound for you',
                    icon: Icons.graphic_eq_rounded,
                    tone: p.brand,
                    onTap: () =>
                        _open(context, const CommunicationSettingsScreen()),
                  ),
                AppRow(
                  title: 'Saved phrases',
                  value: '${app.phrases.length}',
                  blurb: 'Speak them in one tap',
                  icon: Icons.bookmark_rounded,
                  tone: p.sun,
                  onTap: () => _open(context, const PhrasesScreen()),
                ),
              ],
            ),

            const SizedBox(height: AppGap.xl),
            const SectionLabel('Calling'),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    app.path.hasAssistant
                        ? 'Your assistant number'
                        : 'Outgoing number',
                    style: context.type.titleMedium,
                  ),
                  if (app.publicCallingNumber.isNotEmpty)
                    SelectableText(
                      prettyPhone(app.publicCallingNumber),
                      style: context.type.titleLarge,
                    ),
                  Text(app.callingLineStatus, style: context.type.bodySmall),
                  if (app.publicCallingNumber.isEmpty)
                    TextButton(
                      onPressed: app.onRetryLine,
                      child: const Text('Retry number setup'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppGap.md),
            RowGroup(
              children: [
                AppRow(
                  title: 'Call preferences',
                  value: app.defaultCallMode.title,
                  blurb: app.path.hasAssistant
                      ? 'Modes, incoming calls, speaker'
                      : 'Modes and speaker',
                  icon: Icons.phone_rounded,
                  tone: p.talk,
                  onTap: () => _open(context, const CallingSettingsScreen()),
                ),
                if (app.path.hasAssistant)
                  AppRow(
                    title: 'Assistant',
                    blurb: 'How independently it can act',
                    icon: Icons.auto_awesome_rounded,
                    tone: p.assist,
                    onTap: () =>
                        _open(context, const AssistantSettingsScreen()),
                  ),
              ],
            ),

            const SizedBox(height: AppGap.xl),
            const SectionLabel('Accessibility'),
            RowGroup(
              children: [
                AppRow(
                  title: 'Reading and display',
                  blurb: 'Text size, contrast, motion, haptics',
                  icon: Icons.accessibility_new_rounded,
                  tone: p.brand,
                  onTap: () =>
                      _open(context, const AccessibilitySettingsScreen()),
                ),
              ],
            ),

            const SizedBox(height: AppGap.xl),
            const SectionLabel('Privacy and legal'),
            RowGroup(
              children: [
                AppRow(
                  title: 'Transcripts and data',
                  value: app.retention.label,
                  blurb: 'What we keep, for how long',
                  icon: Icons.lock_rounded,
                  tone: p.inkSoft,
                  onTap: () => _open(context, const PrivacySettingsScreen()),
                ),
                AppRow(
                  title: 'Privacy policy',
                  blurb: 'What we collect and why',
                  icon: Icons.policy_rounded,
                  tone: p.inkSoft,
                  onTap: () => _open(
                    context,
                    const LegalScreen(
                      title: 'Privacy policy',
                      asset: 'assets/legal/privacy.txt',
                    ),
                  ),
                ),
                AppRow(
                  title: 'Terms of use',
                  blurb: 'The agreement you are using this under',
                  icon: Icons.description_rounded,
                  tone: p.inkSoft,
                  onTap: () => _open(
                    context,
                    const LegalScreen(
                      title: 'Terms of use',
                      asset: 'assets/legal/terms.txt',
                    ),
                  ),
                ),
                // Its own row, not a control inside another screen: both
                // stores require deletion to be easy to find.
                AppRow(
                  title: 'Delete my account',
                  blurb: 'Remove your account and everything in it',
                  icon: Icons.person_remove_rounded,
                  tone: p.urgent,
                  onTap: () => _open(
                    context,
                    const PrivacySettingsScreen(startDelete: true),
                  ),
                ),
              ],
            ),

            const SizedBox(height: AppGap.xl),
            RowGroup(
              children: [
                AppRow(
                  title: 'Sign out',
                  blurb: app.phone.isEmpty
                      ? 'End this session'
                      : 'Signed in as ${app.phone}',
                  icon: Icons.logout_rounded,
                  onTap: () => _signOut(context),
                ),
              ],
            ),
            const SizedBox(height: AppGap.xl),
            Center(
              child: Text(
                'CallAssist India',
                style: context.type.bodySmall?.copyWith(color: p.inkFaint),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  static Future<void> _signOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You will need your phone number and a code to sign back in. '
          'Your text size and display settings stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Stay signed in'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: dialogContext.palette.urgent,
              minimumSize: const Size(110, 46),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    // Drop any pushed screens first, so the welcome screen is not left
    // sitting underneath a settings page.
    Navigator.of(context).popUntil((route) => route.isFirst);
    AppScope.read(context).signOut();
  }
}

class _UpgradeCard extends StatelessWidget {
  const _UpgradeCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      color: p.assistSoft,
      elevated: false,
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PaywallScreen())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: Icons.auto_awesome_rounded,
                color: p.assist,
                size: 44,
              ),
              const SizedBox(width: AppGap.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Calling assistant',
                      style: context.type.titleLarge?.copyWith(color: p.assist),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Let AI make your calls — and help keep accessible calling free',
                      style: context.type.bodySmall?.copyWith(
                        color: p.assist.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppGap.lg),
          BigButton(
            label: 'See plans',
            color: p.assist,
            foreground: Colors.white,
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const PaywallScreen())),
          ),
        ],
      ),
    );
  }
}

class _ImpactTeaser extends StatelessWidget {
  const _ImpactTeaser();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ImpactScreen())),
      child: Row(
        children: [
          IconTile(icon: Icons.favorite_rounded, color: p.brand, size: 46),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your impact', style: context.type.titleLarge),
                const SizedBox(height: 2),
                Text(
                  'Your subscription helps keep accessible calling free',
                  style: context.type.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: p.inkFaint, size: 24),
        ],
      ),
    );
  }
}

/// Shown on an Access account in place of the upgrade card.
class _AccessPlanCard extends StatelessWidget {
  const _AccessPlanCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      color: p.talkSoft,
      elevated: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(
            icon: Icons.volunteer_activism_rounded,
            color: p.talk,
            size: 46,
          ),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CallAssist Access',
                  style: context.type.titleLarge?.copyWith(color: p.talk),
                ),
                const SizedBox(height: 2),
                Text(
                  'Captions, typed speech, sign and translation — '
                  'free, with no limits and nothing to upgrade.',
                  style: context.type.bodyMedium?.copyWith(color: p.ink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
