# Journey picker: pin cue and polish

Đã thêm dấu ghim 12dp ở góc trên trái của ô hành trình; trạng thái ghim vẫn có trong nhãn đọc màn hình. Hai tên có cùng 6 ký tự đầu sau khi chuẩn hóa sẽ hiện thêm ngày, kể cả cặp “Daily English” và “Daily Exercise”. Khi cùng ngày, dùng “Từ dd/M” thay cho số thứ tự. Đã bổ sung mô tả ARB tiếng Anh và kiểm tra màn hình 375×667 ở cỡ chữ 1.35×.

## Changes

- Based on `origin/main` at `a7131fbe`, branch `feat/journey-picker-pin`, worktree `.claude/worktrees/picker-pin`.
- Reviewed `E:/Ourney/agy-work/reports/review-journey-picker-opus.md`, findings 1–5. The shared UI theme cleanup in finding 6 remains outside this task.
- Pinned tiles show an Ourney `pin` glyph, 12dp, in an 18dp cream badge opposite the existing check-in badge. Pending journeys carry no new reminder.
- The UI kit had no `pin` drawing, so an initial mock showed an empty badge. Added the pushpin path to the Ourney icon registry and a regression assertion that its geometry exists.
- Height calculation and detail labels share a normalized six-character prefix key; full-title matches also share this key. Normalization trims, lowercases and folds whitespace.
- Same-day collisions show localized `Từ dd/M` / `From dd/M`. Identical titles with identical start dates still share a visible date; no arbitrary ordinal is added.
- Copy checked against `no-ai-slop` and `ux-copy`: short factual labels, localized VI/EN, no new nagging copy.

## Validation

All Flutter/Dart commands run through `E:/Ourney/agy-work/flutter-locked.ps1 -Task picker-pin`. Other tasks' locks were left intact. Tests use bounded pumps.

- Regenerated all localization sets with `dart run tool/gen_l10n.dart`, then regenerated camera after the VI copy correction.
- Targeted strip and camera layout tests: **29 passed**. Initial short-screen label assertion used the live clock; fixed it to `testNowUtc` and reran successfully.
- At 375×667 and 1.35× text, the preview measures **312.8×417dp**, retains its **3:4** aspect ratio and passes the minimum 320dp height assertion. Labels fit without dropping the day line or shrinking text.
- Core: `dart analyze` clean, **207 tests passed**.
- Final `flutter analyze`: **no issues**.
- Final full `flutter test`, after adding pin geometry: **3,114 passed, 38 skipped**, no failures. The optional screenshot tests are skipped without their environment variable.
- Separate camera mock renderer with `OURNEY_SHOTS_DIR` set: **1 passed**, all six PNGs refreshed. An earlier full run with optional screenshot tests enabled also passed **3,154 tests**.
- `git diff --check`: clean.
- Logs: `E:/Ourney/agy-work/picker-pin-{targeted,core,full,final}.log`.

## Mocks

`tmp/picker-pin/`: four journeys, one pinned, prefix pair with different start dates, 1.35× text; 390×844, 360×844 and 375×667, in light and dark app themes. The camera uses its dark palette in both themes.

Visually inspected the refreshed dark mocks at all three sizes: the pin is visible at top-left, check-in marks remain at bottom-right, prefix peers have day lines, and the short-screen preview and dock fit. Each light mock has the same SHA-256 as its dark counterpart. The partially visible final tile and fading day label indicate sideways scrolling. PNGs are local artifacts; only source, tests, localization and this report are committed. Other optional screenshot output from the earlier run was moved to `tmp/picker-pin-extra/`.

## Delivery

Committed locally on `feat/journey-picker-pin`; no push. Notify `t7` with `hc send t7 'CODEX picker-pin DONE'` after committing.
