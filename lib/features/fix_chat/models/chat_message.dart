enum ChatRole {
  user,
  assistant,
  system,
}

enum FixPhase {
  idle,
  discoveringFiles,
  fetchingFiles,
  generatingFix,
  completed,
  failed,
}

class ChatMessage {
  final String id;
  final ChatRole role;
  final String text;
  final DateTime timestamp;
  final String? modelUsed;
  final List<String> targetFiles;
  final List<String> newFiles;
  final List<String> routeLogs;
  final String? errorCode;

  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
    this.modelUsed,
    this.targetFiles = const [],
    this.newFiles = const [],
    this.routeLogs = const [],
    this.errorCode,
  });

  bool get isError => errorCode != null && errorCode!.isNotEmpty;
}
