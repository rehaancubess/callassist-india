import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/cove.dart';
import '../../widgets/app_widgets.dart';
import '../you/paywall_screen.dart';
import 'new_request_screen.dart';
import 'task_detail_screen.dart';

/// The paid side (scope 14). One place to ask for something, and what is
/// still to happen — not a menu of things it could do.
class AssistantTab extends StatelessWidget {
  const AssistantTab({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final live = app.liveTasks;
    // Finished calls live in Calls now, so this tab only carries what has not
    // happened yet: what is on the phone right now, and what is booked. A
    // scheduled call has to stay visible somewhere — it is not in the call
    // history until it rings.
    final booked = app.tasks
        .where((t) => t.status == AssistantTaskStatus.scheduled)
        .toList(growable: false);

    return AppBackground(
      tint: p.assist,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: p.assist,
          onRefresh: app.refreshTasks,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 130),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Assistant', style: context.type.displaySmall),
                  ),
                  Flexible(
                    child: app.isSubscribed
                        ? Pill(app.plan.label, color: p.assist)
                        : Pill('Free preview', color: p.inkFaint),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tell me what to call about and I will handle it.',
                      style: context.type.bodyLarge?.copyWith(color: p.inkSoft),
                    ),
                  ),
                  const SizedBox(width: AppGap.md),
                  // Busy when something is actually happening, idle otherwise —
                  // so the tab itself answers "is it doing anything?".
                  Cove(
                    size: 76,
                    state: live.isEmpty
                        ? CoveState.idle
                        : coveForTask(live.first.status),
                  ),
                ],
              ),
              const SizedBox(height: AppGap.xl),

              _AskBox(locked: !app.isSubscribed),

              if (live.isNotEmpty) ...[
                const SizedBox(height: AppGap.xxl),
                const SectionLabel('Happening now'),
                for (final task in live) ...[
                  _TaskRow(task: task),
                  const SizedBox(height: AppGap.sm),
                ],
              ],

              if (booked.isNotEmpty) ...[
                const SizedBox(height: AppGap.xxl),
                const SectionLabel('Booked for later'),
                for (final task in booked) ...[
                  _TaskRow(task: task),
                  const SizedBox(height: AppGap.sm),
                ],
              ],

              if (live.isEmpty && booked.isEmpty) ...[
                const SizedBox(height: AppGap.xxl),
                SoftCard(
                  color: p.surfaceSoft,
                  elevated: false,
                  child: Row(
                    children: [
                      const Cove(size: 56, state: CoveState.idle),
                      const SizedBox(width: AppGap.md),
                      Expanded(
                        child: Text(
                          'Nothing on yet. Tell me what to call about and it will '
                          'show up here — including calls booked for later.',
                          style: context.type.bodyMedium?.copyWith(
                            color: p.inkSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static void _start(BuildContext context, {bool dictate = false}) {
    if (!context.app.isSubscribed) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PaywallScreen()));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => NewRequestScreen(dictate: dictate)),
    );
  }
}

class _AskBox extends StatelessWidget {
  const _AskBox({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      onTap: () => AssistantTab._start(context),
      padding: const EdgeInsets.fromLTRB(18, 18, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: Icons.auto_awesome_rounded,
                color: p.assist,
                size: 42,
              ),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: Text(
                  'What should I call about?',
                  style: context.type.titleLarge?.copyWith(color: p.inkFaint),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppGap.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  locked
                      ? 'Included with a subscription'
                      : 'Type it, or tap the mic and say it',
                  style: context.type.bodySmall,
                ),
              ),
              if (locked)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.lock_rounded, size: 20, color: p.assist),
                )
              else
                IconButton.filled(
                  tooltip: 'Speak your request',
                  onPressed: () => AssistantTab._start(context, dictate: true),
                  style: IconButton.styleFrom(
                    backgroundColor: p.assist,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.mic_rounded, size: 24),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task});

  final AssistantTask task;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final who = context.app.nameForTask(task);
    final tone = switch (task.status) {
      AssistantTaskStatus.needsYou => p.sun,
      AssistantTaskStatus.calling || AssistantTaskStatus.onHold => p.assist,
      AssistantTaskStatus.done => p.talk,
      AssistantTaskStatus.failed => p.urgent,
      _ => p.inkSoft,
    };
    final isLive =
        task.status == AssistantTaskStatus.calling ||
        task.status == AssistantTaskStatus.onHold ||
        task.status == AssistantTaskStatus.needsYou;

    return SoftCard(
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TaskDetailScreen(taskId: task.id)),
      ),
      child: Row(
        children: [
          // Cove wears the job's state, so a glance down the list says which
          // one is on hold and which one is waiting on you — the two that
          // actually need a person.
          SizedBox(
            width: 46,
            child: Center(
              child: Cove(
                size: 46,
                state: coveForTask(task.status),
                animate: isLive,
              ),
            ),
          ),
          const SizedBox(width: AppGap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  style: context.type.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  task.status == AssistantTaskStatus.onHold &&
                          task.holdMinutes != null
                      ? 'On hold for ${task.holdMinutes} min — we will tell you when a person answers'
                      : task.retrying
                      ? '$who · trying again ${task.whenLabel}'
                      : task.status == AssistantTaskStatus.scheduled
                      ? '$who · ${task.whenLabel}'
                      : (task.result?.outcome ?? who),
                  style: context.type.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppGap.sm),
          Pill(
            task.retrying ? 'Retrying' : task.status.label,
            color: tone,
            dense: true,
          ),
        ],
      ),
    );
  }
}
