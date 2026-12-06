import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/models/chat_message_model.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';

void main() {
  group('AI Copilot 4-Role & Model Tests', () {
    test('resolveRoleMode supports all 4 SmartStay roles', () {
      expect(
        AiChatProvider.resolveRoleMode(isAdmin: true, userRole: 'Quản trị viên'),
        'admin',
      );
      expect(
        AiChatProvider.resolveRoleMode(isAdmin: true, userRole: 'Quản lý vận hành'),
        'manager',
      );
      expect(
        AiChatProvider.resolveRoleMode(isAdmin: true, userRole: 'Kỹ thuật viên'),
        'technician',
      );
      expect(
        AiChatProvider.resolveRoleMode(isAdmin: false, userRole: 'Cư dân'),
        'resident',
      );
      expect(
        AiChatProvider.resolveRoleMode(isAdmin: true, explicitRoleMode: 'technician'),
        'technician',
      );
    });

    test('ChatMessageModel parses structured cards and pendingAction', () {
      final msg = ChatMessageModel.fromJson({
        'id': 'm-1',
        'content': 'Đã chuẩn bị thao tác phát thông báo.',
        'isUser': false,
        'timestamp': '2026-12-06T12:00:00Z',
        'cards': [
          {
            'type': 'metrics',
            'title': 'Tổng quan tài chính',
            'metrics': [
              {'label': 'Công nợ', 'value': '3,620,000 đ', 'tone': 'danger'},
              {'label': 'Lấp đầy', 'value': '80%', 'tone': 'success'},
            ],
          },
          {
            'type': 'table',
            'title': 'Sự cố Kanban',
            'columns': ['Mã', 'Phòng', 'Trạng thái'],
            'rows': [
              ['SC-001', 'P.305', 'Chờ xử lý'],
            ],
          },
        ],
        'pendingAction': {
          'actionId': 'act-123',
          'toolName': 'broadcast_notice',
          'title': 'Xác nhận phát thông báo',
          'summary': 'Bảo trì thang máy 14h',
          'confirmLabel': 'Xác nhận phát thông báo',
        },
      });

      expect(msg.cards.length, 2);
      expect(msg.cards[0].type, 'metrics');
      expect(msg.cards[0].metrics.length, 2);
      expect(msg.cards[1].type, 'table');
      expect(msg.cards[1].rows.first, ['SC-001', 'P.305', 'Chờ xử lý']);
      expect(msg.pendingAction, isNotNull);
      expect(msg.pendingAction!.actionId, 'act-123');
      expect(msg.pendingAction!.status, 'pending');

      final confirmed = msg.pendingAction!.copyWith(
        status: 'confirmed',
        resultMessage: 'Đã phát thông báo thành công.',
      );
      expect(confirmed.status, 'confirmed');
      expect(confirmed.resultMessage, 'Đã phát thông báo thành công.');
    });

    test('syncRoleGreeting updates role-specific chips for technician', () {
      final prov = AiChatProvider();
      prov.syncRoleGreeting(
        isAdmin: true,
        roleMode: 'technician',
        userName: 'Nguyễn Văn Bình',
      );
      expect(prov.activeRoleMode, 'technician');
      expect(prov.quickChips, isNotEmpty);
      expect(
        prov.quickChips.any((c) => c.toLowerCase().contains('sự cố')),
        isTrue,
      );
    });
  });
}
