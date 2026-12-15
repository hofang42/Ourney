// Riverpod wiring of the data layer (B1). Features never import this file
// except for [mediaFileProvider]; they use the repository providers declared
// in lib/app/providers.dart, which createDataOverrides() points here.
import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Provider, StreamProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../features/checkin/checkin_drafts.dart';
import '../features/import/data/import_job_store.dart';
import '../features/profile/profile_providers.dart'
    show accountInsightsRepositoryProvider;
import '../features/update/data/update_providers.dart';
import 'data_context.dart' show checkinDraftDirName;
import 'data_layer.dart';
import 'db/app_database.dart';
import 'dead_uploads.dart';
import 'pending_group_uploads.dart';
import 'remote/remote_api.dart';
import 'remote/supabase_remote_api.dart';
import 'repositories/account_insights_repository.dart';

part 'data_providers.g.dart';

/// Platform resources the data layer runs on (opened in createDataOverrides,
/// in-memory in tests).
class DataEnvironment {
  const DataEnvironment({
    required this.db,
    required this.mediaRoot,
    this.remote,
    this.connectivity,
    this.listenLifecycle = true,
    this.autoSync = true,
  });

  final AppDatabase db;

  /// Media cache root (laid out like the `media` bucket).
  final Directory mediaRoot;

  /// Test seam: replaces the Supabase transport (forces Supabase mode).
  final RemoteApi? remote;

  /// Connectivity changes (connectivity_plus); null disables that trigger.
  final Stream<List<ConnectivityResult>> Function()? connectivity;
  final bool listenLifecycle;
  final bool autoSync;
}

/// Shared-preferences key of the local-only guest user id.
const String guestUserIdKey = 'data.guestUserId';

/// The stable guest id (created and persisted on first use).
String guestUserIdFrom(SharedPreferencesWithCache prefs) {
  final existing = prefs.getString(guestUserIdKey);
  if (existing != null && existing.isNotEmpty) return existing;
  final id = const Uuid().v4();
  // The cache updates synchronously; the platform write completes later.
  unawaited(prefs.setString(guestUserIdKey, id));
  return id;
}

@Riverpod(keepAlive: true)
DataEnvironment dataEnvironment(Ref ref) => throw UnimplementedError(
  'dataEnvironmentProvider is overridden by createDataOverrides().',
);

/// Builds the repositories for the configured mode: Supabase when a client
/// exists (or a test [DataEnvironment.remote]), local-only otherwise.
@Riverpod(keepAlive: true)
DataLayer dataLayer(Ref ref) {
  final env = ref.watch(dataEnvironmentProvider);
  final client = ref.watch(supabaseClientProvider);
  final remote =
      env.remote ?? (client == null ? null : SupabaseRemoteApi(client));
  final DataLayer layer;
  if (remote == null) {
    layer = DataLayer.localOnly(
      db: env.db,
      mediaRoot: env.mediaRoot,
      guestUserId: guestUserIdFrom(ref.watch(sharedPreferencesProvider)),
    );
  } else {
    layer = DataLayer.supabase(
      db: env.db,
      mediaRoot: env.mediaRoot,
      remote: remote,
      connectivity: env.connectivity?.call(),
      listenLifecycle: env.listenLifecycle,
      autoSync: env.autoSync,
      syncPaused: ref.read(appUpdateWorkPausedProvider),
    );
    ref.listen(appUpdateWorkPausedProvider, (_, forced) {
      layer.setSyncPaused(forced);
      if (!forced && env.autoSync) unawaited(layer.syncNow());
    });
  }
  ref.onDispose(layer.dispose);
  return layer;
}

/// Absolute path of a displayable file for a storage path (check-in photo or
/// thumbnail, avatar): own media straight from disk, other members' media
/// downloaded once through a 1 h signed URL and cached by path.
///
/// ```dart
/// final file = ref.watch(mediaFileProvider(checkIn.thumbPath));
/// file.when(data: (p) => Image.file(File(p)), ...);
/// ```
@riverpod
Future<String> mediaFile(Ref ref, String storagePath) =>
    ref.watch(mediaStoreProvider).localFileFor(storagePath);

/// Dead check-in uploads (Retry / Discard); null in local-only mode or when
/// the data layer is not wired (tests).
final deadUploadsProvider = Provider<DeadUploads?>((ref) {
  try {
    return ref.watch(dataLayerProvider).deadUploads;
  } on Object {
    return null;
  }
});

final pendingGroupUploadsProvider = Provider<PendingGroupUploads?>((_) => null);
final pendingGroupPhotoProvider = StreamProvider.autoDispose
    .family<bool, String>((ref, id) {
      ref.watch(currentUserIdProvider);
      return ref.watch(pendingGroupUploadsProvider)?.watch(id) ??
          Stream.value(false);
    });

/// Check-in uploads of a journey that need an explicit retry.
final deadJourneyUploadsProvider = StreamProvider.autoDispose
    .family<List<DeadUpload>, String>((ref, journeyId) {
      ref.watch(currentUserIdProvider);
      final dead = ref.watch(deadUploadsProvider);
      return dead?.watch(journeyId: journeyId) ?? Stream.value(const []);
    });

/// Full pull notifications, available in Supabase mode when data is wired.
final serverPullsProvider = Provider<Stream<void>?>((ref) {
  try {
    return ref.watch(dataLayerProvider).ctx.sync?.completedPulls;
  } on Object {
    return null;
  }
});

/// The social repository of [layer] chosen by [pick], or the same
/// "not wired" [UnimplementedError] as the placeholder providers when the
/// layer runs local-only (the UI then shows NeedsServerView).
T _socialOf<T>(DataLayer layer, T? Function(DataLayer) pick, String name) =>
    pick(layer) ??
    (throw UnimplementedError(
      '$name is not wired: social features need a server (local-only mode).',
    ));

/// Overrides of the social v1.3 providers (only when a backend is
/// configured; see createDataOverrides).
List<Override> socialOverrides() => [
  friendRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.friends,
      'friendRepositoryProvider',
    ),
  ),
  sharingRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.sharing,
      'sharingRepositoryProvider',
    ),
  ),
  shareConsentRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.shareConsents,
      'shareConsentRepositoryProvider',
    ),
  ),
  chatRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.chat,
      'chatRepositoryProvider',
    ),
  ),
  insightsRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.insights,
      'insightsRepositoryProvider',
    ),
  ),
  featureRequestRepositoryProvider.overrideWith(
    (ref) => _socialOf(
      ref.watch(dataLayerProvider),
      (l) => l.featureRequests,
      'featureRequestRepositoryProvider',
    ),
  ),
];

/// Overrides for the placeholder repository providers of lib/app/providers.dart.
/// [social] also wires the social v1.3 providers (defaults to "a test
/// transport is set"; createDataOverrides passes `config.hasBackend`).
List<Override> dataOverrides(DataEnvironment env, {bool? social}) => [
  dataEnvironmentProvider.overrideWithValue(env),
  pendingGroupUploadsProvider.overrideWith((ref) {
    final layer = ref.watch(dataLayerProvider);
    return layer.isLocalOnly ? null : PendingGroupUploads(layer.ctx);
  }),
  checkinDraftStorageProvider.overrideWith((ref) {
    ref.watch(currentUserIdProvider);
    final layer = ref.watch(dataLayerProvider);
    final me = layer.ctx.userId;
    return me == null
        ? null
        : CheckinDraftStorage(
            Directory('${env.mediaRoot.parent.path}/$checkinDraftDirName'),
            me,
            libraryOwner: layer.isLocalOnly ? 'local' : me,
          );
  }),
  authRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).auth,
  ),
  profileRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).profiles,
  ),
  journeyRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).journeys,
  ),
  legacyWeightPrivacyRepairProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).journeys.repairLegacyHiddenWeight,
  ),
  checkInRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).checkIns,
  ),
  groupRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).groups,
  ),
  safetyRepositoryProvider.overrideWith(
    (ref) => ref.watch(dataLayerProvider).safety,
  ),
  mediaStoreProvider.overrideWith((ref) => ref.watch(dataLayerProvider).media),
  importJobStoreProvider.overrideWith(
    (ref) => DriftImportJobStore(ref.watch(dataEnvironmentProvider).db),
  ),
  accountInsightsRepositoryProvider.overrideWith((ref) {
    final remote = ref.watch(dataLayerProvider).ctx.remote;
    return remote == null ? null : SupabaseAccountInsightsRepository(remote);
  }),
  if (social ?? env.remote != null) ...socialOverrides(),
];
