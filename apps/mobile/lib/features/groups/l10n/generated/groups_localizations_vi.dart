// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'groups_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class GroupsL10nVi extends GroupsL10n {
  GroupsL10nVi([String locale = 'vi']) : super(locale);

  @override
  String groups_memberCount(int count) {
    return '$count thành viên';
  }

  @override
  String groups_openSquad(String name) {
    return 'Mở nhóm $name';
  }

  @override
  String get groups_endedPhotos =>
      'Hành trình đã kết thúc. Bạn vẫn có thể xem lại ảnh.';

  @override
  String get groups_endPhotosMessage =>
      'Sau đó, không ai có thể thêm ảnh. Mọi người vẫn có thể xem lại ảnh đã chia sẻ.';

  @override
  String get groups_wallLoadError => 'Không tải được nhóm.';

  @override
  String groups_photoBy(String name) {
    return 'Ảnh của $name';
  }

  @override
  String groups_openPhotoBy(String name) {
    return 'Mở ảnh của $name';
  }

  @override
  String get groups_title => 'Nhóm';

  @override
  String get groups_screenTitle => 'nhóm.';

  @override
  String get groups_joinWithCode => 'Nhập mã mời';

  @override
  String get groups_activeSection => 'Đang chạy';

  @override
  String get groups_finishedSection => 'Đã kết thúc';

  @override
  String get groups_loadError => 'Không tải được danh sách nhóm.';

  @override
  String get groups_statusEnded => 'Đã kết thúc';

  @override
  String get groups_statusArchived => 'Đã lưu trữ';

  @override
  String groups_dayOf(int day, int total) {
    return 'Ngày $day/$total';
  }

  @override
  String groups_dayOpen(int day) {
    return 'Ngày $day';
  }

  @override
  String get groups_joinTitle => 'tham gia nhóm.';

  @override
  String get groups_joinCodeLabel => 'Mã mời';

  @override
  String get groups_joinCodeHint => '8 chữ cái hoặc chữ số';

  @override
  String get groups_joinInvalidCode => 'Mã mời gồm đúng 8 chữ cái hoặc chữ số.';

  @override
  String get groups_joinPreviewTitle => 'Bạn được mời vào một hành trình nhóm';

  @override
  String get groups_joinRules =>
      'Tiến độ của bạn tính từ ngày tham gia, và bạn vẫn xem được lịch sử của nhóm.';

  @override
  String get groups_joinButton => 'Tham gia';

  @override
  String get groups_joinLater => 'Để sau';

  @override
  String get groups_errorNotFound =>
      'Không có nhóm nào dùng mã này. Có thể chủ nhóm đã đổi mã, hãy xin mã mới nhé.';

  @override
  String get groups_errorFull => 'Nhóm đã đầy.';

  @override
  String groups_errorFullCapacity(int capacity) {
    return 'Nhóm này đã đủ $capacity thành viên.';
  }

  @override
  String get groups_checkCapacity => 'Kiểm tra chỗ trống';

  @override
  String get groups_errorBlocked => 'Bạn không thể tham gia nhóm này.';

  @override
  String get groups_errorEnded => 'Hành trình này đã kết thúc.';

  @override
  String get groups_errorSyncPending =>
      'Ảnh vẫn đang tải lên, thử lại sau ít phút.';

  @override
  String get groups_errorForbidden => 'Bạn không có quyền làm việc này.';

  @override
  String get groups_errorNotAlone =>
      'Nhóm vẫn còn thành viên khác. Hãy kết thúc hành trình thay vì xóa.';

  @override
  String get groups_errorInvalid => 'Không thể thực hiện thao tác này.';

  @override
  String groups_todayHeader(int done, int total) {
    return 'Hôm nay $done/$total người đã check-in';
  }

  @override
  String get groups_doneSection => 'Đã check-in hôm nay';

  @override
  String get groups_pendingSection => 'Chưa check-in hôm nay';

  @override
  String get groups_statusDone => 'Xong hôm nay';

  @override
  String get groups_statusPending => 'Chưa check-in';

  @override
  String get groups_you => 'Bạn';

  @override
  String get groups_ownerBadge => 'Chủ nhóm';

  @override
  String groups_latestPhoto(String date) {
    return 'Ảnh gần nhất: $date';
  }

  @override
  String get groups_noPhotoYet => 'Chưa có check-in nào';

  @override
  String get groups_endedBanner =>
      'Hành trình đã kết thúc. Ảnh và chuỗi chỉ còn để xem.';

  @override
  String get groups_notFoundTitle => 'Không tìm thấy nhóm';

  @override
  String get groups_notMember => 'Bạn không còn là thành viên của nhóm này.';

  @override
  String get groups_todayLoadError => 'Không tải được hoạt động hôm nay.';

  @override
  String get groups_openTimeline => 'Dòng thời gian của tôi';

  @override
  String get groups_invite => 'Mời bạn';

  @override
  String get groups_moreActions => 'Thêm thao tác';

  @override
  String groups_memberActions(String name) {
    return 'Thao tác với $name';
  }

  @override
  String groups_reactSemantics(String emoji, int count) {
    return 'Thả $emoji, $count lượt';
  }

  @override
  String get groups_actionRotate => 'Đổi mã mời';

  @override
  String get groups_rotateTitle => 'Đổi mã mời?';

  @override
  String get groups_rotateMessage =>
      'Mã và link hiện tại sẽ hết hiệu lực. Thành viên đang ở trong nhóm vẫn giữ nguyên.';

  @override
  String get groups_rotateDone => 'Đã tạo mã mời mới.';

  @override
  String get groups_actionEnd => 'Kết thúc hành trình';

  @override
  String get groups_endTitle => 'Kết thúc hành trình cho cả nhóm?';

  @override
  String get groups_endMessage =>
      'Sau đó không ai check-in được nữa. Ảnh và chuỗi vẫn còn để mọi người xem lại.';

  @override
  String get groups_actionDelete => 'Xóa hành trình';

  @override
  String get groups_deleteTitle => 'Xóa hành trình nhóm này?';

  @override
  String get groups_deleteMessage =>
      'Bạn là thành viên duy nhất. Hành trình và ảnh của bạn sẽ bị xóa vĩnh viễn.';

  @override
  String get groups_actionLeave => 'Rời nhóm';

  @override
  String get groups_leaveTitle => 'Rời nhóm này?';

  @override
  String get groups_leaveMessage =>
      'Các check-in của bạn sẽ bị ẩn khỏi nhóm. Nếu tham gia lại bằng mã mời, chúng sẽ hiện lại.';

  @override
  String get groups_leaveOwnerNote =>
      'Nếu còn thành viên đủ điều kiện, người tham gia sớm nhất sẽ trở thành chủ nhóm. Nếu không, hành trình sẽ được lưu trữ.';

  @override
  String get groups_wallRefreshError =>
      'Chưa cập nhật được tường nhóm. Bạn đang xem ảnh đã tải lần trước.';

  @override
  String get groups_leftDone => 'Bạn đã rời nhóm.';

  @override
  String get groups_actionRemove => 'Xóa khỏi nhóm';

  @override
  String groups_removeTitle(String name) {
    return 'Xóa $name khỏi nhóm?';
  }

  @override
  String get groups_removeMessage =>
      'Check-in của người này sẽ bị ẩn khỏi nhóm. Họ vẫn có thể tham gia lại bằng mã mời nếu bạn không đổi mã.';

  @override
  String groups_removedDone(String name) {
    return 'Đã xóa $name khỏi nhóm.';
  }

  @override
  String get groups_actionReport => 'Báo cáo';

  @override
  String get groups_actionBlock => 'Chặn';

  @override
  String get groups_inviteTitle => 'mời bạn bè.';

  @override
  String get groups_inviteMessage =>
      'Gửi mã hoặc link cho bạn bè. Nhóm tối đa 10 người.';

  @override
  String get groups_copyCode => 'Sao chép mã';

  @override
  String get groups_copied => 'Đã sao chép mã mời.';

  @override
  String get groups_shareLink => 'Chia sẻ link';

  @override
  String groups_shareText(String title, String link, String code) {
    return 'Cùng mình theo hành trình \"$title\" trên Ourney: $link (mã mời $code)';
  }

  @override
  String get groups_qrSemantics => 'Mã QR của link mời';

  @override
  String get groups_noInviteCode => 'Nhóm chưa có mã mời.';

  @override
  String get groups_inviteClosed =>
      'Hành trình đã kết thúc nên không mời thêm được.';

  @override
  String groups_previewOwner(String name) {
    return 'Chủ nhóm: $name';
  }

  @override
  String get groups_previewMembers => 'Thành viên';

  @override
  String groups_previewMembersValue(int count, int max) {
    return '$count/$max người';
  }

  @override
  String get groups_previewDuration => 'Thời lượng';

  @override
  String groups_previewDurationValue(int days) {
    return '$days ngày';
  }

  @override
  String get groups_previewDurationOpen => 'Không giới hạn';

  @override
  String get groups_previewProgress => 'Tiến độ';

  @override
  String groups_previewProgressValue(int day, int total) {
    return 'Ngày $day/$total';
  }

  @override
  String groups_previewProgressOpen(int day) {
    return 'Ngày $day';
  }

  @override
  String get groups_previewPrivate =>
      'Nhóm này không có link công khai. Chỉ người có mã mới vào được.';

  @override
  String get groups_previewAlreadyMember => 'Bạn đã ở trong nhóm này.';

  @override
  String get groups_previewOpenGroup => 'Mở nhóm';

  @override
  String get groups_previewLoading => 'Đang tìm nhóm…';

  @override
  String get groups_errorRateLimited =>
      'Bạn thử quá nhiều lần. Chờ một lát rồi thử lại nhé.';

  @override
  String get groups_inviteSheetTitle => 'Mời theo tên người dùng';

  @override
  String get groups_inviteHandleLabel => 'Tên người dùng';

  @override
  String get groups_inviteSend => 'Gửi lời mời';

  @override
  String get groups_inviteSent => 'Đã gửi lời mời';

  @override
  String get groups_invitePendingTitle => 'Đã gửi, chờ phản hồi';

  @override
  String get groups_invitePendingEmpty => 'Chưa có lời mời nào đang chờ.';

  @override
  String get groups_inviteRevoke => 'Thu hồi';

  @override
  String get groups_inviteRevoked => 'Đã thu hồi lời mời';

  @override
  String get groups_inviteShareCode => 'Chia sẻ mã mời';

  @override
  String get groups_inviteNeedsHandle => 'Hãy nhập tên người dùng.';

  @override
  String get groups_codeLabel => 'Mã mời';

  @override
  String get groups_codeHint => 'Mã gồm 8 ký tự';

  @override
  String get groups_pasteCode => 'Dán';

  @override
  String get groups_pasteNoCode => 'Clipboard không có mã mời';

  @override
  String get groups_joinAction => 'Tham gia';

  @override
  String get groups_todayHeading => 'Hôm nay';

  @override
  String groups_checkedInCount(int done, int total) {
    return '$done/$total đã check-in';
  }

  @override
  String get groups_memberWaiting => 'chưa';

  @override
  String groups_openTodayOf(String name) {
    return 'Mở nhóm hôm nay của $name';
  }

  @override
  String get groups_pendingInvitesHeading => 'Lời mời vào nhóm';

  @override
  String groups_inviteLine(String inviter, String title) {
    return '$inviter mời bạn vào $title';
  }

  @override
  String get groups_inviteAccept => 'Tham gia';

  @override
  String get groups_inviteSkip => 'Bỏ qua';

  @override
  String get groups_memberReport => 'Báo cáo người dùng';

  @override
  String get groups_memberBlock => 'Chặn';

  @override
  String groups_memberHandle(String username) {
    return '@$username';
  }

  @override
  String groups_memberCheckedAt(String time) {
    return 'Đã check-in lúc $time';
  }

  @override
  String get groups_memberNotYetToday => 'Hôm nay chưa check-in';

  @override
  String groups_memberStreak(int count) {
    return '$count ngày liên tiếp';
  }

  @override
  String get groups_memberCheckInNow => 'Check-in ngay';

  @override
  String get groups_memberAddPhoto => 'Thêm ảnh';

  @override
  String groups_overflowMore(int count) {
    return '+$count';
  }

  @override
  String get groups_emptyCardTitle => 'chưa có nhóm nào.';

  @override
  String get groups_emptyCardBody =>
      'Nhập mã mời để vào nhóm hoặc tạo hành trình nhóm.';

  @override
  String groups_wallUpdated(String time) {
    return 'Cập nhật lúc $time';
  }

  @override
  String groups_wallWaiting(String name) {
    return '$name · CHƯA CHỤP';
  }

  @override
  String get groups_quietTitle => 'Nhóm hôm nay.';

  @override
  String get groups_quietIntro => 'Xếp theo tên, không theo kết quả.';

  @override
  String groups_quietDone(String time) {
    return 'Đã chụp $time';
  }

  @override
  String get groups_quietNotYet => 'Chưa chụp';

  @override
  String groups_quietSteady(int count) {
    return 'đều đặn $count/7';
  }

  @override
  String get groups_quietShow => 'Xem ảnh';

  @override
  String get groups_quietHide => 'Ẩn ảnh';

  @override
  String get groups_quietFooter => 'Không ai bị so cân. Chỉ đếm sự đều đặn.';

  @override
  String groups_memoryTitle(int done, int total) {
    return 'HÔM NAY · $done/$total ĐÃ CÓ KHUNG';
  }

  @override
  String groups_memoryFrame(String name, String time) {
    return '$name · $time';
  }

  @override
  String groups_memoryMissing(String name) {
    return '$name · CHƯA CÓ KHUNG';
  }

  @override
  String get groups_coupleTitle => 'Hôm nay của hai đứa';

  @override
  String groups_coupleDone(String name, String time) {
    return '$name · đã chụp $time';
  }

  @override
  String groups_coupleCheckedIn(String name) {
    return '$name · đã check-in';
  }

  @override
  String groups_coupleWaiting(String name) {
    return '$name · đang chờ';
  }

  @override
  String groups_flexerTitle(int done, int total) {
    return '$done/$total ĐÃ CHẠY';
  }

  @override
  String groups_flexerDone(String time) {
    return 'Đã chạy · $time';
  }

  @override
  String get groups_flexerPending => 'CHƯA CHẠY';

  @override
  String groups_flexerTrainedTitle(int done, int total) {
    return '$done/$total ĐÃ TẬP';
  }

  @override
  String groups_flexerTrainedDone(String time) {
    return 'Đã tập · $time';
  }

  @override
  String get groups_flexerTrainedPending => 'CHƯA TẬP';

  @override
  String groups_minimalTitle(int done, int total) {
    return '$done/$total ĐÃ XONG';
  }

  @override
  String get groups_minimalPending => 'CHƯA';

  @override
  String get groups_inviteRevokeTitle => 'Thu hồi lời mời?';

  @override
  String get groups_inviteRevokeMessage =>
      'Người được mời sẽ không thể dùng lời mời này nữa.';

  @override
  String groups_flexerKm(String km) {
    return '$km KM';
  }

  @override
  String groups_flexerKmPace(String km, String pace) {
    return '$km KM · $pace /KM';
  }
}
