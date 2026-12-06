import 'package:ourney_core/ourney_core.dart' show validateInviteCode;

import 'app_routes.dart';

/// Custom URL scheme registered by the platform projects (`ourney://`).
const String kDeepLinkScheme = 'ourney';

/// Canonical web domain for Universal Links / App Links (`https://ourney.tech`).
const String kDeepLinkWebHost = 'ourney.tech';

/// Who is (or is not) signed in, as seen by the router.
enum AuthStatus {
  /// No backend configured (FR-A5): there is no sign-in at all.
  localOnly,

  /// Backend configured and a session exists.
  signedIn,

  /// Backend configured and no session: guarded routes go to `/auth`.
  signedOut,
}

/// Whether the signed-in account has a row in `public.profiles` yet (DE-04 / H1).
enum ProfileGateStatus {
  /// Still checking `ProfileRepository.watchMe()` for the signed-in session.
  unknown,

  /// Confirmed no profile row yet (or initial profile fetch failed/timed out
  /// with no local row): must complete `/profile/setup` before protected
  /// routes or server RPCs run.
  needsSetup,

  /// Profile exists (or local-only / unwired in tests).
  ready,
}

/// Maps custom-scheme (`ourney://{friend,f,join,j,journey,p,capture,journeys,groups}/...`)
/// and web (`https://ourney.tech/{f,j,join,p}/<id>`) deep links to an in-app
/// route. Returns null for non-deep-link URIs or unallowlisted hosts/paths.
String? normalizeDeepLink(Uri uri) {
  final query = uri.hasQuery ? '?${uri.query}' : '';
  if (uri.scheme == kDeepLinkScheme) {
    final host = uri.host.toLowerCase();
    final rest = uri.path;
    if (host.isEmpty) {
      if (rest.isEmpty || rest == '/') return AppRoutes.capture;
      return null;
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host == 'capture') {
      if (segments.isEmpty) {
        final qId = uri.queryParameters['journeyId'];
        if (qId != null && qId.isNotEmpty) {
          return '${AppRoutes.capture}?journeyId=${Uri.encodeQueryComponent(qId)}';
        }
        return uri.hasQuery ? '${AppRoutes.capture}$query' : AppRoutes.capture;
      }
      if (segments.length == 1) {
        final id = Uri.encodeQueryComponent(segments.single);
        return '${AppRoutes.capture}?journeyId=$id';
      }
      return null;
    }
    if (host == 'journeys') {
      if (segments.isEmpty) return '${AppRoutes.journeys}$query';
      if (segments.length == 1 && segments.single.toLowerCase() == 'new') {
        return '${AppRoutes.journeyNew}$query';
      }
      return null;
    }
    if (host == 'groups') {
      if (segments.isEmpty) return '${AppRoutes.groups}$query';
      if (segments.length == 1) {
        final id = Uri.encodeComponent(segments.single);
        return '${AppRoutes.groups}/$id$query';
      }
      return null;
    }
    if (segments.length != 1) return null;
    final id = Uri.encodeComponent(segments.single);
    final prefix = switch (host) {
      'friend' || 'f' => '/f',
      'join' || 'j' => '/join',
      'journey' => '/journey',
      'p' => '/p',
      _ => null,
    };
    if (prefix == null) return null;
    return '$prefix/$id$query';
  }

  if (uri.scheme == 'https' || uri.scheme == 'http') {
    if (uri.host.toLowerCase() != kDeepLinkWebHost) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length != 2) return null;
    final kind = segments[0].toLowerCase();
    final id = Uri.encodeComponent(segments[1]);
    final prefix = switch (kind) {
      'f' => '/f',
      'j' || 'join' => '/join',
      'p' => '/p',
      _ => null,
    };
    if (prefix == null) return null;
    return '$prefix/$id$query';
  }

  return null;
}

/// Token used when an external invite link (`/j/`, `/join/`, `/f/`, `/friend/`)
/// is truncated or has extra path segments, so the target invite screen shows
/// its invalid-link error state instead of silently dropping onto `/capture`.
const String kMalformedInviteSegment = '__invalid__';

/// Maps truncated or multi-segment external invite deep links (where
/// [normalizeDeepLink] returns null) to the corresponding invite screen's
/// invalid-code/token route (`UX-30`).
String? malformedInviteFallback(Uri uri) {
  if (uri.scheme == kDeepLinkScheme) {
    final host = uri.host.toLowerCase();
    return switch (host) {
      'join' || 'j' => '/join/$kMalformedInviteSegment',
      'friend' || 'f' => '/f/$kMalformedInviteSegment',
      _ => null,
    };
  }
  if (uri.scheme == 'https' || uri.scheme == 'http') {
    if (uri.host.toLowerCase() != kDeepLinkWebHost) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    return switch (segments.first.toLowerCase()) {
      'j' || 'join' => '/join/$kMalformedInviteSegment',
      'f' => '/f/$kMalformedInviteSegment',
      _ => null,
    };
  }
  return null;
}

/// Paths reachable before onboarding is finished.
const List<String> _preOnboardingPrefixes = [
  AppRoutes.onboarding,
  AppRoutes.safety,
];

/// First-sign-in profile setup path (`profileSetupPath`), owned by the profile
/// feature. Signing out from `/profile/setup` carries `?from=` back to `/auth`
/// instead of wrapping `/profile/setup` as the post-login target (DE-07).
const String kProfileSetupPath = '${AppRoutes.profile}/setup';

/// Pure redirect policy used by the app router (unit-tested).
///
/// Order: deep-link normalisation -> onboarding gate -> auth gate (only when
/// a backend is configured) -> bounce away from finished gates.
/// The original location is preserved in `?from=` and restored afterwards,
/// so a deep link opened on a fresh install still lands after onboarding.
String? resolveRedirect({
  required Uri uri,
  required bool onboarded,
  bool quizDeferred = false,
  required AuthStatus auth,
  ProfileGateStatus profileGate = ProfileGateStatus.ready,
}) {
  if (uri.scheme == kDeepLinkScheme) {
    return normalizeDeepLink(uri) ??
        malformedInviteFallback(uri) ??
        AppRoutes.capture;
  }

  Uri inAppUri = uri;
  final bool isExternalUri = uri.hasScheme || uri.hasAuthority;
  if (isExternalUri) {
    final normalized = normalizeDeepLink(uri) ?? malformedInviteFallback(uri);
    if (normalized == null) return AppRoutes.capture;
    inAppUri = Uri.parse(normalized);
  }

  final rawPath = inAppUri.path.isEmpty ? '/' : inAppUri.path;
  if (rawPath == '/') return AppRoutes.capture;
  final path = rawPath;

  bool under(List<String> prefixes) =>
      prefixes.any((p) => pathHasPrefix(path, p));

  // A first-run invite can postpone the quiz for this session. Opening the
  // ordinary onboarding or create-journey entry offers it again.
  final resumeQuiz =
      path == AppRoutes.journeyNew ||
      (path == AppRoutes.onboarding && !isJourneyInvite(safeFrom(inAppUri)));
  if (!onboarded && (!quizDeferred || resumeQuiz)) {
    if (pathHasPrefix(path, kProfileSetupPath) || path == AppRoutes.auth) {
      return _carryFrom(AppRoutes.onboarding, inAppUri);
    }
    if (under(_preOnboardingPrefixes)) return null;
    return _withFrom(AppRoutes.onboarding, inAppUri);
  }

  if (auth == AuthStatus.signedOut) {
    if (pathHasPrefix(path, kProfileSetupPath)) {
      return _carryFrom(AppRoutes.auth, inAppUri);
    }
    if (under(preAuthPrefixes)) {
      // Onboarding is done; continue to sign-in, keeping the target.
      if (pathHasPrefix(path, AppRoutes.onboarding)) {
        return _carryFrom(AppRoutes.auth, inAppUri);
      }
      return null;
    }
    return _withFrom(AppRoutes.auth, inAppUri);
  }

  if (auth == AuthStatus.signedIn) {
    if (profileGate == ProfileGateStatus.unknown) {
      // Hold on `/auth` (or `/capture`, `/onboarding`, `/profile/setup`,
      // `/safety`) while checking whether a profile row exists, and redirect
      // cold-start deep links (such as `/f/<token>` or `/join/<code>`) to
      // `/auth?from=...` so target screens never mount or fire server RPCs
      // before `/profile/setup` (DE-04 / H1 / P2).
      if (path == AppRoutes.capture ||
          pathHasPrefix(path, AppRoutes.auth) ||
          pathHasPrefix(path, AppRoutes.onboarding) ||
          pathHasPrefix(path, kProfileSetupPath) ||
          pathHasPrefix(path, AppRoutes.safety)) {
        return null;
      }
      return _withFrom(AppRoutes.auth, inAppUri);
    }
    if (profileGate == ProfileGateStatus.needsSetup) {
      if (pathHasPrefix(path, kProfileSetupPath) ||
          pathHasPrefix(path, AppRoutes.safety)) {
        return null;
      }
      if (pathHasPrefix(path, AppRoutes.onboarding) ||
          pathHasPrefix(path, AppRoutes.auth)) {
        return _carryFrom(kProfileSetupPath, inAppUri);
      }
      return _withFrom(kProfileSetupPath, inAppUri);
    }
  }

  // Gates already satisfied: leave onboarding/auth for the saved target.
  if (pathHasPrefix(path, AppRoutes.onboarding) ||
      pathHasPrefix(path, AppRoutes.auth)) {
    return safeFrom(inAppUri) ?? AppRoutes.capture;
  }
  if (isExternalUri) {
    return inAppUri.toString();
  }
  return null;
}

/// The `?from=` target of [uri] if it is a safe in-app path, else null.
String? safeFrom(Uri uri) {
  final from = uri.queryParameters[AppRoutes.fromParam];
  if (from == null || from.isEmpty) return null;
  // Only in-app absolute paths; never another scheme/host or `//host`.
  if (!from.startsWith('/') || from.startsWith('//')) return null;
  final target = Uri.tryParse(from);
  if (target == null || target.hasScheme || target.hasAuthority) return null;
  if (pathHasPrefix(target.path, AppRoutes.onboarding) ||
      pathHasPrefix(target.path, AppRoutes.auth) ||
      pathHasPrefix(target.path, kProfileSetupPath)) {
    return null;
  }
  return from;
}

/// Only the canonical join route with a well-formed code describes a journey
/// invitation. Query parameters are never used as evidence of an invitation.
bool isJourneyInvite(String? destination) {
  if (destination == null) return false;
  final uri = Uri.tryParse(destination);
  if (uri == null || uri.hasScheme || uri.hasAuthority) {
    return false;
  }
  const prefix = '/join/';
  if (!uri.path.startsWith(prefix)) return false;
  final code = uri.path.substring(prefix.length);
  return validateInviteCode(code.toUpperCase()) == null;
}

/// The in-app part (`path?query`) of [uri]. A universal link such as
/// `https://ourney.tech/f/<token>` reaches the router with scheme and host;
/// keeping them in `?from=` would make [safeFrom] reject the target later.
String _inAppTarget(Uri uri) {
  if (uri.hasScheme || uri.hasAuthority) {
    return normalizeDeepLink(uri) ??
        malformedInviteFallback(uri) ??
        AppRoutes.capture;
  }
  final path = uri.path.isEmpty ? '/' : uri.path;
  return uri.hasQuery ? '$path?${uri.query}' : path;
}

String _withFrom(String gate, Uri original) {
  final target = _inAppTarget(original);
  if (target == AppRoutes.capture ||
      pathHasPrefix(target, AppRoutes.onboarding) ||
      pathHasPrefix(target, AppRoutes.auth) ||
      pathHasPrefix(target, kProfileSetupPath)) {
    return gate;
  }
  return Uri(
    path: gate,
    queryParameters: {AppRoutes.fromParam: target},
  ).toString();
}

String _carryFrom(String gate, Uri current) {
  final from = safeFrom(current);
  if (from == null) return gate;
  return Uri(
    path: gate,
    queryParameters: {AppRoutes.fromParam: from},
  ).toString();
}
