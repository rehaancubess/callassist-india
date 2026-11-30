import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/cove.dart';
import '../../widgets/app_widgets.dart';
import '../assistant/new_request_screen.dart';
import '../assistant/task_detail_screen.dart';
import '../call/start_call.dart';
import '../call/dial_pad_screen.dart';
import '../contacts/contacts_screen.dart';
import '../shell.dart';
import '../you/paywall_screen.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final assistantAccount = app.path.hasAssistant;
    final live = app.liveTasks;

    return AppBackground(
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          // Home is where the number lives, so pulling asks for it again.
          onRefresh: app.refreshLine,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 130),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Name on its own line, as big as the greeting: it is the
                        // one word on this screen that is about them.
                        Text(
                          app.displayName.isEmpty
                              ? '${_greeting()},'
                              : '${_greeting()},\n${app.displayName}',
                          style: context.type.displaySmall,
                        ),
                        const SizedBox(height: AppGap.sm),
                        Text(
                          assistantAccount
                              ? 'Let CallAssist handle your calls today.'
                              : 'Call anyone, your way.',
                          style: context.type.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  // Cove greets you and, for an assistant account, quietly says
                  // whether anything is happening — an emoji cannot do that.
                  Cove(
                    size: 72,
                    state: assistantAccount && live.isNotEmpty
                        ? coveForTask(live.first.status)
                        : CoveState.idle,
                  ),
                ],
              ),
              const SizedBox(height: AppGap.xxl),

              if (assistantAccount && live.isNotEmpty) ...[
                _LiveTaskBanner(task: live.first),
                const SizedBox(height: AppGap.xl),
              ],

              // The primary action differs by account: an Access user came here
              // to make a call themselves, an Assistant user came to delegate.
              if (assistantAccount)
                _HeroCard(
                  title: 'Tell me what\nto call about',
                  blurb: app.isSubscribed
                      ? "I'll make the call for you"
                      : 'Choose a plan to get started',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => app.isSubscribed
                          ? const NewRequestScreen()
                          : const PaywallScreen(),
                    ),
                  ),
                )
              else
                _HeroCard(
                  title: 'Call someone',
                  blurb: 'Captions and typing — your way',
                  onTap: () => startCall(context),
                ),

              const SizedBox(height: AppGap.xl),
              const _NumberCard(),

              const SizedBox(height: AppGap.xl),
              // An assistant account does not place calls itself, so a dial pad
              // and a call log are shelf-fillers on this screen. Contacts still
              // earns its place: it is who the assistant calls.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (assistantAccount) ...[
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.auto_awesome_rounded,
                          label: 'My requests',
                          blurb: 'Track ongoing and past',
                          color: p.assist,
                          onTap: () => ShellController.maybeOf(
                            context,
                          )?.goTo(AppTab.assistant),
                        ),
                      ),
                      const SizedBox(width: AppGap.md),
                    ],
                    Expanded(
                      child: _ActionTile(
                        icon: Icons.people_alt_rounded,
                        label: 'Contacts',
                        blurb: assistantAccount
                            ? 'People I can call for you'
                            : 'People you call',
                        color: p.brand,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ContactsScreen(),
                          ),
                        ),
                      ),
                    ),
                    if (app.path.hasAccess) ...[
                      const SizedBox(width: AppGap.md),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.history_rounded,
                          label: 'Recent',
                          blurb: 'Calls & transcripts',
                          color: p.talk,
                          onTap: () => ShellController.maybeOf(
                            context,
                          )?.goTo(AppTab.calls),
                        ),
                      ),
                      const SizedBox(width: AppGap.md),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.dialpad_rounded,
                          label: 'Quick call',
                          blurb: 'Any number',
                          color: p.assist,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DialPadScreen(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: AppGap.xl),
              SoftCard(
                color: p.surfaceSoft,
                elevated: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                child: Row(
                  children: [
                    Icon(Icons.favorite_rounded, color: p.assist, size: 20),
                    const SizedBox(width: AppGap.md),
                    Expanded(
                      child: Text(
                        'More time for what matters to you.',
                        style: context.type.titleSmall,
                      ),
                    ),
                    Icon(Icons.eco_rounded, color: p.brand, size: 20),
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

/// The one thing this screen is for, drawn as the mockup's filled card rather
/// than a button: a sage panel with the action spelled out and a round arrow.
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.title,
    required this.blurb,
    required this.onTap,
  });

  final String title;
  final String blurb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      color: p.brand,
      onTap: onTap,
      radius: AppRadius.hero,
      padding: const EdgeInsets.fromLTRB(22, 22, 18, 22),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.type.headlineMedium?.copyWith(
                    color: p.onBrand,
                  ),
                ),
                const SizedBox(height: AppGap.sm),
                Text(
                  blurb,
                  style: context.type.bodyMedium?.copyWith(
                    color: p.onBrand.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppGap.md),
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.assist, shape: BoxShape.circle),
            child: Icon(
              Icons.arrow_forward_rounded,
              // The accent is a pale peach after dark and a deep clay in the
              // light theme, so the arrow has to pick its own contrast.
              color: p.assist.computeLuminance() > 0.5 ? p.ink : Colors.white,
              size: 24,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.blurb,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String blurb;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color, size: 44),
          const SizedBox(height: AppGap.lg),
          Text(label, style: context.type.titleMedium),
          const SizedBox(height: 2),
          Text(blurb, style: context.type.bodySmall),
        ],
      ),
    );
  }
}

/// The number the person on the other end will see.
///
/// On Home rather than only in settings: an assistant account hands this
/// number out, and everyone else needs to recognise it when it calls them
/// back. It also shows plainly when the line is not ready yet, because
/// "nothing happens when I call" is otherwise indistinguishable from a bug.
class _NumberCard extends StatelessWidget {
  const _NumberCard();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final number = app.publicCallingNumber;
    final ready = number.isNotEmpty;

    return SoftCard(
      elevated: false,
      color: p.surfaceSoft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          IconTile(icon: Icons.phone_in_talk_rounded, color: p.brand, size: 42),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your number',
                  style: context.type.labelMedium?.copyWith(color: p.inkSoft),
                ),
                const SizedBox(height: 3),
                Text(
                  ready
                      ? prettyPhone(number)
                      : app.lineBusy
                      ? 'Setting up…'
                      : 'Not assigned yet',
                  style: context.type.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(app.callingLineStatus, style: context.type.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: AppGap.sm),
          if (ready)
            IconButton(
              tooltip: 'Copy number',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: number));
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Number copied')));
              },
              icon: Icon(Icons.copy_rounded, color: p.inkSoft, size: 20),
            )
          else if (!app.lineBusy && app.onRetryLine != null)
            TextButton(onPressed: app.onRetryLine, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _LiveTaskBanner extends StatelessWidget {
  const _LiveTaskBanner({required this.task});

  final AssistantTask task;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final needsYou = task.status == AssistantTaskStatus.needsYou;
    final tone = needsYou ? p.sun : p.assist;
    return SoftCard(
      color: tone.withValues(alpha: context.isDark ? 0.18 : 0.1),
      border: tone.withValues(alpha: 0.4),
      elevated: false,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TaskDetailScreen(taskId: task.id)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          LivePulse(color: tone),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  needsYou ? 'Your assistant needs you' : task.status.label,
                  style: context.type.titleSmall?.copyWith(color: tone),
                ),
                const SizedBox(height: 2),
                Text(
                  task.title,
                  style: context.type.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: tone, size: 24),
        ],
      ),
    );
  }
}
