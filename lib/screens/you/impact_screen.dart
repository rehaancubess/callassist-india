import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';

/// The impact model (scope 21).
///
/// Warm, brief, and never guilt-heavy. Only figures we could genuinely
/// calculate appear here — everything else is stated qualitatively.
class ImpactScreen extends StatelessWidget {
  const ImpactScreen({super.key, this.justSubscribed = false});

  final bool justSubscribed;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;

    return Scaffold(
      body: AppBackground(
        tint: p.brand,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    SoftBackButton(
                      icon: justSubscribed
                          ? Icons.close_rounded
                          : Icons.arrow_back_rounded,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, AppGap.xl, 22, 20),
                  children: [
                    if (justSubscribed) ...[
                      Text("You're in ❤️", style: context.type.displayMedium),
                      const SizedBox(height: AppGap.md),
                      Text(
                        'Your subscription does not just give you a calling assistant. '
                        'It also helps keep accessible calling free for people who need it.',
                        style: context.type.bodyLarge?.copyWith(
                          color: p.inkSoft,
                        ),
                      ),
                    ] else ...[
                      IconTile(
                        icon: Icons.favorite_rounded,
                        color: p.brand,
                        size: 72,
                      ),
                      const SizedBox(height: AppGap.xl),
                      Text('Your impact', style: context.type.displaySmall),
                      const SizedBox(height: AppGap.sm),
                      Text(
                        'What your subscription made possible.',
                        style: context.type.bodyLarge?.copyWith(
                          color: p.inkSoft,
                        ),
                      ),
                    ],

                    const SizedBox(height: AppGap.xxl),
                    const SectionLabel('This month'),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your subscription helped support accessible calling on CallAssist India.',
                            style: context.type.headlineSmall?.copyWith(
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: AppGap.lg),
                          Divider(color: p.outline),
                          const SizedBox(height: AppGap.lg),
                          Row(
                            children: [
                              Expanded(
                                child: _Stat(
                                  value: app.plan.price,
                                  label: 'Your plan, monthly',
                                ),
                              ),
                              Container(width: 1, height: 44, color: p.outline),
                              Expanded(
                                child: _Stat(
                                  value: '100%',
                                  label: 'Of Access stays free',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: AppGap.xl),
                    SoftCard(
                      color: p.surfaceSoft,
                      elevated: false,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.insights_rounded,
                            size: 20,
                            color: p.inkSoft,
                          ),
                          const SizedBox(width: AppGap.md),
                          Expanded(
                            child: Text(
                              'Once enough calls have gone through, this page will show the '
                              'actual number of accessible minutes your subscription funded. '
                              'We would rather show you nothing than a number we made up.',
                              style: context.type.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (justSubscribed) ...[
                      const SizedBox(height: AppGap.xxl),
                      BigButton(
                        label: 'Start using your assistant',
                        icon: Icons.auto_awesome_rounded,
                        color: p.assist,
                        foreground: Colors.white,
                        onPressed: () =>
                            Navigator.of(context).popUntil((r) => r.isFirst),
                      ),
                    ],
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

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: context.type.displaySmall?.copyWith(
            color: context.palette.brand,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: context.type.bodySmall, textAlign: TextAlign.center),
      ],
    );
  }
}
