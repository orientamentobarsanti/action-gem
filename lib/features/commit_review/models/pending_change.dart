enum PendingChangeType {
  modify,
  create,
}

class PendingChange {
  final String path;
  final PendingChangeType type;
  final String content;
  final String reason;
  final bool selected;

  const PendingChange({
    required this.path,
    required this.type,
    required this.content,
    this.reason = '',
    this.selected = true,
  });

  bool get isNewFile => type == PendingChangeType.create;

  PendingChange copyWith({
    String? path,
    PendingChangeType? type,
    String? content,
    String? reason,
    bool? selected,
  }) {
    return PendingChange(
      path: path ?? this.path,
      type: type ?? this.type,
      content: content ?? this.content,
      reason: reason ?? this.reason,
      selected: selected ?? this.selected,
    );
  }
}
