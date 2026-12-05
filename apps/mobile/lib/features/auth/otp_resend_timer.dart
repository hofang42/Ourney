import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

/// The resend interval starts when the service accepts a request.
class OtpResendTimer {
  OtpResendTimer(this.onChange);

  final ValueChanged<int> onChange;
  DateTime? _deadline;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  int _last = 0;

  void start(int seconds) {
    cancel();
    _deadline = clock.now().add(Duration(seconds: seconds));
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _refresh();
  }

  void _refresh() {
    final deadline = _deadline;
    if (deadline == null) return;
    final micros = deadline.difference(clock.now()).inMicroseconds;
    final remaining = micros <= 0
        ? 0
        : (micros - 1) ~/ Duration.microsecondsPerSecond + 1;
    if (_last != remaining) {
      _last = remaining;
      onChange(remaining);
    }
    if (remaining == 0) cancel();
  }

  void cancel() {
    _timer?.cancel();
    _lifecycle?.dispose();
    _lifecycle = null;
    _deadline = null;
    _last = 0;
  }
}
