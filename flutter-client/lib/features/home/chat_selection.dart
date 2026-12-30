enum ChatSelectionKind { newSession, device, session }

class ChatSelection {
  const ChatSelection._(this.kind, this.id);

  const ChatSelection.newSession() : this._(ChatSelectionKind.newSession, null);

  const ChatSelection.device(String id) : this._(ChatSelectionKind.device, id);

  const ChatSelection.session(String id)
    : this._(ChatSelectionKind.session, id);

  final ChatSelectionKind kind;
  final String? id;

  @override
  bool operator ==(Object other) {
    return other is ChatSelection && other.kind == kind && other.id == id;
  }

  @override
  int get hashCode => Object.hash(kind, id);
}
