import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/sip_service.dart' show LiveCallStatus;

/// What Cove is doing.
///
/// The states are the app's real ones, not decoration: a Deaf or non-speaking
/// user often cannot hear whether a call is ringing, connected or on hold, and
/// a caption arriving is not the same signal as a person answering. The mascot
/// carries that state at a glance, at any size.
enum CoveState {
  idle,
  listening,
  speaking,
  thinking,
  calling,
  onHold,
  done,
  needsYou,
}

/// Cove's face for an assistant job.
///
/// One mapping, used everywhere a task appears, so a glance at a list row and a
/// glance at the detail screen never disagree about what is happening.
CoveState coveForTask(AssistantTaskStatus status) => switch (status) {
  AssistantTaskStatus.draft => CoveState.idle,
  AssistantTaskStatus.scheduled => CoveState.idle,
  AssistantTaskStatus.calling => CoveState.calling,
  AssistantTaskStatus.onHold => CoveState.onHold,
  AssistantTaskStatus.needsYou => CoveState.needsYou,
  AssistantTaskStatus.done => CoveState.done,
  // A failed job still needs the user, and "needs you" is the state that
  // actually gets looked at. Nothing is gained by a sad face.
  AssistantTaskStatus.failed => CoveState.needsYou,
};

/// Cove's face during a live call.
///
/// [hearing] is true while the other person's words are arriving as captions,
/// [saying] while something the user typed is being spoken into the call. Both
/// are things a Deaf or non-speaking user has no other way to perceive: there
/// is no ringtone they hear, no sound of a voice answering, and no audible
/// confirmation that their typed sentence went out.
CoveState coveForCall(
  LiveCallStatus status, {
  bool hearing = false,
  bool saying = false,
}) => switch (status) {
  LiveCallStatus.idle => CoveState.idle,
  LiveCallStatus.dialling || LiveCallStatus.ringing => CoveState.calling,
  LiveCallStatus.connected when saying => CoveState.speaking,
  LiveCallStatus.connected when hearing => CoveState.listening,
  LiveCallStatus.connected => CoveState.listening,
  LiveCallStatus.ended => CoveState.done,
  LiveCallStatus.failed => CoveState.needsYou,
};

/// The CallCentral mascot.
///
/// Drawn rather than shipped as images. One painter serves every size from a
/// 24px status dot to a 160px onboarding illustration with no assets to keep in
/// step, it inherits the palette so it stays right in dark mode, and it can be
/// animated per-part — which matters, because the brief is to animate the
/// shape, the flap and the ripples, never the whole screen. A screen that moves
/// under someone reading captions is a screen they cannot read.
class Cove extends StatefulWidget {
  const Cove({
    super.key,
    this.state = CoveState.idle,
    this.size = 96,
    this.animate = true,
    this.decorated = true,
  });

  final CoveState state;
  final double size;

  /// Set false for a still portrait — a list row, a screenshot, or when the
  /// user has asked for reduced motion.
  final bool animate;

  /// Set false for Cove alone, without the state's mark around it (the idle
  /// arrow, ripples, check and so on) — the app icon is Cove, not a state.
  final bool decorated;

  @override
  State<Cove> createState() => _CoveState();
}

class _CoveState extends State<Cove> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Someone who has asked their phone to stop moving things has asked this
    // too. It also means a screen showing Cove can actually come to rest,
    // rather than repainting for the life of the app.
    final still =
        !widget.animate ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (still && _clock.isAnimating) {
      _clock.stop();
    } else if (!still && !_clock.isAnimating) {
      _clock.repeat();
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _CovePainter(
            state: widget.state,
            beat: still ? 0.25 : _clock.value,
            dark: dark,
            decorated: widget.decorated,
          ),
        ),
      ),
    );
  }
}

class _CovePainter extends CustomPainter {
  _CovePainter({
    required this.state,
    required this.beat,
    required this.dark,
    this.decorated = true,
  });

  final CoveState state;

  /// 0..1, looping. Everything that moves is a function of this.
  final double beat;
  final bool dark;
  final bool decorated;

  // Slightly lifted in dark mode so the body does not sink into the page.
  Color get _body => dark ? const Color(0xFF9CB597) : const Color(0xFF8FA98A);
  Color get _flap => dark ? const Color(0xFF7C9A79) : const Color(0xFF6E8C6B);
  Color get _face => dark ? const Color(0xFFF3EFE4) : const Color(0xFFFBF7EC);
  Color get _feature => const Color(0xFF2C2A26);
  Color get _accent => const Color(0xFFE8A055);
  Color get _alert => const Color(0xFFE8733A);
  Color get _wonder => const Color(0xFF8E9BD6);

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn in a 140-unit square so the numbers below read as the sketch did,
    // then scaled to whatever this instance is.
    final scale = size.width / 140;
    canvas.save();
    canvas.scale(scale);
    canvas.translate(70, 74);

    final breath = math.sin(beat * math.pi * 2);
    _shadow(canvas);
    _bodyAndFlap(canvas, breath);
    _faceAndFeatures(canvas);
    if (decorated) _decoration(canvas, breath);
    canvas.restore();
  }

  void _shadow(Canvas canvas) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(2, 52), width: 84, height: 14),
      Paint()..color = Colors.black.withValues(alpha: dark ? 0.18 : 0.06),
    );
  }

  void _bodyAndFlap(Canvas canvas, double breath) {
    // The squash is the whole animation: a couple of units of vertical give,
    // pivoting on the base so it reads as breathing rather than floating.
    final squash = 1 + breath * 0.022;
    canvas.save();
    canvas.translate(0, 52);
    canvas.scale(1 / squash, squash);
    canvas.translate(0, -52);

    canvas.drawPath(
      Path()
        ..moveTo(-52, 12)
        ..cubicTo(-54, -32, -22, -54, 6, -52)
        ..cubicTo(40, -50, 56, -24, 55, 8)
        ..cubicTo(54, 36, 30, 52, -2, 52)
        ..cubicTo(-34, 52, -51, 38, -52, 12)
        ..close(),
      Paint()..color = _body,
    );

    // The flap leans a little on its own, a beat behind the body.
    canvas.save();
    canvas.translate(26, -30);
    canvas.rotate(breath * 0.05);
    canvas.translate(-26, 30);
    canvas.drawPath(
      Path()
        ..moveTo(24, -44)
        ..cubicTo(46, -46, 58, -30, 54, -8)
        ..cubicTo(50, 12, 34, 18, 26, 8)
        ..cubicTo(18, -2, 16, -28, 24, -44)
        ..close(),
      Paint()..color = _flap,
    );
    canvas.save();
    canvas.translate(40, -14);
    canvas.rotate(0.24);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 18, height: 26),
      Paint()..color = _accent,
    );
    canvas.restore();
    canvas.restore();
    canvas.restore();
  }

  void _faceAndFeatures(Canvas canvas) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-10, -2), width: 68, height: 66),
      Paint()..color = _face,
    );

    final line = Paint()
      ..color = _feature
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final solid = Paint()..color = _feature;

    if (state == CoveState.done) {
      // Eyes closed and curved — the only state that reads as pleased.
      canvas.drawPath(
        Path()
          ..moveTo(-29, -8)
          ..quadraticBezierTo(-23, -15, -17, -8),
        line,
      );
      canvas.drawPath(
        Path()
          ..moveTo(-5, -8)
          ..quadraticBezierTo(1, -15, 7, -8),
        line,
      );
    } else {
      canvas.drawCircle(const Offset(-23, -7), 4.2, solid);
      canvas.drawCircle(const Offset(1, -7), 4.2, solid);
    }

    switch (state) {
      case CoveState.speaking:
        canvas.drawPath(
          Path()
            ..moveTo(-18, 6)
            ..quadraticBezierTo(-11, 17, -4, 6)
            ..close(),
          solid,
        );
      case CoveState.thinking:
        // Straight mouth. Thinking is not a happy state or a sad one.
        canvas.drawLine(const Offset(-17, 9), const Offset(-5, 9), line);
      case _:
        canvas.drawPath(
          Path()
            ..moveTo(-16, 8)
            ..quadraticBezierTo(-11, 14, -6, 8),
          line,
        );
    }
  }

  void _decoration(Canvas canvas, double breath) {
    switch (state) {
      case CoveState.idle:
        _idleArrow(canvas);
      case CoveState.listening:
        _ripples(canvas, _body, breath);
      case CoveState.speaking:
        _ripples(canvas, _accent, breath);
      case CoveState.calling:
        _ripples(canvas, _body, breath, single: true);
      case CoveState.thinking:
        _thinkingDots(canvas);
      case CoveState.onHold:
        _orbit(canvas);
      case CoveState.done:
        _check(canvas);
      case CoveState.needsYou:
        _badge(canvas);
    }
  }

  /// Ripples fade outward rather than travelling, so a 24px Cove still reads.
  void _ripples(
    Canvas canvas,
    Color color,
    double breath, {
    bool single = false,
  }) {
    final pulse = (breath + 1) / 2;
    final near = Paint()
      ..color = color
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(
      Path()
        ..moveTo(66, -22)
        ..quadraticBezierTo(76, -8, 66, 6),
      near,
    );
    if (single) return;
    canvas.drawPath(
      Path()
        ..moveTo(78, -32)
        ..quadraticBezierTo(94, -8, 78, 16),
      Paint()
        ..color = color.withValues(alpha: 0.25 + pulse * 0.5)
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  void _idleArrow(Canvas canvas) {
    final stroke = Paint()
      ..color = _feature.withValues(alpha: 0.35)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(2, -74), const Offset(2, -62), stroke);
    canvas.drawPath(
      Path()
        ..moveTo(-4, -70)
        ..lineTo(2, -76)
        ..lineTo(8, -70),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-4, -66)
        ..lineTo(2, -60)
        ..lineTo(8, -66),
      stroke,
    );
  }

  void _thinkingDots(Canvas canvas) {
    for (var i = 0; i < 3; i++) {
      // Each dot leads the next, so the row reads left to right.
      final phase = (beat + i * 0.18) % 1;
      final lift = math.sin(phase * math.pi * 2);
      canvas.drawCircle(
        Offset(62 + i * 16, -46 + lift * 2.5),
        4,
        Paint()
          ..color = _wonder.withValues(alpha: 0.55 + (lift + 1) / 2 * 0.45),
      );
    }
  }

  void _orbit(Canvas canvas) {
    // Dots going round, because hold has no end you can see.
    for (var i = 0; i < 22; i++) {
      final angle = (i / 22 + beat * 0.5) * math.pi * 2;
      canvas.drawCircle(
        Offset(math.cos(angle) * 74, math.sin(angle) * 58 - 2),
        2.2,
        Paint()..color = _body.withValues(alpha: 0.55),
      );
    }
  }

  void _check(Canvas canvas) {
    canvas.drawPath(
      Path()
        ..moveTo(60, -44)
        ..lineTo(70, -34)
        ..lineTo(88, -54),
      Paint()
        ..color = const Color(0xFF5F8F5C)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  void _badge(Canvas canvas) {
    // Gently pulsing, because "needs you" is the one state that must not be
    // missed — and the one a person cannot be told about by sound.
    final pulse = (math.sin(beat * math.pi * 2) + 1) / 2;
    canvas.drawCircle(
      const Offset(58, -48),
      10 + pulse * 1.5,
      Paint()..color = _alert,
    );
  }

  @override
  bool shouldRepaint(_CovePainter old) =>
      old.state != state ||
      old.beat != beat ||
      old.dark != dark ||
      old.decorated != decorated;
}
