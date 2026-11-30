import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import '../contacts/contacts_screen.dart';
import 'call_detail_screen.dart';

/// Calls in and out, with what was said (scope 11, 25). Contacts are one tap
/// away in the corner rather than a tab of their own.
class CallsTab extends StatefulWidget {
  const CallsTab({super.key});

  @override
  State<CallsTab> createState() => _CallsTabState();
}

class _CallsTabState extends State<CallsTab> {
  int _segment = 0;

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, AppGap.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Calls', style: context.type.displaySmall),
                        const SizedBox(height: 2),
                        Text(
                          'Your recent calls, at a glance.',
                          style: context.type.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  SoftBackButton(
                    icon: Icons.people_alt_rounded,
                    semanticLabel: 'Contacts',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ContactsScreen()),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _Segments(
                index: _segment,
                labels: const ['Incoming', 'Outgoing'],
                onChanged: (i) => setState(() => _segment = i),
              ),
            ),
            Expanded(child: _Recents(incoming: _segment == 0)),
          ],
        ),
      ),
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments({
    required this.index,
    required this.labels,
    required this.onChanged,
  });

  final int index;
  final List<String> labels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceSoft,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: AppMotion.quick,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == index ? p.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    boxShadow: i == index
                        ? [BoxShadow(color: p.shadow, blurRadius: 10)]
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    style: context.type.titleSmall?.copyWith(
                      color: i == index ? p.ink : p.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Recents extends StatelessWidget {
  const _Recents({required this.incoming});

  final bool incoming;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final grouped = app.callsByDayFor(incoming: incoming);

    return RefreshIndicator(
      onRefresh: app.refreshCalls,
      child: ListView(
        // Scrollable even when empty, so pulling down still refreshes.
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, AppGap.xl, 20, 130),
        children: [
          if (grouped.isEmpty)
            EmptyNote(
              icon: incoming
                  ? Icons.call_received_rounded
                  : Icons.call_made_rounded,
              title: incoming
                  ? 'No incoming calls yet'
                  : 'No outgoing calls yet',
              blurb: incoming
                  ? 'Calls to your number show up here with a summary you can read.'
                  : 'Calls you make, or ask me to make, show up here with a summary you can read.',
            ),
          for (final entry in grouped.entries) ...[
            SectionLabel(entry.key),
            for (final call in entry.value) ...[
              _CallRow(call: call),
              const SizedBox(height: AppGap.sm),
            ],
            const SizedBox(height: AppGap.lg),
          ],
        ],
      ),
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow({required this.call});

  final CallRecord call;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final missed = call.direction == CallDirection.missed;
    final name = context.app.nameForCall(call);
    final shown = name == call.phone.trim() ? prettyPhone(name) : name;
    // A call that never connected says why, in place of a length it never had.
    final status = missed ? 'Missed' : call.endLabel;
    final alert = status != null;

    return SoftCard(
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CallDetailScreen(callId: call.id)),
      ),
      child: Row(
        children: [
          Monogram(
            initials: initialsOf(name),
            accent: call.accent,
            icon: call.kind == CallKind.assistant
                ? Icons.auto_awesome_rounded
                : null,
          ),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      switch (call.direction) {
                        CallDirection.outgoing => Icons.call_made_rounded,
                        CallDirection.incoming => Icons.call_received_rounded,
                        CallDirection.missed => Icons.call_missed_rounded,
                      },
                      size: 15,
                      color: missed ? p.urgent : p.inkFaint,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        shown,
                        style: context.type.titleMedium?.copyWith(
                          color: missed ? p.urgent : p.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  call.summary?.outcome ?? call.role ?? call.phone,
                  style: context.type.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppGap.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                call.timeLabel,
                style: context.type.labelSmall?.copyWith(color: p.inkFaint),
              ),
              const SizedBox(height: 3),
              Text(
                status ?? call.duration,
                style: context.type.labelSmall?.copyWith(
                  color: alert ? p.urgent : p.inkSoft,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
