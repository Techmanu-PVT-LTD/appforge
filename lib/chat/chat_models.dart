enum ChangeKind { created, edited, deleted }

class FileChange {
  const FileChange(this.path, this.kind);

  final String path;
  final ChangeKind kind;

  Map<String, Object?> toJson() => {'path': path, 'kind': kind.name};

  factory FileChange.fromJson(Map<String, Object?> json) => FileChange(
    json['path']! as String,
    ChangeKind.values.byName(json['kind']! as String),
  );
}

enum ChatRole { user, assistant }

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.text,
    this.changes = const [],
    this.note,
    this.isError = false,
  });

  final ChatRole role;
  final String text;
  final List<FileChange> changes;

  /// Short status shown under an assistant reply, e.g. a preview limitation.
  final String? note;
  final bool isError;

  ChatMessage copyWith({
    String? text,
    List<FileChange>? changes,
    String? note,
    bool? isError,
  }) {
    return ChatMessage(
      role: role,
      text: text ?? this.text,
      changes: changes ?? this.changes,
      note: note ?? this.note,
      isError: isError ?? this.isError,
    );
  }

  Map<String, Object?> toJson() => {
    'role': role.name,
    'text': text,
    if (changes.isNotEmpty)
      'changes': [for (final change in changes) change.toJson()],
    if (note != null) 'note': note,
    if (isError) 'isError': true,
  };

  factory ChatMessage.fromJson(Map<String, Object?> json) => ChatMessage(
    role: ChatRole.values.byName(json['role']! as String),
    text: json['text']! as String,
    changes: [
      for (final change in (json['changes'] as List?) ?? const [])
        FileChange.fromJson((change as Map).cast<String, Object?>()),
    ],
    note: json['note'] as String?,
    isError: (json['isError'] as bool?) ?? false,
  );
}
