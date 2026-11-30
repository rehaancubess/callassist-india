import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import '../call/call_ended_screen.dart';
import '../call/start_call.dart';

/// A single call: the useful outcome first, the full transcript underneath,
/// and one obvious way to delete it (scope 11, 12, 23).
class CallDetailScreen extends StatelessWidget {
  const CallDetailScreen({super.key, required this.callId});

  final String callId;

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this transcript?'),
        content: const Text(
          'The conversation will be removed from this device and from our servers. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: dialogContext.palette.urgent,
              minimumSize: const Size(100, 46),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    context.app.deleteCall(callId);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    CallRecord? call;
    for (final c in app.calls) {
      if (c.id == callId) call = c;
    }

    if (call == null) {
      return Scaffold(
        body: AppBackground(
          child: SafeArea(
            child: EmptyNote(
              icon: Icons.delete_outline_rounded,
              title: 'Deleted',
              blurb: 'This transcript is gone.',
              action: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ),
          ),
        ),
      );
    }

    final record = call;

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
                      onPressed: () =>
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Sharing opens the system sheet'),
                            ),
                          ),
                      icon: Icon(Icons.ios_share_rounded, color: p.inkSoft),
                    ),
                    IconButton(
                      onPressed: () => _confirmDelete(context),
                      icon: Icon(Icons.delete_outline_rounded, color: p.urgent),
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
                            initials: initialsOf(
                              context.app.nameForCall(record),
                            ),
                            accent: record.accent,
                            size: 82,
                            icon: record.kind == CallKind.assistant
                                ? Icons.auto_awesome_rounded
                                : null,
                          ),
                          const SizedBox(height: AppGap.lg),
                          Text(
                            context.app.nameForCall(record),
                            style: context.type.headlineMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${record.dayLabel} · ${record.timeLabel} · ${record.duration}',
                            style: context.type.bodyMedium,
                          ),
                          if (record.languageNote != null) ...[
                            const SizedBox(height: AppGap.md),
                            Pill(
                              record.languageNote!,
                              icon: Icons.translate_rounded,
                              color: p.talk,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppGap.xxl),

                    if (record.summary != null) ...[
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CardHeading(
                              icon: Icons.auto_awesome_rounded,
                              label: 'Outcome',
                              color: p.brand,
                              emphasis: true,
                            ),
                            const SizedBox(height: AppGap.md),
                            Text(
                              record.summary!.outcome,
                              style: context.type.headlineSmall?.copyWith(
                                height: 1.35,
                              ),
                            ),
                            if (record.summary!.facts.isNotEmpty) ...[
                              const SizedBox(height: AppGap.xl),
                              for (final fact in record.summary!.facts)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 96,
                                        child: Text(
                                          fact.label,
                                          style: context.type.bodySmall,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          fact.value,
                                          style: context.type.titleSmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppGap.xl),
                    ],

                    if (record.transcript.isNotEmpty) ...[
                      const SectionLabel('Full conversation'),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final line in record.transcript) ...[
                              TranscriptRow(line: line),
                              if (line != record.transcript.last)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppGap.lg,
                                  ),
                                  child: Divider(height: 1, color: p.outline),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ] else
                      SoftCard(
                        color: p.surfaceSoft,
                        elevated: false,
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_rounded,
                              size: 20,
                              color: p.inkSoft,
                            ),
                            const SizedBox(width: AppGap.md),
                            Expanded(
                              child: Text(
                                'The transcript for this call has been deleted.',
                                style: context.type.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: AppGap.xxl),
                    BigButton(
                      label: 'Call again',
                      icon: Icons.phone_rounded,
                      color: p.talk,
                      foreground: Colors.white,
                      onPressed: () {
                        final contact =
                            app.contactForPhone(record.phone) ??
                            Contact(
                              id: record.id,
                              name: app.nameForCall(record),
                              phone: record.phone,
                              role: record.role,
                              accent: record.accent,
                            );
                        startCall(context, contact: contact);
                      },
                    ),
                    const SizedBox(height: AppGap.md),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Saved to your contacts'),
                            ),
                          ),
                      icon: const Icon(Icons.person_add_alt_rounded, size: 19),
                      label: const Text('Save contact'),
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
