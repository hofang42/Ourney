// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'camera_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class CameraL10nVi extends CameraL10n {
  CameraL10nVi([String locale = 'vi']) : super(locale);

  @override
  String get camera_title => 'Chụp check-in';

  @override
  String get camera_shutter => 'Chụp ảnh check-in';

  @override
  String camera_shutterFor(String journey) {
    return 'Chụp ảnh check-in cho $journey';
  }

  @override
  String get camera_flashOff => 'Đèn flash: tắt';

  @override
  String get camera_flashAuto => 'Đèn flash: tự động';

  @override
  String get camera_flashOn => 'Đèn flash: bật';

  @override
  String get camera_flashUnavailable => 'Camera này không có đèn flash';

  @override
  String get camera_switchLens => 'Đổi camera trước/sau';

  @override
  String get camera_galleryFailed => 'Chưa mở được thư viện ảnh.';

  @override
  String get camera_gallery => 'Chọn ảnh từ thư viện';

  @override
  String get camera_journeyPicker => 'Chọn hành trình';

  @override
  String get camera_recoveryTitle => 'Chọn nơi dùng ảnh';

  @override
  String get camera_recoveryMessage =>
      'Không tìm được nơi bạn định dùng ảnh. Hãy chọn hành trình rồi chọn lại ảnh, hoặc đóng để giữ ảnh trong thư viện.';

  @override
  String get camera_journeysError => 'Không tải được hành trình';

  @override
  String get camera_noJourneyTitle => 'Bắt đầu hành trình đầu tiên';

  @override
  String get camera_noJourneyMessage =>
      'Chọn một việc muốn làm đều, rồi chụp tấm đầu tiên nhé.';

  @override
  String get camera_noJourneyAction => 'Tạo hành trình';

  @override
  String get camera_prePromptTitle => 'Mỗi ngày một tấm ảnh';

  @override
  String get camera_prePromptMessage =>
      'Ourney cần camera để bạn chụp ảnh check-in. Ảnh chỉ được đăng khi bạn bấm Đăng.';

  @override
  String get camera_prePromptAction => 'Cho phép camera';

  @override
  String get camera_deniedTitle => 'Chưa có quyền camera';

  @override
  String get camera_deniedMessage =>
      'Bật quyền camera để chụp check-in. Bạn vẫn có thể chọn ảnh từ thư viện.';

  @override
  String camera_settingsFailed(String path) {
    return 'Chưa mở được Cài đặt. $path';
  }

  @override
  String get camera_deniedSettingsPathIos =>
      'Mở Cài đặt › Quyền riêng tư & Bảo mật › Camera, bật Ourney rồi quay lại.';

  @override
  String get camera_deniedSettingsPath =>
      'Vào Cài đặt › Ứng dụng › Ourney › Quyền › Camera, bật lên rồi quay lại.';

  @override
  String get camera_openSettings => 'Mở Cài đặt';

  @override
  String get camera_restrictedMessage =>
      'Camera đang bị giới hạn trên máy này. Bạn vẫn có thể chọn ảnh từ thư viện.';

  @override
  String get camera_unavailableTitle => 'Không tìm thấy camera';

  @override
  String get camera_unavailableMessage =>
      'Máy này không có camera dùng được. Hãy chọn ảnh từ thư viện.';

  @override
  String get camera_failedTitle => 'Camera chưa mở được';

  @override
  String get camera_starting => 'Đang mở camera…';

  @override
  String get camera_captureFailed => 'Chụp chưa được. Thử lại nhé.';

  @override
  String get camera_timeoutTitle => 'Chụp ảnh mất quá nhiều thời gian.';

  @override
  String get camera_timeoutMessage =>
      'Bạn có thể thử lại hoặc chọn ảnh từ thư viện.';

  @override
  String get camera_grid => 'Lưới căn khung';

  @override
  String camera_streakChip(int days) {
    return 'Chuỗi $days ngày';
  }

  @override
  String get camera_ghostOn => 'Bóng ngày 1 · Bật';

  @override
  String get camera_ghostOff => 'Bóng ngày 1 · Tắt';

  @override
  String get camera_pickerTitle => 'Tất cả hành trình';

  @override
  String get camera_pickerSearch => 'Tìm hành trình';

  @override
  String get camera_pickerEmpty => 'Không có hành trình nào khớp.';

  @override
  String get camera_pickerNotShot => 'Chưa check-in hôm nay';

  @override
  String get camera_pickerShot => 'Đã check-in hôm nay';

  @override
  String get camera_pickerEnded => 'Đã kết thúc';

  @override
  String get camera_pickerPinned => 'Đã ghim';

  @override
  String get camera_pickerAll => 'Tất cả';

  @override
  String camera_pickerDay(int day) {
    return 'Ngày $day';
  }

  @override
  String camera_pickerStart(String date) {
    return 'Từ $date';
  }

  @override
  String camera_allJourneysCount(int count) {
    return 'Tất cả hành trình ($count)';
  }

  @override
  String camera_chipDay(String title, int day) {
    return '$title · Ngày $day';
  }

  @override
  String get camera_partnerPhoto => 'Ảnh của người ấy';

  @override
  String get camera_partnerPhotoEnlargeHint => 'Chạm để phóng to';

  @override
  String get camera_partnerPhotoShrinkHint => 'Chạm để thu nhỏ';
}
