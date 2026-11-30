import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'live_call_screen.dart';

/// Type any number (scope 3, "Quick Call").
class DialPadScreen extends StatefulWidget {
  const DialPadScreen({super.key});

  @override
  State<DialPadScreen> createState() => _DialPadScreenState();
}

class _DialPadScreenState extends State<DialPadScreen> {
  String _digits = '';

  static const _keys = [
    ['1', ''],
    ['2', 'ABC'],
    ['3', 'DEF'],
    ['4', 'GHI'],
    ['5', 'JKL'],
    ['6', 'MNO'],
    ['7', 'PQRS'],
    ['8', 'TUV'],
    ['9', 'WXYZ'],
    ['*', ''],
    ['0', '+'],
    ['#', ''],
  ];

  void _press(String key) {
    if (context.app.haptics) HapticFeedback.lightImpact();
    setState(() => _digits += key);
  }

  void _backspace() {
    if (_digits.isEmpty) return;
    if (context.app.haptics) HapticFeedback.lightImpact();
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  String get _formatted {
    if (_digits.isEmpty) return '';
    if (_digits.length <= 5) return _digits;
    return '${_digits.substring(0, 5)} ${_digits.substring(5)}';
  }

  void _call() {
    final app = context.app;
    final contact = Contact(
      id: 'dial-$_digits',
      name: _formatted,
      phone: _formatted,
      role: 'Unknown number',
      speaksLanguage: app.theirLanguages.isEmpty
          ? 'hi'
          : app.theirLanguages.first,
      accent: 3,
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LiveCallScreen(
          contact: contact,
          mode: app.resolveMode(CallMode.automatic),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              ScreenHeader(title: 'Quick call'),
              const Spacer(),
              SizedBox(
                height: 64,
                child: Center(
                  child: Text(
                    _formatted.isEmpty ? 'Enter a number' : _formatted,
                    style: context.type.displayMedium?.copyWith(
                      color: _formatted.isEmpty ? p.inkFaint : p.ink,
                    ),
                  ),
                ),
              ),
              Text(
                'This call will use ${context.app.resolveMode(CallMode.automatic).title}',
                style: context.type.bodySmall,
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 34),
                child: GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: AppGap.md,
                  crossAxisSpacing: AppGap.xl,
                  childAspectRatio: 1.35,
                  children: [
                    for (final key in _keys)
                      _DialKey(
                        digit: key[0],
                        letters: key[1],
                        onTap: () => _press(key[0]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppGap.xl),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 34),
                child: Row(
                  children: [
                    const SizedBox(width: 56),
                    Expanded(
                      child: Center(
                        child: RoundControl(
                          icon: Icons.phone_rounded,
                          semanticLabel: 'Start call',
                          enabled: _digits.length >= 3,
                          size: 72,
                          background: _digits.length < 3 ? p.outline : p.talk,
                          foreground: Colors.white,
                          onPressed: _digits.length < 3 ? () {} : _call,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 56,
                      child: _digits.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _backspace,
                              tooltip: 'Delete last digit',
                              icon: Icon(
                                Icons.backspace_rounded,
                                color: p.inkSoft,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppGap.xxl),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialKey extends StatelessWidget {
  const _DialKey({
    required this.digit,
    required this.letters,
    required this.onTap,
  });

  final String digit;
  final String letters;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        // Keys live in a fixed grid, so shrink the glyphs rather than
        // overflow when the caption size is turned up.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                digit,
                style: context.type.displaySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontVariations: appFontWeight(FontWeight.w600),
                ),
              ),
              if (letters.isNotEmpty)
                Text(
                  letters,
                  style: context.type.labelSmall?.copyWith(
                    color: p.inkFaint,
                    letterSpacing: 1.6,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
