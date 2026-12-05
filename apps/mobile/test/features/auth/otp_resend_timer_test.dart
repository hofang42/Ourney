import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/auth/otp_resend_timer.dart';

void main() {
  testWidgets(
    'resuming recomputes the remaining time even before any timer tick',
    (tester) async {
      var now = DateTime.utc(2026);
      await withClock(Clock(() => now), () async {
        final changes = <int>[];
        final timer = OtpResendTimer(changes.add);
        addTearDown(timer.cancel);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        timer.start(60);
        for (final delay in [25, 36]) {
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          now = now.add(Duration(seconds: delay));
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        expect(changes, [60, 35, 0]);
        await tester.pump(const Duration(seconds: 2));
        expect(changes, [60, 35, 0]);
      });
    },
  );
}
