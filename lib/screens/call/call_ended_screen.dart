import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/languages.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';

/// What a call leaves behind (scope 12): a short, useful outcome rather than a
/// wall of text. The transcript is one tap away, and easy to delete.
class CallEndedScreen extends StatefulWidget {
  const CallEndedScreen({
    super.key,
    required this.contact,
    required this.duration,
    required this.lines,
    this.callId,
  });

  /// The history entry for this call, removed by Delete.
  final String? callId;
  final Contact contact;
  final String duration;
  final List<TranscriptLine> lines;

  @override
  State<CallEndedScreen> createState() => _CallEndedScreenState();
}

class _CallEndedScreenState extends State<CallEndedScreen> {
  bool _working = true;

  @override
  void initState() {
    super.initState();
    Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _working = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final spoke = widget.lines.isNotEmpty;

    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 30, 22, AppGap.xxl),
                  children: [
                    Center(
                      child: Column(
                        children: [
                          Monogram(
                            initials: widget.contact.initials,
                            accent: widget.contact.accent,
                            size: 76,
                          ),
                          const SizedBox(height: AppGap.lg),
                          Text(
                            'Call ended',
                            style: context.type.headlineMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${widget.contact.name} · ${widget.duration}',
                            style: context.type.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppGap.xxl),
                    if (_working)
                      SoftCard(
                        child: Row(
                          children: [
                            SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: p.brand,
                              ),
                            ),
                            const SizedBox(width: AppGap.lg),
                            Text(
                              'Writing your summary…',
                              style: context.type.titleMedium,
                            ),
                          ],
                        ),
                      )
                    else if (spoke)
                      _Summary(contact: widget.contact, lines: widget.lines)
                    else
                      SoftCard(
                        color: p.surfaceSoft,
                        elevated: false,
                        child: Text(
                          'Nothing was said on this call, so there is nothing to summarise.',
                          style: context.type.bodyLarge,
                        ),
                      ),
                    if (!_working && spoke) ...[
                      const SizedBox(height: AppGap.xl),
                      const SectionLabel('Transcript'),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final line in widget.lines) ...[
                              TranscriptRow(line: line),
                              if (line != widget.lines.last)
                                const SizedBox(height: AppGap.lg),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
                child: Column(
                  children: [
                    BigButton(
                      label: 'Done',
                      onPressed: () =>
                          Navigator.of(context).popUntil((r) => r.isFirst),
                    ),
                    const SizedBox(height: AppGap.md),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.refresh_rounded, size: 19),
                            label: const Text('Call again'),
                          ),
                        ),
                        const SizedBox(width: AppGap.md),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              if (widget.callId != null) {
                                context.app.deleteCall(widget.callId!);
                              }
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Transcript deleted'),
                                ),
                              );
                              Navigator.of(context).popUntil((r) => r.isFirst);
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                            ),
                            label: const Text('Delete'),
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

class _Summary extends StatelessWidget {
  const _Summary({required this.contact, required this.lines});

  final Contact contact;
  final List<TranscriptLine> lines;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lastFromUser = lines.where((l) => l.fromUser).lastOrNull;

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeading(
            icon: Icons.auto_awesome_rounded,
            label: 'What happened',
            color: p.brand,
            emphasis: true,
          ),
          const SizedBox(height: AppGap.md),
          Text(
            lastFromUser == null
                ? '${contact.name} said: "${lines.last.text}"'
                : 'You spoke with ${contact.name} and told them: "${lastFromUser.text}"',
            style: context.type.bodyLarge?.copyWith(fontSize: 18),
          ),
          const SizedBox(height: AppGap.lg),
          Wrap(
            spacing: AppGap.sm,
            runSpacing: AppGap.sm,
            children: [
              Pill('${lines.length} turns', icon: Icons.forum_rounded),
              if (lines.any((l) => l.isTranslated || l.translationOnly))
                Pill(
                  'Translated',
                  icon: Icons.translate_rounded,
                  color: p.talk,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One line of a saved transcript. Shared by the call detail screen.
class TranscriptRow extends StatefulWidget {
  const TranscriptRow({super.key, required this.line});

  final TranscriptLine line;

  @override
  State<TranscriptRow> createState() => _TranscriptRowState();
}

class _TranscriptRowState extends State<TranscriptRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final line = widget.line;
    final tone = line.fromUser ? p.brand : p.inkSoft;

    return GestureDetector(
      onTap: line.isTranslated ? () => setState(() => _open = !_open) : null,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                line.fromUser ? 'You' : line.speaker,
                style: context.type.labelSmall?.copyWith(color: tone),
              ),
              if (line.timeLabel != null) ...[
                const SizedBox(width: 6),
                Text(
                  line.timeLabel!,
                  style: context.type.labelSmall?.copyWith(color: p.inkFaint),
                ),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Text(line.text, style: context.type.bodyLarge),
          if (line.isTranslated) ...[
            const SizedBox(height: 4),
            if (_open)
              Text(
                line.original ?? '',
                style: context.type.bodyMedium?.copyWith(
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              Text(
                'Translated · tap to see the original',
                style: context.type.labelSmall?.copyWith(color: p.inkFaint),
              ),
          ],
          if (line.translationOnly) ...[
            const SizedBox(height: 4),
            Text(
              'Translated from ${languageName(line.originalLanguage!)}',
              style: context.type.labelSmall?.copyWith(color: p.inkFaint),
            ),
          ],
        ],
      ),
    );
  }
}
