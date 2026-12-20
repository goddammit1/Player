import 'dart:io' show HttpException, SocketException;

import 'package:dio/dio.dart';

/// The two origins serve the same snapshots and Genius API. Only the gateway
/// is registered for Android App Links. Never forward a self-hosted request.
abstract final class ShareServer {
  static const gateway =
      'https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net';
  static const worker =
      'https://player-share-server.player-share-server.workers.dev';
  static const configuredBaseUrl = String.fromEnvironment('SHARE_BASE_URL');

  static String normalize(String value) {
    final base = value.trim().replaceAll(RegExp(r'/+$'), '');
    final lower = base.toLowerCase();
    if (lower == gateway || lower == '$gateway:443') return gateway;
    return base;
  }

  /// Each operation starts at the configured origin. Rebuild the request
  /// once on transport or gateway failure, preserving the caller's Dio
  /// client (proxy, timeouts) and the original, replayable bytes.
  static Future<Response<T>> request<T>(
    String base,
    Future<Response<T>> Function(String origin) send,
  ) async {
    if (base != gateway) return send(base);
    try {
      final response = await send(base);
      // Genius clients accept all status codes, playlist clients throw.
      if (!_retryResponse(response)) return response;
    } on DioException catch (error) {
      final retry = switch (error.type) {
        DioExceptionType.badResponse => _retryResponse(error.response),
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => true,
        DioExceptionType.unknown =>
          error.error is SocketException || error.error is HttpException,
        _ => false,
      };
      if (!retry) rethrow;
    }
    return send(worker);
  }

  static bool _retryResponse(Response<dynamic>? response) {
    if (response == null) return false;
    final code = response.statusCode ?? 0;
    // Respect backoff and explicit Worker configuration/admission failures.
    return code >= 500 &&
        code < 600 &&
        response.headers['retry-after'] == null &&
        response.headers['x-share-error'] == null;
  }

  static Future<Response<dynamic>> searchGenius(
    Dio dio, {
    required String base,
    required String query,
    required String devToken,
    Duration? workerTimeout,
  }) => request<dynamic>(base, (origin) {
    final direct = origin.isEmpty;
    return dio.get<dynamic>(
      direct ? 'https://api.genius.com/search' : '$origin/api/genius/search',
      queryParameters: {'q': query, 'per_page': 10},
      options: Options(
        headers: {
          'Accept': 'application/json',
          if (direct) 'Authorization': 'Bearer $devToken',
        },
        receiveTimeout: direct ? null : workerTimeout,
      ),
    );
  });
}
