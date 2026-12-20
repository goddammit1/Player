// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Player';

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get settingsAppearanceSubtitle => 'Тема, режим поиска, вибрация';

  @override
  String get settingsCacheTitle => 'Кэш';

  @override
  String get settingsCacheSubtitle => 'Управление данными музыки и обложек';

  @override
  String get settingsSourcesTitle => 'Источники';

  @override
  String get settingsSourcesSubtitle => 'Зеркало Muzmo и доступность';

  @override
  String get settingsNetworkTitle => 'Сеть';

  @override
  String get settingsNetworkSubtitle =>
      'HTTP- или SOCKS5-прокси для источников';

  @override
  String get settingsBackupTitle => 'Резервная копия';

  @override
  String get settingsBackupSubtitle =>
      'Сохранить настройки, плейлисты и историю';

  @override
  String get settingsAboutTitle => 'О приложении';

  @override
  String get settingsAboutSubtitle => 'Версия, GitHub, обновления';

  @override
  String get settingsSoulseekTitle => 'Soulseek';

  @override
  String get settingsSoulseekSubtitle => 'P2P-сеть, аккаунт, загрузки';

  @override
  String get appearanceTitle => 'Внешний вид';

  @override
  String get appearanceTheme => 'Тема';

  @override
  String get themeFixed => 'Фиксированная';

  @override
  String get themeFixedDescription => 'Стандартная тёмно-серая палитра.';

  @override
  String get themeClassic => 'Классическая';

  @override
  String get themeClassicDescription => 'Цвета обложки, исходный алгоритм.';

  @override
  String get themePerceptual => 'Перцептивная';

  @override
  String get themePerceptualDescription =>
      'Цвета обложки с ровной яркостью и контрастом.';

  @override
  String get themeBlur => 'Размытие';

  @override
  String get themeBlurDescription => 'Размытая обложка за плеером.';

  @override
  String get appearanceColors => 'Цвета';

  @override
  String get appearanceColorIntensity => 'Интенсивность цветов';

  @override
  String get intensityVibrant => 'Яркие';

  @override
  String get intensityVibrantDescription => 'Насыщенные цвета обложки (100%).';

  @override
  String get intensityNeutral => 'Нейтральные';

  @override
  String get intensityNeutralDescription =>
      'Слегка приглушённые цвета обложки (80%).';

  @override
  String get intensityPastel => 'Пастельные';

  @override
  String get intensityPastelDescription =>
      'Спокойные, приглушённые цвета обложки (50%).';

  @override
  String get appearanceSearch => 'Поиск';

  @override
  String get appearanceViewMode => 'Режим отображения';

  @override
  String get viewGrid => 'Сетка';

  @override
  String get viewList => 'Список';

  @override
  String get viewGridDescription => 'Крупные обложки в цветных рамках.';

  @override
  String get viewListDescription => 'Компактный список с маленькими обложками.';

  @override
  String get appearanceLyrics => 'Тексты песен';

  @override
  String get lyricsGradient => 'Градиентная заливка караоке';

  @override
  String get lyricsGradientOn =>
      'Активная строка заполняется сверху вниз по ходу трека.';

  @override
  String get lyricsGradientOff => 'Активная строка выделена без анимации.';

  @override
  String get lyricsBlur => 'Размывать дальние строки';

  @override
  String get lyricsBlurOn =>
      'Неактивные строки размываются по мере удаления от текущей.';

  @override
  String get lyricsBlurOff => 'Все строки остаются чёткими.';

  @override
  String get lyricsTextSize => 'Размер текста';

  @override
  String get lyricsSizeSmall => 'Малый';

  @override
  String get lyricsSizeMedium => 'Средний';

  @override
  String get lyricsSizeLarge => 'Крупный';

  @override
  String get lyricsFontWeight => 'Насыщенность шрифта';

  @override
  String get lyricsWeightLite => 'Лёгкая';

  @override
  String get lyricsWeightDefault => 'Обычная';

  @override
  String get lyricsWeightHighlight => 'Выразительная';

  @override
  String get lyricsTapCompensation => 'Компенсация нажатия';

  @override
  String lyricsCompensationValue(int ms) {
    return '$ms мс · вычитается из каждой метки. Задержка беспроводного вывода также вычитается.';
  }

  @override
  String get appearanceAnimation => 'Анимация';

  @override
  String get appearancePlayerOpening => 'Открытие плеера';

  @override
  String get animationFade => 'Затухание';

  @override
  String get animationFadeDescription =>
      'Плавный переход между мини-плеером и полным экраном.';

  @override
  String get animationMorphing => 'Морфинг';

  @override
  String get animationMorphingDescription =>
      'Обложка перелетает из мини-плеера на своё место.';

  @override
  String get appearancePlayer => 'Плеер';

  @override
  String get ambientGlow => 'Свечение по громкости';

  @override
  String get ambientGlowOn =>
      'Градиент фона становится ярче вместе с громкостью трека.';

  @override
  String get ambientGlowOff => 'Фон не меняется в зависимости от громкости.';

  @override
  String get appearanceHaptics => 'Вибрация';

  @override
  String get vibrationFeedback => 'Вибрация при взаимодействии';

  @override
  String get vibrationOn =>
      'Вибрация при управлении плеером, полосой прогресса и очередью.';

  @override
  String get vibrationOff => 'Вибрация отключена.';

  @override
  String get appearanceTabAnimations => 'Анимации';

  @override
  String get appearanceTabOther => 'Другое';

  @override
  String get appearanceEditPlayer => 'Изменить плеер';

  @override
  String get appearanceGeneralSection => 'Основное';

  @override
  String get appearanceInteractionSection => 'Взаимодействие';

  @override
  String get appearanceTapAnimation => 'Анимация нажатия';

  @override
  String get appearanceTapAnimationOn =>
      'Желейное движение, сильная амплитуда (14 %).';

  @override
  String get appearanceTapAnimationOff =>
      'У кнопок и карточек нет анимации нажатия.';

  @override
  String get appearanceAnimationSpeed => 'Скорость анимации';

  @override
  String get appearanceSpeedFast => 'Быстро';

  @override
  String get appearanceSpeedNormal => 'Обычно';

  @override
  String get appearanceSpeedSmooth => 'Плавно';

  @override
  String get appearanceListsSection => 'Списки';

  @override
  String get appearanceListEntrance => 'Появление списка';

  @override
  String get appearanceListEntranceOn => 'Новые строки выезжают при прокрутке.';

  @override
  String get appearanceListEntranceOff => 'Строки появляются без анимации.';

  @override
  String get appearanceMotion => 'Движение';

  @override
  String get appearanceMotionSpring => 'Пружина';

  @override
  String get appearanceMotionGrow => 'Рост';

  @override
  String get appearanceVelocityBoost => 'Усиление при скорости';

  @override
  String get appearanceVelocityBoostOn =>
      'Пружина сильнее при быстрой прокрутке.';

  @override
  String get appearanceVelocityBoostOff => 'Сила пружины постоянна.';

  @override
  String get appearanceSpeed => 'Скорость';

  @override
  String get appearanceSpeedSlow => 'Медленно';

  @override
  String get appearanceSpringStrength => 'Сила пружины';

  @override
  String get appearanceStrengthLight => 'Лёгкая';

  @override
  String get appearanceStrengthMedium => 'Средняя';

  @override
  String get appearanceStrengthStrong => 'Сильная';

  @override
  String get languageSection => 'Язык';

  @override
  String get languageSystem => 'Системный';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageRussian => 'Русский';

  @override
  String get languageDescription =>
      'Язык интерфейса. «Системный» следует настройкам устройства.';

  @override
  String get playlistsTitle => 'Плейлисты';

  @override
  String get homeSearch => 'Поиск';

  @override
  String get homeAddNew => 'Добавить';

  @override
  String get homeCreateEmptyPlaylist => 'Создать пустой плейлист';

  @override
  String get homeImportFromFile => 'Импортировать из файла';

  @override
  String get homeImportFromLink => 'Импортировать по ссылке';

  @override
  String get homeCouldNotLoadPlaylists => 'Не удалось загрузить плейлисты';

  @override
  String get aboutTitle => 'О приложении';

  @override
  String get aboutVersion => 'Версия';

  @override
  String get aboutCheckUpdates => 'Проверить обновления';

  @override
  String get aboutDiagnosticLogs => 'Логи диагностики';

  @override
  String aboutDiagnosticLogsSubtitle(int count) {
    return 'Последние $count строк, секреты скрыты';
  }

  @override
  String get aboutDiagnosticReportSubtitle =>
      'Отправьте отчёт разработчику, если что-то пошло не так';

  @override
  String get aboutDiagnosticShareSubject => 'Player: логи диагностики';

  @override
  String get aboutLicenses => 'Лицензии открытого кода';

  @override
  String get aboutLicensesSubtitle => 'Пакеты, исходный код и тексты лицензий';

  @override
  String get aboutDisclaimer => 'Отказ от ответственности';

  @override
  String get aboutDisclaimerSubtitle =>
      'Как обрабатываются источники и контент';

  @override
  String get aboutDisclaimerBody =>
      'Player — открытый клиент для общедоступных музыкальных источников и пиринговой сети Soulseek. Он не размещает, не хранит и не транслирует защищённый авторским правом контент со своих серверов: аудио запрашивается напрямую у сторонних сервисов или участников сети.\n\nПриложение не связано с Muzmo, SoundCloud, Soulseek, Genius и их правообладателями. Вы отвечаете за соблюдение законов и условий обслуживания, которые к вам применяются.';

  @override
  String get aboutSectionLinks => 'Ссылки';

  @override
  String get aboutSourceCode => 'Исходный код';

  @override
  String get aboutReportIssue => 'Сообщить об ошибке';

  @override
  String get aboutSectionDetails => 'Подробности';

  @override
  String get searchPlaceholder => 'Поиск...';

  @override
  String get searchRecent => 'Недавние запросы';

  @override
  String get searchClearAll => 'Очистить';

  @override
  String get searchStartTyping => 'Начните вводить запрос';

  @override
  String get searchSearchingPeers => 'Поиск по пользователям Soulseek…';

  @override
  String searchCantReachAnySource(String summary) {
    return 'Не удалось связаться ни с одним источником$summary. Проверьте сеть или настройки прокси.';
  }

  @override
  String get searchSomeSourcesFailed =>
      'Часть источников недоступна. Результаты могут быть неполными.';

  @override
  String get searchNoMatches => 'Ничего не найдено. Попробуйте другой запрос.';

  @override
  String get searchTryAgain => 'Повторить';

  @override
  String get searchNetworkSettings => 'Настройки сети';

  @override
  String searchSourceUnavailable(String name) {
    return '$name, недоступен';
  }

  @override
  String searchSourceFailedSemantics(String name, String reason) {
    return '$name, последний поиск не удался ($reason). Выберите, чтобы повторить.';
  }

  @override
  String get searchSourceFailedTooltip =>
      'Последний поиск не удался. Выберите источник, чтобы повторить.';

  @override
  String get sourceTimedOut => 'таймаут';

  @override
  String get sourceNetworkError => 'ошибка сети';

  @override
  String sourceHttpCode(String code) {
    return 'HTTP $code';
  }

  @override
  String get sourceInitError => 'не удалось инициализировать';

  @override
  String sourceFailureTooltip(String reason) {
    return 'Последний поиск не удался: $reason. Выберите источник, чтобы повторить.';
  }

  @override
  String get sourceFailureTimeoutEmpty => 'Источник не ответил вовремя.';

  @override
  String get sourceFailureNetworkEmpty => 'Источник недоступен по сети.';

  @override
  String sourceFailureHttpEmpty(String code) {
    return 'Источник вернул HTTP $code.';
  }

  @override
  String get sourceFailureInitEmpty =>
      'Источник не смог инициализировать сессию или client_id.';

  @override
  String get play => 'Играть';

  @override
  String get playFolder => 'Играть папку';

  @override
  String trackCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треков',
      few: '$count трека',
      one: '$count трек',
    );
    return '$_temp0';
  }

  @override
  String get orderSaved => 'Порядок сохранён';

  @override
  String get rename => 'Переименовать';

  @override
  String get removeCoverImage => 'Удалить обложку';

  @override
  String get setCoverImage => 'Установить обложку';

  @override
  String get exportPlaylist => 'Экспортировать плейлист';

  @override
  String get shareLink => 'Поделиться ссылкой';

  @override
  String get cacheAllTracks => 'Загрузить все треки в кэш';

  @override
  String get deletePlaylist => 'Удалить плейлист';

  @override
  String get nothingToCache => 'Нечего кэшировать';

  @override
  String get cachingAlreadyRunning => 'Кэширование уже выполняется';

  @override
  String get cachingFailed => 'Не удалось выполнить кэширование';

  @override
  String cachingCancelled(int done, int total) {
    return 'Кэширование отменено — сохранено $done из $total';
  }

  @override
  String playlistCached(int downloaded, int already) {
    return 'Плейлист в кэше: загружено $downloaded, уже было в кэше $already';
  }

  @override
  String playlistCachedWithUnavailable(
    int downloaded,
    int already,
    int unavailable,
  ) {
    return 'Плейлист в кэше: загружено $downloaded, уже было в кэше $already, недоступно $unavailable';
  }

  @override
  String cachedWithErrors(int failed, int total) {
    return 'Кэширование с ошибками: не удалось $failed из $total';
  }

  @override
  String get playlistExported => 'Плейлист экспортирован';

  @override
  String get exportFailed => 'Не удалось экспортировать';

  @override
  String get gotIt => 'Понятно';

  @override
  String get renamePlaylist => 'Переименовать плейлист';

  @override
  String get renamePlaylistSubtitle => 'Введите новое название плейлиста';

  @override
  String get playlistNameHint => 'Название плейлиста...';

  @override
  String get save => 'Сохранить';

  @override
  String get sortBy => 'Сортировка';

  @override
  String get playlistDeleted => 'Плейлист удалён';

  @override
  String get pause => 'Пауза';

  @override
  String get shuffle => 'Перемешать';

  @override
  String get reorderTracks => 'Изменить порядок';

  @override
  String get nothingFound => 'Ничего не найдено';

  @override
  String get noTracksYet => 'Пока нет треков.\nНайдите их через Поиск 🔍';

  @override
  String get removeFromPlaylist => 'Удалить из плейлиста';

  @override
  String get findReplacement => 'Найти замену';

  @override
  String youtubeUnavailable(String artist) {
    return '$artist · YouTube недоступен';
  }

  @override
  String replaceTrackTitle(String title) {
    return 'Заменить «$title»';
  }

  @override
  String get replacementHint =>
      'Нажмите для прослушивания · удерживайте для замены';

  @override
  String searchFailed(String error) {
    return 'Поиск не удался: $error';
  }

  @override
  String get noResultsFound => 'Ничего не найдено';

  @override
  String get useThisTrack => 'Использовать этот трек';

  @override
  String get sortByDate => 'По дате';

  @override
  String get sortByTitle => 'По названию';

  @override
  String get sortByArtist => 'По исполнителю';

  @override
  String get sortManual => 'Вручную';

  @override
  String get playlistSearchHint => 'Поиск в плейлисте';

  @override
  String get noTrack => 'Нет трека';

  @override
  String get lyricsSearching => 'Ищем текст песни…';

  @override
  String get lyricsInstrumentalTitle => 'Инструментал';

  @override
  String get lyricsInstrumentalBody => 'У этого трека нет текста.';

  @override
  String get lyricsLoadFailedTitle => 'Не удалось загрузить текст';

  @override
  String get lyricsCheckConnection =>
      'Проверьте соединение и попробуйте ещё раз.';

  @override
  String get retry => 'Повторить';

  @override
  String get lyricsNotFoundTitle => 'Не найдено';

  @override
  String get lyricsNotFoundBody => 'Текст для этого трека не найден.';

  @override
  String get lyricsDone => 'Готово';

  @override
  String get lyricsAdd => 'Добавить текст';

  @override
  String get lyricsResync => 'Синхронизировать заново';

  @override
  String get lyricsSync => 'Синхронизировать';

  @override
  String get undo => 'Отменить';

  @override
  String get undoStamp => 'Отменить метку';

  @override
  String get instrumentalBreak => 'Инструментальный проигрыш';

  @override
  String lyricsSyncSemantics(String text) {
    return '$text, нажмите, когда начнётся эта строка';
  }

  @override
  String lyricsSaveFailed(String error) {
    return 'Не удалось сохранить текст: $error';
  }

  @override
  String get changeAlbum => 'Сменить обложку';

  @override
  String get restoreOriginal => 'Вернуть исходную';

  @override
  String get dateEarlier => 'Ранее';

  @override
  String get dateToday => 'Сегодня';

  @override
  String get dateYesterday => 'Вчера';

  @override
  String dateLong(String month, int day, int year) {
    return '$day $month $year';
  }

  @override
  String get monthJanuary => 'января';

  @override
  String get monthFebruary => 'февраля';

  @override
  String get monthMarch => 'марта';

  @override
  String get monthApril => 'апреля';

  @override
  String get monthMay => 'мая';

  @override
  String get monthJune => 'июня';

  @override
  String get monthJuly => 'июля';

  @override
  String get monthAugust => 'августа';

  @override
  String get monthSeptember => 'сентября';

  @override
  String get monthOctober => 'октября';

  @override
  String get monthNovember => 'ноября';

  @override
  String get monthDecember => 'декабря';

  @override
  String get downloadsTitle => 'Загрузки';

  @override
  String get downloadsFind => 'Поиск в загрузках';

  @override
  String get downloadsFailedLoad => 'Не удалось загрузить список загрузок';

  @override
  String get downloadsFailedPause => 'Не удалось приостановить загрузку';

  @override
  String get downloadsFailedResume => 'Не удалось продолжить загрузку';

  @override
  String get downloadsFailedCancel => 'Не удалось отменить загрузку';

  @override
  String get downloadsFailedRetry => 'Не удалось повторить загрузку';

  @override
  String get downloadsFailedClearFailed =>
      'Не удалось очистить неудачные загрузки';

  @override
  String get downloadsRemove => 'Удалить из загрузок';

  @override
  String get downloadsRemoved => 'Удалено из загрузок';

  @override
  String get downloadsFailedRemove => 'Не удалось удалить';

  @override
  String get downloadsClearTitle => 'Очистить загрузки';

  @override
  String get downloadsClearBody =>
      'Все загруженные и кэшированные треки, включая загрузки Soulseek, будут удалены.\nЭто действие нельзя отменить.';

  @override
  String get clear => 'Очистить';

  @override
  String get downloadsCleared => 'Загрузки очищены';

  @override
  String get downloadsFailedClear => 'Не удалось очистить загрузки';

  @override
  String get downloading => 'Загружается';

  @override
  String get failed => 'Ошибка';

  @override
  String get downloadsEmptyTitle => 'Загрузок пока нет';

  @override
  String get downloadsEmptyBody =>
      'Прослушанные и загруженные треки появятся здесь';

  @override
  String get cacheTitle => 'Кэш';

  @override
  String get cacheAudioSection => 'Аудиокэш';

  @override
  String get cacheArtworkSection => 'Кэш обложек';

  @override
  String get cacheLyricsSection => 'Кэш текстов';

  @override
  String get cacheCachedTracks => 'Кэшированные треки';

  @override
  String get cacheCachedArtwork => 'Кэшированные обложки';

  @override
  String get cacheCachedLyrics => 'Кэшированные тексты';

  @override
  String get cacheClearAll => 'Очистить весь кэш';

  @override
  String fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count файла',
      many: '$count файлов',
      few: '$count файла',
      one: '$count файл',
    );
    return '$_temp0';
  }

  @override
  String get unlimited => 'Без ограничения';

  @override
  String get noLimit => 'без ограничения';

  @override
  String get sizeLimit => 'Лимит размера';

  @override
  String sizeLimitFor(String title) {
    return 'Лимит размера: $title';
  }

  @override
  String sizeOf(String limit) {
    return 'из $limit';
  }

  @override
  String get cacheClearAudioTitle => 'Очистить аудиокэш?';

  @override
  String get cacheClearAudioBody =>
      'Все кэшированные треки из всех источников, включая загрузки Soulseek, будут удалены. Они загрузятся заново при следующем воспроизведении.';

  @override
  String get cacheAudioCleared => 'Аудиокэш очищен';

  @override
  String get cacheClearArtworkTitle => 'Очистить кэш обложек?';

  @override
  String get cacheClearArtworkBody =>
      'Все кэшированные обложки будут удалены. Они загрузятся заново при следующем просмотре.';

  @override
  String get cacheArtworkCleared => 'Кэш обложек очищен';

  @override
  String get cacheClearLyricsTitle => 'Очистить кэш текстов?';

  @override
  String get cacheClearLyricsBody =>
      'Загруженные тексты будут удалены. Они загрузятся снова при следующем открытии трека. Ваши изменённые тексты сохранятся.';

  @override
  String get cacheLyricsCleared => 'Кэш текстов очищен';

  @override
  String get cacheClearAllTitle => 'Очистить весь кэш?';

  @override
  String get cacheClearAllBody =>
      'Все кэшированные треки, обложки и тексты будут удалены. Это действие нельзя отменить.';

  @override
  String get cacheAllCleared => 'Весь кэш очищен';

  @override
  String get cacheFailedClearAudio => 'Не удалось очистить аудиокэш';

  @override
  String get cancel => 'Отмена';

  @override
  String get streaming => 'Стриминг';

  @override
  String get backupTitle => 'Резервная копия';

  @override
  String get backupExport => 'Экспортировать всё';

  @override
  String get backupExportSubtitle => 'Сохранить плейлисты, историю и настройки';

  @override
  String get backupExported => 'Резервная копия экспортирована';

  @override
  String backupExportFailed(String error) {
    return 'Не удалось экспортировать: $error';
  }

  @override
  String get backupImport => 'Импортировать всё';

  @override
  String get backupImportSubtitle =>
      'Восстановить плейлисты, историю и настройки';

  @override
  String get backupRestored => 'Данные восстановлены';

  @override
  String backupImportFailed(String error) {
    return 'Не удалось импортировать: $error';
  }

  @override
  String get networkTitle => 'Сеть';

  @override
  String get proxySection => 'Прокси';

  @override
  String get connectionLabel => 'Подключение';

  @override
  String get proxyDirectDescription =>
      'Использует прямое подключение или системный HTTP-прокси, если он настроен.';

  @override
  String get proxyRemoteDescription =>
      'Только поиск и метаданные. Аудио и изображения могут загружаться напрямую.';

  @override
  String get hostField => 'Хост';

  @override
  String get portField => 'Порт';

  @override
  String get usernameOptional => 'Имя пользователя (необязательно)';

  @override
  String get passwordOptional => 'Пароль (необязательно)';

  @override
  String get showPassword => 'Показать пароль';

  @override
  String get hidePassword => 'Скрыть пароль';

  @override
  String get saving => 'Сохранение…';

  @override
  String get resetting => 'Сброс…';

  @override
  String get resetToDirect => 'Сбросить на прямое подключение';

  @override
  String get checking => 'Проверка…';

  @override
  String get check => 'Проверить';

  @override
  String get proxyKeystoreNote =>
      'Пароль хранится в системном хранилище вместе с профилем прокси и не входит в резервную копию. После импорта копии на другом устройстве введите пароль заново.';

  @override
  String get networkSaved => 'Настройки сети сохранены';

  @override
  String get networkCouldNotLoad => 'Не удалось загрузить настройки сети';

  @override
  String get networkCouldNotSave =>
      'Не удалось сохранить настройки прокси на этом устройстве';

  @override
  String get networkCouldNotReset => 'Не удалось сбросить настройки прокси';

  @override
  String get resetProxyTitle => 'Сбросить прокси?';

  @override
  String get resetProxyBody =>
      'Прокси будет отключён, сохранённые адрес, имя пользователя и пароль удалены. Источники будут подключаться напрямую или через системный HTTP-прокси.';

  @override
  String get reset => 'Сбросить';

  @override
  String get directPasswordKeptNotice =>
      'Прямое подключение активно, но старый пароль не удалось удалить из системного хранилища.';

  @override
  String get directRestored => 'Прокси отключён';

  @override
  String get directRestoredPasswordKept =>
      'Прокси отключён; сохранённый пароль остался';

  @override
  String get directSaveFirst => 'Без прокси: сначала сохраните прокси';

  @override
  String get appliedDirect => 'Активно: без прокси';

  @override
  String appliedProxy(String type) {
    return 'Активно: $type';
  }

  @override
  String get proxyTypeDirect => 'Напрямую';

  @override
  String get proxyDirectConnection => 'Прямое подключение';

  @override
  String get validationHost => 'Введите хост прокси, например 127.0.0.1';

  @override
  String get validationPort => 'Порт должен быть от 1 до 65535';

  @override
  String get validationUsernameOrClear =>
      'Введите имя пользователя или очистите пароль';

  @override
  String get validationHttpColon =>
      'Имя пользователя HTTP Basic не может содержать двоеточие';

  @override
  String get validationSocks5Password =>
      'Пароль SOCKS5 не может быть пустым, если указано имя пользователя';

  @override
  String get validationLineBreaks =>
      'Имя пользователя и пароль не могут содержать переводы строк';

  @override
  String get validationSocks5TooLong =>
      'Имя пользователя и пароль SOCKS5 должны быть не длиннее 255 байт';

  @override
  String checkReachable(String code) {
    return 'Проверено: прокси и SoundCloud ответили (HTTP $code).';
  }

  @override
  String checkTargetHttp(String code) {
    return 'Проверено: прокси работает, но SoundCloud вернул HTTP $code.';
  }

  @override
  String get check407 => 'Прокси отклонил учётные данные (HTTP 407).';

  @override
  String get checkSocks502 =>
      'SOCKS5-прокси не смог связаться с SoundCloud. Проверьте адрес и учётные данные.';

  @override
  String checkProxyHttp(String code) {
    return 'Прокси вернул HTTP $code.';
  }

  @override
  String checkTunnelHttp(String code) {
    return 'Туннель прокси открылся, но SoundCloud вернул HTTP $code.';
  }

  @override
  String get checkNoResponse => 'Проверка не удалась: через прокси нет ответа.';

  @override
  String get sourcesMirrorUrl => 'Адрес зеркала';

  @override
  String sourcesInvalidUrl(String url) {
    return 'Введите корректный http(s)-адрес, например $url';
  }

  @override
  String get sourcesSaved =>
      'Зеркало сохранено. Новые поиски используют этот адрес.';

  @override
  String get sourcesSaveFailed =>
      'Не удалось сохранить зеркало на этом устройстве';

  @override
  String get sourcesResetDone => 'Зеркало по умолчанию восстановлено';

  @override
  String get sourcesResetFailed => 'Не удалось сбросить зеркало';

  @override
  String sourcesDescription(String url) {
    return 'Используется для поиска и получения ссылок на поток. По умолчанию: $url. Кэшированные результаты не затрагиваются.';
  }

  @override
  String get historyTitle => 'История';

  @override
  String get historyClearTitle => 'Очистить историю';

  @override
  String get historyClearBody =>
      'Удалить всю историю прослушивания?\nЭто действие нельзя отменить.';

  @override
  String get historyEmpty => 'История прослушивания пока пуста';

  @override
  String get historySearchHint => 'Слушали раньше?';

  @override
  String historyLoadFailed(String error) {
    return 'Не удалось загрузить историю:\n$error';
  }

  @override
  String get historySourceUnavailable => 'Источник этого трека недоступен';

  @override
  String get historyRemove => 'Удалить из истории';

  @override
  String licensesLoadFailed(String error) {
    return 'Не удалось загрузить лицензии: $error';
  }

  @override
  String get licensesGplSection => 'GPL-3.0';

  @override
  String get licensesApplicationLibraries => 'Библиотеки приложения';

  @override
  String get licensesTransitive => 'Транзитивные зависимости';

  @override
  String get licensesPlatform => 'Платформа и движок';

  @override
  String licensesNothingMatchesQuery(String query) {
    return 'Нет совпадений по «$query».';
  }

  @override
  String licensesCouldNotOpen(String url) {
    return 'Не удалось открыть $url';
  }

  @override
  String get licensesSearchHint => 'Поиск по пакетам и лицензиям';

  @override
  String get licensesNothingMatches => 'Нет совпадений.';

  @override
  String get licensesNoWarranty => 'Поставляется без гарантии.';

  @override
  String get licensesNoText =>
      'Для этого пакета не зарегистрирован текст лицензии.';

  @override
  String get writeHere => 'Введите текст...';

  @override
  String get createPlaylist => 'Создать плейлист';

  @override
  String get evokeNewFeelings => 'Новые эмоции';

  @override
  String get writeYourMood => 'Опишите настроение...';

  @override
  String get create => 'Создать';

  @override
  String get confirm => 'Подтвердить';

  @override
  String get ok => 'ОК';

  @override
  String reportBuildFailed(String error) {
    return 'Не удалось собрать отчёт: $error';
  }

  @override
  String get close => 'Закрыть';

  @override
  String get copied => 'Скопировано';

  @override
  String get copy => 'Копировать';

  @override
  String get share => 'Поделиться';

  @override
  String get updateChecking => 'Проверка обновлений...';

  @override
  String get updateUpToDate => 'У вас последняя версия';

  @override
  String updateCurrentVersion(String version) {
    return 'Текущая версия: $version';
  }

  @override
  String get updateCheckFailed => 'Не удалось проверить обновления';

  @override
  String get updateNoNotes => 'Заметки к релизу не указаны.';

  @override
  String updateTitle(String version) {
    return 'Обновление $version';
  }

  @override
  String updateInstalled(String version) {
    return 'Установлено: $version';
  }

  @override
  String updateDownloadingPercent(int percent) {
    return 'Загрузка $percent%';
  }

  @override
  String get updateStartingDownload => 'Начинаем загрузку...';

  @override
  String get updateLater => 'Позже';

  @override
  String get updateBetaBanner =>
      'Это бета-версия: возможны ошибки и нестабильная работа';

  @override
  String get updatePermissionRequired =>
      'Разрешите установку из этого источника, затем нажмите «Установить».';

  @override
  String get updateActionOpenRelease => 'Открыть страницу релиза';

  @override
  String get updateActionInstallBeta => 'Установить (бета)';

  @override
  String get updateActionInstall => 'Установить';

  @override
  String get updateActionDownloadInstallBeta => 'Скачать и установить (бета)';

  @override
  String get updateActionDownloadInstall => 'Скачать и установить';

  @override
  String get updateWindowsReady =>
      'Загружено. Нажмите «Установить» — приложение закроется и перезапустится обновлённым.';

  @override
  String get updateAndroidReady =>
      'Загружено. Если установщик не открылся — разрешите установку из этого источника и нажмите «Установить».';

  @override
  String get updateUnpacking => 'Распаковываю обновление…';

  @override
  String get updateOpeningInstaller => 'Открываю установщик…';

  @override
  String get updateRestarting => 'Перезапуск…';

  @override
  String updateManualBody(String asset) {
    return 'Нет прав на запись в папку приложения. Скачайте $asset со страницы релиза и распакуйте поверх установленной версии.';
  }

  @override
  String get trackAddToPlaylist => 'Добавить в плейлист';

  @override
  String get trackPlayNext => 'Играть следующим';

  @override
  String get volume => 'Громкость';

  @override
  String get off => 'Выкл.';

  @override
  String downloadFailed(String error) {
    return 'Не удалось скачать: $error';
  }

  @override
  String get queued => 'В очереди';

  @override
  String get queuedAtPeer => 'В очереди у пользователя Soulseek';

  @override
  String get connectingToPeer => 'Подключение к пользователю Soulseek…';

  @override
  String get paused => 'Приостановлено';

  @override
  String deleteFailed(String error) {
    return 'Не удалось удалить: $error';
  }

  @override
  String get endOfSong => 'До конца трека';

  @override
  String minutesLeft(int minutes) {
    return 'Осталось $minutes мин';
  }

  @override
  String get lessThanMinuteLeft => 'Осталось меньше минуты';

  @override
  String get cached => 'В кэше';

  @override
  String get download => 'Скачать';

  @override
  String get availableOffline => 'Доступно офлайн';

  @override
  String get sleepTimer => 'Таймер сна';

  @override
  String get editInfo => 'Изменить данные';

  @override
  String get renamed => 'Переименовано';

  @override
  String get artistAndTitle => 'Исполнитель и название';

  @override
  String get editLyrics => 'Изменить текст';

  @override
  String get edited => 'Изменено';

  @override
  String get text => 'Текст';

  @override
  String get details => 'Подробности';

  @override
  String get openFolder => 'Открыть папку';

  @override
  String downloadingPercent(int percent) {
    return 'Загрузка… $percent%';
  }

  @override
  String get downloadingEllipsis => 'Загрузка…';

  @override
  String get unknownError => 'неизвестная ошибка';

  @override
  String get lyricsEditorLoadFailed =>
      'Не удалось загрузить текст. Можно ввести его вручную.';

  @override
  String get lyricsEditorNotFound =>
      'Текст не найден. Можно добавить его вручную.';

  @override
  String lyricsEditorSaveFailed(String error) {
    return 'Не удалось сохранить текст: $error';
  }

  @override
  String get lyricsUnsyncTitle => 'Снять синхронизацию?';

  @override
  String get lyricsUnsyncBody =>
      'Все метки времени будут удалены. Текст сохранится.';

  @override
  String get lyricsUnsyncAction => 'Снять синхронизацию';

  @override
  String get lyricsResetTitle => 'Сбросить текст?';

  @override
  String get lyricsResetBody =>
      'Ваши изменения будут удалены. Текст загрузится заново.';

  @override
  String get lyricsResetAction => 'Сбросить';

  @override
  String lyricsUnsyncFailed(String error) {
    return 'Не удалось снять синхронизацию: $error';
  }

  @override
  String lyricsResetFailed(String error) {
    return 'Не удалось сбросить: $error';
  }

  @override
  String get lyricsDiscardTitle => 'Отменить изменения?';

  @override
  String get lyricsDiscardBody => 'Изменения текста будут потеряны.';

  @override
  String get lyricsDiscardAction => 'Отменить';

  @override
  String get lyricsKeepEditing => 'Продолжить редактирование';

  @override
  String get lyricsResetMenu => 'Сбросить текст';

  @override
  String get lyricsPasteHint =>
      'Вставьте текст сюда: каждая строка станет отдельной строкой текста.';

  @override
  String lyricsLineCount(int timed) {
    return 'Строк размечено: $timed';
  }

  @override
  String get lyricsSaveSync => 'Сохранить и синхронизировать';

  @override
  String get lyricsUnsyncButton => 'Снять синхронизацию';

  @override
  String get sleepTimerTitle => 'Таймер сна';

  @override
  String minutesShort(int minutes) {
    return '$minutes мин';
  }

  @override
  String get set => 'Установить';

  @override
  String cachingPlaylist(String name) {
    return 'Кэширование «$name»';
  }

  @override
  String get cancelling => 'Отмена…';

  @override
  String get findPlaylist => 'Найти плейлист';

  @override
  String get failedToLoad => 'Не удалось загрузить';

  @override
  String get addedToPlaylist => 'Добавлено в плейлист';

  @override
  String addedToPlaylists(int count) {
    return 'Добавлено в плейлисты: $count';
  }

  @override
  String get noPlaylistsYet => 'Плейлистов пока нет';

  @override
  String get newPlaylist => 'Новый плейлист';

  @override
  String get playlistName => 'Название плейлиста';

  @override
  String get myPlaylist => 'Мой плейлист';

  @override
  String get done => 'Готово';

  @override
  String get queue => 'Очередь';

  @override
  String get lyricsToggle => 'Текст песни';

  @override
  String get moreActions => 'Дополнительные действия';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треков',
      few: '$count трека',
      one: '$count трек',
    );
    return '$_temp0';
  }

  @override
  String get repeat => 'Повтор';

  @override
  String get queueEmpty => 'Очередь пуста';

  @override
  String get source => 'Источник';

  @override
  String get duration => 'Длительность';

  @override
  String get output => 'Вывод';

  @override
  String get bitrate => 'Битрейт';

  @override
  String get unavailable => 'недоступно';

  @override
  String get wireless => 'Беспроводной';

  @override
  String get wired => 'Проводной';

  @override
  String get titleCannotBeEmpty => 'Название не может быть пустым';

  @override
  String saveFailed(String error) {
    return 'Не удалось сохранить: $error';
  }

  @override
  String get originalRestored => 'Исходные данные восстановлены';

  @override
  String resetFailed(String error) {
    return 'Не удалось сбросить: $error';
  }

  @override
  String get editTrackInfo => 'Изменить данные трека';

  @override
  String get artist => 'Исполнитель';

  @override
  String get titleField => 'Название';

  @override
  String get fromFilename => 'Из имени файла';

  @override
  String get use => 'Использовать';

  @override
  String get resetToOriginal => 'Вернуть исходные';

  @override
  String get importFailed => 'Не удалось импортировать';

  @override
  String get importComplete => 'Импорт завершён';

  @override
  String importAdded(int count) {
    return 'Добавлено: $count';
  }

  @override
  String get importFromLinkTitle => 'Импорт по ссылке';

  @override
  String get pasteShareLink => 'Вставьте ссылку на плейлист';

  @override
  String get shareLinkHint => 'https://…/p/…';

  @override
  String get importAction => 'Импортировать';

  @override
  String get importPlaylistTitle => 'Импортировать плейлист?';

  @override
  String playlistShareSummary(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треков',
      few: '$count трека',
      one: '$count трек',
    );
    return '«$name» · $_temp0';
  }

  @override
  String playlistAdded(String name) {
    return 'Плейлист «$name» добавлен';
  }

  @override
  String get shareFailed => 'Не удалось поделиться';

  @override
  String get linkCopied => 'Ссылка скопирована';

  @override
  String linkCopiedExpires(String expiry) {
    return 'Ссылка скопирована — действует до $expiry (местное время)';
  }

  @override
  String linkExpires(String expiry) {
    return 'Ссылка действует до $expiry (местное время)';
  }

  @override
  String dateShort(int day, String month, int year) {
    return '$day $month $year';
  }

  @override
  String get monthShortJan => 'янв.';

  @override
  String get monthShortFeb => 'февр.';

  @override
  String get monthShortMar => 'мар.';

  @override
  String get monthShortApr => 'апр.';

  @override
  String get monthShortMay => 'мая';

  @override
  String get monthShortJun => 'июн.';

  @override
  String get monthShortJul => 'июл.';

  @override
  String get monthShortAug => 'авг.';

  @override
  String get monthShortSep => 'сент.';

  @override
  String get monthShortOct => 'окт.';

  @override
  String get monthShortNov => 'нояб.';

  @override
  String get monthShortDec => 'дек.';

  @override
  String downloadingTrack(String title) {
    return 'Загрузка «$title»…';
  }

  @override
  String get downloadStarted => 'Загрузка началась';

  @override
  String get savedForOffline => 'Сохранено офлайн';

  @override
  String get playNext => 'Играть следующим';

  @override
  String get addToQueue => 'Добавить в очередь';

  @override
  String get addToPlaylistEllipsis => 'Добавить в плейлист…';

  @override
  String get removeDownload => 'Удалить загрузку';

  @override
  String get downloadPaused => 'Загрузка приостановлена';

  @override
  String get downloadStatusUnavailable => 'Статус загрузки недоступен';

  @override
  String get sleepTimerEllipsis => 'Таймер сна…';

  @override
  String willPlayNext(String title) {
    return '«$title» будет играть следующим';
  }

  @override
  String addedToQueue(String title) {
    return '«$title» добавлен в очередь';
  }

  @override
  String couldNotLoadPlaylistsWithError(String error) {
    return 'Не удалось загрузить плейлисты: $error';
  }

  @override
  String get nameField => 'Название';

  @override
  String deletePlaylistConfirm(String name) {
    return 'Удалить «$name»?';
  }

  @override
  String get clearQueue => 'Очистить очередь';

  @override
  String get clearQueueBody =>
      'Воспроизведение остановится, все треки будут удалены из очереди.';

  @override
  String get playNow => 'Играть сейчас';

  @override
  String get removeFromQueue => 'Удалить из очереди';

  @override
  String get trackColumn => 'Трек';

  @override
  String get noTrackPlaying => 'Ничего не играет';

  @override
  String get boost => 'Усиление';

  @override
  String get changeCover => 'Сменить обложку';

  @override
  String get remove => 'Удалить';

  @override
  String get delete => 'Удалить';

  @override
  String get lessThanMinuteShort => '<1 мин';

  @override
  String get transferIdle => 'Ожидание';

  @override
  String get transferConnecting => 'Подключение';

  @override
  String get transferSearching => 'Поиск';

  @override
  String get transferPrebuffered => 'Предзагрузка';

  @override
  String get transferCompleted => 'Завершено';

  @override
  String get transferCancelled => 'Отменено';

  @override
  String get resume => 'Продолжить';

  @override
  String get peerOffline => 'Пользователь Soulseek офлайн';

  @override
  String get peerUnreachable => 'Пользователь Soulseek недоступен';

  @override
  String get queuedAtPeerNoReply =>
      'В очереди у пользователя Soulseek · нет ответа';

  @override
  String queuedAtPeerPlace(int place) {
    return 'В очереди у пользователя Soulseek · №$place';
  }

  @override
  String get pinned => 'Закреплён';

  @override
  String get unpinned => 'Откреплён';

  @override
  String get pinFailed => 'Не удалось обновить статус закрепления';

  @override
  String get cacheFileRemoved => 'Файл кэша удалён';

  @override
  String get removeCacheFileFailed => 'Не удалось удалить файл кэша';

  @override
  String cleanedUpFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Очищено $count файла',
      many: 'Очищено $count файлов',
      few: 'Очищено $count файла',
      one: 'Очищен $count файл',
      zero: 'Нечего очищать',
    );
    return '$_temp0';
  }

  @override
  String get cleanupFailed => 'Не удалось очистить';

  @override
  String get clearSoulseekCacheTitle => 'Очистить весь кэш Soulseek?';

  @override
  String get clearSoulseekCacheBody =>
      'Все кэшированные файлы Soulseek будут безвозвратно удалены с этого устройства. Закреплённые файлы тоже будут удалены.';

  @override
  String removedFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Удалено $count файла',
      many: 'Удалено $count файлов',
      few: 'Удалено $count файла',
      one: 'Удалён $count файл',
      zero: 'Файлы не удалены',
    );
    return '$_temp0';
  }

  @override
  String get soulseekCacheTitle => 'Кэш Soulseek';

  @override
  String get noCachedFiles => 'Нет кэшированных файлов';

  @override
  String get downloadedSoulseekHere =>
      'Загруженные файлы Soulseek появятся здесь';

  @override
  String get cleanupLru => 'Очистка (LRU)';

  @override
  String get clearAll => 'Очистить всё';

  @override
  String get incomplete => 'не завершено';

  @override
  String get unknown => 'Неизвестно';

  @override
  String get loadingFullFolder => 'Загрузка папки…';

  @override
  String get peerUnavailableMatchesOnly =>
      'Пользователь Soulseek недоступен — только совпавшие файлы';

  @override
  String get matches => 'Совпадения';

  @override
  String get restOfFolder => 'Остальная папка';

  @override
  String get soulseekEnterCredentials => 'Введите имя пользователя и пароль';

  @override
  String soulseekRetrying(int attempt, int max) {
    return 'Повтор ($attempt/$max)…';
  }

  @override
  String get soulseekConnectedCredsNotSaved =>
      'Подключение установлено, но учётные данные не удалось сохранить на этом устройстве. См. «Дополнительно» → «Диагностика хранилища».';

  @override
  String get soulseekConnectFailedDefault => 'Не удалось подключиться';

  @override
  String soulseekConnectionFailed(String message) {
    return 'Ошибка подключения: $message';
  }

  @override
  String get soulseekSaved => 'Сохранено';

  @override
  String get soulseekCredsNotSaved =>
      'Учётные данные не удалось сохранить на этом устройстве. См. «Дополнительно» → «Диагностика хранилища».';

  @override
  String get soulseekGenerateTitle => 'Создать новый аккаунт?';

  @override
  String get soulseekGenerateBody =>
      'Текущие имя пользователя и пароль будут заменены новым случайным аккаунтом Soulseek, приложение переподключится.';

  @override
  String get soulseekGenerate => 'Создать';

  @override
  String get soulseekAccountGeneratedNotSaved =>
      'Аккаунт создан, но учётные данные не удалось сохранить на этом устройстве. См. «Дополнительно» → «Диагностика хранилища».';

  @override
  String soulseekAccountCreated(String username) {
    return 'Аккаунт $username создан. Подключение…';
  }

  @override
  String get soulseekDisconnected => 'Отключено';

  @override
  String get soulseekDisconnectFailed => 'Не удалось отключиться';

  @override
  String get soulseekClearTitle => 'Очистить учётные данные?';

  @override
  String get soulseekClearBody =>
      'Имя пользователя и пароль Soulseek будут безвозвратно удалены с этого устройства. Чтобы подключиться снова, их придётся ввести заново.';

  @override
  String get soulseekCredsCleared => 'Учётные данные очищены';

  @override
  String get soulseekClearFailed => 'Не удалось очистить учётные данные';

  @override
  String get listenerPort => 'Порт прослушивания';

  @override
  String get listenerPortSubtitle => 'Порт входящих подключений (1–65535)';

  @override
  String get soulseekUnavailableWindowsTitle =>
      'Компоненты Soulseek отсутствуют';

  @override
  String get soulseekUnavailableAndroidTitle =>
      'Soulseek недоступен на этой платформе';

  @override
  String get soulseekUnavailableWindowsBody =>
      'Папка soulseek не найдена рядом с приложением. Соберите приложение через tools/build_windows.ps1.';

  @override
  String get soulseekUnavailableAndroidBody =>
      'Для этой функции нужен нативный плагин Soulseek, который работает только на Android и Windows.';

  @override
  String get accountSection => 'Аккаунт';

  @override
  String get soulseekNoSignup =>
      'Регистрация не нужна: Soulseek регистрирует любой свободный логин и пароль при первом подключении. Создайте готовый аккаунт ниже или введите свой.';

  @override
  String get soulseekLargerHidden =>
      'Файлы больше лимита скрыты из результатов поиска';

  @override
  String get advancedSection => 'Дополнительно';

  @override
  String get soulseekOnline => 'В сети';

  @override
  String soulseekAsAccount(String name) {
    return 'как $name';
  }

  @override
  String get soulseekSigningIn => 'Вход…';

  @override
  String get soulseekOffline => 'Не в сети';

  @override
  String get soulseekDisconnect => 'Отключиться';

  @override
  String get soulseekConnect => 'Подключиться';

  @override
  String get soulseekStateDisconnected => 'Отключено';

  @override
  String get soulseekStateConnecting => 'Подключение…';

  @override
  String get soulseekStateConnected => 'Подключено';

  @override
  String get soulseekStateReconnecting => 'Переподключение…';

  @override
  String get soulseekStateFailed => 'Ошибка подключения';

  @override
  String get soulseekP2PBody =>
      'Soulseek — пиринговая сеть: вы скачиваете напрямую у других пользователей, а ваша общая папка видна им.';

  @override
  String get soulseekNoticeBody =>
      'Поддержка Soulseek включает изменённую версию Soulseek.NET. Она не поддерживается, не одобрена и не связана с проектом Soulseek.NET или его авторами.';

  @override
  String get username => 'Имя пользователя';

  @override
  String get password => 'Пароль';

  @override
  String get generateAccount => 'Создать аккаунт';

  @override
  String get saveAndReconnect => 'Сохранить и переподключиться';

  @override
  String get losslessOnly => 'Только без потерь';

  @override
  String get losslessFormats => 'FLAC, WAV, ALAC, APE, WV';

  @override
  String get formats => 'Форматы';

  @override
  String get searchTimeout => 'Таймаут поиска';

  @override
  String get searchTimeoutSemantics => 'Таймаут поиска, секунды';

  @override
  String get maxFileSize => 'Максимальный размер файла';

  @override
  String get playWhileDownloading => 'Играть во время загрузки';

  @override
  String get playWhileDownloadingSubtitle => 'Начинать до окончания загрузки';

  @override
  String get parallelDownloads => 'Параллельные загрузки';

  @override
  String activeCount(int count) {
    return 'активно: $count';
  }

  @override
  String get internalStorageDefault => 'Внутреннее хранилище (по умолчанию)';

  @override
  String get showLess => 'Свернуть';

  @override
  String get showMore => 'Показать ещё';

  @override
  String get sharedFolder => 'Общая папка';

  @override
  String get sharedFolderBody =>
      'Soulseek раздаёт файлы из внутреннего каталога приложения. На Android это приватная область приложения. Загруженные файлы кэшируются здесь и доступны другим пользователям Soulseek.';

  @override
  String get storageDiagnostics => 'Диагностика хранилища';

  @override
  String get storageDiagnosticsSubtitle =>
      'Отчёт для разработчика, если учётные данные не сохраняются. Паролей не содержит.';

  @override
  String get diagnosticsTitle => 'Диагностика';

  @override
  String get diagnosticsSubtitle => 'Отправьте отчёт разработчику';

  @override
  String get diagnosticsShareSubject => 'Player: диагностика хранилища';

  @override
  String get clearAccountData => 'Очистить данные аккаунта';

  @override
  String soulseekDownloadsSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count загрузки Soulseek',
      many: '$count загрузок Soulseek',
      few: '$count загрузки Soulseek',
      one: '$count загрузка Soulseek',
    );
    return '$_temp0';
  }

  @override
  String playbackError(String error) {
    return 'Ошибка воспроизведения: $error';
  }

  @override
  String proxySemantics(String label) {
    return 'Прокси $label';
  }

  @override
  String get languageSaveFailed =>
      'Не удалось сохранить язык на этом устройстве';

  @override
  String peerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count пользователя Soulseek',
      many: '$count пользователей Soulseek',
      few: '$count пользователя Soulseek',
      one: '$count пользователь Soulseek',
      zero: '0 пользователей Soulseek',
    );
    return '$_temp0';
  }

  @override
  String get unknownArtist => 'Неизвестный исполнитель';

  @override
  String get betaBadge => 'БЕТА';

  @override
  String get licenseThirdPartyNotices => 'Уведомления третьих сторон';

  @override
  String get licenseModifiedNotice => 'Уведомление об изменённой версии';

  @override
  String get licenseUnknown => 'Неизвестно';

  @override
  String get proxyDirectSemantics => 'Прямое подключение';

  @override
  String get errorNotValidJson => 'Некорректный JSON-файл';

  @override
  String get errorUnexpectedJson => 'Неожиданная структура JSON';

  @override
  String get errorNotPlaylistBackup => 'Это не резервная копия плейлиста';

  @override
  String get errorNoPlaylistsInFile => 'В файле не найдено плейлистов';

  @override
  String errorNoValidPlaylists(int skipped) {
    return 'В файле нет корректных плейлистов (пропущено: $skipped)';
  }

  @override
  String errorUnsupportedBackupVersion(String version, int max) {
    return 'Неподдерживаемая версия копии: $version (максимум: $max)';
  }

  @override
  String get errorNotFullBackup => 'Это не файл полной резервной копии';

  @override
  String get errorShareEmpty => 'Плейлист пуст — нечем поделиться';

  @override
  String errorShareTooMany(int max) {
    return 'В плейлисте слишком много треков для публикации (максимум $max)';
  }

  @override
  String get errorShareTooLarge => 'Плейлист слишком большой для публикации';

  @override
  String get errorShareInvalidResponse =>
      'Сервер публикации вернул некорректный ответ';

  @override
  String get errorShareEmptyResponse => 'Сервер публикации вернул пустой ответ';

  @override
  String get errorShareNotLink => 'Это не ссылка на плейлист';

  @override
  String get errorShareNotConfigured => 'Публикация по ссылке не настроена';

  @override
  String get errorShareNotFound =>
      'Плейлист не найден — возможно, ссылка повреждена или истекла';

  @override
  String get errorShareRateLimited =>
      'Слишком много публикаций — попробуйте через минуту';

  @override
  String get errorShareUnavailable =>
      'Сервер публикации временно недоступен — попробуйте позже';

  @override
  String errorShareServerStatus(String status) {
    return 'Ошибка сервера публикации ($status)';
  }

  @override
  String get errorShareReach => 'Не удалось связаться с сервером публикации';

  @override
  String errorUpdateHttp(String code) {
    return 'Сервер обновлений вернул HTTP $code';
  }

  @override
  String get errorUpdateNoReleases =>
      'Сервер обновлений не вернул опубликованных релизов';

  @override
  String errorUpdateNoAsset(String asset) {
    return 'В последнем релизе нет файла $asset';
  }

  @override
  String get errorUpdateNoTag => 'У последнего релиза нет тега версии';

  @override
  String errorUpdateManifestHttp(String code) {
    return 'version.json вернул HTTP $code';
  }

  @override
  String errorUpdateSchema(String schema) {
    return 'Неподдерживаемая схема version.json: $schema';
  }

  @override
  String get errorUpdateManifestNoVersion => 'В version.json нет версии';

  @override
  String get errorUpdateEmptyPackage => 'Скачанный пакет обновления пуст';

  @override
  String errorUpdateMissingExe(String file) {
    return 'В пакете обновления нет $file';
  }

  @override
  String get errorUpdateUnpack => 'Не удалось распаковать пакет обновления';

  @override
  String get errorUpdateUnsupported =>
      'Установка из приложения доступна только на Android и Windows';

  @override
  String get errorUpdateActionFailed =>
      'Не удалось скачать или установить обновление';

  @override
  String get errorProxyRead => 'Не удалось прочитать настройки сети';

  @override
  String get errorProxyPasswordUnavailable =>
      'Сохранённый пароль прокси недоступен';

  @override
  String get errorProxyPasswordMissing =>
      'Пароль прокси отсутствует; введите его заново';

  @override
  String get errorProxyPasswordOther =>
      'Сохранённый пароль относится к другому прокси; введите его заново';

  @override
  String get errorProxySocks5Password =>
      'Пароль SOCKS5 не может быть пустым; введите его заново';

  @override
  String get errorProxyStart =>
      'Не удалось запустить прокси; используется прямое подключение';

  @override
  String errorSearchNoResponse(String source, int seconds) {
    return '$source: нет ответа за $seconds с';
  }

  @override
  String get errorSoulseekKicked =>
      'Подключение прервано: этот аккаунт вошёл с другого устройства';

  @override
  String get backupSaveDialogTitle => 'Сохранить резервную копию';

  @override
  String get backupPlaylistSubject => 'Резервная копия плейлистов Player';

  @override
  String get backupFullSubject => 'Полная резервная копия Player';

  @override
  String get previousTrack => 'Предыдущий трек';

  @override
  String get nextTrack => 'Следующий трек';

  @override
  String get rewind5 => 'Назад на 5 секунд';

  @override
  String get forward5 => 'Вперёд на 5 секунд';

  @override
  String get mute => 'Выключить звук';

  @override
  String get unmute => 'Включить звук';

  @override
  String get cacheChannelName => 'Кэширование плейлиста';

  @override
  String get cacheChannelDescription => 'Прогресс кэширования плейлиста';

  @override
  String cacheNotificationTitle(String name) {
    return 'Кэширование «$name»';
  }

  @override
  String cacheNotificationProgress(int completed, int total, String title) {
    return '$completed / $total · $title';
  }

  @override
  String get cacheNotificationCancelled => 'Кэширование отменено';

  @override
  String get cacheNotificationDone => 'Плейлист в кэше';

  @override
  String get cacheNotificationErrors => 'Кэширование завершилось с ошибками';

  @override
  String cacheNotificationBody(int downloaded, int cached) {
    return 'Загружено $downloaded, уже было в кэше $cached';
  }

  @override
  String cacheNotificationBodyWithErrors(
    int downloaded,
    int cached,
    int failed,
  ) {
    return 'Загружено $downloaded, уже было в кэше $cached, ошибок: $failed';
  }

  @override
  String get trackMenu => 'Меню трека';

  @override
  String get secondsShort => 'с';

  @override
  String get millisecondsShort => 'мс';

  @override
  String get appearancePlayerLayout => 'Раскладка плеера';

  @override
  String get appearancePlayerLayoutSubtitle =>
      'Экран, который открывается из мини-плеера';

  @override
  String get playerLayoutShow => 'Показать';

  @override
  String get playerLayoutScrollUp => 'Прокрутить вверх';

  @override
  String get playerLayoutScrollDown => 'Прокрутить вниз';

  @override
  String get playerLayoutSaved => 'Раскладка применена';

  @override
  String get playerLayoutSaveFailed => 'Не удалось сохранить раскладку';

  @override
  String get playerLayoutLyricsPanel => 'Поле текста песни';

  @override
  String get playerLayoutMiniArtwork => 'Мини-обложка';

  @override
  String get playerLayoutTrackSemantics => 'Перемотка';

  @override
  String get playerLayoutMoreLabel => 'Ещё';

  @override
  String get playerLayoutUndo => 'Отменить';

  @override
  String get playerLayoutRedo => 'Повторить';

  @override
  String layoutElapsedValue(String time) {
    return 'Прошло $time';
  }

  @override
  String layoutRemainingValue(String time) {
    return 'Осталось $time';
  }

  @override
  String layoutDurationValue(String time) {
    return 'Длительность $time';
  }

  @override
  String get layoutRepeatOff => 'Выкл.';

  @override
  String get layoutRepeatAll => 'Вся очередь';

  @override
  String get layoutRepeatOne => 'Один трек';

  @override
  String get layoutAlignLeft => 'Слева';

  @override
  String get layoutAlignCenter => 'По центру';

  @override
  String get layoutAlignRight => 'Справа';

  @override
  String get layoutAlignTop => 'Сверху';

  @override
  String get layoutAlignMiddle => 'Посередине';

  @override
  String get layoutAlignBottom => 'Снизу';

  @override
  String get layoutOverflowScroll => 'Прокрутка';

  @override
  String get layoutOverflowEllipsis => 'Многоточие';

  @override
  String get layoutElementArtwork => 'Обложка';

  @override
  String get layoutElementTitle => 'Название трека';

  @override
  String get layoutElementArtist => 'Исполнитель';

  @override
  String get layoutElementPrevious => 'Предыдущий трек';

  @override
  String get layoutElementPlayPause => 'Воспроизведение / пауза';

  @override
  String get layoutElementNext => 'Следующий трек';

  @override
  String get layoutElementRepeat => 'Повтор';

  @override
  String get layoutElementLyrics => 'Текст песни';

  @override
  String get layoutElementQueue => 'Очередь';

  @override
  String get layoutElementMore => 'Ещё';

  @override
  String get layoutElementTrack => 'Дорожка трека';

  @override
  String get layoutElementMarker => 'Маркер позиции';

  @override
  String get layoutElementElapsed => 'Прошедшее время';

  @override
  String get layoutElementRemaining => 'Длительность / остаток';

  @override
  String get layoutArtworkSquare => 'Квадрат';

  @override
  String get layoutArtworkFrame => 'В рамке';

  @override
  String get layoutArtworkCard => 'Мягкая карточка';

  @override
  String get layoutArtworkCircle => 'Круг';

  @override
  String get layoutTitleLargeCenter => 'Крупное по центру';

  @override
  String get layoutTitleCompactLeft => 'Компактное слева';

  @override
  String get layoutTitleTwoLines => 'В две строки';

  @override
  String get layoutArtistCenter => 'По центру';

  @override
  String get layoutArtistCompactLeft => 'Компактно слева';

  @override
  String get layoutArtistSecondary => 'Вторичная строка';

  @override
  String get layoutNavDarkCircle => 'Тёмный круг';

  @override
  String get layoutNavOutlineSquare => 'Контурный квадрат';

  @override
  String get layoutNavAccentSquare => 'Акцентный квадрат';

  @override
  String get layoutNavFilledSquare => 'Залитый круг';

  @override
  String get layoutNavArrowBare => 'Стрелка без фона';

  @override
  String get layoutPlayCapsule => 'Горизонтальная капсула';

  @override
  String get layoutPlayCircle => 'Круг';

  @override
  String get layoutPlayTallCapsule => 'Высокая капсула';

  @override
  String get layoutPlayBare => 'Без подложки';

  @override
  String get layoutPlayAccentSquare => 'Акцентный квадрат';

  @override
  String get layoutControlIconOnly => 'Только иконка';

  @override
  String get layoutRepeatCircle => 'Круг';

  @override
  String get layoutRepeatOutlineSquare => 'Контурный квадрат';

  @override
  String get layoutRepeatPill => 'Капсула с режимом';

  @override
  String get layoutLyricsQuotesCircle => 'Круг с кавычками';

  @override
  String get layoutLyricsOutline => 'Контурная иконка';

  @override
  String get layoutLyricsPill => 'Капсула «Текст»';

  @override
  String get layoutQueueWidePill => 'Широкая капсула';

  @override
  String get layoutQueueCompactCircle => 'Компактный круг';

  @override
  String get layoutQueuePill => 'Капсула «Очередь»';

  @override
  String get layoutMoreCircleDots => 'Круг с троеточием';

  @override
  String get layoutMoreOutlineSquare => 'Контурный квадрат';

  @override
  String get layoutMorePill => 'Капсула «Ещё»';

  @override
  String get layoutTrackSplitBar => 'Разрезанная полоса';

  @override
  String get layoutTrackThinLine => 'Тонкая линия';

  @override
  String get layoutTrackFilledCapsule => 'Заполненная капсула';

  @override
  String get layoutTrackSegments => 'Сегменты';

  @override
  String get layoutTrackWave => 'Волна';

  @override
  String get layoutTrackTicks => 'Шкала с рисками';

  @override
  String get layoutMarkerBar => 'Вертикальный штрих';

  @override
  String get layoutMarkerDot => 'Круглая точка';

  @override
  String get layoutMarkerRing => 'Кольцо';

  @override
  String get layoutMarkerCapsule => 'Короткая капсула';

  @override
  String get layoutMarkerTouchOnly => 'Только при касании';

  @override
  String get layoutTimeCompact => 'Компактное';

  @override
  String get layoutTimeLabeled => 'С подписью';

  @override
  String get layoutTimeDuration => 'Полная длительность';

  @override
  String get layoutTimeRemaining => 'Остаток';

  @override
  String get layoutTimePill => 'Время в капсуле';

  @override
  String get layoutTitleBadge => 'Название на плашке';

  @override
  String get layoutLyricsPanelCompact => 'Компактный текст';

  @override
  String get layoutTrackAmplitude => 'Форма сигнала';

  @override
  String get playerEditorBack => 'Назад';

  @override
  String get playerEditorCancelAll => 'Отменить все изменения';

  @override
  String get playerEditorAllUndone => 'Все изменения отменены';

  @override
  String get playerEditorZones => 'Зоны';

  @override
  String get playerEditorThemes => 'Темы';

  @override
  String get playerEditorDefaultLayout => 'По умолчанию';

  @override
  String get playerEditorMyLayout => 'Моя раскладка';

  @override
  String get playerEditorApplyLayout => 'Применить';

  @override
  String get playerEditorNoSavedLayouts =>
      'Нажмите «Готово», чтобы сохранить раскладку';

  @override
  String get playerEditorZoneArtwork => 'Обложка';

  @override
  String get playerEditorZoneData => 'Данные трека';

  @override
  String get playerEditorZoneControls => 'Управление';

  @override
  String get playerEditorZoneSlider => 'Слайдер';

  @override
  String get playerEditorZoneBottom => 'Нижние кнопки';

  @override
  String get playerEditorPresetIconOnly => 'Без подложки';

  @override
  String get playerEditorPrevPreset => 'Предыдущий вид';

  @override
  String get playerEditorNextPreset => 'Следующий вид';

  @override
  String get playerEditorMoveUp => 'Переместить выше';

  @override
  String get playerEditorMoveDown => 'Переместить ниже';

  @override
  String get playerEditorGestureHint =>
      'Нажмите для выбора, ещё раз — настройка, удержание — перенос';

  @override
  String get playerEditorZonesHint =>
      'Нажмите на зону, чтобы добавить её на сцену';

  @override
  String get playerEditorAllZonesAdded => 'Все зоны уже на сцене';

  @override
  String get playerEditorDeleteZone => 'Удалить зону';

  @override
  String get playerEditorDiscardTitle => 'Отменить изменения?';

  @override
  String get playerEditorDiscardBody =>
      'Черновик раскладки будет потерян. Сохранённая раскладка останется прежней.';

  @override
  String get playerEditorKeepEditing => 'Продолжить';

  @override
  String get playerEditorLayoutName => 'Название раскладки';

  @override
  String get playerEditorSampleTitle => 'Полночь в городе (расширенная версия)';

  @override
  String get playerEditorSampleArtist => 'The Paper Lights';

  @override
  String get playerEditorZoneLyrics => 'Текст песни';

  @override
  String get playerEditorResize => 'Размер';

  @override
  String get playerEditorRemove => 'Удалить';

  @override
  String get playerEditorResetSize => 'Сбросить размер';

  @override
  String get playerEditorFocusHint =>
      'Перетащите элемент на свободное место, чтобы переместить его';

  @override
  String get playerEditorGridSnap => 'Привязка к сетке';

  @override
  String get playerEditorNavButtons => 'Назад / вперёд';

  @override
  String get playerEditorTimeStyle => 'Вид времени';

  @override
  String get playerEditorTimeMode => 'Отображение времени';

  @override
  String get playerEditorAlign => 'Выравнивание';

  @override
  String get playerEditorOverflow => 'Длинное название';

  @override
  String get playerEditorAutoHeight => 'Высота по тексту';

  @override
  String get playerEditorFixedHeight => 'Фиксированная высота';

  @override
  String get playerEditorGrowWide => 'Шире';

  @override
  String get playerEditorGrowNarrow => 'Уже';

  @override
  String get playerEditorGrowTall => 'Выше';

  @override
  String get playerEditorGrowShort => 'Ниже';

  @override
  String get playerEditorScenePlayer => 'Плеер';

  @override
  String get playerEditorSceneLyrics => 'С текстом песни';

  @override
  String get playerEditorSaveAsNew => 'Сохранить как новую';

  @override
  String get playerEditorPresetPills => 'Капсулы';

  @override
  String get playerEditorPresetOutline => 'Контурные';

  @override
  String get playerEditorPresetCircles => 'Круги';

  @override
  String get playerEditorAddNewButtons => 'Добавить кнопки';

  @override
  String get playerEditorAddElements => 'Добавить элементы';

  @override
  String get playerEditorAllButtonsAdded =>
      'Все кнопки уже добавлены в раскладку';

  @override
  String get playerEditorClearAll => 'Убрать все зоны';

  @override
  String get playerEditorEmptyCanvas => 'На раскладке нет зон';

  @override
  String get playerEditorAddZoneAction => 'Добавить зоны';

  @override
  String get playerEditorMissingPlayPause =>
      'Добавьте кнопку воспроизведения перед сохранением';

  @override
  String get playerEditorMissingLyricsPanel =>
      'Добавьте зону текста песни перед сохранением';

  @override
  String get layoutElementShuffle => 'Перемешать';

  @override
  String get layoutElementSleepTimer => 'Таймер сна';

  @override
  String get layoutElementDetails => 'Подробнее';

  @override
  String get layoutElementAddToPlaylist => 'В плейлист';

  @override
  String get layoutElementEditLyrics => 'Изменить текст';

  @override
  String get layoutElementDownload => 'Скачать';

  @override
  String get layoutActionCircle => 'Круг';

  @override
  String get layoutActionOutlineSquare => 'Контурный квадрат';

  @override
  String get layoutActionPill => 'Капсула';

  @override
  String get playerLayoutDamagedNotice =>
      'Сохранённая раскладка повреждена. Открыта «Исходная», остальные раскладки доступны.';

  @override
  String playerLayoutDamagedNamed(String name) {
    return 'Раскладка «$name» повреждена. Открыта «Исходная», остальные раскладки доступны.';
  }

  @override
  String get playerLayoutMissingActiveNotice =>
      'Выбранная раскладка не найдена. Открыта «Исходная».';

  @override
  String get playerLayoutUnsupportedVersion =>
      'Сохранённая раскладка новее поддерживаемой версии. Показан стандартный вид.';

  @override
  String get playerLayoutReadFailedNotice =>
      'Не удалось прочитать хранилище раскладок. Открыта «Исходная».';
}
