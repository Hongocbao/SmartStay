import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../widgets/smartstay_ui.dart';
import '../../models/ticket_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/ticket_provider.dart';
import '../../utils/provider_scope.dart';
import '../../utils/formatters.dart';
import '../../widgets/call_center_modal.dart';
import 'ticket_detail_screen.dart';
import 'create_ticket_screen.dart';
import '../../theme/smartstay_theme.dart';

class TicketListScreen extends StatelessWidget {
  final Function(int)? onNavigateTab;

  const TicketListScreen({super.key, this.onNavigateTab});

  Uint8List? _decodeDataUrlBytes(String? dataUrl) {
    if (dataUrl == null || !dataUrl.startsWith('data:image')) return null;
    final comma = dataUrl.indexOf(',');
    if (comma <= 0 || comma + 1 >= dataUrl.length) return null;
    try {
      return base64Decode(dataUrl.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  Widget _buildVisualIncidentBanner(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEEF2FF), Color(0xFFF8FAFC)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.camera_alt_rounded, color: SmartStayColors.accentOf(context), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Báo Cáo Sự Cố Trực Quan (Chụp Ảnh & Quay Video Hiện Trường)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Chụp ảnh hoặc quay video sự cố đang gặp phải (rò rỉ nước, máy lạnh kêu, chập điện, khóa IoT...) để Kỹ thuật viên & AI Triage chẩn đoán chính xác.',
            style: TextStyle(fontSize: 12.5, color: SmartStayColors.secondaryInkOf(context), height: 1.4),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CreateTicketScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.add_a_photo_rounded, size: 17),
                label: const Text(
                  'Chụp Ảnh / Quay Video Báo Sự Cố',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const CreateTicketScreen(initialQuickAction: 'photo'),
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: SmartStayColors.accentOf(context).withValues(alpha: 0.65)),
                  backgroundColor: SmartStayColors.surfaceOf(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  Icons.camera_alt_outlined,
                  size: 17,
                  color: SmartStayColors.accentOf(context),
                ),
                label: Text(
                  'Chụp Ảnh Nhanh',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: SmartStayColors.accentOf(context),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const CreateTicketScreen(initialQuickAction: 'video'),
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.65)),
                  backgroundColor: SmartStayColors.surfaceOf(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  Icons.videocam_rounded,
                  size: 17,
                  color: SmartStayColors.dangerOf(context),
                ),
                label: Text(
                  'Quay Video Nhanh',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: SmartStayColors.dangerOf(context),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => showSmartStayCallModal(
                  context,
                  initialTargetRole: 'QuanLy',
                  initialTargetName: 'Ban Quản Lý (Báo sự cố trực tiếp)',
                  initialVideo: true,
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: SmartStayColors.accentOf(context).withValues(alpha: 0.65)),
                  backgroundColor: SmartStayColors.surfaceOf(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  Icons.video_call_rounded,
                  size: 17,
                  color: SmartStayColors.accentOf(context),
                ),
                label: Text(
                  'Gọi Video báo Quản Lý',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: SmartStayColors.accentOf(context),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMediaSummaryRow(TicketModel t) {
    final photos = t.images.where((m) => m.imageType != 'VideoSuCo').toList();
    final videos = t.images.where((m) => m.imageType == 'VideoSuCo').toList();
    if (photos.isEmpty && videos.isEmpty) {
      return const SizedBox.shrink();
    }

    final firstPhotoBytes =
        photos.isNotEmpty ? _decodeDataUrlBytes(photos.first.mediaUrl) : null;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (firstPhotoBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                firstPhotoBytes,
                height: 110,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (photos.isNotEmpty)
                Builder(
                  builder: (context) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: SmartStayColors.infoSoftOf(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: SmartStayColors.infoOf(context).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.photo_camera_rounded,
                          size: 13,
                          color: SmartStayColors.infoOf(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Có ${photos.length} Ảnh hiện trường',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: SmartStayColors.infoOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (videos.isNotEmpty)
                Builder(
                  builder: (context) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: SmartStayColors.dangerSoftOf(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_rounded,
                          size: 13,
                          color: SmartStayColors.dangerOf(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Có ${videos.length} Video hiện trường',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: SmartStayColors.dangerOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final ticketProv = context.watch<TicketProvider>();
    final hasRoom = auth.isStaff || auth.hasAssignedRoom;
    final tickets = hasRoom ? ticketProv.tickets : const <TicketModel>[];

    if (!hasRoom) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Báo cáo sự cố & Bảo trì'),
          centerTitle: true,
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            await auth.refreshProfileFromServer();
            await ticketProv.syncTicketsFromCloud();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SmartStayEmptyState(
                icon: Icons.handyman_rounded,
                title: 'Bạn chưa có phòng lưu trú',
                subtitle:
                    'Chức năng gửi phiếu báo hỏng hóc & bảo trì phòng chỉ mở sau khi bạn đăng ký thuê phòng và được Ban Quản Lý phê duyệt.',
                actionLabel: onNavigateTab != null
                    ? 'Khám Phá & Thuê Phòng'
                    : 'Kiểm tra lại trạng thái',
                onAction: () {
                  if (onNavigateTab != null) {
                    onNavigateTab!.call(7);
                  } else {
                    auth.refreshProfileFromServer();
                  }
                },
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo sự cố & Bảo trì'),
        centerTitle: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('create_ticket_header_btn'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateTicketScreen()),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.add_a_photo_rounded, size: 16),
              label: const Text(
                'Báo sự cố mới',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ticketProv.syncTicketsFromCloud();
          if (context.mounted) {
            showSmartStayToast(context, 'Đã đồng bộ danh sách sự cố!', isSuccess: true);
          }
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          itemCount: tickets.isEmpty ? 2 : tickets.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildVisualIncidentBanner(context);
            }
            if (tickets.isEmpty) {
              return SmartStayEmptyState(
                icon: Icons.handyman_rounded,
                title: 'Chưa có phiếu sự cố nào',
                subtitle: 'Bấm "Chụp Ảnh / Quay Video Báo Sự Cố" ở trên để tạo phiếu mới.',
                actionLabel: 'Đồng bộ lại',
                onAction: ticketProv.syncTicketsFromCloud,
              );
            }

          final t = tickets[index - 1];

          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SmartStayColors.borderOf(context)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => TicketDetailScreen(ticket: t)),
                );
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppFormatters.priorityColor(t.priority).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            t.priority,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppFormatters.priorityColor(t.priority),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.ticketCode,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: SmartStayColors.mutedInkOf(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppFormatters.ticketStatusColor(t.status).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            t.status,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppFormatters.ticketStatusColor(t.status),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      t.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      t.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: SmartStayColors.mutedInkOf(context)),
                    ),
                    _buildMediaSummaryRow(t),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Tạo lúc: ${AppFormatters.dateTime(t.createdAt)}',
                          style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 14,
                              color: SmartStayColors.mutedInkOf(context),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${t.comments.length}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }
}
