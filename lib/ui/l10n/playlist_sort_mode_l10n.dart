import '../../core/providers/playlist_sort_mode.dart';
import '../../l10n/app_localizations.dart';

/// Подписи режимов сортировки плейлиста для меню и кнопки сортировки.
extension PlaylistSortModeL10n on PlaylistSortMode {
  String label(AppLocalizations l10n) {
    return switch (this) {
      PlaylistSortMode.date => l10n.sortByDate,
      PlaylistSortMode.title => l10n.sortByTitle,
      PlaylistSortMode.artist => l10n.sortByArtist,
      PlaylistSortMode.manual => l10n.sortManual,
    };
  }
}
