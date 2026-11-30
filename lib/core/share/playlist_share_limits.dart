/// Лимиты публичного снимка плейлиста.
///
/// Источник истины — `share-server/src/limits.ts`. Значения продублированы,
/// чтобы клиент отклонял заведомо неподходящий снимок до сети и объяснял
/// причину; сервер всё равно проверяет всё заново.
class PlaylistShareLimits {
  PlaylistShareLimits._();

  static const int maxCompressedBytes = 256 * 1024;
  static const int maxJsonBytes = 4 * 1024 * 1024;
  static const int maxTracks = 3000;
  static const int maxNameLength = 200;
  static const int maxStringLength = 1000;
  static const int maxUrlLength = 2000;
  static const int maxExtraKeys = 32;
  static const int maxExtraKeyLength = 100;
  static const int maxExtraDepth = 4;
  static const int maxExtraNodes = 300;
}
