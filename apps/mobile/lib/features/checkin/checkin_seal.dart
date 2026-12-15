import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../ui/ui.dart';

/// Share the success timeline so a rebuild, such as an invitation becoming
/// available, can't start a second celebration.
class CheckinSeal extends StatelessWidget {
  const CheckinSeal({
    required this.animation,
    required this.milestone,
    super.key,
  });

  final Milestone? milestone;

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final decoration = BoxDecoration(
      color: ui.accent,
      shape: BoxShape.circle,
      border: Border.all(color: ui.ink, width: 3),
      boxShadow: ui.hardShadow(),
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        key: const ValueKey('checkin-seal-art'),
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final ms = animation.value * UiMotion.confetti.inMilliseconds;
            double phase(double start, double end) =>
                ((ms - start) / (end - start)).clamp(0.0, 1.0);
            final scale =
                0.86 +
                0.21 * Curves.easeInOut.transform(phase(0, 280)) -
                0.09 * Curves.easeOut.transform(phase(280, 420)) +
                0.02 * Curves.easeInOut.transform(phase(420, 540));
            final kind = milestone;
            final tick = Curves.easeInOut.transform(phase(125, 505));
            final sparks = phase(390, 920);
            return Transform.scale(
              key: const ValueKey('checkin-minimal-dot'),
              scale: scale,
              child: SizedBox(
                width: 196,
                height: 144,
                child: CustomPaint(
                  key: ValueKey('seal-${kind?.name ?? "first"}'),
                  painter: kind == null
                      ? _SealSparks(
                          progress: sparks,
                          accent: ui.accent,
                          ink: ui.ink,
                        )
                      : _AwardPainter(
                          kind: kind,
                          reveal: Curves.easeOutCubic.transform(phase(0, 560)),
                          tick: tick,
                          spark: sparks,
                          ink: ui.ink,
                        ),
                  child: kind == null
                      ? Center(
                          child: Container(
                            width: 120,
                            height: 120,
                            alignment: Alignment.center,
                            decoration: decoration,
                            child: CustomPaint(
                              size: const Size.square(68),
                              painter: _SealTick(
                                progress: tick,
                                color: ui.onAccent,
                              ),
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SealTick extends CustomPainter {
  const _SealTick({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final a = Offset(size.width * .12, size.height * .50);
    final b = Offset(size.width * .39, size.height * .76);
    final c = Offset(size.width * .88, size.height * .23);
    // Spend time in proportion to the two stroke lengths. This keeps the
    // pen moving through the bend without a pause or a second round cap.
    final first = (b - a).distance;
    final length = progress * (first + (c - b).distance);
    final tick = Path()..moveTo(a.dx, a.dy);
    if (length <= first) {
      final end = Offset.lerp(a, b, length / first)!;
      tick.lineTo(end.dx, end.dy);
    } else {
      final end = Offset.lerp(b, c, (length - first) / (c - b).distance)!;
      tick
        ..lineTo(b.dx, b.dy)
        ..lineTo(end.dx, end.dy);
    }
    canvas.drawPath(
      tick,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = size.width * .105,
    );
  }

  @override
  bool shouldRepaint(_SealTick old) =>
      old.progress != progress || old.color != color;
}

/// Four short rays and two hand-drawn glints, confined to the sticker's
/// margins so they cannot cover the heading or milestone row.
class _SealSparks extends CustomPainter {
  const _SealSparks({
    required this.progress,
    required this.accent,
    required this.ink,
  });

  final double progress;
  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final travel = Curves.easeOutCubic.transform(progress);
    final strength = math.sin(math.pi * progress);
    final ray = Paint()
      ..color = accent.withValues(alpha: strength)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final glint = Paint()..color = ink.withValues(alpha: strength);
    final center = size.center(Offset.zero);
    for (final sign in [-1.0, 1.0]) {
      for (final angle in [-.12, .60]) {
        final direction = Offset(math.cos(angle), math.sin(angle)) * sign;
        final start = center + direction * (63 + travel * 16);
        canvas.drawLine(start, start + direction * (13 * strength), ray);
      }
      final point = center + Offset(56 + travel * 14, -36 - travel * 12) * sign;
      final r = 9 * strength;
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.drawPath(
        Path()
          ..moveTo(0, -r)
          ..quadraticBezierTo(r * .1, -r * .1, r, 0)
          ..quadraticBezierTo(r * .1, r * .1, 0, r)
          ..quadraticBezierTo(-r * .1, r * .1, -r, 0)
          ..quadraticBezierTo(-r * .1, -r * .1, 0, -r)
          ..close(),
        glint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SealSparks old) =>
      old.progress != progress || old.accent != accent || old.ink != ink;
}

/// Original milestone stickers use the same 196 x 144 drawing area. Only the
/// artwork moves. Text, tap targets and the scroll position stay in layout.
class _AwardPainter extends CustomPainter {
  const _AwardPainter({
    required this.kind,
    required this.reveal,
    required this.tick,
    required this.spark,
    required this.ink,
  });

  final Milestone kind;
  final double reveal;
  final double tick;
  final double spark;
  final Color ink;

  static const _line = Color(0xff211d27);
  static const _cream = Color(0xfffffaea);
  static const _mint = Color(0xff69e3b5);
  static const _gold = Color(0xffffcc49);
  static const _orange = Color(0xfff6803d);
  static const _purple = Color(0xffaa8aff);

  Paint _stroke(double width, [Color color = _line]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  void _shape(Canvas c, Path path, Color fill, {double width = 3}) {
    c.drawPath(path, Paint()..color = fill);
    c.drawPath(path, _stroke(width));
  }

  void _sticker(Canvas c, Path path, Color color) {
    c.drawPath(path.shift(const Offset(3, 4)), _stroke(8));
    c.drawPath(path, _stroke(9, _cream));
    _shape(c, path, color);
  }

  Path _rect(double x, double y, double w, double h, double radius) => Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(radius),
      ),
    );

  void _check(Canvas c, Offset center, double side) {
    c.save();
    c.translate(center.dx - side / 2, center.dy - side / 2);
    _SealTick(progress: tick, color: _line).paint(c, Size.square(side));
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final accent = switch (kind) {
      Milestone.sevenDays => _mint,
      Milestone.thirtyDays => _purple,
      Milestone.completed => _gold,
    };
    switch (kind) {
      case Milestone.sevenDays:
        _week(canvas);
      case Milestone.thirtyDays:
        _medal(canvas);
      case Milestone.completed:
        _cup(canvas);
    }
    if (spark > 0 && spark < 1) {
      final strength = math.sin(math.pi * spark);
      for (final side in [-1.0, 1.0]) {
        final x = side * (67 + 16 * spark);
        final y = side * (kind == Milestone.completed ? 37.0 : 26.0);
        final center = Offset(x, y);
        final r = 8 * strength;
        canvas.drawLine(
          center - Offset(r, 0),
          center + Offset(r, 0),
          _stroke(3, accent),
        );
        canvas.drawLine(
          center - Offset(0, r),
          center + Offset(0, r),
          _stroke(3, accent),
        );
        canvas.drawCircle(Offset(x, -y), 3 * strength, Paint()..color = ink);
      }
    }
    canvas.restore();
  }

  // Seven pips light up in sequence under the check as the page swings in.
  void _week(Canvas c) {
    c.save();
    c.translate(0, -8 * (1 - reveal));
    c.rotate(-.10 + .42 * (1 - reveal));
    final page = _rect(-51, -46, 102, 98, 14);
    _sticker(c, page, _cream);
    c.save();
    c.clipPath(page);
    c.drawRect(const Rect.fromLTWH(-52, -46, 104, 24), Paint()..color = _mint);
    c.restore();
    c.drawPath(page, _stroke(3));
    c.drawLine(const Offset(-49, -22), const Offset(49, -22), _stroke(3));
    for (final x in [-28.0, 0.0, 28.0]) {
      _shape(c, _rect(x - 4, -55, 8, 20, 4), _cream);
    }
    c.drawCircle(const Offset(0, 5), 22, Paint()..color = _mint);
    _check(c, const Offset(0, 5), 39);
    for (var i = 0; i < 7; i++) {
      final point = Offset((i - 3) * 12, 38);
      final p = (tick * 7 - i).clamp(0.0, 1.0);
      c.drawCircle(point, 3.8, Paint()..color = Color.lerp(_cream, _mint, p)!);
      c.drawCircle(point, 3.8, _stroke(1.6));
    }
    c.restore();
  }

  // A scalloped medal settles while its two ribbons fan out underneath.
  void _medal(Canvas c) {
    c.save();
    c.translate(0, -10);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.rotate(side * (.12 + reveal * .29));
      final ribbon = Path()
        ..moveTo(-16, 16)
        ..lineTo(16, 16)
        ..lineTo(16, 66)
        ..lineTo(0, 55)
        ..lineTo(-16, 66)
        ..close();
      _shape(c, ribbon, _purple);
      c.drawLine(const Offset(0, 30), const Offset(0, 49), _stroke(6, _cream));
      c.restore();
    }
    c.rotate((reveal - 1) * .66);
    final edge = Path();
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      final start = Offset.fromDirection(a, 43);
      final mid = Offset.fromDirection(a + math.pi / 12, 56);
      final end = Offset.fromDirection(a + math.pi / 6, 43);
      if (i == 0) edge.moveTo(start.dx, start.dy);
      edge.quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy);
    }
    _sticker(c, edge..close(), _purple);
    c.drawCircle(Offset.zero, 34, Paint()..color = _cream);
    c.drawCircle(Offset.zero, 34, _stroke(3));
    for (var i = 0; i < 12; i++) {
      c.drawCircle(
        Offset.fromDirection((i + .5) * math.pi / 6, 41),
        2,
        Paint()..color = _line,
      );
    }
    _check(c, Offset.zero, 52);
    c.restore();
  }

  // The trophy rises from its plinth and two laurel branches unfold.
  void _cup(Canvas c) {
    c.save();
    c.translate(0, 10 * (1 - reveal));
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.scale(side, 1);
      final handle = Path()
        ..moveTo(34, -34)
        ..lineTo(58, -34)
        ..quadraticBezierTo(60, -5, 30, 0);
      c.drawPath(handle, _stroke(12));
      c.drawPath(handle, _stroke(6, _gold));
      c.save();
      c.translate(30, 50);
      c.rotate((1 - reveal) * .6);
      final branch = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(27, -9, 33, -33);
      c.drawPath(branch, _stroke(2.5, ink));
      for (var i = 0; i < 3; i++) {
        c.save();
        c.translate(11.0 + i * 9, -6.0 - i * 9);
        c.rotate(-.55 - i * .28);
        for (final sign in [-1.0, 1.0]) {
          c.save();
          c.scale(1, sign);
          c.drawPath(
            Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(-3, -9, 8, -11)
              ..quadraticBezierTo(11, -4, 0, 0),
            Paint()..color = _mint,
          );
          c.restore();
        }
        c.restore();
      }
      c.restore();
      c.restore();
    }
    _shape(c, _rect(-9, 5, 18, 35, 3), _orange);
    _shape(c, _rect(-26, 32, 52, 20, 5), _gold);
    _shape(c, _rect(-34, 46, 68, 12, 5), _orange);
    final bowl = Path()
      ..moveTo(-42, -43)
      ..lineTo(42, -43)
      ..cubicTo(40, 37, -40, 37, -42, -43)
      ..close();
    _sticker(c, bowl, _gold);
    _shape(c, _rect(-47, -50, 94, 12, 6), _orange);
    c.drawPath(
      Path()
        ..moveTo(-32, -29)
        ..quadraticBezierTo(-31, -15, -24, -8),
      _stroke(4, _cream),
    );
    _check(c, const Offset(0, -12), 40);
    c.restore();
  }

  @override
  bool shouldRepaint(_AwardPainter old) =>
      old.kind != kind ||
      old.reveal != reveal ||
      old.tick != tick ||
      old.spark != spark ||
      old.ink != ink;
}
