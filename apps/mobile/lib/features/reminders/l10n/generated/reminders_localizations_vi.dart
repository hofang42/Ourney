// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'reminders_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class RemindersL10nVi extends RemindersL10n {
  RemindersL10nVi([String locale = 'vi']) : super(locale);

  @override
  String get reminders_title => 'nhắc nhở.';

  @override
  String get reminders_intro => 'Chọn giờ nhắc hằng ngày cho từng hành trình.';

  @override
  String get reminders_journeysHeader => 'hành trình';

  @override
  String reminders_toggleLabel(String journey) {
    return 'Nhắc hằng ngày cho $journey';
  }

  @override
  String reminders_timeOn(String time) {
    return 'Nhắc hằng ngày lúc $time theo giờ máy';
  }

  @override
  String get reminders_timeOff => 'Nhắc hằng ngày đang tắt';

  @override
  String reminders_changeTime(String time) {
    return 'Đổi giờ nhắc ($time)';
  }

  @override
  String get reminders_pickTimeHelp => 'Giờ nhắc check-in';

  @override
  String reminders_previewDevice(String date, String time) {
    return 'Lần nhắc hằng ngày tới ($date): $time trên máy này';
  }

  @override
  String reminders_previewEveningDevice(String date, String time) {
    return 'Lần nhắc chụp ảnh buổi tối tới ($date): $time trên máy này';
  }

  @override
  String get reminders_previewEveningNone =>
      'Chưa có lịch nhắc chụp ảnh buổi tối cho hành trình này.';

  @override
  String reminders_previewJourney(String device, String time) {
    return '$device · $time giờ hành trình';
  }

  @override
  String get reminders_previewCheckedIn =>
      'Bạn đã check-in cho ngày hôm nay của hành trình.';

  @override
  String get reminders_previewNone =>
      'Hiện chưa có lời nhắc nào được lên lịch.';

  @override
  String get reminders_previewNeedsPermission =>
      'Bật thông báo để nhận lời nhắc trên máy này.';

  @override
  String get reminders_previewUnavailable =>
      'Chưa có thông tin về lần nhắc tới.';

  @override
  String get reminders_streakAlertTitle => 'Nhắc chụp ảnh buổi tối';

  @override
  String get reminders_eveningPermissionBody =>
      'Bật thông báo để nhận lời nhắc lúc 21:00 theo giờ hành trình nếu hôm qua bạn đã chụp ảnh và hôm nay chưa chụp.';

  @override
  String get reminders_streakAlertSubtitle =>
      'Nhắc lúc 21:00 theo giờ hành trình nếu hôm qua bạn đã chụp ảnh và hôm nay chưa chụp. Lời nhắc này hoạt động cả khi tắt nhắc hằng ngày.';

  @override
  String get reminders_emptyTitle => 'Chưa có hành trình nào';

  @override
  String get reminders_emptyCreate => 'Tạo hành trình';

  @override
  String get reminders_emptyMessage =>
      'Có hành trình rồi thì đặt giờ nhắc ở đây.';

  @override
  String get reminders_unavailableJourney =>
      'Hành trình của lời nhắc này không còn khả dụng.';

  @override
  String get reminders_loadError =>
      'Không tải được danh sách hành trình. Thử lại sau nhé.';

  @override
  String get reminders_retry => 'Thử lại';

  @override
  String get reminders_deniedTitle => 'Thông báo đang tắt';

  @override
  String get reminders_deniedMessage =>
      'Giờ nhắc vẫn được lưu, nhưng cần bật thông báo cho Ourney trong Cài đặt thì nhắc nhở mới hiện.';

  @override
  String get reminders_enableNotifications => 'Bật thông báo';

  @override
  String get reminders_openSettings => 'Mở Cài đặt';

  @override
  String get reminders_permissionTitle => 'Bật thông báo nhé?';

  @override
  String get reminders_permissionMessage =>
      'Ourney có thể gửi lời nhắc vào giờ bạn chọn trên máy này và nhắc chụp ảnh buổi tối theo giờ hành trình. Không quảng cáo.';

  @override
  String get reminders_permissionContinue => 'Tiếp tục';

  @override
  String get reminders_permissionNotNow => 'Để sau';

  @override
  String get reminders_notifTitle => 'Đến giờ check-in rồi';

  @override
  String reminders_notifBody(String journey) {
    return '$journey: chụp một tấm cho hôm nay nào.';
  }

  @override
  String get reminders_alertTitle => 'Hôm nay bạn muốn lưu tấm nào?';

  @override
  String reminders_alertBody(String journey) {
    return '$journey: một tấm hôm nay là đủ rồi.';
  }

  @override
  String reminders_alertBodyAt(String journey, String time) {
    return '$journey: một tấm hôm nay là đủ rồi (ngày mới của hành trình bắt đầu lúc $time).';
  }

  @override
  String get reminders_channelName => 'Nhắc check-in';

  @override
  String get reminders_channelDescription =>
      'Lời nhắc check-in hằng ngày và lời nhắc nhẹ buổi tối.';
}
