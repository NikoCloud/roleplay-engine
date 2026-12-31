/// The four kinds of text a user can write.
enum PartKind {
  speech,
  action,

  /// Private to the user. The character must never be sent this.
  thought,

  /// Guidance for the scene, not something anyone said.
  direction,
}

/// A stretch of a message that is all one kind.
///
/// The kind is stored with the text, never worked out from punctuation.
class MessagePart {
  const MessagePart(this.kind, this.text);

  factory MessagePart.fromJson(Map<String, Object?> json) => MessagePart(
    PartKind.values.byName(json['kind']! as String),
    json['text']! as String,
  );

  final PartKind kind;
  final String text;

  Map<String, Object?> toJson() => {'kind': kind.name, 'text': text};

  @override
  bool operator ==(Object other) =>
      other is MessagePart && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);
}
