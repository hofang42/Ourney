import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kDebugMode, TargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/config.dart';
import 'app/data_overrides.dart';
import 'app/providers.dart';
import 'features/checkin/dev_image_share.dart';
import 'features/update/data/update_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Pre-warm the Liquid Glass shaders (no first-frame flash on the dock). Not
  // awaited: the camera must open fast, and the dock falls back to blur until ready.
  unawaited(LiquidGlassWidgets.initialize(enablePerformanceMonitor: false));
  final packageInfo = readUpdatePackageInfo().timeout(
    const Duration(milliseconds: 250),
    onTimeout: () => null,
  );

  final config = AppConfig.fromEnvironment();
  // FR-A5: without SUPABASE_URL/SUPABASE_ANON_KEY run local-only and never
  // touch Supabase.
  if (config.hasBackend) {
    await Supabase.initialize(
      url: config.supabaseUrl,
      publishableKey: config.supabaseAnonKey,
    );
  }

  final prefs = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(),
  );
  final dataOverrides = await createDataOverrides(config);

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        sharedPreferencesProvider.overrideWithValue(prefs),
        packageInfoProvider.overrideWithValue(await packageInfo),
        ...dataOverrides,
      ],
      child:
          kDebugMode &&
              const bool.fromEnvironment('OURNEY_DEV_SHARE') &&
              defaultTargetPlatform == TargetPlatform.android
          ? const DevImageShareHost(child: OurneyApp())
          : const OurneyApp(),
    ),
  );
}
