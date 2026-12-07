// Thin transport seam over supabase_flutter so the sync/repository logic can
// be tested with a fake (test/data/fake_remote_api.dart). Every method throws
// an [OurneyException] already mapped with `mapRemoteError`; network failures
// surface as `OurneyErrorCode.offline`.
import 'dart:io';

import 'package:ourney_core/ourney_core.dart' show mediaBucket;

/// A row as returned by PostgREST (snake_case keys, ISO timestamps).
typedef RemoteRow = Map<String, dynamic>;

/// Inclusive timestamp for the first page, or the exclusive (timestamp, PK)
/// of the last row consumed. Keep server microseconds intact.
class PullPage {
  const PullPage({this.since, this.keys = const []});

  final String? since;
  final List<String> keys;

  static List<String> keyColumns(String table) => switch (table) {
    'memberships' => const ['journey_id', 'user_id'],
    'reactions' => const ['checkin_id', 'user_id'],
    'blocks' => const ['blocker_id', 'blocked_id'],
    'check_in_metrics' || 'check_in_extras' => const ['checkin_id'],
    'journeys' ||
    'profiles' ||
    'check_ins' ||
    'checkin_tombstones' => const ['id'],
    _ => throw ArgumentError.value(table, 'table'),
  };

  factory PullPage.after(String table, RemoteRow row) => PullPage(
    since: row['updated_at'] as String,
    keys: [for (final col in keyColumns(table)) row[col] as String],
  );
}

/// Private bucket of chat photos (v1.3, docs/contracts/sharing.md). Object
/// keys keep the `messages/` prefix: `messages/{conversation}/{sender}/{id}.jpg`.
const String messagesBucket = 'messages';

/// The storage bucket holding [path]: `messages/...` lives in
/// [messagesBucket], everything else (`checkins/`, `avatars/`) in `media`.
String storageBucketFor(String path) =>
    path.startsWith('$messagesBucket/') ? messagesBucket : mediaBucket;

abstract interface class RemoteApi {
  // --- Auth -----------------------------------------------------------------
  String? get currentUserId;
  Stream<String?> watchUserId();

  /// Email, else phone, of the signed-in account (null when signed out).
  String? get signInIdentifier;

  /// `terms_version` of the signed-in account's profile (null when unknown
  /// or signed out). Populated when the own `profiles` row is selected or
  /// [recordTermsAccepted] succeeds.
  int? get acceptedTermsVersion;
  Future<void> recordTermsAccepted(int version);
  Future<void> sendOtp(String email);
  Future<void> verifyOtp(String email, String code);
  Future<void> sendPhoneOtp(String e164Phone);
  Future<void> verifyPhoneOtp(String e164Phone, String code);

  /// True when the server wants the emailed code before a session exists.
  Future<bool> signUpWithPassword(String email, String password);
  Future<void> confirmSignUp(String email, String code);
  Future<void> signInWithPassword(String email, String password);
  Future<void> sendPasswordReset(String email);

  /// Verifies the recovery code (signs in) then sets [newPassword].
  Future<void> resetPassword(String email, String code, String newPassword);

  /// Whether the signed-in account has a password set (`rpc auth_has_password`).
  Future<bool> hasPassword();

  /// Verifies the 6-digit recovery [code] for the signed-in account's email and
  /// updates the password to [newPassword].
  Future<void> updatePassword(
    String newPassword, {
    required String code,
    bool signOutOthers = false,
  });

  /// Clears any cached recovery-code verification state and cleans up any
  /// half-completed unauthenticated recovery session locally. Never throws.
  Future<void> cancelPasswordFlow();

  /// Signs out. [global] also revokes the refresh tokens of every device
  /// (falls back to a local sign-out when the server is unreachable). Never
  /// throws.
  Future<void> signOut({bool global = false});

  // --- Database ---------------------------------------------------------------
  /// `select * from [table]` with equality / `in` filters, optionally only
  /// rows from [page], ordered by update time and the table's primary key.
  Future<List<RemoteRow>> select(
    String table, {
    Map<String, Object> eq = const {},
    Map<String, List<Object>> inList = const {},
    PullPage? page,
    bool onlyLive = false,
    int? limit,
  });

  /// `insert ... on conflict ([onConflict]) do update`.
  Future<void> upsert(
    String table,
    RemoteRow row, {
    required String onConflict,
    bool ignoreDuplicates = false,
  });

  Future<void> insert(String table, RemoteRow row);

  /// `delete from [table] where [match]` (RLS decides what goes).
  Future<void> delete(String table, {required Map<String, Object> match});

  /// `update [table] set [values] where [match]`; returns the updated rows.
  Future<List<RemoteRow>> update(
    String table,
    RemoteRow values, {
    required Map<String, Object> match,
  });

  /// `rpc/<fn>`. Returns the decoded JSON (row object, scalar, list, null).
  Future<Object?> rpc(String fn, [Map<String, dynamic> params = const {}]);

  /// POST to an Edge Function; returns the decoded JSON body.
  Future<Object?> invokeFunction(String name, {Object? body});

  // --- Realtime ---------------------------------------------------------------
  /// New rows of [table] (Supabase Realtime `INSERT`, RLS-filtered), only
  /// those with `[column] = [value]` when both are given. Subscribes on
  /// listen and unsubscribes on cancel. May emit errors (channel failure);
  /// callers treat it as a best-effort trigger.
  Stream<RemoteRow> watchInserts(String table, {String? column, String? value});

  // --- Storage (bucket by path, see [storageBucketFor]) ----------------------
  /// Uploads [file] to [path] (overwrites; content type image/jpeg).
  Future<void> uploadFile(String path, File file);

  /// Uploads JPEG [bytes] to [path] (overwrites; content type image/jpeg).
  Future<void> uploadBytes(String path, List<int> bytes);

  /// Names (full paths) of the objects directly under [prefix].
  Future<List<String>> listFiles(String prefix);
  Future<void> removeFiles(List<String> paths);

  /// Downloads [path] through a signed URL (TTL 1 h) into [target].
  Future<void> downloadToFile(String path, File target);
}
