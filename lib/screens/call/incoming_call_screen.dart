import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/sip_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'live_call_screen.dart';

/// Incoming call (scope 10). CallCentral is not only a dialler.
class IncomingCallScreen extends StatelessWidget {
  const IncomingCallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final sip = SipScope.of(context);
    final number = sip.incoming?.remote_identity ?? '';
    final contact =
        app.contacts.where((c) => c.phone == number).firstOrNull ??
        Contact(
          id: 'incoming',
          name: number.isEmpty ? 'Unknown caller' : number,
          phone: number,
          role: 'Incoming call',
        );

    return Scaffold(
      body: AppBackground(
        tint: p.talk,
        child: SafeArea(
          child: SpaciousBody(
            padding: const EdgeInsets.fromLTRB(26, 20, 26, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Spacer(flex: 2),
                Monogram(
                  initials: contact.initials,
                  accent: contact.accent,
                  size: 116,
                ),
                const SizedBox(height: AppGap.xl),
                Text(
                  '${contact.name} is calling',
                  style: context.type.displaySmall,
                ),
                const SizedBox(height: AppGap.sm),
                Text(
                  contact.role == null
                      ? contact.phone
                      : '${contact.role} · ${contact.phone}',
                  style: context.type.bodyLarge?.copyWith(color: p.inkSoft),
                ),
                const SizedBox(height: AppGap.xxl),
                SoftCard(
                  color: p.talkSoft,
                  elevated: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CardHeading(
                        icon: Icons.auto_awesome_rounded,
                        label: 'If you answer with CallAssist',
                        color: p.talk,
                      ),
                      const SizedBox(height: AppGap.md),
                      _Line(text: 'Live captions turn on straight away'),
                      _Line(
                        text:
                            'Your replies: ${app.resolveMode(CallMode.automatic).you}',
                      ),
                      if (app.announceAssistance)
                        _Line(
                          text:
                              'We tell them the call is assisted, so they speak normally',
                        ),
                    ],
                  ),
                ),
                const Spacer(flex: 3),
                BigButton(
                  label: 'Answer with CallAssist',
                  icon: Icons.phone_in_talk_rounded,
                  color: p.talk,
                  foreground: Colors.white,
                  onPressed: () {
                    if (sip.incoming == null) return;
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => LiveCallScreen(
                          contact: contact,
                          mode: app.resolveMode(CallMode.automatic),
                          incoming: true,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppGap.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          sip.hangUp();
                          Navigator.of(context).maybePop();
                        },
                        child: const Text('Decline'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_rounded, size: 17, color: p.talk),
          const SizedBox(width: AppGap.sm),
          Expanded(
            child: Text(
              text,
              style: context.type.bodyMedium?.copyWith(color: p.ink),
            ),
          ),
        ],
      ),
    );
  }
}
