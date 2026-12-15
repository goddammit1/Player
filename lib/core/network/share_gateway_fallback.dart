import 'package:dio/dio.dart';

const playerShareGatewayHost =
    'd5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net';
const playerShareWorkerHost =
    'player-share-server.player-share-server.workers.dev';

final _playlistPath = RegExp(r'^/api/p/[0-9A-Za-z]{10}$');
const _availabilityStatuses = {500, 502, 503, 504};
const _credentialHeaders = {
  'authorization',
  'cookie',
  'host',
  'x-api-key',
  'proxy-authorization',
  'x-gateway-token',
  'x-real-remote-address',
};

bool _allowsFallback(RequestOptions request) => !request.headers.keys.any(
  (name) => _credentialHeaders.contains(name.toLowerCase()),
);

bool _isUnavailable(DioException error) => switch (error.type) {
  DioExceptionType.connectionTimeout ||
  DioExceptionType.sendTimeout ||
  DioExceptionType.receiveTimeout ||
  DioExceptionType.connectionError => true,
  DioExceptionType.badResponse => _availabilityStatuses.contains(
    error.response?.statusCode,
  ),
  _ => false,
};

/// Retries an anonymous, read-only Player API request via the same Worker
/// once if the canonical gateway is unavailable.
Future<Response<T>> getWithShareGatewayFallback<T>(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  Options? options,
}) async {
  Future<Response<T>> get(String target) =>
      dio.get<T>(target, queryParameters: queryParameters, options: options);

  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != playerShareGatewayHost ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      (uri.path != '/api/genius/search' && !_playlistPath.hasMatch(uri.path))) {
    return get(url);
  }

  final fallback = uri.replace(host: playerShareWorkerHost).toString();
  final Response<T> response;
  try {
    response = await get(url);
  } on DioException catch (error) {
    if (!_isUnavailable(error) || !_allowsFallback(error.requestOptions)) {
      rethrow;
    }
    return get(fallback);
  }
  if (_availabilityStatuses.contains(response.statusCode) &&
      _allowsFallback(response.requestOptions)) {
    return get(fallback);
  }
  return response;
}
