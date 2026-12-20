import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/ai_page_context_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';
import 'package:smartstay/widgets/ai_floating_bubble.dart';

void main() {
  group('AiPageContextProvider - Context, Security & Suggestions', () {
    test('Enforces < 2KB UTF-8 JSON and strips secrets/social_chat', () {
      final ctx = AiPageContextProvider();
      ctx.updateScreenContext(
        route: '/HoaDon/Index',
        pageTitle: 'Quản lý Hóa đơn & VietQR',
        activeFilters: {
          'status': 'Chưa thanh toán',
          'password': 'secret_password_123',
          'token': 'Bearer eyJhbGciOiJIUzI1NiJ9.abcdef123456',
          'social_chat': 'tin nhan rieng tu',
        },
        visibleMetrics: List.generate(
          12,
          (i) => AiVisibleMetric(
            label: 'Chỉ số vận hành rất dài số $i để kiểm tra giới hạn dung lượng JSON',
            value: '184.937.500 đ - dữ liệu mẫu chi tiết $i',
          ),
        ),
      );

      final payload = ctx.buildApiPayload();
      final encodedBytes = utf8.encode(jsonEncode(payload)).length;
      expect(encodedBytes, lessThan(2048));
      final filters = payload['activeFilters'] as Map<String, String>;
      expect(filters.containsKey('password'), isFalse);
      expect(filters.containsKey('token'), isFalse);
      expect(filters.containsKey('social_chat'), isFalse);
      expect(filters['status'], 'Chưa thanh toán');

      // Chuyển sang màn hình Bạn bè & Nhắn tin (social_chat) -> khóa chia sẻ & tự đóng panel
      ctx.setPanelOpen(true);
      expect(ctx.isPanelOpen, isTrue);
      ctx.updateScreenContext(
        route: '/resident/social_chat',
        pageTitle: 'Bạn bè & Nhắn tin',
        visibleMetrics: const [AiVisibleMetric(label: 'Tin nhắn', value: 'Mật khẩu wifi là 123456')],
      );
      expect(ctx.snapshot.isPrivateScreen, isTrue);
      expect(ctx.isPanelOpen, isFalse);
      final privatePayload = ctx.buildApiPayload();
      expect(privatePayload['sharePageContext'], isFalse);
      expect(privatePayload['visibleMetrics'], isEmpty);
    });

    test('Updates 3 contextual suggestions per route and enforces RBAC mentions', () {
      final ctx = AiPageContextProvider();

      ctx.updateScreenContext(route: '/SuCo/Kanban', pageTitle: 'Sự cố Kanban');
      final kanbanChips = ctx.quickSuggestionsForCurrentPage('admin');
      expect(kanbanChips.length, 3);
      expect(kanbanChips[0], contains('SLA'));

      ctx.updateScreenContext(route: '/HoaDon/Index', pageTitle: 'Hóa đơn & VietQR');
      final invChips = ctx.quickSuggestionsForCurrentPage('admin');
      expect(invChips.length, 3);
      expect(invChips.any((c) => c.contains('VietQR')), isTrue);

      ctx.updateScreenContext(route: '/Phong/SoDo', pageTitle: 'Sơ đồ phòng');
      final roomChips = ctx.quickSuggestionsForCurrentPage('admin');
      expect(roomChips.length, 3);
      expect(roomChips[0], contains('giường ở ghép'));

      // Cư dân ở màn hình Ghi chỉ số
      ctx.updateScreenContext(route: '/resident/services/meter', pageTitle: 'Ghi chỉ số điện nước');
      final resChips = ctx.quickSuggestionsForCurrentPage('resident', hasRoom: true);
      expect(resChips.length, 3);
      expect(resChips[0], contains('bậc thang'));

      // Mention RBAC: Cư dân không bao giờ thấy @CauHinh hay @DKP
      final resMentions = ctx.mentionOptionsForCurrentPage(
        'resident',
        ownRoomCode: 'P.305',
        hasRoom: true,
      );
      expect(resMentions.any((m) => m.tag == '@P.305'), isTrue);
      expect(resMentions.any((m) => m.tag == '@CauHinh'), isFalse);
      expect(resMentions.any((m) => m.tag == '@DKP'), isFalse);
    });
  });

  group('AiCopilotPanel - Gemini Side Panel UI & Accessibility (Light & Dark)', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('Renders Context Pill, @mentions, Mode Dropdown cleanly in $brightness', (tester) async {
        final auth = AuthProvider();
        final aiChat = AiChatProvider();
        final pageCtx = AiPageContextProvider();
        pageCtx.updateScreenContext(
          route: '/Home/Index',
          pageTitle: 'Tổng quan vận hành',
          selectedEntity: const AiSelectedEntity(
            type: 'incident',
            code: 'SC-2026-101',
            label: 'Rò rỉ ống nước',
          ),
        );
        addTearDown(() {
          auth.dispose();
          aiChat.dispose();
          pageCtx.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<AiChatProvider>.value(value: aiChat),
              ChangeNotifierProvider<AiPageContextProvider>.value(value: pageCtx),
            ],
            child: MaterialApp(
              theme: brightness == Brightness.dark
                  ? SmartStayTheme.dark()
                  : SmartStayTheme.light(),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 372,
                    height: 760,
                    child: AiCopilotPanel(
                      isDockedSidePanel: true,
                      canToggleDockMode: true,
                      onClose: () {},
                      onToggleDockMode: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Context Pill hiển thị đúng tên trang & tắt được bằng nút ×
        expect(find.byKey(const Key('ai_context_pill_active')), findsOneWidget);
        expect(find.textContaining('Đang chia sẻ: "Tổng quan vận hành"'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ai_context_pill_dismiss')));
        await tester.pumpAndSettle();
        expect(pageCtx.sharePageContext, isFalse);
        expect(find.byKey(const Key('ai_context_pill_enable')), findsOneWidget);

        // Bật lại chia sẻ trang
        await tester.tap(find.byKey(const Key('ai_context_pill_enable')));
        await tester.pumpAndSettle();
        expect(pageCtx.sharePageContext, isTrue);

        // 2. Mở menu @mention khi bấm nút @ (với user mặc định chưa có phòng -> chỉ hiện thẻ công khai @KhamPha)
        await tester.tap(find.byKey(const Key('ai_mention_trigger_btn')));
        await tester.pumpAndSettle();
        expect(find.text('@KhamPha'), findsOneWidget);
        await tester.tap(find.text('@KhamPha'));
        await tester.pumpAndSettle();
        expect(pageCtx.attachedMentions, contains('@KhamPha'));

        // 3. Đổi chế độ trả lời trong dropdown (Tự động -> Phân tích sâu)
        await tester.tap(find.byKey(const Key('ai_mode_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Phân tích sâu').last);
        await tester.pumpAndSettle();
        expect(pageCtx.mode, 'deep');

        // 4. Kiểm tra Accessibility: mọi nút chạm đều có semantic label hợp lệ
        final handle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  });
}
