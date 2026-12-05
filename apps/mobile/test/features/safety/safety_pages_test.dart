import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/config.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/profile/profile_providers.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/features/safety/safety_paths.dart';
import 'package:ourney/ui/components/ourney_icons.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../profile/fakes.dart' show FakeProfileRepository;
import 'safety_fakes.dart';

class _SlowTermsAuthRepository extends FakeAuthRepository {
  _SlowTermsAuthRepository({super.userId});

  final Completer<void> blocker = Completer<void>();

  @override
  Future<void> recordTermsAccepted(int version) async {
    recordedTerms.add(version);
    await blocker.future;
    termsVersion = version;
  }
}

void main() {
  group('hub (FR-F3)', () {
    testWidgets('reachable before onboarding; links to the three pages', (
      tester,
    ) async {
      final c = await pumpOurneyApp(tester, onboarded: false);
      await goTo(tester, c, AppRoutes.safety);
      expect(locationOf(c), AppRoutes.safety);
      expect(byKey('safety-hub'), findsOneWidget);
      // Local-only: no one to block.
      expect(byKey('safety-hub-blocked'), findsNothing);

      await tester.tap(byKey('safety-hub-eula'));
      await tester.pumpAndSettle();
      expect(byKey('safety-eula'), findsOneWidget);
      expect(find.text('2. Không dung thứ nội dung phản cảm'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate((w) => w is OurneyIcon && w.name == 'back'),
      );
      await tester.pumpAndSettle();

      await tester.tap(byKey('safety-hub-privacy'));
      await tester.pumpAndSettle();
      expect(byKey('safety-privacy'), findsOneWidget);
      expect(find.textContaining('Không bán dữ liệu'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate((w) => w is OurneyIcon && w.name == 'back'),
      );
      await tester.pumpAndSettle();

      await tester.tap(byKey('safety-hub-contact'));
      await tester.pumpAndSettle();
      expect(byKey('safety-contact'), findsOneWidget);
      expect(find.text(AppConfig.defaultSupportEmail), findsOneWidget);
    });

    testWidgets('signed in: blocked people entry', (tester) async {
      final c = await pumpSignedInApp(tester);
      await goTo(tester, c, AppRoutes.safety);
      await tester.tap(byKey('safety-hub-blocked'));
      await tester.pumpAndSettle();
      expect(byKey('safety-blocked'), findsOneWidget);
    });

    testWidgets('legal pages in English, deep-linked, at 2x text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final c = await pumpOurneyApp(tester, locale: const Locale('en'));
      await goTo(tester, c, SafetyPaths.eula);
      expect(
        find.text('2. Zero tolerance for objectionable content'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Profile > Settings > Delete account'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await goTo(tester, c, SafetyPaths.privacy);
      expect(find.text('What we store'), findsOneWidget);
      expect(
        find.textContaining('Your email or phone number'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Profile > Settings > Delete account'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Profile > Settings > Contact'),
        findsOneWidget,
      );
      // Back from a deep link goes to the hub.
      await tester.tap(
        find.byWidgetPredicate((w) => w is OurneyIcon && w.name == 'back'),
      );
      await tester.pumpAndSettle();
      expect(locationOf(c), AppRoutes.safety);
      expect(tester.takeException(), isNull);
    });
  });

  group('contact', () {
    for (final (language, address, subject, paragraphs) in [
      (
        'vi',
        AppConfig.defaultSupportEmail,
        'Ourney - hỗ trợ',
        [
          'Nếu bạn gặp sự cố, hãy trả lời những câu phù hợp hoặc viết lời nhắn riêng.',
          'Lúc đó bạn đang làm gì?',
          'Điều gì đã xảy ra?',
          'Bạn dùng điện thoại nào (iPhone hay Android) và phiên bản Ourney nào '
              '(xem ở Hồ sơ > Cài đặt)?',
          'Bạn có thể đính kèm ảnh chụp màn hình nếu muốn. '
              'Hãy che thông tin riêng tư trong ảnh trước khi gửi.',
        ],
      ),
      (
        'en',
        'help@example.com',
        'Ourney - support',
        [
          'Reporting a problem? Use any of these prompts or write your own message.',
          'What were you doing?',
          'What happened?',
          'Which phone (iPhone or Android) and Ourney version '
              '(Profile > Settings) were you using?',
          'If a screenshot would help, you can attach one. Hide any private details first.',
        ],
      ),
    ]) {
      testWidgets('opens an editable support draft in $language', (
        tester,
      ) async {
        final launched = <Uri>[];
        final c = await pumpOurneyApp(
          tester,
          locale: Locale(language),
          config: AppConfig(
            supabaseUrl: '',
            supabaseAnonKey: '',
            supportEmail: address,
          ),
          overrides: [
            safetyUrlLauncherProvider.overrideWithValue((uri) async {
              launched.add(uri);
              return true;
            }),
          ],
        );
        await goTo(tester, c, SafetyPaths.contact);
        expect(find.text(address), findsOneWidget);
        await tester.tap(byKey('safety-contact-send'));
        await tester.pumpAndSettle();

        final uri = launched.single;
        expect(uri.scheme, 'mailto');
        expect(uri.path, address);
        expect(uri.query, isNot(contains('+')));
        expect(uri.queryParametersAll, {
          'subject': [subject],
          'body': [paragraphs.join('\r\n\r\n')],
        });
      });
    }

    testWidgets('explains when the mail launcher throws', (tester) async {
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          safetyUrlLauncherProvider.overrideWithValue(
            (_) async => throw PlatformException(code: 'unavailable'),
          ),
        ],
      );
      await goTo(tester, c, SafetyPaths.contact);
      await tester.tap(byKey('safety-contact-send'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Không mở được ứng dụng email'),
        findsOneWidget,
      );
    });

    testWidgets('can copy just the address when no mail app opens', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          safetyUrlLauncherProvider.overrideWithValue((_) async => false),
        ],
      );
      await goTo(tester, c, SafetyPaths.contact);
      await tester.tap(byKey('safety-contact-send'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Không mở được ứng dụng email'),
        findsOneWidget,
      );
      expect(copied, isNull);
      await tester.tap(byKey('safety-contact-copy'));
      await tester.pumpAndSettle();
      expect(copied, AppConfig.defaultSupportEmail);
      expect(find.text('Đã sao chép địa chỉ email.'), findsOneWidget);
    });
  });

  group('terms consent & TermsUpdateSheet (§4.4 / §4.5)', () {
    testWidgets(
      'accept() stores the per-account version and calls recordTermsAccepted '
      'without blocking on a slow network call (M3)',
      (tester) async {
        final auth = _SlowTermsAuthRepository(userId: 'u1');
        final c = await pumpSignedInApp(
          tester,
          eulaAccepted: false,
          auth: auth,
        );
        expect(c.read(eulaAcceptedProvider), isFalse);

        await c.read(eulaAcceptedProvider.notifier).accept();

        expect(c.read(eulaAcceptedProvider), isTrue);
        expect(
          c
              .read(sharedPreferencesProvider)
              .getInt(SafetyPrefs.termsVersionFor('u1')),
          kTermsVersion,
        );
        expect(auth.recordedTerms, [kTermsVersion]);
        // Rebuilding eulaAcceptedProvider while the RPC is still in flight must
        // not spawn a second concurrent accept_terms RPC (M2).
        c.invalidate(myProfileProvider);
        c.read(eulaAcceptedProvider);
        expect(auth.recordedTerms, [kTermsVersion]);
        auth.blocker.complete();
      },
    );

    testWidgets(
      'H2: cold start with a cached local Profile(termsVersion: 1) and null '
      'auth.acceptedTermsVersion shows TermsUpdateSheet when kTermsVersion '
      'bumps to 2',
      (tester) async {
        // Simulate cold start: auth.acceptedTermsVersion is null (volatile RAM
        // before any remote profile select), while Drift has the cached
        // ProfileRow with termsVersion = 1.
        final auth = FakeAuthRepository(userId: 'u1', termsVersion: null);
        final profiles = FakeProfileRepository(
          const Profile(
            id: 'u1',
            username: 'alice',
            displayName: 'Alice',
            termsVersion: 1,
          ),
        );
        await pumpSignedInApp(
          tester,
          eulaAccepted: false,
          auth: auth,
          overrides: [
            profileRepositoryProvider.overrideWithValue(profiles),
            termsVersionProvider.overrideWithValue(2),
          ],
        );
        expect(byKey('safety-terms-update-sheet'), findsOneWidget);
        expect(find.text('Điều khoản vừa cập nhật'), findsOneWidget);
      },
    );

    testWidgets('an account that already accepted is remembered locally', (
      tester,
    ) async {
      final c = await pumpSignedInApp(
        tester,
        eulaAccepted: false,
        auth: FakeAuthRepository(userId: 'u1', termsVersion: kTermsVersion),
      );
      expect(c.read(eulaAcceptedProvider), isTrue);
      expect(c.read(needsTermsUpdateProvider), isFalse);
      expect(
        c
            .read(sharedPreferencesProvider)
            .getInt(SafetyPrefs.termsVersionFor('u1')),
        kTermsVersion,
      );
    });

    testWidgets(
      'an older accepted version or legacy boolean is asked again and never '
      'forges server consent (H1)',
      (tester) async {
        final auth = FakeAuthRepository(userId: 'u1', termsVersion: 1);
        final prefs = await testPrefs({
          OnboardingComplete.prefsKey: true,
          SafetyPrefs.eulaAccepted: true,
          SafetyPrefs.termsVersionFor('u1'): 1,
        });
        final c = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(testBackendConfig),
            sharedPreferencesProvider.overrideWithValue(prefs),
            supabaseClientProvider.overrideWithValue(null),
            authRepositoryProvider.overrideWithValue(auth),
            termsVersionProvider.overrideWithValue(2),
          ],
        );
        addTearDown(c.dispose);

        expect(c.read(eulaAcceptedProvider), isFalse);
        expect(c.read(needsTermsUpdateProvider), isTrue);
        expect(auth.recordedTerms, isEmpty);
      },
    );

    testWidgets(
      'AppShell shows dismissible TermsUpdateSheet when 0 < server '
      'terms_version < kTermsVersion (§4.5)',
      (tester) async {
        final auth = FakeAuthRepository(userId: 'u1', termsVersion: 1);
        final c = await pumpSignedInApp(
          tester,
          eulaAccepted: false,
          auth: auth,
          overrides: [termsVersionProvider.overrideWithValue(2)],
        );
        expect(byKey('safety-terms-update-sheet'), findsOneWidget);
        expect(find.text('Điều khoản vừa cập nhật'), findsOneWidget);

        // Dismissible via "Để sau" without blocking the app.
        await tester.tap(byKey('safety-terms-update-later'));
        await tester.pumpAndSettle();
        expect(byKey('safety-terms-update-sheet'), findsNothing);
        expect(auth.recordedTerms, isEmpty);
        expect(locationOf(c), AppRoutes.capture);
      },
    );

    testWidgets(
      'TermsUpdateSheet Agree and continue records the bumped terms version '
      '(§4.5)',
      (tester) async {
        final auth = FakeAuthRepository(userId: 'u1', termsVersion: 1);
        final c = await pumpSignedInApp(
          tester,
          eulaAccepted: false,
          auth: auth,
          overrides: [termsVersionProvider.overrideWithValue(2)],
        );
        expect(byKey('safety-terms-update-sheet'), findsOneWidget);

        await tester.tap(byKey('safety-terms-update-accept'));
        await tester.pumpAndSettle();

        expect(byKey('safety-terms-update-sheet'), findsNothing);
        expect(c.read(eulaAcceptedProvider), isTrue);
        expect(c.read(needsTermsUpdateProvider), isFalse);
        expect(auth.recordedTerms, [2]);
        expect(
          c
              .read(sharedPreferencesProvider)
              .getInt(SafetyPrefs.termsVersionFor('u1')),
          2,
        );
      },
    );

    test('provider reads and resets the stored flag', () async {
      final prefs = await testPrefs({SafetyPrefs.eulaAccepted: true});
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      expect(c.read(eulaAcceptedProvider), isTrue);
      await c.read(eulaAcceptedProvider.notifier).reset();
      expect(c.read(eulaAcceptedProvider), isFalse);
      expect(prefs.getBool(SafetyPrefs.eulaAccepted), isNull);
    });
  });
}
