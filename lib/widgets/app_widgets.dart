import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';

// --- Accents -----------------------------------------------------------------

/// Six accents used for avatars and cards so the app feels populated by people
/// rather than by rows of grey.
///
/// All six sit inside the sage-and-peach family rather than spanning the
/// spectrum: a purple or hot pink avatar reads as a different app's component
/// dropped into this one.
List<Color> accentColors(BuildContext context) {
  return context.isDark
      ? const [
          Color(0xFFF2AC7D),
          Color(0xFFA9CDA3),
          Color(0xFF8FC9B6),
          Color(0xFFE4C27A),
          Color(0xFFE09B8B),
          Color(0xFF7FB08A),
        ]
      : const [
          Color(0xFF9A521F),
          Color(0xFF3D6B4A),
          Color(0xFF2F7A66),
          Color(0xFF8A6410),
          Color(0xFFA9503F),
          Color(0xFF3F7A55),
        ];
}

Color accentFor(BuildContext context, int index) {
  final colors = accentColors(context);
  return colors[index.abs() % colors.length];
}

/// Groups a phone number the way a person writes it down: +91 80435 13852.
///
/// Anything unexpected is returned untouched — a number the user is about to
/// read out is the wrong place to be clever.
String prettyPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    return '+91 ${digits.substring(2, 7)} ${digits.substring(7)}';
  }
  if (digits.length == 10) {
    return '${digits.substring(0, 5)} ${digits.substring(5)}';
  }
  return raw;
}

// --- Structure ---------------------------------------------------------------

/// The warm ground every screen sits on: a soft vertical wash rather than a
/// flat fill, which keeps large empty areas from feeling clinical.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child, this.tint});

  final Widget child;

  /// Optional hue bled into the top of the screen — used to colour-code
  /// emergency and assistant contexts.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final top = tint == null
        ? p.canvasAlt
        : Color.alphaBlend(tint!.withValues(alpha: 0.07), p.canvasAlt);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, p.canvas],
          stops: const [0, 0.42],
        ),
      ),
      child: child,
    );
  }
}

/// A rounded, softly shadowed surface. The workhorse container of the app.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppGap.xl),
    this.color,
    this.onTap,
    this.radius = AppRadius.card,
    this.border,
    this.elevated = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;
  final Color? border;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: shape,
        border: border == null ? null : Border.all(color: border!, width: 1.5),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: p.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  _tick(context);
                  onTap!();
                },
          borderRadius: shape,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

void _tick(BuildContext context) {
  if (AppScope.read(context).haptics) HapticFeedback.selectionClick();
}

/// Small all-caps label that opens a group of content.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: AppGap.md),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: context.type.labelSmall?.copyWith(
                color: context.palette.inkSoft,
                letterSpacing: 1.1,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Screen title block: a big friendly heading with optional supporting line.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.subtitle, this.emoji});

  final String title;
  final String? subtitle;
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          emoji == null ? title : '$title $emoji',
          style: context.type.displaySmall,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppGap.sm),
          Text(
            subtitle!,
            style: context.type.bodyLarge?.copyWith(
              color: context.palette.inkSoft,
            ),
          ),
        ],
      ],
    );
  }
}

// --- Identity ----------------------------------------------------------------

/// Initials avatar. Stands in for a contact photo until real ones exist.
class Monogram extends StatelessWidget {
  const Monogram({
    super.key,
    required this.initials,
    this.accent = 0,
    this.size = 52,
    this.icon,
  });

  final String initials;
  final int accent;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = accentFor(context, accent);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.22 : 0.14),
        shape: BoxShape.circle,
      ),
      child: icon != null
          ? Icon(icon, color: color, size: size * 0.46)
          : Text(
              initials,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontVariations: appFontWeight(FontWeight.w800),
                fontSize: size * 0.36,
                letterSpacing: 0.2,
              ),
            ),
    );
  }
}

/// Icon inside a soft rounded square — used on option cards and settings rows.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    required this.color,
    this.size = 46,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// A full-height column that keeps its [Spacer]s while there is room and
/// starts scrolling when there is not — which is exactly what happens once
/// caption size is turned up on a screen laid out by eye.
class SpaciousBody extends StatelessWidget {
  const SpaciousBody({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - padding.vertical,
            ),
            child: IntrinsicHeight(child: child),
          ),
        );
      },
    );
  }
}

/// Back button and title — the standard top of a pushed screen.
///
/// Centralised so the title always has room to shrink instead of pushing the
/// row past the screen edge at large caption sizes.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.color,
  });

  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          leading ?? const SoftBackButton(),
          const SizedBox(width: AppGap.md),
          Expanded(
            child: Text(
              title,
              style: context.type.headlineSmall?.copyWith(color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// The icon-and-label line that opens a card.
///
/// Extracted because the hand-rolled version — a bare [Text] beside a
/// fixed-size [Icon] — overflows as soon as caption size is turned up.
class CardHeading extends StatelessWidget {
  const CardHeading({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    this.iconSize = 18,
    this.emphasis = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final double iconSize;

  /// Uses the tighter all-caps label style instead of a title.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: iconSize, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style:
                (emphasis ? context.type.labelMedium : context.type.titleSmall)
                    ?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// Small rounded tag. Used for languages, statuses and translation notes.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon, this.dense = false});

  final String text;
  final Color? color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.inkSoft;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 9 : 12,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: c.withValues(alpha: context.isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 12 : 14, color: c),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  (dense ? context.type.labelSmall : context.type.labelMedium)
                      ?.copyWith(color: c),
            ),
          ),
        ],
      ),
    );
  }
}

// --- Choices -----------------------------------------------------------------

/// A large, tappable option row. Works as a checkbox or a radio depending on
/// [multi]; both are drawn big enough to hit comfortably.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.blurb,
    this.icon,
    this.accent,
    this.multi = false,
    this.trailing,
    this.badge,
  });

  final String title;
  final String? blurb;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accent;
  final bool multi;

  /// Replaces the selection indicator entirely. Prefer [badge].
  final Widget? trailing;

  /// Shown next to the selection indicator, so state stays visible.
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tone = accent ?? p.brand;
    return SoftCard(
      onTap: onTap,
      elevated: false,
      color: selected
          ? tone.withValues(alpha: context.isDark ? 0.16 : 0.09)
          : p.surface,
      border: selected ? tone : p.outline,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          if (icon != null) ...[
            IconTile(icon: icon!, color: tone, size: 42),
            const SizedBox(width: AppGap.lg),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.type.titleMedium),
                if (blurb != null) ...[
                  const SizedBox(height: 3),
                  Text(blurb!, style: context.type.bodySmall),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppGap.md),
          if (trailing != null)
            trailing!
          else ...[
            if (badge != null) ...[badge!, const SizedBox(width: AppGap.md)],
            _Indicator(selected: selected, multi: multi, tone: tone),
          ],
        ],
      ),
    );
  }
}

class _Indicator extends StatelessWidget {
  const _Indicator({
    required this.selected,
    required this.multi,
    required this.tone,
  });

  final bool selected;
  final bool multi;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.quick,
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: selected ? tone : Colors.transparent,
        border: selected
            ? null
            : Border.all(color: context.palette.outline, width: 2),
        borderRadius: BorderRadius.circular(multi ? 9 : 999),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
          : null,
    );
  }
}

/// Selectable chip, used for language grids and mode pickers.
class SelectChip extends StatelessWidget {
  const SelectChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.sublabel,
    this.tone,
  });

  final String label;
  final String? sublabel;
  final bool selected;
  final VoidCallback onTap;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = tone ?? p.brand;
    return Material(
      color: selected
          ? c.withValues(alpha: context.isDark ? 0.2 : 0.11)
          : p.surface,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: InkWell(
        onTap: () {
          _tick(context);
          onTap();
        },
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: AnimatedContainer(
          duration: AppMotion.quick,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.chip),
            border: Border.all(
              color: selected ? c : p.outline,
              width: selected ? 2 : 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 16, color: c),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: context.type.titleSmall?.copyWith(
                  color: selected ? c : p.ink,
                ),
              ),
              if (sublabel != null) ...[
                const SizedBox(width: 6),
                Text(
                  sublabel!,
                  style: context.type.bodySmall?.copyWith(
                    color: selected ? c.withValues(alpha: 0.8) : p.inkFaint,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// --- Buttons -----------------------------------------------------------------

/// The one unmissable action on a screen. Deliberately oversized.
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
    this.foreground,
    this.subtitle,
    this.enabled = true,
  });

  final String label;
  final String? subtitle;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final Color? foreground;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = color ?? p.brand;
    final fg = foreground ?? p.onBrand;
    final live = enabled && onPressed != null;
    return Opacity(
      opacity: live ? 1 : 0.45,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.button),
        elevation: 0,
        child: InkWell(
          onTap: live
              ? () {
                  if (AppScope.read(context).haptics) {
                    HapticFeedback.mediumImpact();
                  }
                  onPressed!();
                }
              : null,
          borderRadius: BorderRadius.circular(AppRadius.button),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: fg, size: 24),
                  const SizedBox(width: AppGap.md),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: context.type.labelLarge?.copyWith(
                          color: fg,
                          fontSize: 18,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: context.type.bodySmall?.copyWith(
                            color: fg.withValues(alpha: 0.82),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular control used on call screens (mute, speaker, end).
class RoundControl extends StatelessWidget {
  const RoundControl({
    super.key,
    required this.icon,
    required this.onPressed,
    this.label,
    this.semanticLabel,
    this.enabled = true,
    this.background,
    this.foreground,
    this.size = 62,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? label;
  final String? semanticLabel;
  final bool enabled;
  final Color? background;
  final Color? foreground;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = !enabled
        ? p.surfaceSoft
        : background ?? (active ? p.ink : p.surface);
    final fg = !enabled ? p.inkSoft : foreground ?? (active ? p.canvas : p.ink);
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      onTap: enabled ? onPressed : null,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: bg,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: !enabled
                  ? null
                  : () {
                      if (AppScope.read(context).haptics) {
                        HapticFeedback.lightImpact();
                      }
                      onPressed();
                    },
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: fg, size: size * 0.42),
              ),
            ),
          ),
          if (label != null) ...[
            const SizedBox(height: 7),
            Text(
              label!,
              style: context.type.labelSmall?.copyWith(color: p.inkSoft),
            ),
          ],
        ],
      ),
    );
  }
}

/// Back chevron that matches the rounded language of the app.
class SoftBackButton extends StatelessWidget {
  const SoftBackButton({
    super.key,
    this.onTap,
    this.icon = Icons.arrow_back_rounded,
    this.semanticLabel,
  });

  final VoidCallback? onTap;
  final IconData icon;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label:
          semanticLabel ??
          (icon == Icons.close_rounded
              ? MaterialLocalizations.of(context).closeButtonTooltip
              : MaterialLocalizations.of(context).backButtonTooltip),
      onTap: onTap ?? () => Navigator.of(context).maybePop(),
      excludeSemantics: true,
      child: Material(
        color: p.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap ?? () => Navigator.of(context).maybePop(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, size: 22, color: p.ink),
          ),
        ),
      ),
    );
  }
}

// --- Rows --------------------------------------------------------------------

/// A settings or menu row.
class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.title,
    this.value,
    this.blurb,
    this.icon,
    this.tone,
    this.onTap,
    this.trailing,
    this.danger = false,
  });

  final String title;
  final String? value;
  final String? blurb;
  final IconData? icon;
  final Color? tone;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = danger ? p.urgent : (tone ?? p.inkSoft);
    final stackedValue = value != null && blurb != null;
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              _tick(context);
              onTap!();
            },
      borderRadius: BorderRadius.circular(AppRadius.field),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
        child: Row(
          children: [
            if (icon != null) ...[
              IconTile(icon: icon!, color: c, size: 38),
              const SizedBox(width: AppGap.lg),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.type.titleMedium?.copyWith(
                      color: danger ? p.urgent : p.ink,
                    ),
                  ),
                  if (blurb != null) ...[
                    const SizedBox(height: 2),
                    Text(blurb!, style: context.type.bodySmall),
                  ],
                  // With a blurb present there is no room for a value beside
                  // it — the two wrap into each other — so it goes underneath.
                  if (stackedValue) ...[
                    const SizedBox(height: 5),
                    Text(
                      value!,
                      style: context.type.titleSmall?.copyWith(color: c),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null && !stackedValue)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 148),
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.bodyMedium?.copyWith(color: p.inkSoft),
                ),
              ),
            if (trailing != null) ...[
              const SizedBox(width: AppGap.sm),
              trailing!,
            ],
            if (trailing == null && onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: p.inkFaint, size: 22),
            ],
          ],
        ),
      ),
    );
  }
}

/// Settings row carrying a switch.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.blurb,
    this.icon,
    this.tone,
  });

  final String title;
  final String? blurb;
  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData? icon;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    return AppRow(
      title: title,
      blurb: blurb,
      icon: icon,
      tone: tone,
      onTap: () => onChanged(!value),
      trailing: Switch.adaptive(
        value: value,
        onChanged: (v) {
          _tick(context);
          onChanged(v);
        },
      ),
    );
  }
}

/// Groups rows into one card with hairlines between them.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppGap.lg,
        vertical: AppGap.sm,
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(height: 1, color: context.palette.outline),
          ],
        ],
      ),
    );
  }
}

// --- Feedback ----------------------------------------------------------------

/// A calm empty state. Never scolds, always offers the next step.
class EmptyNote extends StatelessWidget {
  const EmptyNote({
    super.key,
    required this.icon,
    required this.title,
    required this.blurb,
    this.action,
  });

  final IconData icon;
  final String title;
  final String blurb;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 44),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon: icon, color: p.brand, size: 68),
            const SizedBox(height: AppGap.xl),
            Text(
              title,
              style: context.type.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppGap.sm),
            Text(
              blurb,
              style: context.type.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: AppGap.xl), action!],
          ],
        ),
      ),
    );
  }
}

/// A gently pulsing ring behind live indicators. Respects reduced motion.
class LivePulse extends StatefulWidget {
  const LivePulse({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  State<LivePulse> createState() => _LivePulseState();
}

class _LivePulseState extends State<LivePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = context.app.reduceMotion;
    final dot = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    if (still) return dot;
    return SizedBox(
      width: widget.size * 2.6,
      height: widget.size * 2.6,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1 + t * 1.6),
                height: widget.size * (1 + t * 1.6),
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: (1 - t) * 0.32),
                  shape: BoxShape.circle,
                ),
              ),
              child!,
            ],
          );
        },
        child: dot,
      ),
    );
  }
}

/// Progress dots for multi-step flows.
class StepDots extends StatelessWidget {
  const StepDots({super.key, required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: AppMotion.base,
            curve: AppMotion.curve,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 26 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i <= index ? p.brand : p.outline,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
      ],
    );
  }
}

/// Waveform used while someone is speaking. Purely decorative.
class SpeakingBars extends StatefulWidget {
  const SpeakingBars({
    super.key,
    required this.color,
    this.bars = 4,
    this.height = 18,
  });

  final Color color;
  final int bars;
  final double height;

  @override
  State<SpeakingBars> createState() => _SpeakingBarsState();
}

class _SpeakingBarsState extends State<SpeakingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.app.reduceMotion) {
      return Icon(
        Icons.graphic_eq_rounded,
        size: widget.height,
        color: widget.color,
      );
    }
    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.bars; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.6),
                  child: Container(
                    width: 3.5,
                    height:
                        widget.height *
                        (0.32 +
                            0.68 *
                                (0.5 +
                                    0.5 *
                                        math.sin(
                                          (_c.value * 2 * math.pi) + i * 1.1,
                                        ))),
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
