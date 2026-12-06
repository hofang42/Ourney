import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/providers.dart';
import '../../ui/ui.dart';
import 'captured_photo.dart';
import 'checkin_screen.dart';

/// Check-in feature (B3). Full screen on the root navigator (covers the
/// bottom bar). Open with
/// `context.push(AppRoutes.checkin, extra: CapturedPhoto(...))`.
final List<RouteBase> checkinRoutes = [
  GoRoute(
    path: AppRoutes.checkin,
    pageBuilder: (context, state) {
      final extra = state.extra;
      return buildUiPage<void>(
        context: context,
        state: state,
        kind: UiPageTransition.sharedZ,
        child: Consumer(
          builder: (context, ref, _) {
            final owner = ref.watch(appConfigProvider).localOnly
                ? 'local'
                : ref.watch(currentUserIdProvider);
            final photo =
                extra is CapturedPhoto &&
                    (extra.libraryOwner == null || extra.libraryOwner == owner)
                ? extra
                : null;
            // Keep this editor bound to the draft session that opened it.
            print("QA241 route extra=${extra.runtimeType} ownerOK=${extra is CapturedPhoto && extra.libraryOwner == owner} ready=${photo != null}"); return CheckinScreen(key: ValueKey(extra), photo: photo);
          },
        ),
      );
    },
  ),
];
