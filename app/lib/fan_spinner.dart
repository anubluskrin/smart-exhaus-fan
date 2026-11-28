import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';

// Kipas 4 bilah + cincin tipis. Warna diatur lewat colorFilter.
const String _fanSvg =
    '''<svg width="48" height="48" viewBox="0 0 48 48" fill="none" xmlns="http://www.w3.org/2000/svg"><circle cx="24" cy="24" r="22" stroke="#fff" stroke-width="1.5" opacity=".35"/><g fill="#fff"><path id="b" d="M24 21C20 14 20 6 25 4C30 3 30 12 27 20Z"/><path d="M24 21C20 14 20 6 25 4C30 3 30 12 27 20Z" transform="rotate(90 24 24)"/><path d="M24 21C20 14 20 6 25 4C30 3 30 12 27 20Z" transform="rotate(180 24 24)"/><path d="M24 21C20 14 20 6 25 4C30 3 30 12 27 20Z" transform="rotate(270 24 24)"/><circle cx="24" cy="24" r="3.5"/></g></svg>''';

/// Kipas yang berputar. [speed] 0..1 (pwm / 100).
/// Putaran berhenti saat speed = 0 dan makin cepat mengikuti speed,
/// tanpa lompatan sudut saat kecepatan berubah.
class SpinningFan extends StatefulWidget {
  final double speed;
  final double size;
  final Color color;

  const SpinningFan({
    super.key,
    required this.speed,
    this.size = 40,
    this.color = const Color(0xFF7DB8FF),
  });

  @override
  State<SpinningFan> createState() => _SpinningFanState();
}

class _SpinningFanState extends State<SpinningFan>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _angle = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    if (widget.speed > 0) _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = math.min((elapsed - _last).inMicroseconds / 1e6, 0.1);
    _last = elapsed;
    // Putaran per detik: 0,3 (pelan) sampai 3 (penuh).
    final rps = 0.3 + 2.7 * widget.speed.clamp(0.0, 1.0);
    setState(() {
      _angle = (_angle + dt * rps * 2 * math.pi) % (2 * math.pi);
    });
  }

  @override
  void didUpdateWidget(SpinningFan oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.speed > 0 && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (widget.speed <= 0 && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Transform.rotate(
        angle: _angle,
        child: SvgPicture.string(
          _fanSvg,
          width: widget.size,
          height: widget.size,
          colorFilter: ColorFilter.mode(widget.color, BlendMode.srcIn),
        ),
      ),
    );
  }
}