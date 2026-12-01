// lib/sources/source_exceptions.dart
//
// SRC-03: типизированные отказы источников. Нужны, чтобы поиск отличал
// «источник недоступен» (сеть, HTTP, инициализация) от успешного пустого
// ответа и от ошибки разбора, которую не надо показывать как сетевую.

class SourceUnavailableException implements Exception {
  const SourceUnavailableException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class SourceHttpException extends SourceUnavailableException {
  const SourceHttpException(this.statusCode, String source)
    : super('$source: HTTP $statusCode');

  final int statusCode;
}

/// Источник не смог подготовить сессию (например, SoundCloud не получил
/// `client_id`). Отличается от сетевого отказа, чтобы UI показал понятную
/// причину.
class SourceInitException extends SourceUnavailableException {
  const SourceInitException(super.message, {super.cause});
}
