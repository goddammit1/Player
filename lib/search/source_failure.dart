// lib/search/source_failure.dart
//
// SRC-03: причина недоступности источника для чипа фильтра и пустого экрана.
// Храним не только «источник упал», но и почему: таймаут, сеть, HTTP-код
// или сбой инициализации (client_id / сессия). Ошибки разбора сюда не
// попадают.

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../sources/source_exceptions.dart';

enum SourceFailureKind { timeout, network, http, init }

class SourceFailure {
  const SourceFailure._(this.kind, {this.statusCode});

  const SourceFailure.timeout() : this._(SourceFailureKind.timeout);
  const SourceFailure.network() : this._(SourceFailureKind.network);
  const SourceFailure.http(int code)
    : this._(SourceFailureKind.http, statusCode: code);
  const SourceFailure.init() : this._(SourceFailureKind.init);

  final SourceFailureKind kind;
  final int? statusCode;

  /// Короткая подпись для чипа и семантики.
  String get shortLabel => switch (kind) {
    SourceFailureKind.timeout => 'timed out',
    SourceFailureKind.network => 'network error',
    SourceFailureKind.http => 'HTTP ${statusCode ?? 'error'}',
    SourceFailureKind.init => 'could not initialize',
  };

  /// Объяснение для tooltip чипа.
  String get tooltip =>
      'Last search failed: $shortLabel. Select the source to retry.';

  /// Текст пустого экрана выбранного источника.
  String get emptyMessage => switch (kind) {
    SourceFailureKind.timeout => 'The source did not respond in time.',
    SourceFailureKind.network =>
      'The source could not be reached over the network.',
    SourceFailureKind.http =>
      'The source returned HTTP ${statusCode ?? 'error'}.',
    SourceFailureKind.init =>
      'The source could not initialize its session or client ID.',
  };

  /// `null` для ошибок, которые нельзя выдавать за недоступность сети.
  static SourceFailure? fromError(Object error) {
    // Страховка для источника, который не обернул Dio-ошибку сам.
    if (error is DioException) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return const SourceFailure.timeout();
      }
      final status = error.response?.statusCode;
      if (status != null) return SourceFailure.http(status);
      return const SourceFailure.network();
    }
    if (error is SourceHttpException) {
      return SourceFailure.http(error.statusCode);
    }
    if (error is SourceInitException) return const SourceFailure.init();
    if (error is TimeoutException) return const SourceFailure.timeout();
    if (error is SourceUnavailableException ||
        error is SocketException ||
        error is HttpException ||
        error is HandshakeException) {
      return const SourceFailure.network();
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SourceFailure &&
      other.kind == kind &&
      other.statusCode == statusCode;

  @override
  int get hashCode => Object.hash(kind, statusCode);

  @override
  String toString() => 'SourceFailure($shortLabel)';
}
