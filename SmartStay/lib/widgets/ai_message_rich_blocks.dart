import 'package:flutter/material.dart';
import '../models/chat_message_model.dart';

/// Render danh sách thẻ dữ liệu (metrics / table / list) và thẻ xác nhận Tool Calling
/// chuẩn Mobile-First (touch target >= 44dp, màu Indigo/Slate SmartStay).
class AiMessageRichBlocks extends StatelessWidget {
  final List<AiCardModel> cards;
  final AiPendingActionModel? pendingAction;
  final VoidCallback? onConfirmAction;
  final VoidCallback? onCancelAction;

  const AiMessageRichBlocks({
    super.key,
    required this.cards,
    this.pendingAction,
    this.onConfirmAction,
    this.onCancelAction,
  });

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty && pendingAction == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final card in cards) ...[
          const SizedBox(height: 10),
          _buildDataCard(card),
        ],
        if (pendingAction != null) ...[
          const SizedBox(height: 10),
          _buildPendingActionCard(pendingAction!),
        ],
      ],
    );
  }

  Widget _buildDataCard(AiCardModel card) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card.title.isNotEmpty)
            Text(
              card.title,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF4F46E5),
              ),
            ),
          if (card.subtitle != null && card.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              card.subtitle!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
          const SizedBox(height: 8),
          if (card.type == 'metrics' && card.metrics.isNotEmpty)
            _buildMetricsGrid(card.metrics)
          else if (card.type == 'table' && card.columns.isNotEmpty)
            _buildCompactTable(card.columns, card.rows)
          else if (card.items.isNotEmpty)
            _buildBulletList(card.items),
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(List<AiMetricItem> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: metrics.map((m) {
            final valueColor = switch (m.tone) {
              'danger' => const Color(0xFFDC2626),
              'warning' => const Color(0xFFD97706),
              'success' => const Color(0xFF059669),
              'primary' => const Color(0xFF4F46E5),
              _ => const Color(0xFF0F172A),
            };
            return Container(
              width: itemWidth > 110 ? itemWidth : constraints.maxWidth,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    m.value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: valueColor,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildCompactTable(List<String> columns, List<List<String>> rows) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 44,
        columnSpacing: 14,
        horizontalMargin: 8,
        headingRowColor: WidgetStateProperty.all(const Color(0xFFEEF2FF)),
        columns: columns
            .map(
              (c) => DataColumn(
                label: Text(
                  c,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF312E81),
                  ),
                ),
              ),
            )
            .toList(),
        rows: rows.map((r) {
          final padded = List<String>.generate(
            columns.length,
            (i) => i < r.length ? r[i] : '',
          );
          return DataRow(
            cells: padded
                .map(
                  (cell) => DataCell(
                    Text(
                      cell,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                )
                .toList(),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBulletList(List<String> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map(
            (it) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '• ',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      it,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF1E293B),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildPendingActionCard(AiPendingActionModel action) {
    final isConfirmed = action.status == 'confirmed';
    final isCancelled = action.status == 'cancelled';
    final isExecuting = action.status == 'executing';

    final borderColor = isConfirmed
        ? const Color(0xFF10B981)
        : isCancelled
            ? const Color(0xFFCBD5E1)
            : const Color(0xFF6366F1);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isConfirmed
            ? const Color(0xFFECFDF5)
            : isCancelled
                ? const Color(0xFFF8FAFC)
                : const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isConfirmed
                    ? Icons.check_circle_rounded
                    : isCancelled
                        ? Icons.cancel_outlined
                        : Icons.verified_user_rounded,
                size: 16,
                color: borderColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  action.title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isConfirmed
                        ? const Color(0xFF065F46)
                        : isCancelled
                            ? const Color(0xFF64748B)
                            : const Color(0xFF312E81),
                  ),
                ),
              ),
            ],
          ),
          if (action.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              action.summary,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF334155),
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (isConfirmed)
            Text(
              action.resultMessage ?? 'Đã xác nhận và thực thi thành công.',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF059669),
              ),
            )
          else if (isCancelled)
            Text(
              action.resultMessage ?? 'Đã hủy thao tác.',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: ElevatedButton.icon(
                    onPressed: isExecuting ? null : onConfirmAction,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: action.isDestructive
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: isExecuting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 16),
                    label: Text(
                      isExecuting ? 'Đang thực thi...' : action.confirmLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: OutlinedButton(
                    onPressed: isExecuting ? null : onCancelAction,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF475569),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Hủy',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
