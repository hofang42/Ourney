import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'checkin_localizations_en.dart';
import 'checkin_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of CheckinL10n
/// returned by `CheckinL10n.of(context)`.
///
/// Applications need to include `CheckinL10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/checkin_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: CheckinL10n.localizationsDelegates,
///   supportedLocales: CheckinL10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the CheckinL10n.supportedLocales
/// property.
abstract class CheckinL10n {
  CheckinL10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static CheckinL10n of(BuildContext context) {
    return Localizations.of<CheckinL10n>(context, CheckinL10n)!;
  }

  static const LocalizationsDelegate<CheckinL10n> delegate =
      _CheckinL10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi'),
  ];

  /// No description provided for @checkin_draftSaveFailed.
  ///
  /// In vi, this message translates to:
  /// **'Nháp chỉ còn trong phiên này · chạm để mở lại'**
  String get checkin_draftSaveFailed;

  /// No description provided for @checkin_draftPhotoMissing.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy ảnh nháp. Bạn vẫn có thể sao chép chú thích hoặc quay về camera để bỏ nháp.'**
  String get checkin_draftPhotoMissing;

  /// No description provided for @checkin_firstEntry.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh đầu tiên của bạn'**
  String get checkin_firstEntry;

  /// No description provided for @checkin_receiptSaved.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh'**
  String get checkin_receiptSaved;

  /// Title of the checkin feature's main screen.
  ///
  /// In vi, this message translates to:
  /// **'Check-in'**
  String get checkin_title;

  /// Screen reader label of the photo preview.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh check-in'**
  String get checkin_photoSemantics;

  /// Badge on a check-in whose photo was picked from the library instead of taken live (FR-C3).
  ///
  /// In vi, this message translates to:
  /// **'Từ thư viện'**
  String get checkin_fromLibrary;

  /// No description provided for @checkin_captionLabel.
  ///
  /// In vi, this message translates to:
  /// **'Chú thích'**
  String get checkin_captionLabel;

  /// Journey-local date of a library check-in.
  ///
  /// In vi, this message translates to:
  /// **'Ngày lưu ảnh: {date}'**
  String checkin_libraryDay(String date);

  /// How to start a new journey using the original dates.
  ///
  /// In vi, this message translates to:
  /// **'Để tạo hành trình mới theo ngày chụp, chọn “{importAction}”.'**
  String checkin_libraryImportHint(String importAction);

  /// Caption length counter (FR-C4, max 140).
  ///
  /// In vi, this message translates to:
  /// **'{count}/{max}'**
  String checkin_captionCounter(int count, int max);

  /// No description provided for @checkin_captionCounterSemantics.
  ///
  /// In vi, this message translates to:
  /// **'Đã nhập {count} trên {max} ký tự'**
  String checkin_captionCounterSemantics(int count, int max);

  /// No description provided for @checkin_metricInvalid.
  ///
  /// In vi, this message translates to:
  /// **'Nhập một số hợp lệ'**
  String get checkin_metricInvalid;

  /// Shown under the metric field when the member hides metric values from others (weight-loss default, FR-B7).
  ///
  /// In vi, this message translates to:
  /// **'Chỉ mình bạn thấy số này'**
  String get checkin_metricPrivate;

  /// Primary button that posts the check-in (FR-C4).
  ///
  /// In vi, this message translates to:
  /// **'Đăng'**
  String get checkin_post;

  /// No description provided for @checkin_postMemory.
  ///
  /// In vi, this message translates to:
  /// **'Dán vào sổ'**
  String get checkin_postMemory;

  /// No description provided for @checkin_captionLabelMemory.
  ///
  /// In vi, this message translates to:
  /// **'Ghi lại một dòng'**
  String get checkin_captionLabelMemory;

  /// No description provided for @checkin_captionLabelFlexer.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay chạy thế nào?'**
  String get checkin_captionLabelFlexer;

  /// No description provided for @checkin_posting.
  ///
  /// In vi, this message translates to:
  /// **'Đang đăng…'**
  String get checkin_posting;

  /// No description provided for @checkin_errorPhoto.
  ///
  /// In vi, this message translates to:
  /// **'Không xử lý được ảnh này. Thử ảnh khác nhé.'**
  String get checkin_errorPhoto;

  /// No description provided for @checkin_leaveDraftTitle.
  ///
  /// In vi, this message translates to:
  /// **'Rời bản nháp này?'**
  String get checkin_leaveDraftTitle;

  /// No description provided for @checkin_leaveUnsavedPhoto.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh vừa chụp chưa được lưu vào thư viện. Rời đi sẽ bỏ ảnh và nội dung bạn vừa nhập.'**
  String get checkin_leaveUnsavedPhoto;

  /// No description provided for @checkin_leaveDetails.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh vẫn ở trong thư viện. Nội dung bản nháp sẽ bị bỏ khi bạn rời đi.'**
  String get checkin_leaveDetails;

  /// No description provided for @checkin_stayHere.
  ///
  /// In vi, this message translates to:
  /// **'Ở lại'**
  String get checkin_stayHere;

  /// No description provided for @checkin_viewJourney.
  ///
  /// In vi, this message translates to:
  /// **'Xem hành trình'**
  String get checkin_viewJourney;

  /// No description provided for @checkin_savePhoto.
  ///
  /// In vi, this message translates to:
  /// **'Lưu ảnh vào thư viện'**
  String get checkin_savePhoto;

  /// No description provided for @checkin_photoSaved.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh vào thư viện'**
  String get checkin_photoSaved;

  /// No description provided for @checkin_savePhotoFailed.
  ///
  /// In vi, this message translates to:
  /// **'Chưa lưu được ảnh. Kiểm tra quyền truy cập thư viện rồi thử lại.'**
  String get checkin_savePhotoFailed;

  /// No description provided for @checkin_errorEnded.
  ///
  /// In vi, this message translates to:
  /// **'Hành trình đã kết thúc nên không check-in thêm được.'**
  String get checkin_errorEnded;

  /// No description provided for @checkin_missingPhoto.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy ảnh. Quay lại và chụp lại nhé.'**
  String get checkin_missingPhoto;

  /// No description provided for @checkin_missingJourney.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy hành trình này.'**
  String get checkin_missingJourney;

  /// Calm notice after an extra photo of a day that already counted (FR-C8). n >= 2.
  ///
  /// In vi, this message translates to:
  /// **'Đã thêm ảnh thứ {n}'**
  String checkin_photoAdded(int n);

  /// No description provided for @checkin_milestone7.
  ///
  /// In vi, this message translates to:
  /// **'7 ngày liên tục!'**
  String get checkin_milestone7;

  /// No description provided for @checkin_milestone30.
  ///
  /// In vi, this message translates to:
  /// **'30 ngày liên tục!'**
  String get checkin_milestone30;

  /// No description provided for @checkin_milestoneFinish.
  ///
  /// In vi, this message translates to:
  /// **'Về đích rồi!'**
  String get checkin_milestoneFinish;

  /// No description provided for @checkin_milestoneMessage.
  ///
  /// In vi, this message translates to:
  /// **'Khoe thành tích với bạn bè nhé.'**
  String get checkin_milestoneMessage;

  /// No description provided for @checkin_share.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ'**
  String get checkin_share;

  /// No description provided for @checkin_shareSkinMemory.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ poster chuyến đi'**
  String get checkin_shareSkinMemory;

  /// No description provided for @checkin_shareSkinCouple.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ câu chuyện'**
  String get checkin_shareSkinCouple;

  /// No description provided for @checkin_shareSkinFlexer.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ lên Story'**
  String get checkin_shareSkinFlexer;

  /// No description provided for @checkin_shareSkinMinimal.
  ///
  /// In vi, this message translates to:
  /// **'Xuất thẻ'**
  String get checkin_shareSkinMinimal;

  /// No description provided for @checkin_shareSkinQuiet.
  ///
  /// In vi, this message translates to:
  /// **'Tạo thiệp'**
  String get checkin_shareSkinQuiet;

  /// No description provided for @checkin_done_saved.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu vào hành trình của bạn.'**
  String get checkin_done_saved;

  /// No description provided for @checkin_done_savedPrivate.
  ///
  /// In vi, this message translates to:
  /// **'Chỉ mình bạn xem được ảnh này.'**
  String get checkin_done_savedPrivate;

  /// No description provided for @checkin_done_futureMembers.
  ///
  /// In vi, this message translates to:
  /// **'Đã gửi ảnh lên nhóm. Người tham gia sau có thể xem ảnh này.'**
  String get checkin_done_futureMembers;

  /// No description provided for @checkin_done_coupleFutureMembers.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu nửa ảnh của bạn. Người ấy tham gia sau có thể xem ảnh này.'**
  String get checkin_done_coupleFutureMembers;

  /// No description provided for @checkin_done_sharedSquad.
  ///
  /// In vi, this message translates to:
  /// **'Đã gửi ảnh lên nhóm rồi.'**
  String get checkin_done_sharedSquad;

  /// No description provided for @checkin_done_sharedLink.
  ///
  /// In vi, this message translates to:
  /// **'Đã hiển thị trên hành trình chia sẻ.'**
  String get checkin_done_sharedLink;

  /// No description provided for @checkin_done_pendingGroup.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh của bạn, có mạng sẽ gửi lên nhóm'**
  String get checkin_done_pendingGroup;

  /// No description provided for @checkin_done_pendingCouple.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu nửa ảnh của bạn, có mạng sẽ gửi cho người ấy'**
  String get checkin_done_pendingCouple;

  /// No description provided for @checkin_done_pending.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh trên máy. Có mạng sẽ đồng bộ.'**
  String get checkin_done_pending;

  /// No description provided for @checkin_done_uploadFailed.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh trên máy. Bạn có thể thử gửi lại từ hành trình.'**
  String get checkin_done_uploadFailed;

  /// No description provided for @checkin_resumeDraft.
  ///
  /// In vi, this message translates to:
  /// **'Mở lại bản nháp cho {journey}'**
  String checkin_resumeDraft(String journey);

  /// No description provided for @checkin_draftCue.
  ///
  /// In vi, this message translates to:
  /// **'Bản nháp · chạm để mở lại'**
  String get checkin_draftCue;

  /// Hủy gửi ảnh nhóm: Hủy gửi
  ///
  /// In vi, this message translates to:
  /// **'Hủy gửi'**
  String get checkin_withdraw;

  /// Hủy gửi ảnh nhóm: Giữ bản nháp riêng
  ///
  /// In vi, this message translates to:
  /// **'Giữ bản nháp riêng'**
  String get checkin_withdrawPrivate;

  /// Hủy gửi ảnh nhóm: Đã hủy gửi. Mở lại bản nháp riêng từ máy ảnh của nhóm này.
  ///
  /// In vi, this message translates to:
  /// **'Đã hủy gửi. Mở lại bản nháp riêng từ máy ảnh của nhóm này.'**
  String get checkin_withdrawKept;

  /// Hủy gửi ảnh nhóm: Đã hủy gửi.
  ///
  /// In vi, this message translates to:
  /// **'Đã hủy gửi.'**
  String get checkin_withdrawDone;

  /// Hủy gửi ảnh nhóm: Ảnh này đã được gửi vào nhóm.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh này đã được gửi vào nhóm.'**
  String get checkin_withdrawSent;

  /// Hủy gửi ảnh nhóm: Ảnh này không còn trong hàng chờ gửi.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh này không còn trong hàng chờ gửi.'**
  String get checkin_withdrawUnavailable;

  /// Hủy gửi ảnh nhóm: Chưa xác nhận được trạng thái gửi. Hãy kết nối mạng rồi kiểm tra lại.
  ///
  /// In vi, this message translates to:
  /// **'Chưa xác nhận được trạng thái gửi. Ảnh vẫn có thể được gửi khi có mạng lại.'**
  String get checkin_withdrawUnconfirmed;

  /// Giữ bản nháp trên thiết bị
  ///
  /// In vi, this message translates to:
  /// **'Giữ bản nháp'**
  String get checkin_keepDraft;

  /// Xác nhận bỏ ảnh nháp trên máy ảnh
  ///
  /// In vi, this message translates to:
  /// **'Bỏ ảnh này cùng chú thích, số đo và các chi tiết đã nhập trong bản nháp?'**
  String get checkin_discardContents;

  /// No description provided for @checkin_discardDraft.
  ///
  /// In vi, this message translates to:
  /// **'Bỏ bản nháp'**
  String get checkin_discardDraft;

  /// No description provided for @checkin_chooseAnother.
  ///
  /// In vi, this message translates to:
  /// **'Chọn ảnh khác'**
  String get checkin_chooseAnother;

  /// No description provided for @checkin_done_stampChecked.
  ///
  /// In vi, this message translates to:
  /// **'ĐÃ CHECK-IN'**
  String get checkin_done_stampChecked;

  /// No description provided for @checkin_done_stampWeek1.
  ///
  /// In vi, this message translates to:
  /// **'TUẦN 1 XONG'**
  String get checkin_done_stampWeek1;

  /// No description provided for @checkin_done_stampCup.
  ///
  /// In vi, this message translates to:
  /// **'CÚP VỀ TAY'**
  String get checkin_done_stampCup;

  /// No description provided for @checkin_done_memoryStamp.
  ///
  /// In vi, this message translates to:
  /// **'ĐÃ DÁN · NGÀY {day} HÀNH TRÌNH'**
  String checkin_done_memoryStamp(int day);

  /// No description provided for @checkin_done_coupleDay.
  ///
  /// In vi, this message translates to:
  /// **'Ngày {day}'**
  String checkin_done_coupleDay(int day);

  /// No description provided for @checkin_done_coupleSent.
  ///
  /// In vi, this message translates to:
  /// **'Đã gửi nửa ảnh của bạn rồi.'**
  String get checkin_done_coupleSent;

  /// No description provided for @checkin_done_coupleWeek.
  ///
  /// In vi, this message translates to:
  /// **'Tuần đầu bên nhau'**
  String get checkin_done_coupleWeek;

  /// No description provided for @checkin_done_coupleFull30.
  ///
  /// In vi, this message translates to:
  /// **'Tròn 30 ngày'**
  String get checkin_done_coupleFull30;

  /// No description provided for @checkin_done_flexerDay.
  ///
  /// In vi, this message translates to:
  /// **'NGÀY {day}. {streak} NGÀY LIỀN.'**
  String checkin_done_flexerDay(int day, int streak);

  /// No description provided for @checkin_done_flexerWeek.
  ///
  /// In vi, this message translates to:
  /// **'TUẦN ĐẦU XONG'**
  String get checkin_done_flexerWeek;

  /// No description provided for @checkin_done_flexerFinish.
  ///
  /// In vi, this message translates to:
  /// **'VỀ ĐÍCH'**
  String get checkin_done_flexerFinish;

  /// No description provided for @checkin_done_minimalDone.
  ///
  /// In vi, this message translates to:
  /// **'XONG.'**
  String get checkin_done_minimalDone;

  /// No description provided for @checkin_done_minimalWeek.
  ///
  /// In vi, this message translates to:
  /// **'7 NGÀY LIỀN'**
  String get checkin_done_minimalWeek;

  /// No description provided for @checkin_done_minimalFull.
  ///
  /// In vi, this message translates to:
  /// **'ĐỦ 30 NGÀY'**
  String get checkin_done_minimalFull;

  /// No description provided for @checkin_done.
  ///
  /// In vi, this message translates to:
  /// **'Xong'**
  String get checkin_done;

  /// Headline of the success screen without a milestone.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu ảnh ngày {day}'**
  String checkin_chainKept(int day);

  /// Unit after the big streak number.
  ///
  /// In vi, this message translates to:
  /// **'{count, plural, other{ngày}}'**
  String checkin_daysUnit(int count);

  /// Open the camera to replace this check-in photo.
  ///
  /// In vi, this message translates to:
  /// **'Chụp lại'**
  String get checkin_retake;

  /// Accept the camera retake and return to the open check-in.
  ///
  /// In vi, this message translates to:
  /// **'Dùng ảnh này'**
  String get checkin_usePhoto;

  /// Confirmation after accepting a new check-in photo.
  ///
  /// In vi, this message translates to:
  /// **'Đã thay ảnh'**
  String get checkin_photoReplaced;

  /// Privacy tag under the journey name on the compose screen: solo journey.
  ///
  /// In vi, this message translates to:
  /// **'Chỉ mình bạn'**
  String get checkin_privacyPrivate;

  /// No description provided for @checkin_privacyPending.
  ///
  /// In vi, this message translates to:
  /// **'Trong hành trình này'**
  String get checkin_privacyPending;

  /// No description provided for @checkin_privacyFutureMembers.
  ///
  /// In vi, this message translates to:
  /// **'Người tham gia sau có thể xem'**
  String get checkin_privacyFutureMembers;

  /// Privacy tag under the journey name on the compose screen: solo journey shared via public link or with friends.
  ///
  /// In vi, this message translates to:
  /// **'Đã chia sẻ'**
  String get checkin_privacyShared;

  /// Privacy tag on the compose screen: journey shared with one partner.
  ///
  /// In vi, this message translates to:
  /// **'Cặp đôi'**
  String get checkin_privacyCouple;

  /// Privacy tag on the compose screen: group journey.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm'**
  String get checkin_privacySquad;

  /// Rubber stamp on the Moment posted calendar with the day number of the journey.
  ///
  /// In vi, this message translates to:
  /// **'NGÀY {day}'**
  String checkin_dayStamp(int day);

  /// Semantics label of the mini calendar on the success screen.
  ///
  /// In vi, this message translates to:
  /// **'Lịch {days} ngày gần nhất, hôm nay có ảnh'**
  String checkin_calendarSemantics(int days);

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay bạn cảm thấy thế nào?'**
  String get checkin_extraMoodLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Nhẹ nhõm'**
  String get checkin_extraMoodLight;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Bình thường'**
  String get checkin_extraMoodNormal;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Hơi mệt'**
  String get checkin_extraMoodTired;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay học bao lâu?'**
  String get checkin_extraMinutesLabel;

  /// Duration prompt for a workout logged in minutes.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay bạn tập bao lâu?'**
  String get checkin_workoutMinutesLabel;

  /// No description provided for @checkin_extraMinutesValue.
  ///
  /// In vi, this message translates to:
  /// **'{minutes} phút'**
  String checkin_extraMinutesValue(int minutes);

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Khác'**
  String get checkin_extraMinutesOther;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Giảm năm phút'**
  String get checkin_extraMinutesLess;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Tăng năm phút'**
  String get checkin_extraMinutesMore;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Bạn đang ở đâu?'**
  String get checkin_extraPlaceLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Tìm một nơi...'**
  String get checkin_extraPlaceHint;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Món hôm nay'**
  String get checkin_extraDishLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Để trống cũng được'**
  String get checkin_extraDishHint;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Khoảnh khắc hôm nay'**
  String get checkin_extraMomentLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Để trống cũng được'**
  String get checkin_extraMomentHint;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Ai nấu?'**
  String get checkin_extraCookLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Bạn'**
  String get checkin_extraYou;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Người ấy'**
  String get checkin_extraPartner;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Bữa này mấy tim?'**
  String get checkin_extraHeartsLabel;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay mấy tim?'**
  String get checkin_extraHeartsMomentLabel;

  /// No description provided for @checkin_extraHeartsValue.
  ///
  /// In vi, this message translates to:
  /// **'{count} tim'**
  String checkin_extraHeartsValue(int count);

  /// Post screen action when the second Couple journey membership slot is open.
  ///
  /// In vi, this message translates to:
  /// **'Mời người ấy tham gia'**
  String get checkin_coupleInvite;

  /// Post screen status when an active partner has not posted on the captured photo’s journey-local date.
  ///
  /// In vi, this message translates to:
  /// **'Chờ người ấy đăng ảnh'**
  String get checkin_coupleWaiting;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Nhập pace dạng phút:giây, ví dụ 5:42.'**
  String get checkin_extraPaceInvalid;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'VD: 5,3'**
  String get checkin_extraKmHint;

  /// Post screen per-skin input.
  ///
  /// In vi, this message translates to:
  /// **'Quãng đường từ 0,1 đến 500 km, một chữ số thập phân'**
  String get checkin_extraKmInvalid;

  /// No description provided for @checkin_details.
  ///
  /// In vi, this message translates to:
  /// **'Chi tiết'**
  String get checkin_details;

  /// No description provided for @checkin_captionLimitReached.
  ///
  /// In vi, this message translates to:
  /// **'Đã đạt giới hạn {max} ký tự'**
  String checkin_captionLimitReached(int max);

  /// No description provided for @checkin_metricLast.
  ///
  /// In vi, this message translates to:
  /// **'Lần trước: {value}'**
  String checkin_metricLast(String value);

  /// No description provided for @checkin_distanceLabel.
  ///
  /// In vi, this message translates to:
  /// **'Quãng đường'**
  String get checkin_distanceLabel;

  /// No description provided for @checkin_paceLabel.
  ///
  /// In vi, this message translates to:
  /// **'Pace (phút : giây)'**
  String get checkin_paceLabel;

  /// No description provided for @checkin_paceMinutes.
  ///
  /// In vi, this message translates to:
  /// **'phút'**
  String get checkin_paceMinutes;

  /// No description provided for @checkin_paceSeconds.
  ///
  /// In vi, this message translates to:
  /// **'giây'**
  String get checkin_paceSeconds;

  /// No description provided for @checkin_paceInvalid.
  ///
  /// In vi, this message translates to:
  /// **'Giây chỉ từ 00 đến 59.'**
  String get checkin_paceInvalid;

  /// No description provided for @checkin_metricWeight.
  ///
  /// In vi, this message translates to:
  /// **'Cân nặng'**
  String get checkin_metricWeight;

  /// No description provided for @checkin_show.
  ///
  /// In vi, this message translates to:
  /// **'Hiện'**
  String get checkin_show;

  /// No description provided for @checkin_paceMinutesInvalid.
  ///
  /// In vi, this message translates to:
  /// **'Phút phải từ 1 trở lên.'**
  String get checkin_paceMinutesInvalid;
}

class _CheckinL10nDelegate extends LocalizationsDelegate<CheckinL10n> {
  const _CheckinL10nDelegate();

  @override
  Future<CheckinL10n> load(Locale locale) {
    return SynchronousFuture<CheckinL10n>(lookupCheckinL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_CheckinL10nDelegate old) => false;
}

CheckinL10n lookupCheckinL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return CheckinL10nEn();
    case 'vi':
      return CheckinL10nVi();
  }

  throw FlutterError(
    'CheckinL10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
