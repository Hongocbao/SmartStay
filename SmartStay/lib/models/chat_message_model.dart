class AiMetricItem {
  final String label;
  final String value;
  final String tone;

  const AiMetricItem({
    required this.label,
    required this.value,
    this.tone = 'neutral',
  });

  factory AiMetricItem.fromJson(Map<String, dynamic> json) {
    return AiMetricItem(
      label: (json['label'] ?? '').toString(),
      value: (json['value'] ?? '').toString(),
      tone: (json['tone'] ?? 'neutral').toString(),
    );
  }
}

class AiCardModel {
  final String type; // 'metrics' | 'table' | 'list'
  final String title;
  final String? subtitle;
  final List<AiMetricItem> metrics;
  final List<String> columns;
  final List<List<String>> rows;
  final List<String> items;

  const AiCardModel({
    required this.type,
    required this.title,
    this.subtitle,
    this.metrics = const [],
    this.columns = const [],
    this.rows = const [],
    this.items = const [],
  });

  factory AiCardModel.fromJson(Map<String, dynamic> json) {
    final rawMetrics = json['metrics'];
    final rawCols = json['columns'];
    final rawRows = json['rows'];
    final rawItems = json['items'];
    return AiCardModel(
      type: (json['type'] ?? 'list').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: json['subtitle']?.toString(),
      metrics: rawMetrics is List
          ? rawMetrics
              .whereType<Map>()
              .map((m) => AiMetricItem.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : const [],
      columns: rawCols is List ? rawCols.map((c) => c.toString()).toList() : const [],
      rows: rawRows is List
          ? rawRows
              .whereType<List>()
              .map((r) => r.map((cell) => cell.toString()).toList())
              .toList()
          : const [],
      items: rawItems is List ? rawItems.map((i) => i.toString()).toList() : const [],
    );
  }
}

class AiPendingActionModel {
  final String actionId;
  final String toolName;
  final String title;
  final String summary;
  final String confirmLabel;
  final bool isDestructive;
  final String status; // 'pending' | 'executing' | 'confirmed' | 'cancelled'
  final String? resultMessage;

  const AiPendingActionModel({
    required this.actionId,
    required this.toolName,
    required this.title,
    required this.summary,
    this.confirmLabel = 'Xác nhận',
    this.isDestructive = false,
    this.status = 'pending',
    this.resultMessage,
  });

  factory AiPendingActionModel.fromJson(Map<String, dynamic> json) {
    return AiPendingActionModel(
      actionId: (json['actionId'] ?? '').toString(),
      toolName: (json['toolName'] ?? '').toString(),
      title: (json['title'] ?? 'Xác nhận thao tác').toString(),
      summary: (json['description'] ?? json['summary'] ?? '').toString(),
      confirmLabel: (json['confirmLabel'] ?? 'Xác nhận').toString(),
      isDestructive: json['isDestructive'] == true,
      status: (json['status'] ?? 'pending').toString(),
      resultMessage: json['resultMessage']?.toString(),
    );
  }

  AiPendingActionModel copyWith({
    String? status,
    String? resultMessage,
  }) {
    return AiPendingActionModel(
      actionId: actionId,
      toolName: toolName,
      title: title,
      summary: summary,
      confirmLabel: confirmLabel,
      isDestructive: isDestructive,
      status: status ?? this.status,
      resultMessage: resultMessage ?? this.resultMessage,
    );
  }
}

class ChatMessageModel {
  final String id;
  final String content;
  final bool isUser;
  final DateTime timestamp;
  final bool isPending;
  final List<AiCardModel> cards;
  final AiPendingActionModel? pendingAction;
  final String? metaLabel;

  ChatMessageModel({
    required this.id,
    required this.content,
    required this.isUser,
    required this.timestamp,
    this.isPending = false,
    this.cards = const [],
    this.pendingAction,
    this.metaLabel,
  });

  ChatMessageModel copyWith({
    String? content,
    bool? isPending,
    List<AiCardModel>? cards,
    AiPendingActionModel? pendingAction,
    String? metaLabel,
  }) {
    return ChatMessageModel(
      id: id,
      content: content ?? this.content,
      isUser: isUser,
      timestamp: timestamp,
      isPending: isPending ?? this.isPending,
      cards: cards ?? this.cards,
      pendingAction: pendingAction ?? this.pendingAction,
      metaLabel: metaLabel ?? this.metaLabel,
    );
  }

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    final rawCards = json['cards'];
    final rawAction = json['pendingAction'];
    return ChatMessageModel(
      id: (json['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
      content: (json['content'] ?? '').toString(),
      isUser: json['isUser'] == true || json['sender'] == 'user',
      timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ?? DateTime.now(),
      isPending: json['isPending'] == true,
      cards: rawCards is List
          ? rawCards
              .whereType<Map>()
              .map((c) => AiCardModel.fromJson(Map<String, dynamic>.from(c)))
              .toList()
          : const [],
      pendingAction: rawAction is Map
          ? AiPendingActionModel.fromJson(Map<String, dynamic>.from(rawAction))
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'content': content,
      'isUser': isUser,
      'timestamp': timestamp.toIso8601String(),
      'isPending': isPending,
    };
  }
}
