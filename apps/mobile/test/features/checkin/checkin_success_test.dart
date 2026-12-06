import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/data/data_providers.dart' show pendingGroupPhotoProvider;
import 'package:ourney/features/checkin/checkin_controller.dart'
    show myCheckInsProvider;
import 'package:ourney/features/checkin/checkin_progress.dart';
import 'package:ourney/features/checkin/checkin_success.dart';
import 'package:ourney/ui/ui.dart' show UiPolaroid, UiStamp;
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../groups/groups_fakes.dart' show FakeGroupRepository, memberToday;
import '../sharing/sharing_fakes.dart' show FakeSharingRepository, person;
import 'fakes.dart';

void main() {
  // One template per skin.
  final byTemplate = <PersonaSkinId, TemplateId>{};
  for (final t in TemplateId.values) {
    byTemplate.putIfAbsent(personaSkinForTemplate(t), () => t);
  }

  for (final entry in byTemplate.entries) {
    for (final brightness in Brightness.values) {
      for (final milestone in <Milestone?>[null, Milestone.sevenDays]) {
        testWidgets('${entry.key.name} ${brightness.name} '
            '${milestone?.name ?? 'plain'}: done fits 320dp at 1.35x', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(320, 640);
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = 1.35;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final journey = testJourney(templateId: entry.value);
          final day = journey.startDate.addDays(6);
          await tester.pumpWidget(
            ProviderScope(
              child: testApp(
                CheckinSuccessView(
                  outcome: CheckInOutcome(
                    checkIn: testCheckIn(day),
                    streakBefore: 6,
                    streakAfter: 7,
                    milestone: milestone,
                  ),
                  journey: journey,
                  haptics: false,
                  onDone: () {},
                  onShare: () {},
                ),
                brightness: brightness,
              ),
            ),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('checkin-success-screen')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('checkin-streak')), findsOneWidget);
          expect(find.byKey(const ValueKey('checkin-done')), findsOneWidget);
          expect(
            find.byKey(const ValueKey('checkin-milestone')),
            milestone == null ? findsNothing : findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('checkin-share')),
            milestone == null ? findsNothing : findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pump(CheckinSuccessView.autoCloseDelay);
        });
      }
    }
  }

  for (final locale in const [Locale('en'), Locale('vi')]) {
    for (final scale in const [1.0, 1.35]) {
      testWidgets('memory done with a real 300x400 photo: rotated polaroid, '
          'title, stamp never overlap (320dp ${locale.languageCode} x$scale)', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final dir = Directory.systemTemp.createTempSync('ourney_ci');
        addTearDown(() {
          try {
            dir.deleteSync(recursive: true);
          } on FileSystemException {
            // Windows may still hold the decoded file; the OS temp cleans up.
          }
        });
        final file = File('${dir.path}/photo.png');
        await tester.runAsync(() async {
          final rec = ui.PictureRecorder();
          ui.Canvas(rec).drawRect(
            const Rect.fromLTWH(0, 0, 300, 400),
            ui.Paint()..color = const Color(0xFF336699),
          );
          final img = await rec.endRecording().toImage(300, 400);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          file.writeAsBytesSync(bytes!.buffer.asUint8List());
        });
        final journey = testJourney(templateId: TemplateId.travel);
        final day = journey.startDate.addDays(11);
        final base = testCheckIn(day);
        final checkIn = CheckIn(
          id: base.id,
          journeyId: base.journeyId,
          userId: base.userId,
          localDate: base.localDate,
          capturedAt: base.capturedAt,
          photoPath: base.photoPath,
          thumbPath: base.thumbPath,
          localPhotoFile: file.path,
          uploaded: false,
        );
        await tester.pumpWidget(
          ProviderScope(
            child: testApp(
              CheckinSuccessView(
                outcome: CheckInOutcome(
                  checkIn: checkIn,
                  streakBefore: 1,
                  streakAfter: 2,
                  photoOfDay: 2,
                ),
                journey: journey,
                haptics: false,
                onDone: () {},
                onShare: () {},
              ),
              locale: locale,
            ),
          ),
        );
        // The photo decodes on a real isolate: let it finish, then pump.
        for (var n = 0; n < 40; n++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (tester.widget<RawImage>(find.byType(RawImage).first).image !=
              null) {
            break;
          }
        }
        final raw = tester.widget<RawImage>(find.byType(RawImage).first);
        expect(raw.image, isNotNull);

        Rect rotated(Finder f) {
          final box = tester.renderObject<RenderBox>(f);
          return MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
        }

        final polaroid = rotated(find.byType(UiPolaroid));
        final stamp = rotated(
          find
              .descendant(
                of: find.byType(UiStamp),
                matching: find.byType(Container),
              )
              .first,
        );
        final title = rotated(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'Day 12 photo saved' ||
                    w.data == 'Đã lưu ảnh ngày 12'),
          ),
        );
        final streak = rotated(find.byKey(const ValueKey('checkin-streak')));
        expect(polaroid.bottom, lessThanOrEqualTo(stamp.top));
        expect(stamp.bottom, lessThanOrEqualTo(title.top));
        expect(title.bottom, lessThanOrEqualTo(streak.top));
        expect(stamp.left, greaterThanOrEqualTo(0));
        expect(stamp.right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
        await tester.pump(CheckinSuccessView.autoCloseDelay);
      });
    }
  }

  testWidgets('pending group receipt stays available for accessible review', (
    tester,
  ) async {
    final j = testJourney(kind: JourneyKind.group, title: 'Walkers');
    final photo = testCheckIn(j.startDate, journeyId: j.id);
    var closed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testBackendConfig),
          currentUserIdProvider.overrideWithValue(photo.userId),
          pendingGroupPhotoProvider(photo.id)
              .overrideWith((_) => Stream.value(true)),
          myCheckInsProvider(j.id).overrideWith((_) => Stream.value([photo])),
        ],
        child: testApp(
          CheckinSuccessView(
            outcome: CheckInOutcome(
              checkIn: photo,
              streakBefore: 0,
              streakAfter: 1,
            ),
            journey: j,
            haptics: false,
            onDone: () => closed = true,
            onShare: () {},
          ),
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(CheckinSuccessView.autoCloseDelay);
    expect(closed, isFalse);
    final action = find.bySemanticsLabel('Cancel sending');
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Walkers'), findsOneWidget);
    expect(find.bySemanticsLabel('Keep a private draft'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
  });

  testWidgets('UX-03: completion copy reflects actual journey audience', (
    tester,
  ) async {
    Future<void> pumpAudience(
      Journey j, {
      int? activeMemberCount,
      bool? hasSharedViewers,
      int streakAfter = 3,
      Locale locale = const Locale('vi'),
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appConfigProvider.overrideWithValue(testBackendConfig),
            sharingRepositoryProvider.overrideWithValue(
              FakeSharingRepository(
                viewers: hasSharedViewers == true ? [person('friend')] : [],
              ),
            ),
            groupRepositoryProvider.overrideWithValue(
              FakeGroupRepository(
                today: {
                  j.id: [
                    for (var i = 0; i < (activeMemberCount ?? 0); i++)
                      memberToday('u$i', 'Member $i'),
                  ],
                },
              ),
            ),
          ],
          child: testApp(
            CheckinSuccessView(
              outcome: CheckInOutcome(
                checkIn: testCheckIn(
                  j.startDate,
                  journeyId: j.id,
                  uploaded: true,
                ),
                streakBefore: streakAfter - 1,
                streakAfter: streakAfter,
              ),
              journey: j,
              haptics: false,
              onDone: () {},
              onShare: () {},
            ),
            locale: locale,
          ),
        ),
      );
      await tester.pump();
    }

    await pumpAudience(testJourney());
    expect(find.text('Chỉ mình bạn xem được ảnh này.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(testJourney(), locale: const Locale('en'));
    expect(find.text('Only you can see this one.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // Solo journey shared with friends (UX-03).
    await pumpAudience(testJourney(), hasSharedViewers: true);
    expect(find.text('Đã hiển thị trên hành trình chia sẻ.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // 1-member couple before partner joins (UX-03): never mentions squad/nhóm.
    final coupleJourney = testJourney(
      kind: JourneyKind.group,
      maxMembers: 2,
      visibility: JourneyVisibility.group,
    );
    await pumpAudience(coupleJourney, activeMemberCount: 1);
    expect(
      find.text(
        'Đã lưu nửa ảnh của bạn. Người ấy tham gia sau có thể xem ảnh này.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('nhóm'), findsNothing);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(
      coupleJourney,
      activeMemberCount: 1,
      locale: const Locale('en'),
    );
    expect(
      find.text(
        'Your half of the photo is saved. Your partner can see it once they join.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('squad'), findsNothing);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // Couple in unknown (0 members loaded) or shared state still uses couple copy.
    await pumpAudience(coupleJourney, activeMemberCount: 0);
    expect(find.text('Đã gửi nửa ảnh của bạn rồi.'), findsOneWidget);
    expect(find.textContaining('nhóm'), findsNothing);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(
      coupleJourney,
      activeMemberCount: 2,
      hasSharedViewers: true,
      locale: const Locale('en'),
    );
    expect(find.text('Your half of the photo was sent.'), findsOneWidget);
    expect(find.textContaining('squad'), findsNothing);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // 1-member squad before friends join (UX-03).
    await pumpAudience(
      testJourney(
        kind: JourneyKind.group,
        maxMembers: 5,
        visibility: JourneyVisibility.group,
      ),
      activeMemberCount: 1,
    );
    expect(
      find.text('Đã gửi ảnh lên nhóm. Người tham gia sau có thể xem ảnh này.'),
      findsOneWidget,
    );
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // Multi-member squad using Couple visual layout override (UX-03).
    final squadWithCoupleLayout = Journey(
      id: 'j-squad',
      ownerId: 'u1',
      kind: JourneyKind.group,
      templateId: TemplateId.englishDaily,
      title: 'Squad',
      emoji: '📚',
      startDate: const LocalDate(2026, 10, 10),
      durationDays: 30,
      timezone: 'Asia/Ho_Chi_Minh',
      visibility: JourneyVisibility.group,
      status: JourneyStatus.active,
      maxMembers: 5,
      layout: PersonaSkinId.coupleRituals,
    );
    await pumpAudience(squadWithCoupleLayout, activeMemberCount: 3);
    expect(find.text('Đã gửi ảnh lên nhóm rồi.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(
      testJourney(kind: JourneyKind.group, visibility: JourneyVisibility.group),
    );
    expect(find.text('Đã gửi ảnh lên nhóm rồi.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(
      testJourney(
        kind: JourneyKind.group,
        maxMembers: 2,
        visibility: JourneyVisibility.group,
      ),
      activeMemberCount: 2,
    );
    expect(find.text('Đã gửi nửa ảnh của bạn rồi.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    await pumpAudience(testJourney(visibility: JourneyVisibility.link));
    expect(find.text('Đã hiển thị trên hành trình chia sẻ.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // UX-44: English singular 1 DAY STRAIGHT on Day 1 flexer check-in.
    await pumpAudience(
      testJourney(templateId: TemplateId.workout30),
      streakAfter: 1,
      locale: const Locale('en'),
    );
    expect(find.text('DAY 1. 1 DAY STRAIGHT.'), findsOneWidget);
    await tester.pump(CheckinSuccessView.autoCloseDelay);

    // F-41: Vietnamese fallback celebration calendar shows distinct T2..T7, CN headers.
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: testApp(
          CheckinSuccessView(
            outcome: CheckInOutcome(
              checkIn: testCheckIn(const LocalDate(2026, 10, 10)),
              streakBefore: 2,
              streakAfter: 3,
            ),
            haptics: false,
            onDone: () {},
            onShare: () {},
          ),
          locale: const Locale('vi'),
        ),
      ),
    );
    await tester.pump();
    for (final day in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']) {
      expect(find.text(day), findsOneWidget);
    }
    await tester.pump(CheckinSuccessView.autoCloseDelay);
  });
}
