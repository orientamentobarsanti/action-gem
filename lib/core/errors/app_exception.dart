enum AppErrorCategory {
  network,
  auth,
  quota,
  notFound,
  conflict,
  parsing,
  validation,
  server,
  unknown,
}

class AppException implements Exception {
  final String code;
  final AppErrorCategory category;
  final String userMessage;
  final String? suggestion;
  final bool isRetryable;
  final Object? cause;
  final StackTrace? stackTrace;

  const AppException({
    required this.code,
    required this.category,
    required this.userMessage,
    this.suggestion,
    this.isRetryable = false,
    this.cause,
    this.stackTrace,
  });

  @override
  String toString() => 'AppException($code): $userMessage';
}