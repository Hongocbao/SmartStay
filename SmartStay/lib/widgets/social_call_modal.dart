import 'package:flutter/material.dart';

import 'call_center_modal.dart';

/// Màn hình gọi Thoại / Video tối giản chuẩn Messenger/Zalo dành riêng cho ngữ cảnh `social_chat`
/// (Bạn bè & Nhắn tin 1-1 / Nhóm cư dân).
/// Tuyệt đối tách biệt khỏi Tổng đài sự cố/đăng ký phòng (không có nút chọn vai trò, không có biên bản, không có nhật ký tổng đài).
Future<void> showSocialCallModal(
  BuildContext context, {
  int? socialRoomId,
  int? targetUserId,
  String? peerOrGroupName,
  List<String> participantNames = const [],
  bool isGroupCall = false,
  bool initialVideo = true,
  bool autoStart = false,
  Map<String, dynamic>? incomingCall,
}) {
  return showSmartStayCallModal(
    context,
    callPurpose: 'SocialChat',
    socialRoomId: socialRoomId ?? (incomingCall?['socialRoomId'] as num?)?.toInt(),
    targetUserId: targetUserId ?? (incomingCall?['targetUserId'] as num?)?.toInt(),
    initialTargetRole: 'CuDan',
    initialTargetName:
        peerOrGroupName ??
        (incomingCall?['initiatorName']?.toString().trim().isNotEmpty == true
            ? incomingCall!['initiatorName'].toString()
            : 'Cư dân SmartStay'),
    participantNames: participantNames,
    isGroupCall: isGroupCall,
    initialVideo: initialVideo,
    autoStart: autoStart,
    incomingCall: incomingCall,
  );
}
