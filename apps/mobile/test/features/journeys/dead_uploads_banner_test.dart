import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/data/dead_uploads.dart';
import 'package:ourney/features/journeys/ui/dead_uploads_banner.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';

class _FakeDead extends Fake implements DeadUploads {
  final calls = <(DeadUploadAction, String, List<String>)>[];
  @override
  Future<void> apply(
    DeadUploadAction action,
    String journeyId,
    List<DeadUpload> items,
  ) async {
    calls.add((action, journeyId, items.map((i) => i.checkInId).toList()));
  }
}

const dinner = DeadUpload(
  userId: 'me',
  journeyId: 'j',
  queueId: 1,
  checkInId: 'dinner',
  caption: 'Bữa tối',
  localDate: LocalDate(2026, 10, 15),
  reason: OurneyErrorCode.contentPolicy,
  captionPolicy: true,
  thumbnailFile: 'dinner_t.jpg',
);
const mistake = DeadUpload(
  userId: 'me',
  journeyId: 'j',
  queueId: 2,
  checkInId: 'mistake',
  localDate: LocalDate(2026, 10, 16),
  reason: OurneyErrorCode.forbidden,
);
const picnic = DeadUpload(
  userId: 'me',
  journeyId: 'j',
  queueId: 3,
  checkInId: 'picnic',
  localDate: LocalDate(2026, 10, 16),
  reason: OurneyErrorCode.contentPolicy,
  captionPolicy: true,
);
const photos = [dinner, mistake, picnic];

Finder key(String name) => find.byKey(ValueKey(name));

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  late StreamController<List<DeadUpload>> changes;
  late _FakeDead dead;
  setUp(() {
    changes = StreamController<List<DeadUpload>>.broadcast();
    dead = _FakeDead();
    addTearDown(changes.close);
  });

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    String lang = 'en',
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deadUploadsProvider.overrideWithValue(dead),
          deadJourneyUploadsProvider.overrideWith((ref, journeyId) async* {
            yield photos;
            yield* changes.stream;
          }),
        ],
        child: testApp(
          const DeadUploadsBanner(journeyId: 'j'),
          locale: Locale(lang),
          brightness: brightness,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(key('dead-uploads-discard'), findsNothing);
    await tap(tester, key('dead-uploads-review'));
  }

  testWidgets(
    'review starts empty and identifies each photo, date and failure',
    (tester) async {
      await open(tester);
      final label = find.bySemanticsLabel(
        RegExp(r'Photo 1 .*2026\. Caption rejected'),
      );
      expect(label, findsOneWidget);
      expect(find.text('Bữa tối'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Bữa tối')), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(r'Photo 2 .*2026\. No permission to upload'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Photo 3 .*2026\. Caption rejected')),
        findsOneWidget,
      );
      final thumbnail = tester.widget<Image>(
        find.descendant(
          of: key('dead-upload-dinner'),
          matching: find.byType(Image),
        ),
      );
      expect(
        (thumbnail.image as ResizeImage).imageProvider,
        FileImage(File('dinner_t.jpg')),
      );
      expect(
        find.descendant(
          of: key('dead-upload-mistake'),
          matching: find.byType(OurneyIcon),
        ),
        findsOneWidget,
      );
      for (final action in ['retry', 'keep', 'discard']) {
        expect(
          tester.widget<UiButton>(key('dead-uploads-$action')).onPressed,
          isNull,
        );
      }
      await tap(tester, key('dead-upload-mistake'));
      await tap(tester, key('dead-uploads-discard'));
      expect(find.textContaining('1 photo will be deleted'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(dead.calls, isEmpty);
      for (final item in photos) {
        expect(key('dead-upload-${item.checkInId}'), findsOneWidget);
      }
      await tap(tester, key('dead-uploads-discard'));
      await tap(tester, key('dead-uploads-confirm'));
      expect(dead.calls.single.$1, DeadUploadAction.discard);
      expect(dead.calls.single.$2, 'j');
      expect(dead.calls.single.$3, ['mistake']);
    },
  );

  for (final action in [
    DeadUploadAction.retry,
    DeadUploadAction.keepPhotoOnly,
  ]) {
    testWidgets(
      '${action.name} counts and acts on eligible selected photos only',
      (tester) async {
        await open(tester);
        await tap(tester, key('dead-upload-dinner'));
        await tap(tester, key('dead-upload-mistake'));
        expect(find.text('Retry selected (1)'), findsOneWidget);
        expect(find.text('Send without captions (1)'), findsOneWidget);
        expect(find.text('Discard selected (2)'), findsOneWidget);
        await tap(
          tester,
          key(
            action == DeadUploadAction.retry
                ? 'dead-uploads-retry'
                : 'dead-uploads-keep',
          ),
        );
        expect(dead.calls.single.$1, action);
        expect(dead.calls.single.$3, [
          action == DeadUploadAction.retry ? 'mistake' : 'dinner',
        ]);
        expect(find.text('Discard selected (1)'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'discard confirmation loses synced or retried photos even if they fail again',
    (tester) async {
      await open(tester);
      for (final item in photos) {
        await tap(tester, key('dead-upload-${item.checkInId}'));
      }
      changes.add([dinner, mistake]);
      await tester.pumpAndSettle();
      expect(find.text('Discard selected (2)'), findsOneWidget);
      await tap(tester, key('dead-uploads-discard'));
      expect(find.textContaining('2 photos will be deleted'), findsOneWidget);
      changes.add([mistake]);
      await tester.pumpAndSettle();
      changes.add(photos);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 photo will be deleted'), findsOneWidget);
      await tap(tester, key('dead-uploads-confirm'));
      expect(dead.calls.single.$3, ['mistake']);
    },
  );

  testWidgets(
    'last selected photo syncs during confirmation on compact dark Vietnamese UI',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, brightness: Brightness.dark, lang: 'vi');
      expect(find.text('Chú thích không được chấp nhận'), findsNWidgets(2));
      await tap(tester, key('dead-upload-dinner'));
      await tap(tester, key('dead-uploads-discard'));
      changes.add([]);
      await tester.pumpAndSettle();
      expect(
        tester.widget<UiButton>(key('dead-uploads-confirm')).onPressed,
        isNull,
      );
      expect(find.text('Không còn ảnh đã chọn nào để bỏ.'), findsOneWidget);
      await tap(tester, find.text('Hủy'));
      expect(dead.calls, isEmpty);
      expect(find.text('Không còn ảnh nào cần xem lại.'), findsOneWidget);
      await tap(tester, find.text('Đóng'));
      expect(key('dead-uploads-banner'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
