import 'package:flutter/material.dart';

import '../../models/social_chat_models.dart';
import '../../theme/smartstay_theme.dart';
import 'chat_conversation_pane.dart';

/// Màn hình chat riêng trên Mobile (bấm vào hội thoại sẽ mở màn hình này).
/// Trên Desktop/Web, [ChatConversationPane] được nhúng trực tiếp ở cột phải.
class ChatRoomScreen extends StatelessWidget {
  final ChatRoomModel room;
  final bool autoStartVideoCall;

  const ChatRoomScreen({
    super.key,
    required this.room,
    this.autoStartVideoCall = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SmartStayColors.surfaceOf(context),
      body: SafeArea(
        child: ChatConversationPane(
          room: room,
          autoStartVideoCall: autoStartVideoCall,
          onBack: () => Navigator.maybePop(context),
          onLeftRoom: () => Navigator.maybePop(context),
        ),
      ),
    );
  }
}
