import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/share_card/data/share_card_exporter.dart';
import 'package:ourney/features/share_card/domain/share_card_content.dart';
import 'package:ourney_core/ourney_core.dart';

import 'share_card_fakes.dart';

StreakSummary _streak({int current = 0, int completed = 0, int dayIndex = 1}) =>
    StreakSummary(
      current: current,
      best: current,
      completed: completed,
      checkedInToday: false,
      atRisk: current > 0,
      progress: 0,
      dayIndex: dayIndex,
    );

ShareCardContent _content(
  Journey j, {
  Membership? membership,
  StreakSummary? streak,
  int dayNumber = 7,
  List<CheckIn> checkIns = const [],
  ShareCardNumber number = ShareCardNumber.streak,
  bool forceHideMetric = false,
  bool hideMetricOnShare = false,
  bool weightNumbersOptIn = false,
}) => ShareCardContent.from(
  journey: j,
  membership: membership,
  streak: streak ?? _streak(current: 6, completed: 6),
  dayNumber: dayNumber,
  checkIns: checkIns,
  number: number,
  forceHideMetric: forceHideMetric,
  hideMetricOnShare: hideMetricOnShare,
  weightNumbersOptIn: weightNumbersOptIn,
);

void main() {
  test(
    'logged km is used without a custom metric, latest day distance wins',
    () {
      final j = testJourney(templateId: TemplateId.workout30);
      CheckIn run(int day, double? km, [int hour = 2]) => CheckIn(
        id: 'run-$day-$hour',
        journeyId: j.id,
        userId: 'u1',
        localDate: LocalDate(2026, 10, day),
        capturedAt: DateTime.utc(2026, 10, day, hour),
        photoPath: '',
        thumbPath: '',
        extras: CheckInExtras(km: km),
      );
      final checkIns = [
        run(15, 3.0),
        run(16, null),
        run(14, 4.2),
        run(15, 2.4, 12),
      ];
      final c = _content(j, checkIns: checkIns);
      expect(c.metricValue, closeTo(5.4, 0.00001));
      expect(
        _content(j, checkIns: checkIns.reversed.toList()).metricValue,
        closeTo(5.4, 0.00001),
      );
      expect(c.metricUnit, 'km');
      expect(
        _content(j, checkIns: checkIns, forceHideMetric: true).metricValue,
        isNull,
      );
      final weight = testJourney(
        metricName: 'Weight',
        metricUnit: 'kg',
        hideMetricDefault: true,
      );
      final hidden = _content(weight, checkIns: checkIns);
      expect(hidden.metricValue, isNull);
      expect(hidden.metricUnit, isNull);
      final custom = testJourney(metricName: 'Weight', metricUnit: 'kg');
      expect(_content(custom, checkIns: checkIns).metricValue, isNull);
    },
  );

  group('ShareCardFormat (FR-E1)', () {
    test('story is 1080x1920 at x3 with the IG safe zones', () {
      const f = ShareCardFormat.story;
      expect((f.pixelWidth, f.pixelHeight), (1080, 1920));
      expect(f.pixelRatio, 3);
      expect(f.logicalSize, const Size(360, 640));
      expect(f.contentPadding.top * 3, greaterThanOrEqualTo(250));
      expect(f.contentPadding.bottom * 3, greaterThanOrEqualTo(340));
    });

    test('feed is 1080x1350 at x3', () {
      const f = ShareCardFormat.feed;
      expect((f.pixelWidth, f.pixelHeight), (1080, 1350));
      expect(f.logicalSize, const Size(360, 450));
      expect(f.logicalSize * f.pixelRatio, const Size(1080, 1350));
    });

    test('file names only keep safe characters', () {
      expect(
        shareCardBaseName('a/../b c', ShareCardFormat.feed),
        'ourney-abc-feed',
      );
      expect(
        shareCardBaseName('', ShareCardFormat.story),
        'ourney-journey-story',
      );
    });
  });

  group('ShareCardContent', () {
    test('live streak -> streak number', () {
      final c = _content(testJourney());
      expect(c.headline, ShareCardHeadline.streak);
      expect(c.number, 6);
      expect(c.title, 'Tập mỗi ngày');
      expect(c.emoji, '💪');
    });

    test(
      'progress-only cards count active days and skip streak milestones',
      () {
        final j = testJourney().copyWith(dna: {'cadence': 'progress'});
        final card = _content(j, streak: _streak(current: 7, completed: 9));
        expect(card.headline, ShareCardHeadline.checkedIn);
        expect(card.number, 9);
        expect(card.milestone, isNull);
        final complete = _content(
          j,
          streak: _streak(current: 7, completed: 14),
        );
        expect(complete.headline, ShareCardHeadline.finished);
        expect(complete.milestone, Milestone.completed);
        expect(complete.number, 14);
        final wrapped = _content(j, number: ShareCardNumber.day, dayNumber: 12);
        expect(wrapped.headline, ShareCardHeadline.day);
        expect(wrapped.number, 12);
      },
    );

    test('no live streak -> checked-in days', () {
      final c = _content(testJourney(), streak: _streak(completed: 4));
      expect(c.headline, ShareCardHeadline.checkedIn);
      expect(c.number, 4);
    });

    test('completed journey wins (milestone)', () {
      final c = _content(
        testJourney(durationDays: 7),
        streak: _streak(current: 7, completed: 7),
      );
      expect(c.headline, ShareCardHeadline.finished);
      expect(c.number, 7);
      expect(c.totalDays, 7);
      expect(c.milestone, Milestone.completed);
    });

    test('7-day milestone on the exact day', () {
      final c = _content(testJourney(), streak: _streak(current: 7));
      expect(c.milestone, Milestone.sevenDays);
    });

    test('day N mode', () {
      final c = _content(testJourney(), number: ShareCardNumber.day);
      expect(c.headline, ShareCardHeadline.day);
      expect(c.number, 7);
    });
  });

  group('privacy (FR-B7)', () {
    test('weight loss: no metric value and photo blurred', () {
      final j = weightLossJourney();
      final c = _content(
        j,
        membership: testMembership(j),
        checkIns: [
          testCheckIn(j.id, const LocalDate(2026, 10, 15), metricValue: 71.5),
        ],
      );
      expect(c.metricHidden, isTrue);
      expect(c.metricValue, isNull);
      expect(c.metricUnit, isNull);
      expect(c.blurPhoto, isTrue);
    });

    test('weight loss template hides kg even without hideMetricDefault', () {
      final j = testJourney(
        templateId: TemplateId.weightLoss,
        metricName: 'Cân nặng',
        metricUnit: 'kg',
      );
      expect(metricHiddenFor(j, testMembership(j)), isTrue);
    });

    test('weight opt-in lifts only the template default for card data', () {
      final j = testJourney(
        templateId: TemplateId.weightLoss,
        metricName: 'Weight',
        metricUnit: 'kg',
      );
      final checkIns = [
        testCheckIn(j.id, const LocalDate(2026, 10, 15), metricValue: 71.5),
      ];
      final shown = _content(
        j,
        membership: testMembership(j),
        checkIns: checkIns,
        weightNumbersOptIn: true,
      );
      expect((shown.metricHidden, shown.metricValue, shown.metricUnit), (
        false,
        71.5,
        'kg',
      ));

      final guarded = [
        _content(j, membership: testMembership(j), checkIns: checkIns),
        _content(
          weightLossJourney(),
          membership: testMembership(j),
          checkIns: checkIns,
          weightNumbersOptIn: true,
        ),
        _content(
          j,
          membership: testMembership(j, hideMetric: true),
          checkIns: checkIns,
          weightNumbersOptIn: true,
        ),
        _content(
          j,
          membership: testMembership(j),
          checkIns: checkIns,
          hideMetricOnShare: true,
          weightNumbersOptIn: true,
        ),
        _content(
          j,
          membership: testMembership(j),
          checkIns: checkIns,
          forceHideMetric: true,
          weightNumbersOptIn: true,
        ),
      ];
      for (final content in guarded) {
        expect((content.metricHidden, content.metricValue, content.metricUnit), (
          true,
          null,
          null,
        ));
      }
      expect(
        shareMetricHidden(
          j,
          testMembership(j),
          forceHideMetric: false,
          hideWeight: false,
        ),
        isTrue,
      );
    });

    test('other metric journeys show the latest value unless hidden', () {
      final j = testJourney(metricName: 'Phút', metricUnit: 'phút');
      final checkIns = [
        testCheckIn(j.id, const LocalDate(2026, 10, 14), metricValue: 20),
        testCheckIn(j.id, const LocalDate(2026, 10, 15), metricValue: 25),
      ];
      final shown = _content(
        j,
        membership: testMembership(j),
        checkIns: checkIns,
      );
      expect(shown.metricValue, 25);
      expect(shown.metricUnit, 'phút');
      expect(shown.metricHidden, isFalse);

      final hidden = _content(
        j,
        membership: testMembership(j, hideMetric: true),
        checkIns: checkIns,
      );
      expect(hidden.metricValue, isNull);
      expect(hidden.metricHidden, isTrue);
    });

    test('forceHideMetric (Wrapped hide-kg handoff) only adds privacy', () {
      final j = testJourney(metricName: 'Phút', metricUnit: 'phút');
      final checkIns = [
        testCheckIn(j.id, const LocalDate(2026, 10, 14), metricValue: 20),
      ];
      final forced = _content(
        j,
        membership: testMembership(j),
        checkIns: checkIns,
        forceHideMetric: true,
      );
      expect(forced.metricHidden, isTrue);
      expect(forced.metricValue, isNull);
      // `false` never reveals what the journey itself hides.
      final wl = testJourney(
        templateId: TemplateId.weightLoss,
        metricName: 'Cân nặng',
        metricUnit: 'kg',
      );
      expect(_content(wl, membership: testMembership(wl)).metricHidden, isTrue);
    });

    test('membership blurMedia blurs any journey', () {
      final j = testJourney();
      expect(_content(j, membership: testMembership(j)).blurPhoto, isFalse);
      expect(
        _content(j, membership: testMembership(j, blurMedia: true)).blurPhoto,
        isTrue,
      );
    });
  });

  group('public link eligibility (FR-E3)', () {
    test('solo owner with a backend, finished journey (S9)', () {
      final j = testJourney(status: JourneyStatus.ended);
      expect(
        canHavePublicLink(
          journey: j,
          membership: testMembership(j),
          currentUserId: 'u1',
          hasBackend: true,
        ),
        isTrue,
      );
    });

    test('S9: running journeys only while a link is still on (C-B7)', () {
      bool can(Journey j) => canHavePublicLink(
        journey: j,
        membership: testMembership(j),
        currentUserId: 'u1',
        hasBackend: true,
      );
      expect(can(testJourney()), isFalse);
      expect(
        can(
          testJourney(
            visibility: JourneyVisibility.link,
            publicToken: testToken,
          ),
        ),
        isTrue,
        reason: 'the owner can still revoke an old link',
      );
      expect(can(testJourney(status: JourneyStatus.ended)), isTrue);
      expect(can(testJourney(status: JourneyStatus.archived)), isTrue);
    });

    test('never for group journeys, local-only or non-owners', () {
      final group = testJourney(kind: JourneyKind.group);
      expect(
        canHavePublicLink(
          journey: group,
          membership: testMembership(group),
          currentUserId: 'u1',
          hasBackend: true,
        ),
        isFalse,
      );
      final solo = testJourney();
      expect(
        canHavePublicLink(
          journey: solo,
          membership: testMembership(solo),
          currentUserId: null,
          hasBackend: false,
        ),
        isFalse,
      );
      expect(
        canHavePublicLink(
          journey: solo,
          membership: testMembership(solo, userId: 'u2'),
          currentUserId: 'u2',
          hasBackend: true,
        ),
        isFalse,
      );
    });

    test('active token only for a valid solo link token', () {
      expect(
        activePublicToken(
          testJourney(
            visibility: JourneyVisibility.link,
            publicToken: testToken,
          ),
        ),
        testToken,
      );
      expect(activePublicToken(testJourney()), isNull);
      expect(
        activePublicToken(
          testJourney(visibility: JourneyVisibility.link, publicToken: 'BAD'),
        ),
        isNull,
      );
    });
  });

  test('photo candidates: newest day first, one per day', () {
    final a = testCheckIn('j1', const LocalDate(2026, 10, 12));
    final b = testCheckIn('j1', const LocalDate(2026, 10, 15));
    final c = testCheckIn('j1', const LocalDate(2026, 10, 13));
    expect(photoCandidates([a, b, c]).map((x) => x.localDate.day), [
      15,
      13,
      12,
    ]);
  });
}
