import 'package:flutter/material.dart';
import '../models/chat_message_model.dart';
import '../theme/smartstay_theme.dart';

/// Render nội dung phản hồi AI Copilot hỗ trợ định dạng markdown in đậm (`**...**`)
/// và inline code (`` `...` ``) bằng `SelectableText.rich` (RichText) để không lộ dấu `**`.
class AiMarkdownText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Color? codeBackground;
  final Color? codeForeground;

  const AiMarkdownText({
    super.key,
    required this.text,
    required this.style,
    this.codeBackground,
    this.codeForeground,
  });

  static List<InlineSpan> parseSpans(
    String input,
    TextStyle baseStyle, {
    Color? codeBg,
    Color? codeFg,
  }) {
    final spans = <InlineSpan>[];
    final tokenPattern = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`', dotAll: true);
    var cursor = 0;

    for (final match in tokenPattern.allMatches(input)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: input.substring(cursor, match.start), style: baseStyle),
        );
      }
      final boldText = match.group(1);
      final codeText = match.group(2);
      if (boldText != null) {
        spans.add(
          TextSpan(
            text: boldText,
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (codeText != null) {
        spans.add(
          TextSpan(
            text: codeText,
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w600,
              fontFamily: 'monospace',
              color: codeFg ?? baseStyle.color,
              backgroundColor: codeBg,
            ),
          ),
        );
      }
      cursor = match.end;
    }

    if (cursor < input.length) {
      spans.add(TextSpan(text: input.substring(cursor), style: baseStyle));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: input, style: baseStyle));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final bg = codeBackground ?? SmartStayColors.surfaceSubtleOf(context);
    return SelectableText.rich(
      TextSpan(
        style: style,
        children: parseSpans(
          text,
          style,
          codeBg: bg,
          codeFg: codeForeground ?? style.color,
        ),
      ),
    );
  }
}

/// Render danh sách thẻ dữ liệu (metrics / table / list) và thẻ xác nhận Tool Calling
/// chuẩn Mobile-First (touch target >= 44dp, hỗ trợ đầy đủ Light & Dark Mode).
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
          _buildDataCard(context, card),
        ],
        if (pendingAction != null) ...[
          const SizedBox(height: 10),
          _buildPendingActionCard(context, pendingAction!),
        ],
      ],
    );
  }

  Widget _buildDataCard(BuildContext context, AiCardModel card) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceSubtleOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card.title.isNotEmpty)
            Text(
              card.title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: SmartStayColors.accentOf(context),
              ),
            ),
          if (card.subtitle != null && card.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              card.subtitle!,
              style: TextStyle(
                fontSize: 11.5,
                color: SmartStayColors.mutedInkOf(context),
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (card.type == 'metrics' && card.metrics.isNotEmpty)
            _buildMetricsGrid(context, card.metrics)
          else if (card.type == 'table' && card.columns.isNotEmpty)
            _buildCompactTable(context, card.columns, card.rows)
          else if (card.items.isNotEmpty)
            _buildBulletList(context, card.items),
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(BuildContext context, List<AiMetricItem> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: metrics.map((m) {
            final valueColor = switch (m.tone) {
              'danger' => SmartStayColors.dangerOf(context),
              'warning' => SmartStayColors.warningOf(context),
              'success' => SmartStayColors.successOf(context),
              'primary' => SmartStayColors.accentOf(context),
              _ => SmartStayColors.inkOf(context),
            };
            return Container(
              width: itemWidth > 110 ? itemWidth : constraints.maxWidth,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: SmartStayColors.mutedInkOf(context),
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

  Widget _buildCompactTable(
    BuildContext context,
    List<String> columns,
    List<List<String>> rows,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 44,
        columnSpacing: 14,
        horizontalMargin: 8,
        headingRowColor: WidgetStateProperty.all(
          SmartStayColors.accentSoftOf(context),
        ),
        columns: columns
            .map(
              (c) => DataColumn(
                label: Text(
                  c,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: SmartStayColors.accentOf(context),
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
                      style: TextStyle(
                        fontSize: 11.5,
                        color: SmartStayColors.inkOf(context),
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

  Widget _buildBulletList(BuildContext context, List<String> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map(
            (it) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• ',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: SmartStayColors.accentOf(context),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      it,
                      style: TextStyle(
                        fontSize: 12,
                        color: SmartStayColors.inkOf(context),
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

  Widget _buildPendingActionCard(
    BuildContext context,
    AiPendingActionModel action,
  ) {
    final isConfirmed = action.status == 'confirmed';
    final isCancelled = action.status == 'cancelled';
    final isExecuting = action.status == 'executing';

    final borderColor = isConfirmed
        ? SmartStayColors.successOf(context)
        : isCancelled
            ? SmartStayColors.borderOf(context)
            : SmartStayColors.accentOf(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isConfirmed
            ? SmartStayColors.successSoftOf(context)
            : isCancelled
                ? SmartStayColors.surfaceSubtleOf(context)
                : SmartStayColors.accentSoftOf(context),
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
                        ? SmartStayColors.successOf(context)
                        : isCancelled
                            ? SmartStayColors.mutedInkOf(context)
                            : SmartStayColors.accentOf(context),
                  ),
                ),
              ),
            ],
          ),
          if (action.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              action.summary,
              style: TextStyle(
                fontSize: 12,
                color: SmartStayColors.secondaryInkOf(context),
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (isConfirmed)
            Text(
              action.resultMessage ?? 'Đã xác nhận và thực thi thành công.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SmartStayColors.successOf(context),
              ),
            )
          else if (isCancelled)
            Text(
              action.resultMessage ?? 'Đã hủy thao tác.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SmartStayColors.mutedInkOf(context),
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
                          ? SmartStayColors.danger
                          : SmartStayColors.accent,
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
                      foregroundColor: SmartStayColors.inkOf(context),
                      side: BorderSide(
                        color: SmartStayColors.borderStrongOf(context),
                      ),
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
