import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/social_chat_models.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/screens/social/chat_conversation_pane.dart';
import 'package:smartstay/screens/social/chat_room_screen.dart';
import 'package:smartstay/screens/social/resident_social_screen.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  UserModel makeResident() => UserModel(
    userId: 501,
    username: 'cudan501',
    email: 'cudan501@smartstay.vn',
    phone: '0911000501',
    fullName: 'Trần Văn Nam',
    role: 'Cư dân',
    backendRole: 'CuDan',
    roomCode: 'P.305',
    residentProfile: ResidentProfile(
      residentId: 501,
      roomCode: 'P.305',
      buildingName: 'Tòa nhà A',
      floorNumber: 3,
      dateOfBirth: null,
      gender: '',
      idCardNumber: '079200000501',
      permanentAddress: '',
      emergencyContactName: '',
      emergencyContactPhone: '',
    ),
  );

  ChatRoomModel makeGroupRoom() => ChatRoomModel(
    roomId: 101,
    roomType: 'group',
    name: 'Hội cư dân Tầng 3',
    memberCount: 2,
    isOnline: true,
    unreadCount: 3,
    lastMessageText: 'Tối nay họp tầng lúc 20h nhé',
    lastMessageAt: DateTime.now(),
    members: const [
      ChatRoomMemberItem(
        userId: 501,
        fullName: 'Trần Văn Nam',
        roomCode: 'P.305',
        role: 'owner',
        isOnline: true,
      ),
      ChatRoomMemberItem(
        userId: 502,
        fullName: 'Lê Minh Khôi',
        roomCode: 'P.302',
        role: 'member',
        isOnline: true,
      ),
    ],
  );

  List<ChatMessageItem> makeSampleMessages() {
    final now = DateTime.now();
    return [
      ChatMessageItem(
        messageId: 1,
        roomId: 101,
        senderId: 502,
        senderName: 'Lê Minh Khôi',
        isMine: false,
        messageType: 'text',
        content: 'Chào Nam!',
        createdAt: now.subtract(const Duration(minutes: 2)),
      ),
      ChatMessageItem(
        messageId: 2,
        roomId: 101,
        senderId: 502,
        senderName: 'Lê Minh Khôi',
        isMine: false,
        messageType: 'text',
        content: 'Tối nay họp tầng lúc 20h nhé',
        createdAt: now.subtract(const Duration(minutes: 1)),
      ),
      ChatMessageItem(
        messageId: 3,
        roomId: 101,
        senderId: 501,
        senderName: 'Trần Văn Nam',
        isMine: true,
        messageType: 'text',
        content: 'Ok!',
        createdAt: now,
      ),
    ];
  }

  testWidgets(
    'Desktop (1280x800) shows 2-column Messenger layout, compact auto-sized bubbles, long-press Recall/Copy, and Info drawer with Leave Group',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(),
          contract: null,
          roommates: const [],
        );
      final social = SocialChatProvider()
        ..setSocialStateForTest(rooms: [makeGroupRoom()])
        ..setRoomMessagesForTest(101, makeSampleMessages());
      addTearDown(auth.dispose);
      addTearDown(social.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<SocialChatProvider>.value(value: social),
          ],
          child: MaterialApp(
            theme: SmartStayTheme.light(),
            home: const ResidentSocialScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // 1. Both left list and right ChatConversationPane are visible simultaneously
      expect(find.byKey(const Key('room-tile-101')), findsOneWidget);
      expect(find.byType(ChatConversationPane), findsOneWidget);
      expect(find.byKey(const Key('unread-badge-101')), findsOneWidget);
      expect(find.byKey(const Key('online_dot')), findsWidgets);

      // 2. Short bubble "Ok!" auto-sizes tightly and does NOT stretch full width
      final paneWidth = tester.getSize(find.byType(ChatConversationPane)).width;
      final shortBubbleWidth =
          tester.getSize(find.byKey(const Key('bubble-3'))).width;
      expect(shortBubbleWidth, lessThan(paneWidth * 0.35));

      // 3. Long-press own message shows "Sao chép" and "Thu hồi"
      await tester.longPress(find.byKey(const Key('bubble-3')));
      await tester.pumpAndSettle();
      expect(find.text('Sao chép'), findsOneWidget);
      expect(find.text('Thu hồi'), findsOneWidget);
      Navigator.of(tester.element(find.text('Sao chép'))).pop();
      await tester.pumpAndSettle();

      // 4. Clicking Info button opens right Info panel with Members, Images, and Leave Group
      await tester.tap(find.byTooltip('Thông tin đoạn chat'));
      await tester.pumpAndSettle();
      expect(find.text('Thông tin đoạn chat'), findsOneWidget);
      expect(find.text('Thành viên (2)'), findsOneWidget);
      expect(find.text('Ảnh đã gửi (0)'), findsOneWidget);
      expect(find.text('Rời nhóm'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Mobile (375x812) Dark Mode opens ChatRoomScreen on tap with zero overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(),
          contract: null,
          roommates: const [],
        );
      final social = SocialChatProvider()
        ..setSocialStateForTest(rooms: [makeGroupRoom()])
        ..setRoomMessagesForTest(101, makeSampleMessages());
      addTearDown(auth.dispose);
      addTearDown(social.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<SocialChatProvider>.value(value: social),
          ],
          child: MaterialApp(
            theme: SmartStayTheme.dark(),
            home: const ResidentSocialScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // On Mobile, only list is shown initially (no side-by-side pane)
      expect(find.byType(ChatConversationPane), findsNothing);
      expect(find.byKey(const Key('room-tile-101')), findsOneWidget);

      // Tap conversation -> pushes ChatRoomScreen
      await tester.tap(find.byKey(const Key('room-tile-101')));
      await tester.pumpAndSettle();
      expect(find.byType(ChatRoomScreen), findsOneWidget);
      expect(find.byTooltip('Quay lại'), findsOneWidget);
      expect(find.text('Ok!'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
