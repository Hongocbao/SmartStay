import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/social_chat_models.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/room_discovery_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/main_layout.dart';
import 'package:smartstay/screens/social/chat_conversation_pane.dart';
import 'package:smartstay/screens/social/chat_room_screen.dart';
import 'package:smartstay/screens/social/resident_social_screen.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';
import 'package:smartstay/widgets/ai_floating_bubble.dart';
import 'package:smartstay/widgets/call_center_modal.dart';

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

  testWidgets(
    'SocialChat group call modal renders ONLY group name + members + call controls (zero Admin Call Center chrome)',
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
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ],
          child: MaterialApp(
            theme: SmartStayTheme.light(),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showSmartStayCallModal(
                        ctx,
                        callPurpose: 'SocialChat',
                        socialRoomId: 101,
                        initialTargetRole: 'CuDan',
                        initialTargetName: '3 thang bao',
                        participantNames: const [
                          'Trần Văn Nam',
                          'Lê Minh Khôi',
                          'Phạm Thu Hà',
                        ],
                        isGroupCall: true,
                        initialVideo: true,
                        autoStart: false,
                      );
                    },
                    child: const Text('Open Group Call'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Group Call'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('3 thang bao'), findsAtLeastNWidgets(1));
      expect(find.text('Thành viên trong nhóm (3)'), findsOneWidget);
      expect(find.text('Trần Văn Nam'), findsOneWidget);
      expect(find.text('Lê Minh Khôi'), findsOneWidget);
      expect(find.text('Phạm Thu Hà'), findsOneWidget);

      // Zero Admin Call Center form elements
      expect(find.text('Tổng Đài Thoại & Video Call SmartStay'), findsNothing);
      expect(find.text('Chọn nhanh vai trò liên hệ:'), findsNothing);
      expect(find.text('Người nhận cuộc gọi / Số phòng'), findsNothing);
      expect(find.text('Biên bản / Ghi chú tình hình trao đổi'), findsNothing);
      expect(find.textContaining('Nhật ký cuộc gọi gần đây'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'AiFloatingBubble is draggable on normal screens and automatically hidden on Bạn bè & Nhắn tin',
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
      final inv = InvoiceProvider();
      final tickets = TicketProvider();
      final comm = CommunityProvider();
      final ai = AiChatProvider();
      final admin = AdminProvider();
      final discovery = RoomDiscoveryProvider();
      final social = SocialChatProvider();
      final theme = ThemeController();
      addTearDown(auth.dispose);
      addTearDown(inv.dispose);
      addTearDown(tickets.dispose);
      addTearDown(comm.dispose);
      addTearDown(ai.dispose);
      addTearDown(admin.dispose);
      addTearDown(discovery.dispose);
      addTearDown(social.dispose);
      addTearDown(theme.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ThemeController>.value(value: theme),
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
            ChangeNotifierProvider<TicketProvider>.value(value: tickets),
            ChangeNotifierProvider<CommunityProvider>.value(value: comm),
            ChangeNotifierProvider<AiChatProvider>.value(value: ai),
            ChangeNotifierProvider<AdminProvider>.value(value: admin),
            ChangeNotifierProvider<RoomDiscoveryProvider>.value(
              value: discovery,
            ),
            ChangeNotifierProvider<SocialChatProvider>.value(value: social),
          ],
          child: const MaterialApp(home: MainLayout()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      // Visible on Home screen & draggable
      final bubble = find.byKey(const Key('draggable_ai_bubble'));
      expect(bubble, findsOneWidget);
      final beforePos = tester.getTopLeft(bubble);
      await tester.drag(bubble, const Offset(-120, -100));
      await tester.pump();
      final afterPos = tester.getTopLeft(bubble);
      expect(afterPos.dx, lessThan(beforePos.dx));
      expect(afterPos.dy, lessThan(beforePos.dy));

      // Navigate to "Bạn bè & Nhắn tin" -> AiFloatingBubble auto-hides
      await tester.tap(find.text('Bạn bè & Nhắn tin'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(AiFloatingBubble), findsNothing);

      // Topbar Avatar Account Menu Dropdown (spring + stagger reveal)
      expect(find.byKey(const Key('account_avatar_trigger')), findsOneWidget);
      await tester.tap(find.byKey(const Key('account_avatar_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account_avatar_dropdown')), findsOneWidget);
      expect(find.text('Cài đặt / Đổi giao diện'), findsOneWidget);
      expect(find.text('Đăng xuất'), findsOneWidget);

      // Tap outside closes menu cleanly
      await tester.tapAt(const Offset(120, 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account_avatar_dropdown')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Image and video hover ... menu stays functional after mouse exit for React and Recall',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(),
          contract: null,
          roommates: const [],
        );
      final room = makeGroupRoom();
      final social = SocialChatProvider()
        ..setSocialStateForTest(rooms: [room])
        ..setRoomMessagesForTest(101, [
          ChatMessageItem(
            messageId: 41,
            roomId: 101,
            senderId: 501,
            senderName: 'Trần Văn Nam',
            isMine: true,
            messageType: 'image',
            content: '',
            mediaUrl: 'https://example.com/photo.png',
            createdAt: now.subtract(const Duration(minutes: 2)),
          ),
          ChatMessageItem(
            messageId: 42,
            roomId: 101,
            senderId: 501,
            senderName: 'Trần Văn Nam',
            isMine: true,
            messageType: 'video',
            content: '',
            mediaUrl: 'https://example.com/clip.mp4',
            createdAt: now.subtract(const Duration(minutes: 1)),
          ),
        ]);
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
            home: Scaffold(body: ChatConversationPane(room: room)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Verify Gửi video composer button and Video bubble render
      expect(find.byTooltip('Gửi ảnh'), findsOneWidget);
      expect(find.byTooltip('Gửi video'), findsOneWidget);
      expect(find.text('Video · Chạm để xem'), findsOneWidget);

      // Hover over the image bubble to reveal hover actions
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      final imgCenter = tester.getCenter(find.byKey(const Key('bubble-41')));
      await mouse.moveTo(imgCenter);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Tùy chọn tin nhắn'), findsOneWidget);
      await tester.tap(find.byTooltip('Tùy chọn tin nhắn'));
      await tester.pumpAndSettle();

      // Move mouse far away (triggers MouseRegion.onExit) while menu is open
      await mouse.moveTo(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Clicking "Thả cảm xúc" from the ... menu MUST open the Emoji picker (not get silently swallowed!)
      expect(find.text('Thả cảm xúc'), findsOneWidget);
      expect(find.text('Thu hồi tin nhắn'), findsOneWidget);
      await tester.tap(find.text('Thả cảm xúc'));
      await tester.pumpAndSettle();
      expect(find.text('Tìm emoji (vd: cười, tim, trà sữa)...'), findsOneWidget);

      // Close Emoji picker by tapping outside
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Hover over video bubble -> click ... -> click "Thu hồi tin nhắn" -> confirm dialog opens!
      final vidCenter = tester.getCenter(find.byKey(const Key('bubble-42')));
      await mouse.moveTo(vidCenter);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tùy chọn tin nhắn'));
      await tester.pumpAndSettle();
      await mouse.moveTo(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thu hồi tin nhắn'));
      await tester.pumpAndSettle();
      expect(find.text('Thu hồi tin nhắn?'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Zalo-style group features: @mention picker, rich mention highlight, rename group, add/remove/transfer member, and search messages',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(),
          contract: null,
          roommates: const [],
        );
      final room = makeGroupRoom();
      final social = SocialChatProvider()
        ..setSocialStateForTest(
          rooms: [room],
          friends: const [
            FriendshipItem(
              friendshipId: 1,
              userId: 502,
              fullName: 'Lê Minh Khôi',
              phone: '0901000502',
              roomCode: 'P.302',
              status: 'accepted',
              isOnline: true,
            ),
            FriendshipItem(
              friendshipId: 2,
              userId: 503,
              fullName: 'Phạm Thu Hà',
              phone: '0901000503',
              roomCode: 'P.304',
              status: 'accepted',
              isOnline: true,
            ),
          ],
        )
        ..setRoomMessagesForTest(101, [
          ChatMessageItem(
            messageId: 71,
            roomId: 101,
            senderId: 502,
            senderName: 'Lê Minh Khôi',
            isMine: false,
            messageType: 'text',
            content: 'Nhờ @Trần Văn Nam và @Mọi người xem giúp nhé!',
            createdAt: now.subtract(const Duration(minutes: 2)),
          ),
        ]);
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
            home: Scaffold(body: ChatConversationPane(room: room)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Rich mention bubble renders cleanly
      expect(
        find.textContaining('@Trần Văn Nam'),
        findsOneWidget,
      );

      // 2. Click @ button -> Zalo-style mention popup shows @Mọi người and Lê Minh Khôi
      expect(find.byKey(const Key('composer_mention_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('composer_mention_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_mention_popup')), findsOneWidget);
      expect(find.byKey(const Key('mention_option_all')), findsOneWidget);
      expect(find.byKey(const Key('mention_option_502')), findsOneWidget);

      // Filter with diacritic-insensitive query "@khoi" -> matches Lê Minh Khôi
      final textFieldFinder = find.byType(TextField).first;
      await tester.enterText(textFieldFinder, '@khoi');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mention_option_502')), findsOneWidget);
      expect(find.byKey(const Key('mention_option_all')), findsNothing);

      // Tap member option -> replaces "@khoi" with "@Lê Minh Khôi " and closes popup
      await tester.tap(find.byKey(const Key('mention_option_502')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_mention_popup')), findsNothing);
      final tf = tester.widget<TextField>(textFieldFinder);
      expect(tf.controller?.text, '@Lê Minh Khôi ');

      // 3. Click header gear button "Cài đặt nhóm" -> opens Info Panel with Settings card expanded!
      expect(find.byKey(const Key('header_group_settings_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('header_group_settings_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('info_group_settings_card')), findsOneWidget);
      expect(find.byKey(const Key('info_quick_rename')), findsOneWidget);
      expect(find.byKey(const Key('info_quick_add_member')), findsOneWidget);
      expect(find.byKey(const Key('info_quick_search_msg')), findsOneWidget);
      expect(find.byKey(const Key('info_quick_settings')), findsOneWidget);

      // Toggle Pin & Mute settings switches
      await tester.tap(find.byKey(const Key('info_setting_pin_switch')));
      await tester.pumpAndSettle();
      expect(social.isRoomPinned(101), isTrue);
      await tester.tap(find.byKey(const Key('info_setting_mute_switch')));
      await tester.pumpAndSettle();
      expect(social.isRoomMuted(101), isTrue);

      // Collapse Settings card cleanly via "Cài đặt" quick button
      await tester.tap(find.byKey(const Key('info_quick_settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('info_group_settings_card')), findsNothing);
      expect(find.byKey(const Key('info_dissolve_group_btn')), findsOneWidget);

      // 4. Click "Đổi tên" -> Rename Group dialog opens pre-filled with current room name
      await tester.tap(find.byKey(const Key('info_quick_rename')));
      await tester.pumpAndSettle();
      expect(find.text('Đổi tên nhóm'), findsOneWidget);
      final renameField = tester.widget<TextField>(
        find.byKey(const Key('rename_group_input')),
      );
      expect(renameField.controller?.text, 'Hội cư dân Tầng 3');
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // 5. Click "Thêm TV" -> Add Members dialog shows friend NOT yet in group (Phạm Thu Hà)
      await tester.tap(find.byKey(const Key('info_quick_add_member')));
      await tester.pumpAndSettle();
      expect(find.text('Thêm thành viên vào nhóm'), findsOneWidget);
      expect(find.byKey(const Key('add_member_cb_503')), findsOneWidget);
      expect(find.byKey(const Key('add_member_cb_502')), findsNothing);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // 6. Member action menu (⋮) for Lê Minh Khôi shows Tag, Transfer Owner, and Remove
      await tester.tap(find.byKey(const Key('member_menu_502')));
      await tester.pumpAndSettle();
      expect(find.text('Tag @Lê Minh Khôi'), findsOneWidget);
      expect(find.text('Chuyển quyền trưởng nhóm'), findsOneWidget);
      expect(find.text('Xóa khỏi nhóm'), findsOneWidget);
      await tester.tap(find.text('Tag @Lê Minh Khôi'));
      await tester.pumpAndSettle();
      expect(tf.controller?.text, contains('@Lê Minh Khôi'));

      // 7. Click "Tìm tin" -> inline message search filters live
      await tester.tap(find.byKey(const Key('info_quick_search_msg')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('info_search_msg_input')),
        'xem giup',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('xem giúp nhé'), findsAtLeastNWidgets(2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
