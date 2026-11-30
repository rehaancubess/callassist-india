import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/cove.dart';
import '../../widgets/app_widgets.dart';

/// Watch the assistant work (scope 15).
///
/// The user can always see what is being said on their behalf, and is asked
/// before anything they would not obviously have agreed to.
class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen({super.key, required this.taskId});

  final String taskId;

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  Timer? _timer;
  final _live = <TranscriptLine>[];
  int _step = 0;

  List<TranscriptLine> _script(AssistantTask task, String who) => [
    TranscriptLine(
      speaker: who,
      text: 'Good evening, how can I help?',
      fromUser: false,
    ),
    TranscriptLine(
      speaker: 'CallAssist',
      text: 'Hi, ${task.details.isEmpty ? task.request : _opening(task)}',
      fromUser: true,
      spokenAloud: true,
    ),
    TranscriptLine(
      speaker: who,
      text: 'Let me check that for you. One moment.',
      fromUser: false,
    ),
  ];

  String _opening(AssistantTask task) {
    final parts = task.details
        .map((d) => '${d.label.toLowerCase()} ${d.value}')
        .join(', ');
    return "I'd like to arrange $parts.";
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRun());
  }

  void _maybeRun() {
    final task = context.app.taskById(widget.taskId);
    if (task == null || task.status != AssistantTaskStatus.calling) return;
    final script = _script(task, context.app.nameForTask(task));
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (t) {
      if (!mounted) return;
      if (_step >= script.length) {
        t.cancel();
        return;
      }
      setState(() {
        _live.add(script[_step]);
        _step++;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _answer(AssistantTask task, String option) {
    _timer?.cancel();
    final cancelled = option.toLowerCase().contains('cancel');
    context.app.upsertTask(
      task.copyWith(
        status: cancelled
            ? AssistantTaskStatus.failed
            : AssistantTaskStatus.done,
        choice: AssistantChoice(
          question: task.choice!.question,
          options: task.choice!.options,
          chosen: option,
        ),
        result: CallSummary(
          outcome: cancelled
              ? 'Nothing was booked. I ended the call politely.'
              : 'Done — $option.',
          facts: task.details,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final task = app.taskById(widget.taskId);

    if (task == null) {
      return Scaffold(
        body: AppBackground(
          child: SafeArea(
            child: EmptyNote(
              icon: Icons.inbox_rounded,
              title: 'Task removed',
              blurb: 'This request is no longer in your list.',
              action: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ),
          ),
        ),
      );
    }

    final lines = [...task.transcript, ..._live];
    final who = app.nameForTask(task);
    final calling = task.status == AssistantTaskStatus.calling;
    final onHold = task.status == AssistantTaskStatus.onHold;
    final needsYou = task.status == AssistantTaskStatus.needsYou;

    return Scaffold(
      body: AppBackground(
        tint: p.assist,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    const SoftBackButton(),
                    const SizedBox(width: AppGap.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            calling ? 'Calling $who…' : task.title,
                            style: context.type.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(who, style: context.type.bodySmall),
                        ],
                      ),
                    ),
                    // Bigger than a dot on purpose: this screen is where
                    // someone checks what their assistant is doing, and the
                    // face answers before any of the text does.
                    Cove(
                      size: 56,
                      state: coveForTask(task.status),
                      animate: calling || onHold,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, AppGap.xl, 20, 20),
                  children: [
                    if (onHold) _HoldCard(task: task),
                    if (task.result != null)
                      _ResultCard(task: task, result: task.result!),

                    if (lines.isNotEmpty) ...[
                      const SectionLabel('Live conversation'),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final line in lines) ...[
                              _ActivityLine(line: line),
                              if (line != lines.last)
                                const SizedBox(height: AppGap.lg),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppGap.lg),
                    ],

                    if (needsYou && task.choice != null) ...[
                      _ChoiceCard(
                        choice: task.choice!,
                        onPick: (option) => _answer(task, option),
                      ),
                      const SizedBox(height: AppGap.lg),
                    ],

                    const SectionLabel('You asked for'),
                    SoftCard(
                      color: p.surfaceSoft,
                      elevated: false,
                      child: Text(task.request, style: context.type.bodyLarge),
                    ),
                    if (task.details.isNotEmpty) ...[
                      const SizedBox(height: AppGap.lg),
                      SoftCard(
                        child: Column(
                          children: [
                            for (final detail in task.details)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 92,
                                      child: Text(
                                        detail.label,
                                        style: context.type.bodySmall,
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        detail.value,
                                        style: context.type.titleSmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (calling || onHold || needsYou)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'You would join the call and speak yourself',
                                  ),
                                ),
                              ),
                          icon: const Icon(Icons.headset_mic_rounded, size: 19),
                          label: const Text('Take over'),
                        ),
                      ),
                      const SizedBox(width: AppGap.md),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.urgent,
                          ),
                          onPressed: () {
                            _timer?.cancel();
                            context.app.upsertTask(
                              task.copyWith(status: AssistantTaskStatus.failed),
                            );
                            Navigator.of(context).maybePop();
                          },
                          icon: const Icon(Icons.call_end_rounded, size: 19),
                          label: const Text('Stop'),
                        ),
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

class _ActivityLine extends StatelessWidget {
  const _ActivityLine({required this.line});

  final TranscriptLine line;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isUs = line.fromUser;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 4,
          height: 38,
          margin: const EdgeInsets.only(top: 2, right: 12),
          decoration: BoxDecoration(
            color: isUs ? p.assist : p.outline,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isUs ? 'CallAssist' : line.speaker,
                style: context.type.labelSmall?.copyWith(
                  color: isUs ? p.assist : p.inkSoft,
                ),
              ),
              const SizedBox(height: 2),
              Text(line.text, style: context.type.bodyLarge),
            ],
          ),
        ),
      ],
    );
  }
}

/// The assistant stops and asks (scope 15).
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.choice, required this.onPick});

  final AssistantChoice choice;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SoftCard(
      color: p.sunSoft,
      border: p.sun.withValues(alpha: 0.4),
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeading(
            icon: Icons.pan_tool_alt_rounded,
            label: 'I need you for a second',
            color: p.sun,
          ),
          const SizedBox(height: AppGap.md),
          Text(choice.question, style: context.type.headlineSmall),
          const SizedBox(height: AppGap.xl),
          for (final option in choice.options) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: p.sun.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => onPick(option),
                child: Text(option),
              ),
            ),
            const SizedBox(height: AppGap.sm),
          ],
          const SizedBox(height: 4),
          Text(
            'They are still on the line. I will keep them company.',
            style: context.type.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _HoldCard extends StatelessWidget {
  const _HoldCard({required this.task});

  final AssistantTask task;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppGap.lg),
      child: SoftCard(
        color: p.assistSoft,
        elevated: false,
        child: Row(
          children: [
            IconTile(
              icon: Icons.hourglass_bottom_rounded,
              color: p.assist,
              size: 50,
            ),
            const SizedBox(width: AppGap.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Holding for you',
                    style: context.type.titleLarge?.copyWith(color: p.assist),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${task.holdMinutes} minutes so far. Put your phone down — '
                    'I will ring you the moment a person picks up.',
                    style: context.type.bodyMedium?.copyWith(color: p.ink),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.task, required this.result});

  final AssistantTask task;
  final CallSummary result;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // A heading that says "Done" over "nobody answered" reads as a success.
    final (icon, label, tone) = switch (task.status) {
      AssistantTaskStatus.done => (Icons.check_circle_rounded, 'Done', p.talk),
      AssistantTaskStatus.scheduled when task.retrying => (
        Icons.schedule_rounded,
        'Trying again ${task.whenLabel}',
        p.assist,
      ),
      AssistantTaskStatus.failed when task.endReason != null => (
        Icons.error_rounded,
        'Failed',
        p.urgent,
      ),
      AssistantTaskStatus.failed => (
        Icons.error_rounded,
        'Could not finish',
        p.urgent,
      ),
      _ => (Icons.info_rounded, 'So far', p.inkSoft),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppGap.lg),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardHeading(icon: icon, label: label, color: tone, emphasis: true),
            const SizedBox(height: AppGap.md),
            Text(
              result.outcome,
              style: context.type.headlineSmall?.copyWith(height: 1.35),
            ),
            for (final fact in result.facts) ...[
              const SizedBox(height: AppGap.sm),
              Text(
                '${fact.label}: ${fact.value}',
                style: context.type.bodyMedium?.copyWith(color: p.inkSoft),
              ),
            ],
            if (result.next.isNotEmpty) ...[
              const SizedBox(height: AppGap.md),
              CardHeading(
                icon: Icons.arrow_forward_rounded,
                label: 'Next step',
                color: p.brand,
              ),
              const SizedBox(height: AppGap.sm),
              Text(
                result.next,
                style: context.type.bodyLarge?.copyWith(height: 1.35),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
