// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Player';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsAppearanceSubtitle => 'Change theme, search mode, haptics';

  @override
  String get settingsCacheTitle => 'Cache';

  @override
  String get settingsCacheSubtitle => 'Manage data for music, albums';

  @override
  String get settingsSourcesTitle => 'Sources';

  @override
  String get settingsSourcesSubtitle => 'Muzmo mirror and availability';

  @override
  String get settingsNetworkTitle => 'Network';

  @override
  String get settingsNetworkSubtitle => 'HTTP or SOCKS5 proxy for sources';

  @override
  String get settingsBackupTitle => 'Backup';

  @override
  String get settingsBackupSubtitle => 'Save your settings, playlists, history';

  @override
  String get settingsAboutTitle => 'About';

  @override
  String get settingsAboutSubtitle => 'App version, github, updates';

  @override
  String get settingsSoulseekTitle => 'Soulseek';

  @override
  String get settingsSoulseekSubtitle => 'P2P network, account, downloads';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceTheme => 'Theme';

  @override
  String get themeFixed => 'Fixed';

  @override
  String get themeFixedDescription => 'Default dark grey palette.';

  @override
  String get themeClassic => 'Classic';

  @override
  String get themeClassicDescription => 'Artwork colors, original algorithm.';

  @override
  String get themePerceptual => 'Perceptual';

  @override
  String get themePerceptualDescription =>
      'Artwork colors with even brightness and contrast.';

  @override
  String get themeBlur => 'Blur';

  @override
  String get themeBlurDescription => 'Blurred artwork behind the player.';

  @override
  String get appearanceColors => 'Colors';

  @override
  String get appearanceColorIntensity => 'Color intensity';

  @override
  String get intensityVibrant => 'Vibrant';

  @override
  String get intensityVibrantDescription => 'Strong artwork colors (100%).';

  @override
  String get intensityNeutral => 'Neutral';

  @override
  String get intensityNeutralDescription =>
      'Slightly muted artwork colors (80%).';

  @override
  String get intensityPastel => 'Pastel';

  @override
  String get intensityPastelDescription =>
      'Calm, washed-out artwork colors (50%).';

  @override
  String get appearanceSearch => 'Search';

  @override
  String get appearanceViewMode => 'View mode';

  @override
  String get viewGrid => 'Grid';

  @override
  String get viewList => 'List';

  @override
  String get viewGridDescription => 'Large artwork tiles with color frames.';

  @override
  String get viewListDescription => 'Compact list with small artwork.';

  @override
  String get appearanceLyrics => 'Lyrics';

  @override
  String get lyricsGradient => 'Gradient karaoke fill';

  @override
  String get lyricsGradientOn =>
      'The active line fills top to bottom as the track plays.';

  @override
  String get lyricsGradientOff =>
      'The active line is highlighted without animation.';

  @override
  String get lyricsBlur => 'Blur distant lines';

  @override
  String get lyricsBlurOn =>
      'Inactive lines fade into blur away from the current line.';

  @override
  String get lyricsBlurOff => 'All lines stay sharp.';

  @override
  String get lyricsTextSize => 'Text size';

  @override
  String get lyricsSizeSmall => 'Small';

  @override
  String get lyricsSizeMedium => 'Medium';

  @override
  String get lyricsSizeLarge => 'Large';

  @override
  String get lyricsFontWeight => 'Font weight';

  @override
  String get lyricsWeightLite => 'Lite';

  @override
  String get lyricsWeightDefault => 'Default';

  @override
  String get lyricsWeightHighlight => 'Highlight';

  @override
  String get lyricsTapCompensation => 'Tap compensation';

  @override
  String lyricsCompensationValue(int ms) {
    return '$ms ms · subtracted from every stamp. Wireless output delay is also subtracted.';
  }

  @override
  String get appearanceAnimation => 'Animation';

  @override
  String get appearancePlayerOpening => 'Player opening';

  @override
  String get animationFade => 'Fade';

  @override
  String get animationFadeDescription =>
      'Cross-fade between mini player and full screen.';

  @override
  String get animationMorphing => 'Morphing';

  @override
  String get animationMorphingDescription =>
      'Artwork flies from the mini player to its place.';

  @override
  String get appearancePlayer => 'Player';

  @override
  String get ambientGlow => 'Ambient loudness glow';

  @override
  String get ambientGlowOn =>
      'Background gradient brightens with the track loudness.';

  @override
  String get ambientGlowOff =>
      'Background stays static regardless of loudness.';

  @override
  String get appearanceHaptics => 'Haptics';

  @override
  String get vibrationFeedback => 'Vibration feedback';

  @override
  String get vibrationOn =>
      'Haptic feedback on playback controls, progress bar and queue interactions.';

  @override
  String get vibrationOff => 'Haptic feedback is disabled.';

  @override
  String get appearanceTabAnimations => 'Animations';

  @override
  String get appearanceTabOther => 'Other';

  @override
  String get appearanceEditPlayer => 'Edit Player';

  @override
  String get appearanceGeneralSection => 'General';

  @override
  String get appearanceInteractionSection => 'Interaction';

  @override
  String get appearanceTapAnimation => 'Tap animation';

  @override
  String get appearanceTapAnimationOn => 'Jelly motion, strong strength (14%).';

  @override
  String get appearanceTapAnimationOff =>
      'Buttons and cards have no press animation.';

  @override
  String get appearanceAnimationSpeed => 'Animation speed';

  @override
  String get appearanceSpeedFast => 'Fast';

  @override
  String get appearanceSpeedNormal => 'Normal';

  @override
  String get appearanceSpeedSmooth => 'Smooth';

  @override
  String get appearanceListsSection => 'Lists';

  @override
  String get appearanceListEntrance => 'List entrance';

  @override
  String get appearanceListEntranceOn => 'New rows slide in while scrolling.';

  @override
  String get appearanceListEntranceOff => 'Rows appear without animation.';

  @override
  String get appearanceMotion => 'Motion';

  @override
  String get appearanceMotionSpring => 'Spring';

  @override
  String get appearanceMotionGrow => 'Grow';

  @override
  String get appearanceVelocityBoost => 'Velocity boost';

  @override
  String get appearanceVelocityBoostOn =>
      'Spring gets stronger when you scroll fast.';

  @override
  String get appearanceVelocityBoostOff => 'Spring strength stays constant.';

  @override
  String get appearanceSpeed => 'Speed';

  @override
  String get appearanceSpeedSlow => 'Slow';

  @override
  String get appearanceSpringStrength => 'Spring strength';

  @override
  String get appearanceStrengthLight => 'Light';

  @override
  String get appearanceStrengthMedium => 'Medium';

  @override
  String get appearanceStrengthStrong => 'Strong';

  @override
  String get languageSection => 'Language';

  @override
  String get languageSystem => 'System';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageRussian => 'Русский';

  @override
  String get languageDescription =>
      'Interface language. System follows the device.';

  @override
  String get playlistsTitle => 'Playlists';

  @override
  String get homeSearch => 'Search';

  @override
  String get homeAddNew => 'Add new';

  @override
  String get homeCreateEmptyPlaylist => 'Create empty playlist';

  @override
  String get homeImportFromFile => 'Import from file';

  @override
  String get homeImportFromLink => 'Import from link';

  @override
  String get homeCouldNotLoadPlaylists => 'Could not load playlists';

  @override
  String get aboutTitle => 'About';

  @override
  String get aboutVersion => 'Version';

  @override
  String get aboutCheckUpdates => 'Check for updates';

  @override
  String get aboutDiagnosticLogs => 'Diagnostic logs';

  @override
  String aboutDiagnosticLogsSubtitle(int count) {
    return 'Last $count lines, credentials masked';
  }

  @override
  String get aboutDiagnosticReportSubtitle =>
      'Send this report to the developer if something goes wrong';

  @override
  String get aboutDiagnosticShareSubject => 'Player: diagnostic logs';

  @override
  String get aboutLicenses => 'Open-source licenses';

  @override
  String get aboutLicensesSubtitle => 'Packages, source and license texts';

  @override
  String get aboutDisclaimer => 'Disclaimer';

  @override
  String get aboutDisclaimerSubtitle => 'How sources and content are handled';

  @override
  String get aboutDisclaimerBody =>
      'Player is an open-source client for publicly available music sources and the Soulseek peer-to-peer network. It does not host, store, or stream copyrighted content from its own servers: audio is requested directly from third-party services or peers.\n\nThe app is not affiliated with Muzmo, SoundCloud, Soulseek, Genius, or their rightsholders. You are responsible for complying with the laws and terms of service that apply to you.';

  @override
  String get aboutSectionLinks => 'Links';

  @override
  String get aboutSourceCode => 'Source code';

  @override
  String get aboutReportIssue => 'Report Issue';

  @override
  String get aboutSectionDetails => 'Details';

  @override
  String get searchPlaceholder => 'Search...';

  @override
  String get searchRecent => 'Recent searches';

  @override
  String get searchClearAll => 'Clear all';

  @override
  String get searchStartTyping => 'Start typing to search';

  @override
  String get searchSearchingPeers => 'Searching peers…';

  @override
  String searchCantReachAnySource(String summary) {
    return 'Couldn\'t reach any source$summary. Check your network or proxy settings.';
  }

  @override
  String get searchSomeSourcesFailed =>
      'Some sources couldn\'t be reached. Results may be incomplete.';

  @override
  String get searchNoMatches => 'No matches found. Try another query.';

  @override
  String get searchTryAgain => 'Try again';

  @override
  String get searchNetworkSettings => 'Network settings';

  @override
  String searchSourceUnavailable(String name) {
    return '$name, unavailable';
  }

  @override
  String searchSourceFailedSemantics(String name, String reason) {
    return '$name, last search failed ($reason). Select to retry.';
  }

  @override
  String get searchSourceFailedTooltip =>
      'Last search failed. Select the source to retry.';

  @override
  String get sourceTimedOut => 'timed out';

  @override
  String get sourceNetworkError => 'network error';

  @override
  String sourceHttpCode(String code) {
    return 'HTTP $code';
  }

  @override
  String get sourceInitError => 'could not initialize';

  @override
  String sourceFailureTooltip(String reason) {
    return 'Last search failed: $reason. Select the source to retry.';
  }

  @override
  String get sourceFailureTimeoutEmpty => 'The source did not respond in time.';

  @override
  String get sourceFailureNetworkEmpty =>
      'The source could not be reached over the network.';

  @override
  String sourceFailureHttpEmpty(String code) {
    return 'The source returned HTTP $code.';
  }

  @override
  String get sourceFailureInitEmpty =>
      'The source could not initialize its session or client ID.';

  @override
  String get play => 'Play';

  @override
  String get playFolder => 'Play folder';

  @override
  String trackCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
      zero: 'No tracks',
    );
    return '$_temp0';
  }

  @override
  String get orderSaved => 'Order saved';

  @override
  String get rename => 'Rename';

  @override
  String get removeCoverImage => 'Remove cover image';

  @override
  String get setCoverImage => 'Set cover image';

  @override
  String get exportPlaylist => 'Export playlist';

  @override
  String get shareLink => 'Share link';

  @override
  String get cacheAllTracks => 'Cache all tracks';

  @override
  String get deletePlaylist => 'Delete playlist';

  @override
  String get nothingToCache => 'Nothing to cache';

  @override
  String get cachingAlreadyRunning => 'Caching is already running';

  @override
  String get cachingFailed => 'Caching failed';

  @override
  String cachingCancelled(int done, int total) {
    return 'Caching cancelled — $done of $total saved';
  }

  @override
  String playlistCached(int downloaded, int already) {
    return 'Playlist cached: $downloaded downloaded, $already already cached';
  }

  @override
  String playlistCachedWithUnavailable(
    int downloaded,
    int already,
    int unavailable,
  ) {
    return 'Playlist cached: $downloaded downloaded, $already already cached, $unavailable unavailable';
  }

  @override
  String cachedWithErrors(int failed, int total) {
    return 'Cached with errors: $failed of $total failed';
  }

  @override
  String get playlistExported => 'Playlist exported';

  @override
  String get exportFailed => 'Export failed';

  @override
  String get gotIt => 'Got it';

  @override
  String get renamePlaylist => 'Rename Playlist';

  @override
  String get renamePlaylistSubtitle => 'Choose a new title for this collection';

  @override
  String get playlistNameHint => 'Playlist name...';

  @override
  String get save => 'Save';

  @override
  String get sortBy => 'Sort by';

  @override
  String get playlistDeleted => 'Playlist deleted';

  @override
  String get pause => 'Pause';

  @override
  String get shuffle => 'Shuffle';

  @override
  String get reorderTracks => 'Reorder tracks';

  @override
  String get nothingFound => 'Nothing found';

  @override
  String get noTracksYet => 'No tracks yet.\nFind some via Search 🔍';

  @override
  String get removeFromPlaylist => 'Remove from playlist';

  @override
  String get findReplacement => 'Find replacement';

  @override
  String youtubeUnavailable(String artist) {
    return '$artist · YouTube unavailable';
  }

  @override
  String replaceTrackTitle(String title) {
    return 'Replace \"$title\"';
  }

  @override
  String get replacementHint => 'Tap to preview · Long press to replace';

  @override
  String searchFailed(String error) {
    return 'Search failed: $error';
  }

  @override
  String get noResultsFound => 'No results found';

  @override
  String get useThisTrack => 'Use this track';

  @override
  String get sortByDate => 'By date';

  @override
  String get sortByTitle => 'By title';

  @override
  String get sortByArtist => 'By artist';

  @override
  String get sortManual => 'Manual';

  @override
  String get playlistSearchHint => 'Search in playlist';

  @override
  String get noTrack => 'No track';

  @override
  String get lyricsSearching => 'Searching for lyrics…';

  @override
  String get lyricsInstrumentalTitle => 'Instrumental';

  @override
  String get lyricsInstrumentalBody => 'This track has no lyrics.';

  @override
  String get lyricsLoadFailedTitle => 'Couldn\'t load lyrics';

  @override
  String get lyricsCheckConnection => 'Check your connection and try again.';

  @override
  String get retry => 'Retry';

  @override
  String get lyricsNotFoundTitle => 'Not found';

  @override
  String get lyricsNotFoundBody => 'No lyrics found for this track.';

  @override
  String get lyricsDone => 'Done';

  @override
  String get lyricsAdd => 'Add lyrics';

  @override
  String get lyricsResync => 'Resync';

  @override
  String get lyricsSync => 'Sync';

  @override
  String get undo => 'Undo';

  @override
  String get undoStamp => 'Undo stamp';

  @override
  String get instrumentalBreak => 'Instrumental break';

  @override
  String lyricsSyncSemantics(String text) {
    return '$text, tap when this line starts';
  }

  @override
  String lyricsSaveFailed(String error) {
    return 'Failed to save lyrics: $error';
  }

  @override
  String get changeAlbum => 'Change album';

  @override
  String get restoreOriginal => 'Restore original';

  @override
  String get dateEarlier => 'Earlier';

  @override
  String get dateToday => 'Today';

  @override
  String get dateYesterday => 'Yesterday';

  @override
  String dateLong(String month, int day, int year) {
    return '$month $day, $year';
  }

  @override
  String get monthJanuary => 'January';

  @override
  String get monthFebruary => 'February';

  @override
  String get monthMarch => 'March';

  @override
  String get monthApril => 'April';

  @override
  String get monthMay => 'May';

  @override
  String get monthJune => 'June';

  @override
  String get monthJuly => 'July';

  @override
  String get monthAugust => 'August';

  @override
  String get monthSeptember => 'September';

  @override
  String get monthOctober => 'October';

  @override
  String get monthNovember => 'November';

  @override
  String get monthDecember => 'December';

  @override
  String get downloadsTitle => 'Downloads';

  @override
  String get downloadsFind => 'Find in downloads';

  @override
  String get downloadsFailedLoad => 'Failed to load downloads';

  @override
  String get downloadsFailedPause => 'Failed to pause download';

  @override
  String get downloadsFailedResume => 'Failed to resume download';

  @override
  String get downloadsFailedCancel => 'Failed to cancel download';

  @override
  String get downloadsFailedRetry => 'Couldn\'t retry this download';

  @override
  String get downloadsFailedClearFailed => 'Couldn\'t clear failed downloads';

  @override
  String get downloadsRemove => 'Remove from downloads';

  @override
  String get downloadsRemoved => 'Removed from downloads';

  @override
  String get downloadsFailedRemove => 'Failed to remove';

  @override
  String get downloadsClearTitle => 'Clear downloads';

  @override
  String get downloadsClearBody =>
      'All downloaded and cached tracks, including Soulseek downloads, will be deleted.\nThis action cannot be undone.';

  @override
  String get clear => 'Clear';

  @override
  String get downloadsCleared => 'Downloads cleared';

  @override
  String get downloadsFailedClear => 'Failed to clear downloads';

  @override
  String get downloading => 'Downloading';

  @override
  String get failed => 'Failed';

  @override
  String get downloadsEmptyTitle => 'No downloads yet';

  @override
  String get downloadsEmptyBody =>
      'Played and downloaded tracks will appear here';

  @override
  String get cacheTitle => 'Cache';

  @override
  String get cacheAudioSection => 'Audio Cache';

  @override
  String get cacheArtworkSection => 'Artwork Cache';

  @override
  String get cacheLyricsSection => 'Lyrics Cache';

  @override
  String get cacheCachedTracks => 'Cached tracks';

  @override
  String get cacheCachedArtwork => 'Cached artwork';

  @override
  String get cacheCachedLyrics => 'Cached lyrics';

  @override
  String get cacheClearAll => 'Clear all cache';

  @override
  String fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
      zero: 'No files',
    );
    return '$_temp0';
  }

  @override
  String get unlimited => 'Unlimited';

  @override
  String get noLimit => 'no limit';

  @override
  String get sizeLimit => 'Size limit';

  @override
  String sizeLimitFor(String title) {
    return '$title size limit';
  }

  @override
  String sizeOf(String limit) {
    return 'of $limit';
  }

  @override
  String get cacheClearAudioTitle => 'Clear audio cache?';

  @override
  String get cacheClearAudioBody =>
      'All cached tracks from every source, including Soulseek downloads, will be deleted. They will be re-downloaded on next play.';

  @override
  String get cacheAudioCleared => 'Audio cache cleared';

  @override
  String get cacheClearArtworkTitle => 'Clear artwork cache?';

  @override
  String get cacheClearArtworkBody =>
      'All cached artwork will be deleted. They will be re-downloaded on next view.';

  @override
  String get cacheArtworkCleared => 'Artwork cache cleared';

  @override
  String get cacheClearLyricsTitle => 'Clear lyrics cache?';

  @override
  String get cacheClearLyricsBody =>
      'Downloaded lyrics will be deleted. They will be downloaded again the next time a track is opened. Your edited lyrics are kept.';

  @override
  String get cacheLyricsCleared => 'Lyrics cache cleared';

  @override
  String get cacheClearAllTitle => 'Clear all cache?';

  @override
  String get cacheClearAllBody =>
      'All cached tracks, artwork and lyrics will be deleted. This cannot be undone.';

  @override
  String get cacheAllCleared => 'All cache cleared';

  @override
  String get cacheFailedClearAudio => 'Failed to clear audio cache';

  @override
  String get cancel => 'Cancel';

  @override
  String get streaming => 'Streaming';

  @override
  String get backupTitle => 'Backup';

  @override
  String get backupExport => 'Export everything';

  @override
  String get backupExportSubtitle => 'Save playlists, history and settings';

  @override
  String get backupExported => 'Backup exported';

  @override
  String backupExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get backupImport => 'Import everything';

  @override
  String get backupImportSubtitle => 'Restore playlists, history and settings';

  @override
  String get backupRestored => 'Data restored successfully';

  @override
  String backupImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get networkTitle => 'Network';

  @override
  String get proxySection => 'Proxy';

  @override
  String get connectionLabel => 'Connection';

  @override
  String get proxyDirectDescription =>
      'Uses a direct connection or the system HTTP proxy, if one is configured.';

  @override
  String get proxyRemoteDescription =>
      'Search and metadata only. Audio and images may load directly.';

  @override
  String get hostField => 'Host';

  @override
  String get portField => 'Port';

  @override
  String get usernameOptional => 'Username (optional)';

  @override
  String get passwordOptional => 'Password (optional)';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get saving => 'Saving…';

  @override
  String get resetting => 'Resetting…';

  @override
  String get resetToDirect => 'Reset to direct connection';

  @override
  String get checking => 'Checking…';

  @override
  String get check => 'Check';

  @override
  String get proxyKeystoreNote =>
      'The password is kept in the system keystore together with this proxy profile and is not included in backups. After importing a backup on another device, enter the password again.';

  @override
  String get networkSaved => 'Network settings saved';

  @override
  String get networkCouldNotLoad => 'Could not load network settings';

  @override
  String get networkCouldNotSave =>
      'Couldn\'t save proxy settings on this device';

  @override
  String get networkCouldNotReset => 'Couldn\'t reset proxy settings';

  @override
  String get resetProxyTitle => 'Reset proxy?';

  @override
  String get resetProxyBody =>
      'The proxy is disabled and the saved address, username and password are removed. Sources use a direct connection or the system HTTP proxy.';

  @override
  String get reset => 'Reset';

  @override
  String get directPasswordKeptNotice =>
      'Direct connection is active, but the old password could not be removed from the system keystore.';

  @override
  String get directRestored => 'Proxy disabled';

  @override
  String get directRestoredPasswordKept =>
      'Proxy disabled; saved password remains';

  @override
  String get directSaveFirst => 'No proxy: save a proxy first';

  @override
  String get appliedDirect => 'Applied: no proxy';

  @override
  String appliedProxy(String type) {
    return 'Applied: $type';
  }

  @override
  String get proxyTypeDirect => 'Direct';

  @override
  String get proxyDirectConnection => 'Direct connection';

  @override
  String get validationHost => 'Enter a proxy host, for example 127.0.0.1';

  @override
  String get validationPort => 'Port must be between 1 and 65535';

  @override
  String get validationUsernameOrClear =>
      'Enter a username or clear the password';

  @override
  String get validationHttpColon =>
      'HTTP Basic username cannot contain a colon';

  @override
  String get validationSocks5Password =>
      'SOCKS5 password cannot be empty when a username is set';

  @override
  String get validationLineBreaks =>
      'Username and password cannot contain line breaks';

  @override
  String get validationSocks5TooLong =>
      'SOCKS5 username and password must be 255 bytes or shorter';

  @override
  String checkReachable(String code) {
    return 'Checked: the proxy and SoundCloud responded (HTTP $code).';
  }

  @override
  String checkTargetHttp(String code) {
    return 'Checked: the proxy works, but SoundCloud returned HTTP $code.';
  }

  @override
  String get check407 => 'The proxy rejected the credentials (HTTP 407).';

  @override
  String get checkSocks502 =>
      'The SOCKS5 proxy could not reach SoundCloud. Check its address and credentials.';

  @override
  String checkProxyHttp(String code) {
    return 'The proxy returned HTTP $code.';
  }

  @override
  String checkTunnelHttp(String code) {
    return 'The proxy tunnel opened, but SoundCloud returned HTTP $code.';
  }

  @override
  String get checkNoResponse => 'Check failed: no response through the proxy.';

  @override
  String get sourcesMirrorUrl => 'Mirror URL';

  @override
  String sourcesInvalidUrl(String url) {
    return 'Enter a valid http(s) URL, for example $url';
  }

  @override
  String get sourcesSaved => 'Mirror saved. New searches use this address.';

  @override
  String get sourcesSaveFailed => 'Couldn\'t save the mirror on this device';

  @override
  String get sourcesResetDone => 'Default mirror restored';

  @override
  String get sourcesResetFailed => 'Couldn\'t reset the mirror';

  @override
  String sourcesDescription(String url) {
    return 'Used for search and for resolving stream URLs. Default: $url. Cached results are not affected.';
  }

  @override
  String get historyTitle => 'History';

  @override
  String get historyClearTitle => 'Clear History';

  @override
  String get historyClearBody =>
      'Remove all listening history?\nThis action cannot be undone.';

  @override
  String get historyEmpty => 'No listening history yet';

  @override
  String get historySearchHint => 'Played before?';

  @override
  String historyLoadFailed(String error) {
    return 'Failed to load history:\n$error';
  }

  @override
  String get historySourceUnavailable => 'Source unavailable for this track';

  @override
  String get historyRemove => 'Remove from history';

  @override
  String licensesLoadFailed(String error) {
    return 'Could not load licenses: $error';
  }

  @override
  String get licensesGplSection => 'GPL-3.0';

  @override
  String get licensesApplicationLibraries => 'Application libraries';

  @override
  String get licensesTransitive => 'Transitive dependencies';

  @override
  String get licensesPlatform => 'Platform & engine';

  @override
  String licensesNothingMatchesQuery(String query) {
    return 'Nothing matches \"$query\".';
  }

  @override
  String licensesCouldNotOpen(String url) {
    return 'Could not open $url';
  }

  @override
  String get licensesSearchHint => 'Search packages or licenses';

  @override
  String get licensesNothingMatches => 'Nothing matches.';

  @override
  String get licensesNoWarranty => 'Comes with no warranty.';

  @override
  String get licensesNoText =>
      'No license text is registered for this package.';

  @override
  String get writeHere => 'Write here...';

  @override
  String get createPlaylist => 'Create Playlist';

  @override
  String get evokeNewFeelings => 'Evoke new feelings';

  @override
  String get writeYourMood => 'Write your mood...';

  @override
  String get create => 'Create';

  @override
  String get confirm => 'Confirm';

  @override
  String get ok => 'OK';

  @override
  String reportBuildFailed(String error) {
    return 'Failed to build report: $error';
  }

  @override
  String get close => 'Close';

  @override
  String get copied => 'Copied';

  @override
  String get copy => 'Copy';

  @override
  String get share => 'Share';

  @override
  String get updateChecking => 'Checking for updates...';

  @override
  String get updateUpToDate => 'You are up to date';

  @override
  String updateCurrentVersion(String version) {
    return 'Current version: $version';
  }

  @override
  String get updateCheckFailed => 'Update check failed';

  @override
  String get updateNoNotes => 'No release notes were provided.';

  @override
  String updateTitle(String version) {
    return 'Update $version';
  }

  @override
  String updateInstalled(String version) {
    return 'Installed: $version';
  }

  @override
  String updateDownloadingPercent(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get updateStartingDownload => 'Starting download...';

  @override
  String get updateLater => 'Later';

  @override
  String get updateBetaBanner =>
      'This is a beta release: bugs and instability are possible';

  @override
  String get updatePermissionRequired =>
      'Allow installation from this source, then tap “Install”.';

  @override
  String get updateActionOpenRelease => 'Open release page';

  @override
  String get updateActionInstallBeta => 'Install (beta)';

  @override
  String get updateActionInstall => 'Install';

  @override
  String get updateActionDownloadInstallBeta => 'Download and install (beta)';

  @override
  String get updateActionDownloadInstall => 'Download and install';

  @override
  String get updateWindowsReady =>
      'Downloaded. Tap “Install”: the app will close and restart updated.';

  @override
  String get updateAndroidReady =>
      'Downloaded. If the installer did not open, allow installation from this source and tap “Install”.';

  @override
  String get updateUnpacking => 'Unpacking update…';

  @override
  String get updateOpeningInstaller => 'Opening installer…';

  @override
  String get updateRestarting => 'Restarting…';

  @override
  String updateManualBody(String asset) {
    return 'No write access to the app folder. Download $asset from the release page and unpack it over the installed version.';
  }

  @override
  String get trackAddToPlaylist => 'Add to playlist';

  @override
  String get trackPlayNext => 'Play Next';

  @override
  String get volume => 'Volume';

  @override
  String get off => 'Off';

  @override
  String downloadFailed(String error) {
    return 'Download failed: $error';
  }

  @override
  String get queued => 'Queued';

  @override
  String get queuedAtPeer => 'Queued at peer';

  @override
  String get connectingToPeer => 'Connecting to peer…';

  @override
  String get paused => 'Paused';

  @override
  String deleteFailed(String error) {
    return 'Failed to delete: $error';
  }

  @override
  String get endOfSong => 'End of track';

  @override
  String minutesLeft(int minutes) {
    return '$minutes min left';
  }

  @override
  String get lessThanMinuteLeft => '<1 min left';

  @override
  String get cached => 'Cached';

  @override
  String get download => 'Download';

  @override
  String get availableOffline => 'Available offline';

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String get editInfo => 'Edit info';

  @override
  String get renamed => 'Renamed';

  @override
  String get artistAndTitle => 'Artist and title';

  @override
  String get editLyrics => 'Edit lyrics';

  @override
  String get edited => 'Edited';

  @override
  String get text => 'Text';

  @override
  String get details => 'Details';

  @override
  String get openFolder => 'Open folder';

  @override
  String downloadingPercent(int percent) {
    return 'Downloading… $percent%';
  }

  @override
  String get downloadingEllipsis => 'Downloading…';

  @override
  String get unknownError => 'unknown error';

  @override
  String get lyricsEditorLoadFailed =>
      'Couldn\'t load lyrics. You can add text manually.';

  @override
  String get lyricsEditorNotFound =>
      'No lyrics found. You can add text manually.';

  @override
  String lyricsEditorSaveFailed(String error) {
    return 'Failed to save lyrics: $error';
  }

  @override
  String get lyricsUnsyncTitle => 'Unsync lyrics?';

  @override
  String get lyricsUnsyncBody =>
      'All line timings will be cleared. The text will be kept.';

  @override
  String get lyricsUnsyncAction => 'Unsync';

  @override
  String get lyricsResetTitle => 'Reset lyrics?';

  @override
  String get lyricsResetBody =>
      'Your edits will be deleted. Lyrics will be downloaded again.';

  @override
  String get lyricsResetAction => 'Reset';

  @override
  String lyricsUnsyncFailed(String error) {
    return 'Failed to unsync: $error';
  }

  @override
  String lyricsResetFailed(String error) {
    return 'Failed to reset: $error';
  }

  @override
  String get lyricsDiscardTitle => 'Discard changes?';

  @override
  String get lyricsDiscardBody => 'Your lyrics edits will be lost.';

  @override
  String get lyricsDiscardAction => 'Discard';

  @override
  String get lyricsKeepEditing => 'Keep editing';

  @override
  String get lyricsResetMenu => 'Reset lyrics';

  @override
  String get lyricsPasteHint =>
      'Paste lyrics here. Each line becomes one lyric line.';

  @override
  String lyricsLineCount(int timed) {
    return 'Lines timed: $timed';
  }

  @override
  String get lyricsSaveSync => 'Save & sync';

  @override
  String get lyricsUnsyncButton => 'Unsync lyrics';

  @override
  String get sleepTimerTitle => 'Sleep Timer';

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get set => 'Set';

  @override
  String cachingPlaylist(String name) {
    return 'Caching \"$name\"';
  }

  @override
  String get cancelling => 'Cancelling…';

  @override
  String get findPlaylist => 'Find playlist';

  @override
  String get failedToLoad => 'Failed to load';

  @override
  String get addedToPlaylist => 'Added to playlist';

  @override
  String addedToPlaylists(int count) {
    return 'Added to $count playlists';
  }

  @override
  String get noPlaylistsYet => 'No playlists yet';

  @override
  String get newPlaylist => 'New playlist';

  @override
  String get playlistName => 'Playlist name';

  @override
  String get myPlaylist => 'My playlist';

  @override
  String get done => 'Done';

  @override
  String get queue => 'Queue';

  @override
  String get lyricsToggle => 'Lyrics';

  @override
  String get moreActions => 'More actions';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
      zero: '0 tracks',
    );
    return '$_temp0';
  }

  @override
  String get repeat => 'Repeat';

  @override
  String get queueEmpty => 'Queue is empty';

  @override
  String get source => 'Source';

  @override
  String get duration => 'Duration';

  @override
  String get output => 'Output';

  @override
  String get bitrate => 'Bitrate';

  @override
  String get unavailable => 'unavailable';

  @override
  String get wireless => 'Wireless';

  @override
  String get wired => 'Wired';

  @override
  String get titleCannotBeEmpty => 'Title cannot be empty';

  @override
  String saveFailed(String error) {
    return 'Failed to save: $error';
  }

  @override
  String get originalRestored => 'Original info restored';

  @override
  String resetFailed(String error) {
    return 'Failed to reset: $error';
  }

  @override
  String get editTrackInfo => 'Edit track info';

  @override
  String get artist => 'Artist';

  @override
  String get titleField => 'Title';

  @override
  String get fromFilename => 'From filename';

  @override
  String get use => 'Use';

  @override
  String get resetToOriginal => 'Reset to original';

  @override
  String get importFailed => 'Import failed';

  @override
  String get importComplete => 'Import complete';

  @override
  String importAdded(int count) {
    return 'Added: $count';
  }

  @override
  String get importFromLinkTitle => 'Import from link';

  @override
  String get pasteShareLink => 'Paste a shared playlist link';

  @override
  String get shareLinkHint => 'https://…/p/…';

  @override
  String get importAction => 'Import';

  @override
  String get importPlaylistTitle => 'Import playlist?';

  @override
  String playlistShareSummary(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return '\"$name\" · $_temp0';
  }

  @override
  String playlistAdded(String name) {
    return 'Playlist \"$name\" added';
  }

  @override
  String get shareFailed => 'Share failed';

  @override
  String get linkCopied => 'Link copied to clipboard';

  @override
  String linkCopiedExpires(String expiry) {
    return 'Link copied — expires $expiry (local time)';
  }

  @override
  String linkExpires(String expiry) {
    return 'Link expires $expiry (local time)';
  }

  @override
  String dateShort(int day, String month, int year) {
    return '$day $month $year';
  }

  @override
  String get monthShortJan => 'Jan';

  @override
  String get monthShortFeb => 'Feb';

  @override
  String get monthShortMar => 'Mar';

  @override
  String get monthShortApr => 'Apr';

  @override
  String get monthShortMay => 'May';

  @override
  String get monthShortJun => 'Jun';

  @override
  String get monthShortJul => 'Jul';

  @override
  String get monthShortAug => 'Aug';

  @override
  String get monthShortSep => 'Sep';

  @override
  String get monthShortOct => 'Oct';

  @override
  String get monthShortNov => 'Nov';

  @override
  String get monthShortDec => 'Dec';

  @override
  String downloadingTrack(String title) {
    return 'Downloading \"$title\"…';
  }

  @override
  String get downloadStarted => 'Download started';

  @override
  String get savedForOffline => 'Saved for offline';

  @override
  String get playNext => 'Play next';

  @override
  String get addToQueue => 'Add to queue';

  @override
  String get addToPlaylistEllipsis => 'Add to playlist…';

  @override
  String get removeDownload => 'Remove download';

  @override
  String get downloadPaused => 'Download paused';

  @override
  String get downloadStatusUnavailable => 'Download status unavailable';

  @override
  String get sleepTimerEllipsis => 'Sleep timer…';

  @override
  String willPlayNext(String title) {
    return '\"$title\" will play next';
  }

  @override
  String addedToQueue(String title) {
    return '\"$title\" added to queue';
  }

  @override
  String couldNotLoadPlaylistsWithError(String error) {
    return 'Could not load playlists: $error';
  }

  @override
  String get nameField => 'Name';

  @override
  String deletePlaylistConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get clearQueue => 'Clear queue';

  @override
  String get clearQueueBody =>
      'Playback will stop and all tracks will be removed from the queue.';

  @override
  String get playNow => 'Play now';

  @override
  String get removeFromQueue => 'Remove from queue';

  @override
  String get trackColumn => 'Track';

  @override
  String get noTrackPlaying => 'No track playing';

  @override
  String get boost => 'Boost';

  @override
  String get changeCover => 'Change cover';

  @override
  String get remove => 'Remove';

  @override
  String get delete => 'Delete';

  @override
  String get lessThanMinuteShort => '<1 min';

  @override
  String get transferIdle => 'Idle';

  @override
  String get transferConnecting => 'Connecting';

  @override
  String get transferSearching => 'Searching';

  @override
  String get transferPrebuffered => 'Prebuffered';

  @override
  String get transferCompleted => 'Completed';

  @override
  String get transferCancelled => 'Cancelled';

  @override
  String get resume => 'Resume';

  @override
  String get peerOffline => 'Peer offline';

  @override
  String get peerUnreachable => 'Peer unreachable';

  @override
  String get queuedAtPeerNoReply => 'Queued at peer · no reply';

  @override
  String queuedAtPeerPlace(int place) {
    return 'Queued at peer · #$place';
  }

  @override
  String get pinned => 'Pinned';

  @override
  String get unpinned => 'Unpinned';

  @override
  String get pinFailed => 'Failed to update pin status';

  @override
  String get cacheFileRemoved => 'Cache file removed';

  @override
  String get removeCacheFileFailed => 'Failed to remove cache file';

  @override
  String cleanedUpFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cleaned up $count files',
      one: 'Cleaned up 1 file',
      zero: 'No files cleaned up',
    );
    return '$_temp0';
  }

  @override
  String get cleanupFailed => 'Cleanup failed';

  @override
  String get clearSoulseekCacheTitle => 'Clear all Soulseek cache?';

  @override
  String get clearSoulseekCacheBody =>
      'This will permanently remove all cached Soulseek files from this device. Pinned files will also be removed.';

  @override
  String removedFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $count files',
      one: 'Removed 1 file',
      zero: 'No files removed',
    );
    return '$_temp0';
  }

  @override
  String get soulseekCacheTitle => 'Soulseek cache';

  @override
  String get noCachedFiles => 'No cached files';

  @override
  String get downloadedSoulseekHere =>
      'Downloaded Soulseek files will appear here';

  @override
  String get cleanupLru => 'Cleanup (LRU)';

  @override
  String get clearAll => 'Clear all';

  @override
  String get incomplete => 'incomplete';

  @override
  String get unknown => 'Unknown';

  @override
  String get loadingFullFolder => 'Loading full folder…';

  @override
  String get peerUnavailableMatchesOnly =>
      'Peer unavailable — matched files only';

  @override
  String get matches => 'Matches';

  @override
  String get restOfFolder => 'Rest of folder';

  @override
  String get soulseekEnterCredentials => 'Enter username and password';

  @override
  String soulseekRetrying(int attempt, int max) {
    return 'Retrying ($attempt/$max)…';
  }

  @override
  String get soulseekConnectedCredsNotSaved =>
      'Connected, but credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.';

  @override
  String get soulseekConnectFailedDefault => 'Connect failed';

  @override
  String soulseekConnectionFailed(String message) {
    return 'Connection failed: $message';
  }

  @override
  String get soulseekSaved => 'Saved';

  @override
  String get soulseekCredsNotSaved =>
      'Credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.';

  @override
  String get soulseekGenerateTitle => 'Generate new account?';

  @override
  String get soulseekGenerateBody =>
      'The current username and password will be replaced by a new random Soulseek account and the app will reconnect.';

  @override
  String get soulseekGenerate => 'Generate';

  @override
  String get soulseekAccountGeneratedNotSaved =>
      'Account generated, but credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.';

  @override
  String soulseekAccountCreated(String username) {
    return 'Account $username created. Connecting…';
  }

  @override
  String get soulseekDisconnected => 'Disconnected';

  @override
  String get soulseekDisconnectFailed => 'Disconnect failed';

  @override
  String get soulseekClearTitle => 'Clear credentials?';

  @override
  String get soulseekClearBody =>
      'Your Soulseek username and password will be permanently removed from this device. You will need to enter them again to reconnect.';

  @override
  String get soulseekCredsCleared => 'Credentials cleared';

  @override
  String get soulseekClearFailed => 'Failed to clear credentials';

  @override
  String get listenerPort => 'Listener port';

  @override
  String get listenerPortSubtitle =>
      'Port for incoming peer connections (1–65535)';

  @override
  String get soulseekUnavailableWindowsTitle =>
      'Soulseek components are missing';

  @override
  String get soulseekUnavailableAndroidTitle =>
      'Soulseek is unavailable on this platform';

  @override
  String get soulseekUnavailableWindowsBody =>
      'The soulseek folder was not found next to the app. Build the app with tools/build_windows.ps1.';

  @override
  String get soulseekUnavailableAndroidBody =>
      'This feature requires the native Soulseek plugin which runs only on Android and Windows.';

  @override
  String get accountSection => 'Account';

  @override
  String get soulseekNoSignup =>
      'No sign-up needed: Soulseek registers any free username and password on first connect. Generate a ready account below or pick your own.';

  @override
  String get soulseekLargerHidden =>
      'Larger files are hidden from search results';

  @override
  String get advancedSection => 'Advanced';

  @override
  String get soulseekOnline => 'Online';

  @override
  String soulseekAsAccount(String name) {
    return 'as $name';
  }

  @override
  String get soulseekSigningIn => 'Signing in…';

  @override
  String get soulseekOffline => 'Offline';

  @override
  String get soulseekDisconnect => 'Disconnect';

  @override
  String get soulseekConnect => 'Connect';

  @override
  String get soulseekStateDisconnected => 'Disconnected';

  @override
  String get soulseekStateConnecting => 'Connecting…';

  @override
  String get soulseekStateConnected => 'Connected';

  @override
  String get soulseekStateReconnecting => 'Reconnecting…';

  @override
  String get soulseekStateFailed => 'Connection failed';

  @override
  String get soulseekP2PBody =>
      'Soulseek is a peer-to-peer network: you download directly from other users, and your shared folder is visible to them.';

  @override
  String get soulseekNoticeBody =>
      'Soulseek support includes a modified version of Soulseek.NET. It is not maintained by, endorsed by, or affiliated with the Soulseek.NET project or its authors.';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get generateAccount => 'Generate account';

  @override
  String get saveAndReconnect => 'Save and reconnect';

  @override
  String get losslessOnly => 'Lossless only';

  @override
  String get losslessFormats => 'FLAC, WAV, ALAC, APE, WV';

  @override
  String get formats => 'Formats';

  @override
  String get searchTimeout => 'Search timeout';

  @override
  String get searchTimeoutSemantics => 'Search timeout, seconds';

  @override
  String get maxFileSize => 'Max file size';

  @override
  String get playWhileDownloading => 'Play while downloading';

  @override
  String get playWhileDownloadingSubtitle =>
      'Start before the download finishes';

  @override
  String get parallelDownloads => 'Parallel downloads';

  @override
  String activeCount(int count) {
    return '$count active';
  }

  @override
  String get internalStorageDefault => 'Internal storage (default)';

  @override
  String get showLess => 'Show less';

  @override
  String get showMore => 'Show more';

  @override
  String get sharedFolder => 'Shared folder';

  @override
  String get sharedFolderBody =>
      'Soulseek shares files from the internal storage directory of the app. On Android, this is the app\'s private storage area. Downloaded files are cached here and available for sharing with other Soulseek users.';

  @override
  String get storageDiagnostics => 'Storage diagnostics';

  @override
  String get storageDiagnosticsSubtitle =>
      'Report for the developer if credentials fail to save. Contains no passwords.';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle => 'Send this report to the developer';

  @override
  String get diagnosticsShareSubject => 'Player: secure storage diagnostics';

  @override
  String get clearAccountData => 'Clear account data';

  @override
  String soulseekDownloadsSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Soulseek downloads',
      one: '1 Soulseek download',
    );
    return '$_temp0';
  }

  @override
  String playbackError(String error) {
    return 'Playback error: $error';
  }

  @override
  String proxySemantics(String label) {
    return '$label proxy';
  }

  @override
  String get languageSaveFailed => 'Couldn\'t save the language on this device';

  @override
  String peerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count peers',
      one: '1 peer',
      zero: '0 peers',
    );
    return '$_temp0';
  }

  @override
  String get unknownArtist => 'Unknown artist';

  @override
  String get betaBadge => 'BETA';

  @override
  String get licenseThirdPartyNotices => 'Third-party notices';

  @override
  String get licenseModifiedNotice => 'Modified-version notice';

  @override
  String get licenseUnknown => 'Unknown';

  @override
  String get proxyDirectSemantics => 'Direct connection';

  @override
  String get errorNotValidJson => 'Not a valid JSON file';

  @override
  String get errorUnexpectedJson => 'Unexpected JSON structure';

  @override
  String get errorNotPlaylistBackup => 'This file is not a playlist backup';

  @override
  String get errorNoPlaylistsInFile => 'No playlists found in file';

  @override
  String errorNoValidPlaylists(int skipped) {
    return 'No valid playlists in file ($skipped skipped)';
  }

  @override
  String errorUnsupportedBackupVersion(String version, int max) {
    return 'Unsupported backup version: $version (max supported: $max)';
  }

  @override
  String get errorNotFullBackup => 'Not a full backup file';

  @override
  String get errorShareEmpty => 'Playlist is empty - nothing to share';

  @override
  String errorShareTooMany(int max) {
    return 'Playlist has too many tracks to share (max $max)';
  }

  @override
  String get errorShareTooLarge => 'Playlist is too large to share';

  @override
  String get errorShareInvalidResponse =>
      'Share server returned an invalid response';

  @override
  String get errorShareEmptyResponse =>
      'Share server returned an empty response';

  @override
  String get errorShareNotLink => 'This is not a playlist link';

  @override
  String get errorShareNotConfigured => 'Sharing by link is not configured';

  @override
  String get errorShareNotFound =>
      'Playlist not found - the link may be broken or expired';

  @override
  String get errorShareRateLimited => 'Too many shares - try again in a minute';

  @override
  String get errorShareUnavailable =>
      'Share server is temporarily unavailable - try again later';

  @override
  String errorShareServerStatus(String status) {
    return 'Share server error ($status)';
  }

  @override
  String get errorShareReach => 'Could not reach the share server';

  @override
  String errorUpdateHttp(String code) {
    return 'Update server returned HTTP $code';
  }

  @override
  String get errorUpdateNoReleases =>
      'Update server returned no published releases';

  @override
  String errorUpdateNoAsset(String asset) {
    return 'The newest release does not contain $asset';
  }

  @override
  String get errorUpdateNoTag => 'The newest release has no version tag';

  @override
  String errorUpdateManifestHttp(String code) {
    return 'version.json returned HTTP $code';
  }

  @override
  String errorUpdateSchema(String schema) {
    return 'Unsupported version.json schema $schema';
  }

  @override
  String get errorUpdateManifestNoVersion => 'version.json has no version';

  @override
  String get errorUpdateEmptyPackage =>
      'The downloaded update package is empty';

  @override
  String errorUpdateMissingExe(String file) {
    return 'The update package does not contain $file';
  }

  @override
  String get errorUpdateUnpack => 'Couldn\'t unpack the update package';

  @override
  String get errorUpdateUnsupported =>
      'In-app installation is available only on Android and Windows';

  @override
  String get errorUpdateActionFailed =>
      'Couldn\'t download or install the update';

  @override
  String get errorProxyRead => 'Could not read network settings';

  @override
  String get errorProxyPasswordUnavailable =>
      'Stored proxy password is unavailable';

  @override
  String get errorProxyPasswordMissing =>
      'Proxy password is missing; enter it again';

  @override
  String get errorProxyPasswordOther =>
      'Saved password belongs to another proxy; enter it again';

  @override
  String get errorProxySocks5Password =>
      'SOCKS5 password cannot be empty; enter it again';

  @override
  String get errorProxyStart => 'Could not start the proxy; using Direct';

  @override
  String errorSearchNoResponse(String source, int seconds) {
    return '$source: no response in $seconds s';
  }

  @override
  String get errorSoulseekKicked =>
      'Disconnected: this account signed in from another device';

  @override
  String get backupSaveDialogTitle => 'Save backup';

  @override
  String get backupPlaylistSubject => 'Player playlists backup';

  @override
  String get backupFullSubject => 'Player full backup';

  @override
  String get previousTrack => 'Previous track';

  @override
  String get nextTrack => 'Next track';

  @override
  String get rewind5 => 'Rewind 5 seconds';

  @override
  String get forward5 => 'Forward 5 seconds';

  @override
  String get mute => 'Mute';

  @override
  String get unmute => 'Unmute';

  @override
  String get cacheChannelName => 'Playlist caching';

  @override
  String get cacheChannelDescription => 'Progress of playlist caching';

  @override
  String cacheNotificationTitle(String name) {
    return 'Caching \"$name\"';
  }

  @override
  String cacheNotificationProgress(int completed, int total, String title) {
    return '$completed / $total · $title';
  }

  @override
  String get cacheNotificationCancelled => 'Caching cancelled';

  @override
  String get cacheNotificationDone => 'Playlist cached';

  @override
  String get cacheNotificationErrors => 'Caching finished with errors';

  @override
  String cacheNotificationBody(int downloaded, int cached) {
    return '$downloaded downloaded, $cached already cached';
  }

  @override
  String cacheNotificationBodyWithErrors(
    int downloaded,
    int cached,
    int failed,
  ) {
    return '$downloaded downloaded, $cached already cached, $failed failed';
  }

  @override
  String get trackMenu => 'Track menu';

  @override
  String get secondsShort => 's';

  @override
  String get millisecondsShort => 'ms';

  @override
  String get appearancePlayerLayout => 'Player layout';

  @override
  String get appearancePlayerLayoutSubtitle =>
      'Screen opened from the mini player';

  @override
  String get playerLayoutShow => 'Show';

  @override
  String get playerLayoutScrollUp => 'Scroll up';

  @override
  String get playerLayoutScrollDown => 'Scroll down';

  @override
  String get playerLayoutSaved => 'Layout applied';

  @override
  String get playerLayoutSaveFailed => 'Could not save the layout';

  @override
  String get playerLayoutLyricsPanel => 'Lyrics panel';

  @override
  String get playerLayoutMiniArtwork => 'Mini artwork';

  @override
  String get playerLayoutTrackSemantics => 'Seek';

  @override
  String get playerLayoutMoreLabel => 'More';

  @override
  String get playerLayoutUndo => 'Undo';

  @override
  String get playerLayoutRedo => 'Redo';

  @override
  String layoutElapsedValue(String time) {
    return 'Elapsed $time';
  }

  @override
  String layoutRemainingValue(String time) {
    return 'Left $time';
  }

  @override
  String layoutDurationValue(String time) {
    return 'Duration $time';
  }

  @override
  String get layoutRepeatOff => 'Off';

  @override
  String get layoutRepeatAll => 'All';

  @override
  String get layoutRepeatOne => 'One';

  @override
  String get layoutAlignLeft => 'Left';

  @override
  String get layoutAlignCenter => 'Center';

  @override
  String get layoutAlignRight => 'Right';

  @override
  String get layoutAlignTop => 'Top';

  @override
  String get layoutAlignMiddle => 'Middle';

  @override
  String get layoutAlignBottom => 'Bottom';

  @override
  String get layoutOverflowScroll => 'Scroll';

  @override
  String get layoutOverflowEllipsis => 'Ellipsis';

  @override
  String get layoutElementArtwork => 'Cover';

  @override
  String get layoutElementTitle => 'Track title';

  @override
  String get layoutElementArtist => 'Artist';

  @override
  String get layoutElementPrevious => 'Previous track';

  @override
  String get layoutElementPlayPause => 'Play / pause';

  @override
  String get layoutElementNext => 'Next track';

  @override
  String get layoutElementRepeat => 'Repeat';

  @override
  String get layoutElementLyrics => 'Lyrics';

  @override
  String get layoutElementQueue => 'Queue';

  @override
  String get layoutElementMore => 'More';

  @override
  String get layoutElementTrack => 'Progress track';

  @override
  String get layoutElementMarker => 'Position marker';

  @override
  String get layoutElementElapsed => 'Elapsed time';

  @override
  String get layoutElementRemaining => 'Duration / remaining';

  @override
  String get layoutArtworkSquare => 'Square';

  @override
  String get layoutArtworkFrame => 'In frame';

  @override
  String get layoutArtworkCard => 'Rounded card';

  @override
  String get layoutArtworkCircle => 'Circle';

  @override
  String get layoutTitleLargeCenter => 'Large centered';

  @override
  String get layoutTitleCompactLeft => 'Compact left';

  @override
  String get layoutTitleTwoLines => 'Two lines';

  @override
  String get layoutArtistCenter => 'Centered';

  @override
  String get layoutArtistCompactLeft => 'Compact left';

  @override
  String get layoutArtistSecondary => 'Secondary line';

  @override
  String get layoutNavDarkCircle => 'Dark circle';

  @override
  String get layoutNavOutlineSquare => 'Outlined square';

  @override
  String get layoutNavAccentSquare => 'Accent square';

  @override
  String get layoutNavFilledSquare => 'Filled circle';

  @override
  String get layoutNavArrowBare => 'Bare arrow';

  @override
  String get layoutPlayCapsule => 'Horizontal capsule';

  @override
  String get layoutPlayCircle => 'Circle';

  @override
  String get layoutPlayTallCapsule => 'Tall capsule';

  @override
  String get layoutPlayBare => 'Without backing';

  @override
  String get layoutPlayAccentSquare => 'Accent square';

  @override
  String get layoutControlIconOnly => 'Icon only';

  @override
  String get layoutRepeatCircle => 'Circle';

  @override
  String get layoutRepeatOutlineSquare => 'Outlined square';

  @override
  String get layoutRepeatPill => 'Mode capsule';

  @override
  String get layoutLyricsQuotesCircle => 'Quotes circle';

  @override
  String get layoutLyricsOutline => 'Outlined icon';

  @override
  String get layoutLyricsPill => 'Lyrics capsule';

  @override
  String get layoutQueueWidePill => 'Wide capsule';

  @override
  String get layoutQueueCompactCircle => 'Compact circle';

  @override
  String get layoutQueuePill => 'Queue capsule';

  @override
  String get layoutMoreCircleDots => 'Dots circle';

  @override
  String get layoutMoreOutlineSquare => 'Outlined square';

  @override
  String get layoutMorePill => 'More capsule';

  @override
  String get layoutTrackSplitBar => 'Split bar';

  @override
  String get layoutTrackThinLine => 'Thin line';

  @override
  String get layoutTrackFilledCapsule => 'Filled capsule';

  @override
  String get layoutTrackSegments => 'Segments';

  @override
  String get layoutTrackWave => 'Wave';

  @override
  String get layoutTrackTicks => 'Ticks';

  @override
  String get layoutMarkerBar => 'Vertical bar';

  @override
  String get layoutMarkerDot => 'Dot';

  @override
  String get layoutMarkerRing => 'Ring';

  @override
  String get layoutMarkerCapsule => 'Short capsule';

  @override
  String get layoutMarkerTouchOnly => 'On touch only';

  @override
  String get layoutTimeCompact => 'Compact';

  @override
  String get layoutTimeLabeled => 'With label';

  @override
  String get layoutTimeDuration => 'Full duration';

  @override
  String get layoutTimeRemaining => 'Remaining';

  @override
  String get layoutTimePill => 'Time in capsule';

  @override
  String get layoutTitleBadge => 'Title on backing';

  @override
  String get layoutLyricsPanelCompact => 'Compact lyrics';

  @override
  String get layoutTrackAmplitude => 'Audio waveform';

  @override
  String get playerEditorBack => 'Back';

  @override
  String get playerEditorCancelAll => 'Discard all changes';

  @override
  String get playerEditorAllUndone => 'All changes discarded';

  @override
  String get playerEditorZones => 'Zones';

  @override
  String get playerEditorThemes => 'Themes';

  @override
  String get playerEditorDefaultLayout => 'Default';

  @override
  String get playerEditorMyLayout => 'My layout';

  @override
  String get playerEditorApplyLayout => 'Apply';

  @override
  String get playerEditorNoSavedLayouts => 'Press Done to save this layout';

  @override
  String get playerEditorZoneArtwork => 'Artwork';

  @override
  String get playerEditorZoneData => 'Track info';

  @override
  String get playerEditorZoneControls => 'Controls';

  @override
  String get playerEditorZoneSlider => 'Slider';

  @override
  String get playerEditorZoneBottom => 'Bottom buttons';

  @override
  String get playerEditorPresetIconOnly => 'No background';

  @override
  String get playerEditorPrevPreset => 'Previous style';

  @override
  String get playerEditorNextPreset => 'Next style';

  @override
  String get playerEditorMoveUp => 'Move up';

  @override
  String get playerEditorMoveDown => 'Move down';

  @override
  String get playerEditorGestureHint =>
      'Tap a zone to select, tap again to edit, hold to move';

  @override
  String get playerEditorZonesHint => 'Tap a zone to add it to the scene';

  @override
  String get playerEditorAllZonesAdded => 'All zones are already on the scene';

  @override
  String get playerEditorDeleteZone => 'Delete zone';

  @override
  String get playerEditorDiscardTitle => 'Discard changes?';

  @override
  String get playerEditorDiscardBody =>
      'The draft layout will be lost. The saved layout stays as it is.';

  @override
  String get playerEditorKeepEditing => 'Keep editing';

  @override
  String get playerEditorLayoutName => 'Layout name';

  @override
  String get playerEditorSampleTitle => 'Midnight in the City (Extended Mix)';

  @override
  String get playerEditorSampleArtist => 'The Paper Lights';

  @override
  String get playerEditorZoneLyrics => 'Lyrics';

  @override
  String get playerEditorResize => 'Resize';

  @override
  String get playerEditorRemove => 'Remove';

  @override
  String get playerEditorResetSize => 'Reset size';

  @override
  String get playerEditorFocusHint =>
      'Move button to empty space to relocate it.';

  @override
  String get playerEditorGridSnap => 'Snap to grid';

  @override
  String get playerEditorNavButtons => 'Previous / next';

  @override
  String get playerEditorTimeStyle => 'Time style';

  @override
  String get playerEditorTimeMode => 'Time display';

  @override
  String get playerEditorAlign => 'Alignment';

  @override
  String get playerEditorOverflow => 'Long title';

  @override
  String get playerEditorAutoHeight => 'Auto height';

  @override
  String get playerEditorFixedHeight => 'Fixed height';

  @override
  String get playerEditorGrowWide => 'Wider';

  @override
  String get playerEditorGrowNarrow => 'Narrower';

  @override
  String get playerEditorGrowTall => 'Taller';

  @override
  String get playerEditorGrowShort => 'Shorter';

  @override
  String get playerEditorScenePlayer => 'Player';

  @override
  String get playerEditorSceneLyrics => 'With lyrics';

  @override
  String get playerEditorSaveAsNew => 'Save as new';

  @override
  String get playerEditorPresetPills => 'Capsules';

  @override
  String get playerEditorPresetOutline => 'Outlined';

  @override
  String get playerEditorPresetCircles => 'Circles';

  @override
  String get playerEditorAddNewButtons => 'Add new buttons';

  @override
  String get playerEditorAddElements => 'Add elements';

  @override
  String get playerEditorAllButtonsAdded =>
      'All buttons are already on the layout';

  @override
  String get playerEditorClearAll => 'Clear all zones';

  @override
  String get playerEditorEmptyCanvas => 'No zones on the layout';

  @override
  String get playerEditorAddZoneAction => 'Add zones';

  @override
  String get playerEditorMissingPlayPause =>
      'Add the Play / pause button before saving';

  @override
  String get playerEditorMissingLyricsPanel =>
      'Add the Lyrics zone before saving';

  @override
  String get layoutElementShuffle => 'Shuffle';

  @override
  String get layoutElementSleepTimer => 'Sleep timer';

  @override
  String get layoutElementDetails => 'Details';

  @override
  String get layoutElementAddToPlaylist => 'Add to playlist';

  @override
  String get layoutElementEditLyrics => 'Edit lyrics';

  @override
  String get layoutElementDownload => 'Download';

  @override
  String get layoutActionCircle => 'Circle';

  @override
  String get layoutActionOutlineSquare => 'Outlined square';

  @override
  String get layoutActionPill => 'Capsule';

  @override
  String get playerLayoutDamagedNotice =>
      'The saved layout is damaged. Initial is open; other layouts are still available.';

  @override
  String playerLayoutDamagedNamed(String name) {
    return 'Layout \"$name\" is damaged. Initial is open; other layouts are still available.';
  }

  @override
  String get playerLayoutMissingActiveNotice =>
      'The selected layout was not found. Initial is open.';

  @override
  String get playerLayoutUnsupportedVersion =>
      'The saved layout uses a newer format version. Showing the default layout.';

  @override
  String get playerLayoutReadFailedNotice =>
      'Could not read saved layouts. Initial is open.';
}
