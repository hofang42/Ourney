import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'groups_localizations_en.dart';
import 'groups_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of GroupsL10n
/// returned by `GroupsL10n.of(context)`.
///
/// Applications need to include `GroupsL10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/groups_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: GroupsL10n.localizationsDelegates,
///   supportedLocales: GroupsL10n.supportedLocales,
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
/// be consistent with the languages listed in the GroupsL10n.supportedLocales
/// property.
abstract class GroupsL10n {
  GroupsL10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static GroupsL10n of(BuildContext context) {
    return Localizations.of<GroupsL10n>(context, GroupsL10n)!;
  }

  static const LocalizationsDelegate<GroupsL10n> delegate =
      _GroupsL10nDelegate();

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

  /// No description provided for @groups_memberCount.
  ///
  /// In vi, this message translates to:
  /// **'{count} thành viên'**
  String groups_memberCount(int count);

  /// No description provided for @groups_openSquad.
  ///
  /// In vi, this message translates to:
  /// **'Mở nhóm {name}'**
  String groups_openSquad(String name);

  /// No description provided for @groups_endedPhotos.
  ///
  /// In vi, this message translates to:
  /// **'Hành trình đã kết thúc. Bạn vẫn có thể xem lại ảnh.'**
  String get groups_endedPhotos;

  /// No description provided for @groups_endPhotosMessage.
  ///
  /// In vi, this message translates to:
  /// **'Sau đó, không ai có thể thêm ảnh. Mọi người vẫn có thể xem lại ảnh đã chia sẻ.'**
  String get groups_endPhotosMessage;

  /// No description provided for @groups_wallLoadError.
  ///
  /// In vi, this message translates to:
  /// **'Không tải được nhóm.'**
  String get groups_wallLoadError;

  /// No description provided for @groups_photoBy.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh của {name}'**
  String groups_photoBy(String name);

  /// No description provided for @groups_openPhotoBy.
  ///
  /// In vi, this message translates to:
  /// **'Mở ảnh của {name}'**
  String groups_openPhotoBy(String name);

  /// Title of the groups feature's main screen.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm'**
  String get groups_title;

  /// Top-bar heading of the Squad tab and the group screen fallback: lowercase with a trailing period, like the other tab headings.
  ///
  /// In vi, this message translates to:
  /// **'nhóm.'**
  String get groups_screenTitle;

  /// Button opening the manual invite-code entry (FR-D1).
  ///
  /// In vi, this message translates to:
  /// **'Nhập mã mời'**
  String get groups_joinWithCode;

  /// List section header: running group journeys.
  ///
  /// In vi, this message translates to:
  /// **'Đang chạy'**
  String get groups_activeSection;

  /// List section header: ended or archived group journeys.
  ///
  /// In vi, this message translates to:
  /// **'Đã kết thúc'**
  String get groups_finishedSection;

  /// No description provided for @groups_loadError.
  ///
  /// In vi, this message translates to:
  /// **'Không tải được danh sách nhóm.'**
  String get groups_loadError;

  /// No description provided for @groups_statusEnded.
  ///
  /// In vi, this message translates to:
  /// **'Đã kết thúc'**
  String get groups_statusEnded;

  /// No description provided for @groups_statusArchived.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu trữ'**
  String get groups_statusArchived;

  /// Day N of M of the journey.
  ///
  /// In vi, this message translates to:
  /// **'Ngày {day}/{total}'**
  String groups_dayOf(int day, int total);

  /// Day N of an open-ended journey.
  ///
  /// In vi, this message translates to:
  /// **'Ngày {day}'**
  String groups_dayOpen(int day);

  /// No description provided for @groups_joinTitle.
  ///
  /// In vi, this message translates to:
  /// **'tham gia nhóm.'**
  String get groups_joinTitle;

  /// No description provided for @groups_joinCodeLabel.
  ///
  /// In vi, this message translates to:
  /// **'Mã mời'**
  String get groups_joinCodeLabel;

  /// No description provided for @groups_joinCodeHint.
  ///
  /// In vi, this message translates to:
  /// **'8 chữ cái hoặc chữ số'**
  String get groups_joinCodeHint;

  /// No description provided for @groups_joinInvalidCode.
  ///
  /// In vi, this message translates to:
  /// **'Mã mời gồm đúng 8 chữ cái hoặc chữ số.'**
  String get groups_joinInvalidCode;

  /// Shown on /join/<code> before confirming.
  ///
  /// In vi, this message translates to:
  /// **'Bạn được mời vào một hành trình nhóm'**
  String get groups_joinPreviewTitle;

  /// FR-D2 + late-join rule (SRS 3.1).
  ///
  /// In vi, this message translates to:
  /// **'Tiến độ của bạn tính từ ngày tham gia, và bạn vẫn xem được lịch sử của nhóm.'**
  String get groups_joinRules;

  /// No description provided for @groups_joinButton.
  ///
  /// In vi, this message translates to:
  /// **'Tham gia'**
  String get groups_joinButton;

  /// No description provided for @groups_joinLater.
  ///
  /// In vi, this message translates to:
  /// **'Để sau'**
  String get groups_joinLater;

  /// No description provided for @groups_errorNotFound.
  ///
  /// In vi, this message translates to:
  /// **'Không có nhóm nào dùng mã này. Có thể chủ nhóm đã đổi mã, hãy xin mã mới nhé.'**
  String get groups_errorNotFound;

  /// No description provided for @groups_errorFull.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm đã đầy.'**
  String get groups_errorFull;

  /// Shown when a full squad's capacity is known.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm này đã đủ {capacity} thành viên.'**
  String groups_errorFullCapacity(int capacity);

  /// No description provided for @groups_checkCapacity.
  ///
  /// In vi, this message translates to:
  /// **'Kiểm tra chỗ trống'**
  String get groups_checkCapacity;

  /// No description provided for @groups_errorBlocked.
  ///
  /// In vi, this message translates to:
  /// **'Bạn không thể tham gia nhóm này.'**
  String get groups_errorBlocked;

  /// No description provided for @groups_errorEnded.
  ///
  /// In vi, this message translates to:
  /// **'Hành trình này đã kết thúc.'**
  String get groups_errorEnded;

  /// No description provided for @groups_errorSyncPending.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh vẫn đang tải lên, thử lại sau ít phút.'**
  String get groups_errorSyncPending;

  /// No description provided for @groups_errorForbidden.
  ///
  /// In vi, this message translates to:
  /// **'Bạn không có quyền làm việc này.'**
  String get groups_errorForbidden;

  /// No description provided for @groups_errorNotAlone.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm vẫn còn thành viên khác. Hãy kết thúc hành trình thay vì xóa.'**
  String get groups_errorNotAlone;

  /// No description provided for @groups_errorInvalid.
  ///
  /// In vi, this message translates to:
  /// **'Không thể thực hiện thao tác này.'**
  String get groups_errorInvalid;

  /// Consistency summary (FR-D3/D5).
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay {done}/{total} người đã check-in'**
  String groups_todayHeader(int done, int total);

  /// No description provided for @groups_doneSection.
  ///
  /// In vi, this message translates to:
  /// **'Đã check-in hôm nay'**
  String get groups_doneSection;

  /// No description provided for @groups_pendingSection.
  ///
  /// In vi, this message translates to:
  /// **'Chưa check-in hôm nay'**
  String get groups_pendingSection;

  /// Member row status (icon + text, not color only).
  ///
  /// In vi, this message translates to:
  /// **'Xong hôm nay'**
  String get groups_statusDone;

  /// No description provided for @groups_statusPending.
  ///
  /// In vi, this message translates to:
  /// **'Chưa check-in'**
  String get groups_statusPending;

  /// Marks the caller's own row.
  ///
  /// In vi, this message translates to:
  /// **'Bạn'**
  String get groups_you;

  /// No description provided for @groups_ownerBadge.
  ///
  /// In vi, this message translates to:
  /// **'Chủ nhóm'**
  String get groups_ownerBadge;

  /// Caption under a member's latest (older) photo.
  ///
  /// In vi, this message translates to:
  /// **'Ảnh gần nhất: {date}'**
  String groups_latestPhoto(String date);

  /// No description provided for @groups_noPhotoYet.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có check-in nào'**
  String get groups_noPhotoYet;

  /// No description provided for @groups_endedBanner.
  ///
  /// In vi, this message translates to:
  /// **'Hành trình đã kết thúc. Ảnh và chuỗi chỉ còn để xem.'**
  String get groups_endedBanner;

  /// No description provided for @groups_notFoundTitle.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy nhóm'**
  String get groups_notFoundTitle;

  /// No description provided for @groups_notMember.
  ///
  /// In vi, this message translates to:
  /// **'Bạn không còn là thành viên của nhóm này.'**
  String get groups_notMember;

  /// No description provided for @groups_todayLoadError.
  ///
  /// In vi, this message translates to:
  /// **'Không tải được hoạt động hôm nay.'**
  String get groups_todayLoadError;

  /// No description provided for @groups_openTimeline.
  ///
  /// In vi, this message translates to:
  /// **'Dòng thời gian của tôi'**
  String get groups_openTimeline;

  /// Tooltip of the invite button.
  ///
  /// In vi, this message translates to:
  /// **'Mời bạn'**
  String get groups_invite;

  /// Tooltip of an overflow menu.
  ///
  /// In vi, this message translates to:
  /// **'Thêm thao tác'**
  String get groups_moreActions;

  /// Tooltip of a member's overflow menu.
  ///
  /// In vi, this message translates to:
  /// **'Thao tác với {name}'**
  String groups_memberActions(String name);

  /// Screen-reader label of a reaction button (FR-D4).
  ///
  /// In vi, this message translates to:
  /// **'Thả {emoji}, {count} lượt'**
  String groups_reactSemantics(String emoji, int count);

  /// No description provided for @groups_actionRotate.
  ///
  /// In vi, this message translates to:
  /// **'Đổi mã mời'**
  String get groups_actionRotate;

  /// No description provided for @groups_rotateTitle.
  ///
  /// In vi, this message translates to:
  /// **'Đổi mã mời?'**
  String get groups_rotateTitle;

  /// No description provided for @groups_rotateMessage.
  ///
  /// In vi, this message translates to:
  /// **'Mã và link hiện tại sẽ hết hiệu lực. Thành viên đang ở trong nhóm vẫn giữ nguyên.'**
  String get groups_rotateMessage;

  /// No description provided for @groups_rotateDone.
  ///
  /// In vi, this message translates to:
  /// **'Đã tạo mã mời mới.'**
  String get groups_rotateDone;

  /// No description provided for @groups_actionEnd.
  ///
  /// In vi, this message translates to:
  /// **'Kết thúc hành trình'**
  String get groups_actionEnd;

  /// No description provided for @groups_endTitle.
  ///
  /// In vi, this message translates to:
  /// **'Kết thúc hành trình cho cả nhóm?'**
  String get groups_endTitle;

  /// No description provided for @groups_endMessage.
  ///
  /// In vi, this message translates to:
  /// **'Sau đó không ai check-in được nữa. Ảnh và chuỗi vẫn còn để mọi người xem lại.'**
  String get groups_endMessage;

  /// No description provided for @groups_actionDelete.
  ///
  /// In vi, this message translates to:
  /// **'Xóa hành trình'**
  String get groups_actionDelete;

  /// No description provided for @groups_deleteTitle.
  ///
  /// In vi, this message translates to:
  /// **'Xóa hành trình nhóm này?'**
  String get groups_deleteTitle;

  /// No description provided for @groups_deleteMessage.
  ///
  /// In vi, this message translates to:
  /// **'Bạn là thành viên duy nhất. Hành trình và ảnh của bạn sẽ bị xóa vĩnh viễn.'**
  String get groups_deleteMessage;

  /// No description provided for @groups_actionLeave.
  ///
  /// In vi, this message translates to:
  /// **'Rời nhóm'**
  String get groups_actionLeave;

  /// No description provided for @groups_leaveTitle.
  ///
  /// In vi, this message translates to:
  /// **'Rời nhóm này?'**
  String get groups_leaveTitle;

  /// SRS 3.1: leaving hides the member's check-ins.
  ///
  /// In vi, this message translates to:
  /// **'Các check-in của bạn sẽ bị ẩn khỏi nhóm. Nếu tham gia lại bằng mã mời, chúng sẽ hiện lại.'**
  String get groups_leaveMessage;

  /// No description provided for @groups_leaveOwnerNote.
  ///
  /// In vi, this message translates to:
  /// **'Nếu còn thành viên đủ điều kiện, người tham gia sớm nhất sẽ trở thành chủ nhóm. Nếu không, hành trình sẽ được lưu trữ.'**
  String get groups_leaveOwnerNote;

  /// No description provided for @groups_wallRefreshError.
  ///
  /// In vi, this message translates to:
  /// **'Chưa cập nhật được tường nhóm. Bạn đang xem ảnh đã tải lần trước.'**
  String get groups_wallRefreshError;

  /// No description provided for @groups_leftDone.
  ///
  /// In vi, this message translates to:
  /// **'Bạn đã rời nhóm.'**
  String get groups_leftDone;

  /// No description provided for @groups_actionRemove.
  ///
  /// In vi, this message translates to:
  /// **'Xóa khỏi nhóm'**
  String get groups_actionRemove;

  /// No description provided for @groups_removeTitle.
  ///
  /// In vi, this message translates to:
  /// **'Xóa {name} khỏi nhóm?'**
  String groups_removeTitle(String name);

  /// No description provided for @groups_removeMessage.
  ///
  /// In vi, this message translates to:
  /// **'Check-in của người này sẽ bị ẩn khỏi nhóm. Họ vẫn có thể tham gia lại bằng mã mời nếu bạn không đổi mã.'**
  String get groups_removeMessage;

  /// No description provided for @groups_removedDone.
  ///
  /// In vi, this message translates to:
  /// **'Đã xóa {name} khỏi nhóm.'**
  String groups_removedDone(String name);

  /// Member menu entry; the flow belongs to the safety feature.
  ///
  /// In vi, this message translates to:
  /// **'Báo cáo'**
  String get groups_actionReport;

  /// Member menu entry; the flow belongs to the safety feature.
  ///
  /// In vi, this message translates to:
  /// **'Chặn'**
  String get groups_actionBlock;

  /// No description provided for @groups_inviteTitle.
  ///
  /// In vi, this message translates to:
  /// **'mời bạn bè.'**
  String get groups_inviteTitle;

  /// No description provided for @groups_inviteMessage.
  ///
  /// In vi, this message translates to:
  /// **'Gửi mã hoặc link cho bạn bè. Nhóm tối đa 10 người.'**
  String get groups_inviteMessage;

  /// No description provided for @groups_copyCode.
  ///
  /// In vi, this message translates to:
  /// **'Sao chép mã'**
  String get groups_copyCode;

  /// No description provided for @groups_copied.
  ///
  /// In vi, this message translates to:
  /// **'Đã sao chép mã mời.'**
  String get groups_copied;

  /// No description provided for @groups_shareLink.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ link'**
  String get groups_shareLink;

  /// Text sent through the share sheet.
  ///
  /// In vi, this message translates to:
  /// **'Cùng mình theo hành trình \"{title}\" trên Ourney: {link} (mã mời {code})'**
  String groups_shareText(String title, String link, String code);

  /// No description provided for @groups_qrSemantics.
  ///
  /// In vi, this message translates to:
  /// **'Mã QR của link mời'**
  String get groups_qrSemantics;

  /// No description provided for @groups_noInviteCode.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm chưa có mã mời.'**
  String get groups_noInviteCode;

  /// No description provided for @groups_inviteClosed.
  ///
  /// In vi, this message translates to:
  /// **'Hành trình đã kết thúc nên không mời thêm được.'**
  String get groups_inviteClosed;

  /// Join preview: owner line.
  ///
  /// In vi, this message translates to:
  /// **'Chủ nhóm: {name}'**
  String groups_previewOwner(String name);

  /// No description provided for @groups_previewMembers.
  ///
  /// In vi, this message translates to:
  /// **'Thành viên'**
  String get groups_previewMembers;

  /// Join preview: headcount.
  ///
  /// In vi, this message translates to:
  /// **'{count}/{max} người'**
  String groups_previewMembersValue(int count, int max);

  /// No description provided for @groups_previewDuration.
  ///
  /// In vi, this message translates to:
  /// **'Thời lượng'**
  String get groups_previewDuration;

  /// Join preview: journey length.
  ///
  /// In vi, this message translates to:
  /// **'{days} ngày'**
  String groups_previewDurationValue(int days);

  /// No description provided for @groups_previewDurationOpen.
  ///
  /// In vi, this message translates to:
  /// **'Không giới hạn'**
  String get groups_previewDurationOpen;

  /// No description provided for @groups_previewProgress.
  ///
  /// In vi, this message translates to:
  /// **'Tiến độ'**
  String get groups_previewProgress;

  /// Join preview: current day.
  ///
  /// In vi, this message translates to:
  /// **'Ngày {day}/{total}'**
  String groups_previewProgressValue(int day, int total);

  /// Join preview: current day, open-ended.
  ///
  /// In vi, this message translates to:
  /// **'Ngày {day}'**
  String groups_previewProgressOpen(int day);

  /// No description provided for @groups_previewPrivate.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm này không có link công khai. Chỉ người có mã mới vào được.'**
  String get groups_previewPrivate;

  /// No description provided for @groups_previewAlreadyMember.
  ///
  /// In vi, this message translates to:
  /// **'Bạn đã ở trong nhóm này.'**
  String get groups_previewAlreadyMember;

  /// No description provided for @groups_previewOpenGroup.
  ///
  /// In vi, this message translates to:
  /// **'Mở nhóm'**
  String get groups_previewOpenGroup;

  /// No description provided for @groups_previewLoading.
  ///
  /// In vi, this message translates to:
  /// **'Đang tìm nhóm…'**
  String get groups_previewLoading;

  /// No description provided for @groups_errorRateLimited.
  ///
  /// In vi, this message translates to:
  /// **'Bạn thử quá nhiều lần. Chờ một lát rồi thử lại nhé.'**
  String get groups_errorRateLimited;

  /// No description provided for @groups_inviteSheetTitle.
  ///
  /// In vi, this message translates to:
  /// **'Mời theo tên người dùng'**
  String get groups_inviteSheetTitle;

  /// No description provided for @groups_inviteHandleLabel.
  ///
  /// In vi, this message translates to:
  /// **'Tên người dùng'**
  String get groups_inviteHandleLabel;

  /// No description provided for @groups_inviteSend.
  ///
  /// In vi, this message translates to:
  /// **'Gửi lời mời'**
  String get groups_inviteSend;

  /// No description provided for @groups_inviteSent.
  ///
  /// In vi, this message translates to:
  /// **'Đã gửi lời mời'**
  String get groups_inviteSent;

  /// No description provided for @groups_invitePendingTitle.
  ///
  /// In vi, this message translates to:
  /// **'Đã gửi, chờ phản hồi'**
  String get groups_invitePendingTitle;

  /// No description provided for @groups_invitePendingEmpty.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có lời mời nào đang chờ.'**
  String get groups_invitePendingEmpty;

  /// No description provided for @groups_inviteRevoke.
  ///
  /// In vi, this message translates to:
  /// **'Thu hồi'**
  String get groups_inviteRevoke;

  /// No description provided for @groups_inviteRevoked.
  ///
  /// In vi, this message translates to:
  /// **'Đã thu hồi lời mời'**
  String get groups_inviteRevoked;

  /// No description provided for @groups_inviteShareCode.
  ///
  /// In vi, this message translates to:
  /// **'Chia sẻ mã mời'**
  String get groups_inviteShareCode;

  /// No description provided for @groups_inviteNeedsHandle.
  ///
  /// In vi, this message translates to:
  /// **'Hãy nhập tên người dùng.'**
  String get groups_inviteNeedsHandle;

  /// No description provided for @groups_codeLabel.
  ///
  /// In vi, this message translates to:
  /// **'Mã mời'**
  String get groups_codeLabel;

  /// No description provided for @groups_codeHint.
  ///
  /// In vi, this message translates to:
  /// **'Mã gồm 8 ký tự'**
  String get groups_codeHint;

  /// No description provided for @groups_pasteCode.
  ///
  /// In vi, this message translates to:
  /// **'Dán'**
  String get groups_pasteCode;

  /// No description provided for @groups_pasteNoCode.
  ///
  /// In vi, this message translates to:
  /// **'Clipboard không có mã mời'**
  String get groups_pasteNoCode;

  /// No description provided for @groups_joinAction.
  ///
  /// In vi, this message translates to:
  /// **'Tham gia'**
  String get groups_joinAction;

  /// No description provided for @groups_todayHeading.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay'**
  String get groups_todayHeading;

  /// No description provided for @groups_checkedInCount.
  ///
  /// In vi, this message translates to:
  /// **'{done}/{total} đã check-in'**
  String groups_checkedInCount(int done, int total);

  /// No description provided for @groups_memberWaiting.
  ///
  /// In vi, this message translates to:
  /// **'chưa'**
  String get groups_memberWaiting;

  /// No description provided for @groups_openTodayOf.
  ///
  /// In vi, this message translates to:
  /// **'Mở nhóm hôm nay của {name}'**
  String groups_openTodayOf(String name);

  /// No description provided for @groups_pendingInvitesHeading.
  ///
  /// In vi, this message translates to:
  /// **'Lời mời vào nhóm'**
  String get groups_pendingInvitesHeading;

  /// No description provided for @groups_inviteLine.
  ///
  /// In vi, this message translates to:
  /// **'{inviter} mời bạn vào {title}'**
  String groups_inviteLine(String inviter, String title);

  /// No description provided for @groups_inviteAccept.
  ///
  /// In vi, this message translates to:
  /// **'Tham gia'**
  String get groups_inviteAccept;

  /// No description provided for @groups_inviteSkip.
  ///
  /// In vi, this message translates to:
  /// **'Bỏ qua'**
  String get groups_inviteSkip;

  /// No description provided for @groups_memberReport.
  ///
  /// In vi, this message translates to:
  /// **'Báo cáo người dùng'**
  String get groups_memberReport;

  /// No description provided for @groups_memberBlock.
  ///
  /// In vi, this message translates to:
  /// **'Chặn'**
  String get groups_memberBlock;

  /// No description provided for @groups_memberHandle.
  ///
  /// In vi, this message translates to:
  /// **'@{username}'**
  String groups_memberHandle(String username);

  /// No description provided for @groups_memberCheckedAt.
  ///
  /// In vi, this message translates to:
  /// **'Đã check-in lúc {time}'**
  String groups_memberCheckedAt(String time);

  /// No description provided for @groups_memberNotYetToday.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay chưa check-in'**
  String get groups_memberNotYetToday;

  /// No description provided for @groups_memberStreak.
  ///
  /// In vi, this message translates to:
  /// **'{count} ngày liên tiếp'**
  String groups_memberStreak(int count);

  /// No description provided for @groups_memberCheckInNow.
  ///
  /// In vi, this message translates to:
  /// **'Check-in ngay'**
  String get groups_memberCheckInNow;

  /// No description provided for @groups_memberAddPhoto.
  ///
  /// In vi, this message translates to:
  /// **'Thêm ảnh'**
  String get groups_memberAddPhoto;

  /// No description provided for @groups_overflowMore.
  ///
  /// In vi, this message translates to:
  /// **'+{count}'**
  String groups_overflowMore(int count);

  /// No description provided for @groups_emptyCardTitle.
  ///
  /// In vi, this message translates to:
  /// **'chưa có nhóm nào.'**
  String get groups_emptyCardTitle;

  /// No description provided for @groups_emptyCardBody.
  ///
  /// In vi, this message translates to:
  /// **'Nhập mã mời để vào nhóm hoặc tạo hành trình nhóm.'**
  String get groups_emptyCardBody;

  /// No description provided for @groups_wallUpdated.
  ///
  /// In vi, this message translates to:
  /// **'Cập nhật lúc {time}'**
  String groups_wallUpdated(String time);

  /// No description provided for @groups_wallWaiting.
  ///
  /// In vi, this message translates to:
  /// **'{name} · CHƯA CHỤP'**
  String groups_wallWaiting(String name);

  /// No description provided for @groups_quietTitle.
  ///
  /// In vi, this message translates to:
  /// **'Nhóm hôm nay.'**
  String get groups_quietTitle;

  /// No description provided for @groups_quietIntro.
  ///
  /// In vi, this message translates to:
  /// **'Xếp theo tên, không theo kết quả.'**
  String get groups_quietIntro;

  /// No description provided for @groups_quietDone.
  ///
  /// In vi, this message translates to:
  /// **'Đã chụp {time}'**
  String groups_quietDone(String time);

  /// No description provided for @groups_quietNotYet.
  ///
  /// In vi, this message translates to:
  /// **'Chưa chụp'**
  String get groups_quietNotYet;

  /// No description provided for @groups_quietSteady.
  ///
  /// In vi, this message translates to:
  /// **'đều đặn {count}/7'**
  String groups_quietSteady(int count);

  /// No description provided for @groups_quietShow.
  ///
  /// In vi, this message translates to:
  /// **'Xem ảnh'**
  String get groups_quietShow;

  /// No description provided for @groups_quietHide.
  ///
  /// In vi, this message translates to:
  /// **'Ẩn ảnh'**
  String get groups_quietHide;

  /// No description provided for @groups_quietFooter.
  ///
  /// In vi, this message translates to:
  /// **'Không ai bị so cân. Chỉ đếm sự đều đặn.'**
  String get groups_quietFooter;

  /// No description provided for @groups_memoryTitle.
  ///
  /// In vi, this message translates to:
  /// **'HÔM NAY · {done}/{total} ĐÃ CÓ KHUNG'**
  String groups_memoryTitle(int done, int total);

  /// No description provided for @groups_memoryFrame.
  ///
  /// In vi, this message translates to:
  /// **'{name} · {time}'**
  String groups_memoryFrame(String name, String time);

  /// No description provided for @groups_memoryMissing.
  ///
  /// In vi, this message translates to:
  /// **'{name} · CHƯA CÓ KHUNG'**
  String groups_memoryMissing(String name);

  /// No description provided for @groups_coupleTitle.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay của hai đứa'**
  String get groups_coupleTitle;

  /// No description provided for @groups_coupleDone.
  ///
  /// In vi, this message translates to:
  /// **'{name} · đã chụp {time}'**
  String groups_coupleDone(String name, String time);

  /// No description provided for @groups_coupleCheckedIn.
  ///
  /// In vi, this message translates to:
  /// **'{name} · đã check-in'**
  String groups_coupleCheckedIn(String name);

  /// No description provided for @groups_coupleWaiting.
  ///
  /// In vi, this message translates to:
  /// **'{name} · đang chờ'**
  String groups_coupleWaiting(String name);

  /// No description provided for @groups_flexerTitle.
  ///
  /// In vi, this message translates to:
  /// **'{done}/{total} ĐÃ CHẠY'**
  String groups_flexerTitle(int done, int total);

  /// No description provided for @groups_flexerDone.
  ///
  /// In vi, this message translates to:
  /// **'Đã chạy · {time}'**
  String groups_flexerDone(String time);

  /// No description provided for @groups_flexerPending.
  ///
  /// In vi, this message translates to:
  /// **'CHƯA CHẠY'**
  String get groups_flexerPending;

  /// No description provided for @groups_flexerTrainedTitle.
  ///
  /// In vi, this message translates to:
  /// **'{done}/{total} ĐÃ TẬP'**
  String groups_flexerTrainedTitle(int done, int total);

  /// No description provided for @groups_flexerTrainedDone.
  ///
  /// In vi, this message translates to:
  /// **'Đã tập · {time}'**
  String groups_flexerTrainedDone(String time);

  /// No description provided for @groups_flexerTrainedPending.
  ///
  /// In vi, this message translates to:
  /// **'CHƯA TẬP'**
  String get groups_flexerTrainedPending;

  /// No description provided for @groups_minimalTitle.
  ///
  /// In vi, this message translates to:
  /// **'{done}/{total} ĐÃ XONG'**
  String groups_minimalTitle(int done, int total);

  /// No description provided for @groups_minimalPending.
  ///
  /// In vi, this message translates to:
  /// **'CHƯA'**
  String get groups_minimalPending;

  /// Confirm sheet title before revoking a pending invite.
  ///
  /// In vi, this message translates to:
  /// **'Thu hồi lời mời?'**
  String get groups_inviteRevokeTitle;

  /// Confirm sheet body before revoking a pending invite.
  ///
  /// In vi, this message translates to:
  /// **'Người được mời sẽ không thể dùng lời mời này nữa.'**
  String get groups_inviteRevokeMessage;

  /// Flexer wall stat: distance.
  ///
  /// In vi, this message translates to:
  /// **'{km} KM'**
  String groups_flexerKm(String km);

  /// Flexer wall stat: distance and pace.
  ///
  /// In vi, this message translates to:
  /// **'{km} KM · {pace} /KM'**
  String groups_flexerKmPace(String km, String pace);
}

class _GroupsL10nDelegate extends LocalizationsDelegate<GroupsL10n> {
  const _GroupsL10nDelegate();

  @override
  Future<GroupsL10n> load(Locale locale) {
    return SynchronousFuture<GroupsL10n>(lookupGroupsL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_GroupsL10nDelegate old) => false;
}

GroupsL10n lookupGroupsL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return GroupsL10nEn();
    case 'vi':
      return GroupsL10nVi();
  }

  throw FlutterError(
    'GroupsL10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
