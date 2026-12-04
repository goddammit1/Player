import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/widgets.dart';

import '../../l10n/l10n.dart';

/// Имя исполнителя для отображения. Источники помечают подставленный
/// `Unknown` флагом `artistUnknown`; буквальное имя пользователя не трогаем.
String displayArtist(
  BuildContext context,
  String? artist, {
  bool fallback = false,
}) {
  final value = artist?.trim() ?? '';
  if (value.isEmpty || (fallback && value == 'Unknown')) {
    return context.l10n.unknownArtist;
  }
  return value;
}

/// Вариант для [MediaItem], который несёт флаг подстановки в extras.
String displayMediaArtist(BuildContext context, MediaItem? media) {
  final extras = media?.extras;
  return displayArtist(
    context,
    media?.artist,
    fallback:
        extras?['artistIsFallback'] == true || extras?['artistUnknown'] == true,
  );
}

String formatPlayerTime(Duration duration) {
  final total = duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (total % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}
