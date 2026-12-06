import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/features/import/data/import_draft.dart';
import 'package:ourney/features/import/data/import_job_store.dart';
import 'package:ourney/features/import/data/import_photo_picker.dart';
import 'package:ourney/features/import/data/import_types.dart';
import 'package:ourney/features/import/data/photo_dates.dart';
import 'package:ourney/shared/time_zones.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:path/path.dart' as p;

import '../../data/data_test_helpers.dart' show memoryDb, tempDir;
import '../journeys/journeys_fakes.dart' show testNow, testTz;
import 'import_fakes.dart';

class _TestImagePicker extends ImagePicker {
  _TestImagePicker(this.files);

  final List<XFile> files;
  bool? requestedFullMetadata;
  double? requestedWidth;
  double? requestedHeight;
  int? requestedQuality;

  ImageSource? singleSource;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    singleSource = source;
    requestedFullMetadata = requestFullMetadata;
    return files.firstOrNull;
  }

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    requestedFullMetadata = requestFullMetadata;
    requestedWidth = maxWidth;
    requestedHeight = maxHeight;
    requestedQuality = imageQuality;
    return files;
  }
}

/// A minimal JPEG whose EXIF block holds only `DateTimeOriginal` (big endian).
Uint8List jpegWithExif(String dateTimeOriginal) {
  final text = [...dateTimeOriginal.codeUnits, 0]; // 20 bytes
  final tiff = BytesBuilder()
    ..add([0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0, 8]) // header, IFD0 at 8
    ..add([0x00, 0x01]) // IFD0: one entry
    ..add([0x87, 0x69, 0x00, 0x04, 0, 0, 0, 1, 0, 0, 0, 26]) // ExifIFD at 26
    ..add([0, 0, 0, 0]) // no next IFD
    ..add([0x00, 0x01]) // ExifIFD: one entry
    ..add([0x90, 0x03, 0x00, 0x02, 0, 0, 0, 20, 0, 0, 0, 44]) // string at 44
    ..add([0, 0, 0, 0])
    ..add(text);
  final body = BytesBuilder()
    ..add('Exif\x00\x00'.codeUnits)
    ..add(tiff.toBytes());
  final len = body.length + 2;
  return Uint8List.fromList([
    0xFF, 0xD8, // SOI
    0xFF, 0xE1, len >> 8, len & 0xFF, // APP1
    ...body.toBytes(),
    0xFF, 0xD9, // EOI
  ]);
}

// Valid 1x1 RGB PNG with uncompressed pixel data and two text chunks.
// Only the pixel (and its checksums) changes between the two images.
Uint8List _png(int red, int padding) {
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  Uint8List word(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
  void chunk(String name, List<int> data) {
    final payload = Uint8List.fromList([...ascii.encode(name), ...data]);
    var crc = 0xffffffff;
    for (final b in payload) {
      crc ^= b;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >>> 1) ^ (crc.isOdd ? 0xedb88320 : 0);
      }
    }
    out
      ..add(word(data.length))
      ..add(payload)
      ..add(word(crc ^ 0xffffffff));
  }

  chunk('IHDR', [...word(1), ...word(1), 8, 2, 0, 0, 0]);
  final comment = [67, 0, ...List.filled(padding, 97)];
  chunk('tEXt', comment);
  chunk('IDAT', ZLibEncoder(level: 0).convert([0, red, 0, 0]));
  chunk('tEXt', comment);
  chunk('IEND', []);
  return out.takeBytes();
}

void main() {
  test(
    'replacement opens a single gallery pick without requesting full metadata',
    () async {
      final platform = _TestImagePicker([]);
      final picker = ImagePickerImportPicker(platform);
      expect(await picker.pickReplacement(), isNull);
      platform.files.add(XFile('new.jpg'));
      expect((await picker.pickReplacement())!.path, 'new.jpg');
      expect(platform.singleSource, ImageSource.gallery);
      expect(platform.requestedFullMetadata, isFalse);
    },
  );

  final today = const LocalDate(2026, 10, 16);

  test(
    'picker reads capture metadata beyond 1 MiB before compression',
    () async {
      final dir = Directory.systemTemp.createTempSync('retell_metadata');
      addTearDown(() => dir.deleteSync(recursive: true));
      // TIFF permits the DateTimeOriginal string to live at an arbitrary
      // offset. A prefix alone has the IFD entry but not its capture date.
      const offset = 1024 * 1024 + 64;
      final tiff = <int>[
        0x4d,
        0x4d,
        0,
        42,
        0,
        0,
        0,
        8,
        0,
        1,
        0x87,
        0x69,
        0,
        4,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        26,
        0,
        0,
        0,
        0,
        0,
        1,
        0x90,
        3,
        0,
        2,
        0,
        0,
        0,
        20,
        offset >> 24,
        (offset >> 16) & 255,
        (offset >> 8) & 255,
        offset & 255,
        0,
        0,
        0,
        0,
      ];
      final file = File(p.join(dir.path, 'library-copy.tiff'));
      await file.writeAsBytes([
        ...tiff,
        ...List.filled(offset - tiff.length, 0),
        ...'2024:02:03 09:15:30'.codeUnits,
        0,
      ]);
      final platformPicker = _TestImagePicker([XFile(file.path)]);
      final picked = await ImagePickerImportPicker(platformPicker).pickPhotos();
      expect(platformPicker.requestedFullMetadata, isTrue);
      expect(platformPicker.requestedWidth, isNull);
      expect(platformPicker.requestedHeight, isNull);
      expect(platformPicker.requestedQuality, isNull);
      final now = await file.lastModified();
      final drafts = <DraftPhoto>[];
      addPickedPhotos(
        drafts,
        picked,
        now: now,
        today: LocalDate(now.year, now.month, now.day),
      );
      expect(drafts.single.date, const LocalDate(2024, 2, 3));
      expect(drafts.single.source, PhotoDateSource.exif);
      expect(drafts.single.secondsOfDay, 9 * 3600 + 15 * 60 + 30);
    },
  );

  test('a fresh picker copy without EXIF stays undated', () async {
    final dir = Directory.systemTemp.createTempSync('retell_cache_time');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'library-copy.jpg'));
    await file.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
    final picked = await ImagePickerImportPicker(
      _TestImagePicker([XFile(file.path)]),
    ).pickPhotos();
    final now = await file.lastModified();
    for (final minutes in [0, 5, 30]) {
      final drafts = <DraftPhoto>[];
      addPickedPhotos(
        drafts,
        picked,
        now: now.add(Duration(minutes: minutes)),
        today: LocalDate(now.year, now.month, now.day),
      );
      expect(drafts.single.date, isNull, reason: 'copy age $minutes minutes');
      expect(timelineIssue(drafts), TimelineIssue.undated);
    }
  });

  group('parseExifDateTime', () {
    test('reads the wall clock and the offset', () {
      final m = parseExifDateTime('2024:02:03 09:15:30', offset: '+07:00')!;
      expect(m.date, const LocalDate(2024, 2, 3));
      expect(m.secondsOfDay, 9 * 3600 + 15 * 60 + 30);
      expect(m.offsetMinutes, 420);
      expect(
        parseExifDateTime(
          '2024:02:03 09:15:30',
          offset: '-05:30',
        )!.offsetMinutes,
        -330,
      );
    });

    test('rejects zeroed and impossible times', () {
      expect(parseExifDateTime(null), isNull);
      expect(parseExifDateTime('0000:00:00 00:00:00'), isNull);
      expect(parseExifDateTime('2024:02:31 10:00:00'), isNull);
      expect(parseExifDateTime('not a date'), isNull);
      expect(parseExifDateTime('2024:02:03 09:15:30')!.offsetMinutes, isNull);
    });

    test('reads DateTimeOriginal out of real JPEG bytes', () async {
      final m = await readExifMoment(jpegWithExif('2023:07:04 18:30:00'));
      expect(m!.date, const LocalDate(2023, 7, 4));
      expect(m.secondsOfDay, 18 * 3600 + 30 * 60);
    });

    test('a JPEG without EXIF has no capture time', () async {
      expect(
        await readExifMoment(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])),
        isNull,
      );
    });
  });

  group('dateFromFilename', () {
    final now = DateTime(2026, 10, 16, 10);
    const seconds = 9 * 3600 + 15 * 60 + 30;
    final examples = {
      'img-20240203-wa0003.jpg': importNoonSeconds,
      'IMG_20240203_091530.jpg': seconds,
      'IMG_20240203_091530_1.jpg': seconds,
      '20240203_091530(0).jpg': seconds,
      '20240203_091530~2.jpg': seconds,
      '20240203_091530-copy.jpg': seconds,
      'Screenshot_20240203_091530_Chrome.jpg': seconds,
      'PXL_20240203_091530123.PORTRAIT.jpg': seconds,
      'Screenshot_20240203-091530_App.png': seconds,
      '20240203_091530': seconds,
    };
    for (final example in examples.entries) {
      test('reads ${example.key}', () {
        expect(dateFromFilename(example.key, now: now), (
          date: const LocalDate(2024, 2, 3),
          secondsOfDay: example.value,
        ));
      });
    }

    test('rejects old, future, invalid and unmatched names', () {
      for (final name in [
        'IMG-19891231-WA0001.jpg',
        'IMG-20261017-WA0001.jpg',
        'IMG_20261016_100001.jpg',
        'IMG_20240230_091530.jpg',
        '20240203_246060.jpg',
        'unrelated.jpg',
      ]) {
        expect(dateFromFilename(name, now: now), isNull, reason: name);
      }
      expect(dateFromFilename('IMG-20261016-WA0001.jpg', now: now), (
        date: today,
        secondsOfDay: importNoonSeconds,
      ));
    });
  });

  test('wire sources retain compatibility and mark uncertain dates', () {
    expect(PhotoDateSource.fromWire('filename'), PhotoDateSource.filename);
    expect(PhotoDateSource.fromWire('file'), PhotoDateSource.file);
    expect(PhotoDateSource.fromWire('exif'), PhotoDateSource.exif);
    expect(PhotoDateSource.fromWire('manual'), PhotoDateSource.manual);
    expect(PhotoDateSource.fromWire('unknown'), PhotoDateSource.manual);
    expect(PhotoDateSource.values.where((source) => source.isUncertain), [
      PhotoDateSource.filename,
      PhotoDateSource.file,
    ]);
  });

  group('resolvePhotoMoment fallbacks', () {
    PhotoMoment? resolve({
      ExifMoment? exif,
      String? name,
      DateTime? modified,
    }) => resolvePhotoMoment(
      exif: exif,
      name: name,
      modified: modified,
      now: DateTime(2026, 10, 16, 12),
      today: today,
    );

    test('EXIF wins over the file name and modified time', () {
      final m = resolve(
        exif: parseExifDateTime('2024:02:03 09:00:00'),
        name: 'IMG-20231231-WA0001.jpg',
        modified: DateTime(2020, 1, 1),
      )!;
      expect(m.source, PhotoDateSource.exif);
      expect(m.date, const LocalDate(2024, 2, 3));
    });

    test('a plausible file name wins over the modified time', () {
      final m = resolve(
        exif: parseExifDateTime('1989:12:31 09:00:00'),
        name: 'IMG_20240203_091530.jpg',
        modified: DateTime(2020, 1, 1),
      )!;
      expect(m.source, PhotoDateSource.filename);
      expect(m.date, const LocalDate(2024, 2, 3));
      expect(m.secondsOfDay, 9 * 3600 + 15 * 60 + 30);
    });

    test('a plausible file time is the final fallback', () {
      final m = resolve(
        name: 'IMG-20310101-WA0001.jpg',
        modified: DateTime(2021, 5, 6, 8),
      )!;
      expect(m.source, PhotoDateSource.file);
      expect(m.date, const LocalDate(2021, 5, 6));
    });

    test('a file time near now (the picker copy) leaves it undated', () {
      expect(resolve(modified: DateTime(2026, 10, 16, 11, 50)), isNull);
    });

    test('a file time before 1990 leaves it undated', () {
      expect(resolve(modified: DateTime(1970)), isNull);
    });

    test('a file time later today leaves it undated', () {
      expect(resolve(modified: DateTime(2026, 10, 16, 13)), isNull);
    });

    test('an EXIF date in the future or before 1990 is ignored', () {
      expect(resolve(exif: parseExifDateTime('2031:01:01 10:00:00')), isNull);
      expect(
        resolve(
          exif: parseExifDateTime('1980:01:01 10:00:00'),
          modified: DateTime(2022, 3, 3),
        )!.source,
        PhotoDateSource.file,
      );
    });
  });

  group('same-day ordering', () {
    const date = LocalDate(2024, 2, 3);
    DateTime at(int sec, int pos, {DateTime? now}) => importCapturedAt(
      date: date,
      secondsOfDay: sec,
      timezone: testTz,
      now: now ?? testNow,
      position: pos,
    );

    test('EXIF times order the photos, noon plus index otherwise', () {
      expect(at(9 * 3600, 0).isBefore(at(10 * 3600, 1)), isTrue);
      expect(
        at(importNoonSeconds, 0).isBefore(at(importNoonSeconds + 1, 1)),
        isTrue,
      );
      // Noon in Ho Chi Minh City is 05:00 UTC.
      expect(at(importNoonSeconds, 0), DateTime.utc(2024, 2, 3, 5));
    });

    test('equal times still get distinct, ordered instants', () {
      final a = at(9 * 3600, 0);
      final b = at(9 * 3600, 1);
      expect(a.isBefore(b), isTrue);
    });

    test('today is clamped behind now by the margin', () {
      final c = importCapturedAt(
        date: today,
        secondsOfDay: importNoonSeconds + 3000,
        timezone: testTz,
        now: testNow,
      );
      expect(c, testNow.subtract(importClampMargin));
      expect(journeyLocalDateOf(c), today);
    });

    test('the camera offset gives the true instant on the same day', () {
      final c = importCapturedAt(
        date: date,
        secondsOfDay: 9 * 3600,
        timezone: testTz,
        now: testNow,
        offsetMinutes: 420,
      );
      expect(c, DateTime.utc(2024, 2, 3, 2));
    });

    test('several photos today stay strictly ordered after the clamp', () {
      // Noon + 50 min is past the clamp limit (11:45); the earlier one is not.
      final times = [
        importCapturedAt(
          date: today,
          secondsOfDay: 9 * 3600,
          timezone: testTz,
          now: testNow,
          position: 0,
        ),
        for (var i = 1; i < 6; i++)
          importCapturedAt(
            date: today,
            secondsOfDay: importNoonSeconds + 3000 + i * 10,
            timezone: testTz,
            now: testNow,
            position: i,
          ),
      ];
      for (var i = 1; i < times.length; i++) {
        expect(times[i].isAfter(times[i - 1]), isTrue, reason: 'photo $i');
      }
      expect(times.last.isBefore(testNow), isTrue);
    });

    test('draft photos sort by date, time, then picking order', () {
      final list = <DraftPhoto>[];
      addPickedPhotos(
        list,
        [
          fakePhoto('c', taken: DateTime(2024, 2, 3, 9), size: 3),
          fakePhoto('a', taken: DateTime(2024, 2, 2, 9), size: 1),
          fakePhoto('b', taken: DateTime(2024, 2, 3, 9), size: 2),
        ],
        now: testNow,
        today: today,
      );
      expect([for (final p in datedSorted(list)) p.path], ['a', 'c', 'b']);
    });
  });

  group('picking', () {
    for (final padding in [65536, 600000]) {
      test(
        'whole-file identity survives saved and legacy drafts ($padding bytes of padding)',
        () async {
          final dir = tempDir();
          final db = memoryDb();
          final store = DriftImportJobStore(db);
          final a = _png(17, padding);
          final b = _png(18, padding);
          expect(a.length, b.length);
          expect(a.sublist(0, 65536), b.sublist(0, 65536));
          expect(a.sublist(a.length - 65536), b.sublist(b.length - 65536));
          final fileA = await File(p.join(dir.path, 'a.png')).writeAsBytes(a);
          final fileB = await File(p.join(dir.path, 'b.png')).writeAsBytes(b);
          final copy = await fileA.copy(p.join(dir.path, 'copy.png'));
          final photos = await ImagePickerImportPicker(
            _TestImagePicker([
              XFile(fileA.path),
              XFile(fileB.path),
              XFile(copy.path),
            ]),
          ).pickPhotos();
          final draft = <DraftPhoto>[];
          final result = addPickedPhotos(
            draft,
            photos,
            now: testNow,
            today: today,
          );
          expect((result.added, result.duplicates), (2, 1));

          // Persist one original, first with its current key and then with
          // the exact sampled hash written by the previous picker.
          final sampled = sha1.convert([
            ...a.take(65536),
            if (a.length > 1024 * 1024) ...a.skip(a.length - 65536),
            ...a.length.toString().codeUnits,
          ]);
          for (final key in [
            draft.first.dedupeKey,
            'h:$sampled',
            'p:old-path',
          ]) {
            final saved = DraftPhoto(
              id: 'first',
              path: fileA.path,
              dedupeKey: key,
              date: today,
              order: 0,
            )..caption = 'kept';
            await store.create(
              buildImportJob(
                id: 'job',
                ownerId: 'me',
                title: 'Trip',
                type: importTypes.first,
                layout: 'memory',
                continues: false,
                timezone: 'UTC',
                photos: [saved],
                now: testNow,
              ),
            );
            final stored = (await store.get('job'))!.photos.single;
            expect(stored.dedupeKey, key);
            final reopened = [await restoreDraftPhoto(stored)];
            expect(reopened.single.caption, 'kept');
            final repick = addPickedPhotos(
              reopened,
              [photos[1], photos[2]],
              now: testNow,
              today: today,
            );
            expect((repick.added, repick.duplicates), (1, 1));
            expect(reopened.first.dedupeKey, draft.first.dedupeKey);
          }
        },
      );
    }
    test('a cancelled pick does not report date reading progress', () async {
      final picker = ImagePickerImportPicker(_TestImagePicker([]));
      final picked = await picker.pickPhotos(
        onProgress: (done, total) => fail('Unexpected progress: $done/$total'),
      );
      expect(picked, isEmpty);
    });

    test(
      'reports each file and carries its name and screenshot hint',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'import_photo_picker_',
        );
        addTearDown(() => dir.delete(recursive: true));
        Future<XFile> write(String name, List<int> bytes) async {
          final path = p.join(dir.path, name);
          await File(path).writeAsBytes(bytes);
          return XFile(path);
        }

        const jpeg = [0xFF, 0xD8, 0xFF, 0xD9];
        const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        final picker = ImagePickerImportPicker(
          _TestImagePicker([
            await write('Screenshot_20240203-091530.jpg', jpeg),
            XFile(p.join(dir.path, 'missing.jpg')),
            await write('cached-file.png', png),
            await write('ẢNH CHỤP MÀN HÌNH.jpg', jpeg),
            await write('Screen_Shot.jpg', jpeg),
            await write(
              'Screenshot_camera.jpg',
              jpegWithExif('2024:02:03 08:00:00'),
            ),
            await write('photo.jpg', jpeg),
          ]),
        );
        final progress = <(int, int)>[];
        final picked = await picker.pickPhotos(
          onProgress: (done, total) => progress.add((done, total)),
        );
        expect(progress, [for (var i = 0; i <= 7; i++) (i, 7)]);
        expect(picked.first.name, 'Screenshot_20240203-091530.jpg');
        expect(picked.map((photo) => photo.likelyScreenshot), [
          true,
          true,
          true,
          true,
          false,
          false,
        ]);
        final draft = <DraftPhoto>[];
        addPickedPhotos(draft, [picked.first], now: testNow, today: today);
        expect(draft.single.source, PhotoDateSource.filename);
        expect(draft.single.date, const LocalDate(2024, 2, 3));
        expect(draft.single.secondsOfDay, 9 * 3600 + 15 * 60 + 30);
        expect(draft.single.likelyScreenshot, isTrue);
        expect(draft.single.selected, isTrue);
      },
    );

    test('duplicates are skipped by content hash and by EXIF time + size', () {
      final list = <DraftPhoto>[];
      final r = addPickedPhotos(
        list,
        [
          fakePhoto('a', fingerprint: 'h1'),
          fakePhoto('a2', fingerprint: 'h1'),
          fakePhoto('b', taken: DateTime(2024, 1, 1, 8), size: 10),
          fakePhoto('b2', taken: DateTime(2024, 1, 1, 8), size: 10),
          fakePhoto('c', taken: DateTime(2024, 1, 1, 8), size: 11),
        ],
        now: testNow,
        today: today,
      );
      expect(r.added, 3);
      expect(r.duplicates, 2);
    });

    test('the list stops at the cap', () {
      final list = <DraftPhoto>[];
      final r = addPickedPhotos(
        list,
        [for (var i = 0; i < 205; i++) fakePhoto('p$i')],
        now: testNow,
        today: today,
      );
      expect(list, hasLength(importMaxPhotos));
      expect(r.overLimit, 5);
    });
  });

  group('range and timeline', () {
    DraftPhoto photo(int order, LocalDate? d) => DraftPhoto(
      id: 'id$order',
      path: 'p$order',
      dedupeKey: 'k$order',
      order: order,
      date: d,
    );

    test('the range follows the dated photos', () {
      final r = dateRangeOf([
        photo(0, const LocalDate(2024, 2, 6)),
        photo(1, const LocalDate(2024, 2, 3)),
        photo(2, null),
      ])!;
      expect(r.first, const LocalDate(2024, 2, 3));
      expect(r.last, const LocalDate(2024, 2, 6));
    });

    test('undated blocks, and so does a span over 366 days', () {
      expect(timelineIssue([]), TimelineIssue.noPhotos);
      expect(timelineIssue([photo(0, null)]), TimelineIssue.undated);
      expect(
        timelineIssue([
          photo(0, const LocalDate(2020, 1, 1)),
          photo(1, const LocalDate(2021, 1, 2)),
        ]),
        TimelineIssue.tooLong,
      );
      expect(
        timelineIssue([
          photo(0, const LocalDate(2020, 1, 1)),
          photo(1, const LocalDate(2020, 12, 31)),
        ]),
        isNull,
      );
    });

    test('runs of empty days collapse to one row', () {
      final rows = buildTimeline([
        photo(0, const LocalDate(2024, 2, 1)),
        photo(1, const LocalDate(2024, 2, 1)),
        photo(2, const LocalDate(2024, 2, 10)),
        photo(3, const LocalDate(2024, 2, 11)),
        photo(4, null),
      ]);
      expect(rows.first, isA<UndatedHeaderRow>());
      final gaps = rows.whereType<GapRow>().toList();
      expect(gaps, hasLength(1));
      expect(gaps.single.days, 8);
      expect(gaps.single.firstDay, 2);
      expect(rows.whereType<DayHeaderRow>().map((r) => r.day), [1, 10, 11]);
    });
  });

  test('a manual date resets the time of day and the offset', () {
    final p = DraftPhoto(
      id: 'x',
      path: 'x',
      dedupeKey: 'x',
      order: 3,
      date: const LocalDate(2024, 1, 1),
      secondsOfDay: 100,
      offsetMinutes: 60,
      source: PhotoDateSource.exif,
    )..setDate(const LocalDate(2024, 1, 5));
    expect(p.date, const LocalDate(2024, 1, 5));
    expect(p.secondsOfDay, importNoonSeconds + 3);
    expect(p.offsetMinutes, isNull);
    expect(p.source, PhotoDateSource.manual);
  });

  test('F-33: instantInZone and importCapturedAt stay on the target date on DST spring-forward day', () {
    // Australia/Sydney springs forward from AEST (+10) to AEDT (+11) at 02:00 on 2026-10-04.
    const zone = 'Australia/Sydney';
    const springDay = LocalDate(2026, 10, 4);

    final midnight = instantInZone(springDay, 0, zone);
    expect(midnight, DateTime.utc(2026, 10, 3, 14));
    expect(journeyLocalDate(zone, midnight), springDay);

    // Importing a photo for 2026-10-04 at 00:05 Sydney local time (2026-10-03T14:05Z)
    // when limit (now - 15m) slips into yesterday must clamp to 2026-10-04 00:00 local, not yesterday.
    final captured = importCapturedAt(
      date: springDay,
      secondsOfDay: importNoonSeconds,
      timezone: zone,
      now: DateTime.utc(2026, 10, 3, 14, 5),
    );
    expect(journeyLocalDate(zone, captured), springDay);
  });
}

LocalDate journeyLocalDateOf(DateTime instant) {
  final local = instant.add(const Duration(hours: 7));
  return LocalDate(local.year, local.month, local.day);
}
