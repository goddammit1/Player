import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ru'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get appTitle;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsAppearanceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Change theme, search mode, haptics'**
  String get settingsAppearanceSubtitle;

  /// No description provided for @settingsCacheTitle.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get settingsCacheTitle;

  /// No description provided for @settingsCacheSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage data for music, albums'**
  String get settingsCacheSubtitle;

  /// No description provided for @settingsSourcesTitle.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get settingsSourcesTitle;

  /// No description provided for @settingsSourcesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Muzmo mirror and availability'**
  String get settingsSourcesSubtitle;

  /// No description provided for @settingsNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get settingsNetworkTitle;

  /// No description provided for @settingsNetworkSubtitle.
  ///
  /// In en, this message translates to:
  /// **'HTTP or SOCKS5 proxy for sources'**
  String get settingsNetworkSubtitle;

  /// No description provided for @settingsBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get settingsBackupTitle;

  /// No description provided for @settingsBackupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save your settings, playlists, history'**
  String get settingsBackupSubtitle;

  /// No description provided for @settingsAboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAboutTitle;

  /// No description provided for @settingsAboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'App version, github, updates'**
  String get settingsAboutSubtitle;

  /// No description provided for @settingsSoulseekTitle.
  ///
  /// In en, this message translates to:
  /// **'Soulseek'**
  String get settingsSoulseekTitle;

  /// No description provided for @settingsSoulseekSubtitle.
  ///
  /// In en, this message translates to:
  /// **'P2P network, account, downloads'**
  String get settingsSoulseekSubtitle;

  /// No description provided for @appearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceTitle;

  /// No description provided for @appearanceTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get appearanceTheme;

  /// No description provided for @themeFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get themeFixed;

  /// No description provided for @themeFixedDescription.
  ///
  /// In en, this message translates to:
  /// **'Default dark grey palette.'**
  String get themeFixedDescription;

  /// No description provided for @themeClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get themeClassic;

  /// No description provided for @themeClassicDescription.
  ///
  /// In en, this message translates to:
  /// **'Artwork colors, original algorithm.'**
  String get themeClassicDescription;

  /// No description provided for @themePerceptual.
  ///
  /// In en, this message translates to:
  /// **'Perceptual'**
  String get themePerceptual;

  /// No description provided for @themePerceptualDescription.
  ///
  /// In en, this message translates to:
  /// **'Artwork colors with even brightness and contrast.'**
  String get themePerceptualDescription;

  /// No description provided for @themeBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur'**
  String get themeBlur;

  /// No description provided for @themeBlurDescription.
  ///
  /// In en, this message translates to:
  /// **'Blurred artwork behind the player.'**
  String get themeBlurDescription;

  /// No description provided for @appearanceColors.
  ///
  /// In en, this message translates to:
  /// **'Colors'**
  String get appearanceColors;

  /// No description provided for @appearanceColorIntensity.
  ///
  /// In en, this message translates to:
  /// **'Color intensity'**
  String get appearanceColorIntensity;

  /// No description provided for @intensityVibrant.
  ///
  /// In en, this message translates to:
  /// **'Vibrant'**
  String get intensityVibrant;

  /// No description provided for @intensityVibrantDescription.
  ///
  /// In en, this message translates to:
  /// **'Strong artwork colors (100%).'**
  String get intensityVibrantDescription;

  /// No description provided for @intensityNeutral.
  ///
  /// In en, this message translates to:
  /// **'Neutral'**
  String get intensityNeutral;

  /// No description provided for @intensityNeutralDescription.
  ///
  /// In en, this message translates to:
  /// **'Slightly muted artwork colors (80%).'**
  String get intensityNeutralDescription;

  /// No description provided for @intensityPastel.
  ///
  /// In en, this message translates to:
  /// **'Pastel'**
  String get intensityPastel;

  /// No description provided for @intensityPastelDescription.
  ///
  /// In en, this message translates to:
  /// **'Calm, washed-out artwork colors (50%).'**
  String get intensityPastelDescription;

  /// No description provided for @appearanceSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get appearanceSearch;

  /// No description provided for @appearanceViewMode.
  ///
  /// In en, this message translates to:
  /// **'View mode'**
  String get appearanceViewMode;

  /// No description provided for @viewGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get viewGrid;

  /// No description provided for @viewList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get viewList;

  /// No description provided for @viewGridDescription.
  ///
  /// In en, this message translates to:
  /// **'Large artwork tiles with color frames.'**
  String get viewGridDescription;

  /// No description provided for @viewListDescription.
  ///
  /// In en, this message translates to:
  /// **'Compact list with small artwork.'**
  String get viewListDescription;

  /// No description provided for @appearanceLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get appearanceLyrics;

  /// No description provided for @lyricsGradient.
  ///
  /// In en, this message translates to:
  /// **'Gradient karaoke fill'**
  String get lyricsGradient;

  /// No description provided for @lyricsGradientOn.
  ///
  /// In en, this message translates to:
  /// **'The active line fills top to bottom as the track plays.'**
  String get lyricsGradientOn;

  /// No description provided for @lyricsGradientOff.
  ///
  /// In en, this message translates to:
  /// **'The active line is highlighted without animation.'**
  String get lyricsGradientOff;

  /// No description provided for @lyricsBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur distant lines'**
  String get lyricsBlur;

  /// No description provided for @lyricsBlurOn.
  ///
  /// In en, this message translates to:
  /// **'Inactive lines fade into blur away from the current line.'**
  String get lyricsBlurOn;

  /// No description provided for @lyricsBlurOff.
  ///
  /// In en, this message translates to:
  /// **'All lines stay sharp.'**
  String get lyricsBlurOff;

  /// No description provided for @lyricsTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get lyricsTextSize;

  /// No description provided for @lyricsSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get lyricsSizeSmall;

  /// No description provided for @lyricsSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get lyricsSizeMedium;

  /// No description provided for @lyricsSizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get lyricsSizeLarge;

  /// No description provided for @lyricsFontWeight.
  ///
  /// In en, this message translates to:
  /// **'Font weight'**
  String get lyricsFontWeight;

  /// No description provided for @lyricsWeightLite.
  ///
  /// In en, this message translates to:
  /// **'Lite'**
  String get lyricsWeightLite;

  /// No description provided for @lyricsWeightDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get lyricsWeightDefault;

  /// No description provided for @lyricsWeightHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight'**
  String get lyricsWeightHighlight;

  /// No description provided for @lyricsTapCompensation.
  ///
  /// In en, this message translates to:
  /// **'Tap compensation'**
  String get lyricsTapCompensation;

  /// No description provided for @lyricsCompensationValue.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms · subtracted from every stamp. Wireless output delay is also subtracted.'**
  String lyricsCompensationValue(int ms);

  /// No description provided for @appearanceAnimation.
  ///
  /// In en, this message translates to:
  /// **'Animation'**
  String get appearanceAnimation;

  /// No description provided for @appearancePlayerOpening.
  ///
  /// In en, this message translates to:
  /// **'Player opening'**
  String get appearancePlayerOpening;

  /// No description provided for @animationFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get animationFade;

  /// No description provided for @animationFadeDescription.
  ///
  /// In en, this message translates to:
  /// **'Cross-fade between mini player and full screen.'**
  String get animationFadeDescription;

  /// No description provided for @animationMorphing.
  ///
  /// In en, this message translates to:
  /// **'Morphing'**
  String get animationMorphing;

  /// No description provided for @animationMorphingDescription.
  ///
  /// In en, this message translates to:
  /// **'Artwork flies from the mini player to its place.'**
  String get animationMorphingDescription;

  /// No description provided for @appearancePlayer.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get appearancePlayer;

  /// No description provided for @ambientGlow.
  ///
  /// In en, this message translates to:
  /// **'Ambient loudness glow'**
  String get ambientGlow;

  /// No description provided for @ambientGlowOn.
  ///
  /// In en, this message translates to:
  /// **'Background gradient brightens with the track loudness.'**
  String get ambientGlowOn;

  /// No description provided for @ambientGlowOff.
  ///
  /// In en, this message translates to:
  /// **'Background stays static regardless of loudness.'**
  String get ambientGlowOff;

  /// No description provided for @appearanceHaptics.
  ///
  /// In en, this message translates to:
  /// **'Haptics'**
  String get appearanceHaptics;

  /// No description provided for @vibrationFeedback.
  ///
  /// In en, this message translates to:
  /// **'Vibration feedback'**
  String get vibrationFeedback;

  /// No description provided for @vibrationOn.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback on playback controls, progress bar and queue interactions.'**
  String get vibrationOn;

  /// No description provided for @vibrationOff.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback is disabled.'**
  String get vibrationOff;

  /// No description provided for @appearanceTabAnimations.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get appearanceTabAnimations;

  /// No description provided for @appearanceTabOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get appearanceTabOther;

  /// No description provided for @appearanceEditPlayer.
  ///
  /// In en, this message translates to:
  /// **'Edit Player'**
  String get appearanceEditPlayer;

  /// No description provided for @appearanceGeneralSection.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get appearanceGeneralSection;

  /// No description provided for @appearanceInteractionSection.
  ///
  /// In en, this message translates to:
  /// **'Interaction'**
  String get appearanceInteractionSection;

  /// No description provided for @appearanceTapAnimation.
  ///
  /// In en, this message translates to:
  /// **'Tap animation'**
  String get appearanceTapAnimation;

  /// No description provided for @appearanceTapAnimationOn.
  ///
  /// In en, this message translates to:
  /// **'Jelly motion, strong strength (14%).'**
  String get appearanceTapAnimationOn;

  /// No description provided for @appearanceTapAnimationOff.
  ///
  /// In en, this message translates to:
  /// **'Buttons and cards have no press animation.'**
  String get appearanceTapAnimationOff;

  /// No description provided for @appearanceAnimationSpeed.
  ///
  /// In en, this message translates to:
  /// **'Animation speed'**
  String get appearanceAnimationSpeed;

  /// No description provided for @appearanceSpeedFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get appearanceSpeedFast;

  /// No description provided for @appearanceSpeedNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get appearanceSpeedNormal;

  /// No description provided for @appearanceSpeedSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smooth'**
  String get appearanceSpeedSmooth;

  /// No description provided for @appearanceListsSection.
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get appearanceListsSection;

  /// No description provided for @appearanceListEntrance.
  ///
  /// In en, this message translates to:
  /// **'List entrance'**
  String get appearanceListEntrance;

  /// No description provided for @appearanceListEntranceOn.
  ///
  /// In en, this message translates to:
  /// **'New rows slide in while scrolling.'**
  String get appearanceListEntranceOn;

  /// No description provided for @appearanceListEntranceOff.
  ///
  /// In en, this message translates to:
  /// **'Rows appear without animation.'**
  String get appearanceListEntranceOff;

  /// No description provided for @appearanceMotion.
  ///
  /// In en, this message translates to:
  /// **'Motion'**
  String get appearanceMotion;

  /// No description provided for @appearanceMotionSpring.
  ///
  /// In en, this message translates to:
  /// **'Spring'**
  String get appearanceMotionSpring;

  /// No description provided for @appearanceMotionGrow.
  ///
  /// In en, this message translates to:
  /// **'Grow'**
  String get appearanceMotionGrow;

  /// No description provided for @appearanceVelocityBoost.
  ///
  /// In en, this message translates to:
  /// **'Velocity boost'**
  String get appearanceVelocityBoost;

  /// No description provided for @appearanceVelocityBoostOn.
  ///
  /// In en, this message translates to:
  /// **'Spring gets stronger when you scroll fast.'**
  String get appearanceVelocityBoostOn;

  /// No description provided for @appearanceVelocityBoostOff.
  ///
  /// In en, this message translates to:
  /// **'Spring strength stays constant.'**
  String get appearanceVelocityBoostOff;

  /// No description provided for @appearanceSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get appearanceSpeed;

  /// No description provided for @appearanceSpeedSlow.
  ///
  /// In en, this message translates to:
  /// **'Slow'**
  String get appearanceSpeedSlow;

  /// No description provided for @appearanceSpringStrength.
  ///
  /// In en, this message translates to:
  /// **'Spring strength'**
  String get appearanceSpringStrength;

  /// No description provided for @appearanceStrengthLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceStrengthLight;

  /// No description provided for @appearanceStrengthMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get appearanceStrengthMedium;

  /// No description provided for @appearanceStrengthStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get appearanceStrengthStrong;

  /// No description provided for @languageSection.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageSection;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageRussian.
  ///
  /// In en, this message translates to:
  /// **'Русский'**
  String get languageRussian;

  /// No description provided for @languageDescription.
  ///
  /// In en, this message translates to:
  /// **'Interface language. System follows the device.'**
  String get languageDescription;

  /// No description provided for @playlistsTitle.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get playlistsTitle;

  /// No description provided for @homeSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get homeSearch;

  /// No description provided for @homeAddNew.
  ///
  /// In en, this message translates to:
  /// **'Add new'**
  String get homeAddNew;

  /// No description provided for @homeCreateEmptyPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Create empty playlist'**
  String get homeCreateEmptyPlaylist;

  /// No description provided for @homeImportFromFile.
  ///
  /// In en, this message translates to:
  /// **'Import from file'**
  String get homeImportFromFile;

  /// No description provided for @homeImportFromLink.
  ///
  /// In en, this message translates to:
  /// **'Import from link'**
  String get homeImportFromLink;

  /// No description provided for @homeCouldNotLoadPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Could not load playlists'**
  String get homeCouldNotLoadPlaylists;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersion;

  /// No description provided for @aboutCheckUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get aboutCheckUpdates;

  /// No description provided for @aboutDiagnosticLogs.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs'**
  String get aboutDiagnosticLogs;

  /// No description provided for @aboutDiagnosticLogsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Last {count} lines, credentials masked'**
  String aboutDiagnosticLogsSubtitle(int count);

  /// No description provided for @aboutDiagnosticReportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send this report to the developer if something goes wrong'**
  String get aboutDiagnosticReportSubtitle;

  /// No description provided for @aboutDiagnosticShareSubject.
  ///
  /// In en, this message translates to:
  /// **'Player: diagnostic logs'**
  String get aboutDiagnosticShareSubject;

  /// No description provided for @aboutLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get aboutLicenses;

  /// No description provided for @aboutLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Packages, source and license texts'**
  String get aboutLicensesSubtitle;

  /// No description provided for @aboutDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Disclaimer'**
  String get aboutDisclaimer;

  /// No description provided for @aboutDisclaimerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'How sources and content are handled'**
  String get aboutDisclaimerSubtitle;

  /// No description provided for @aboutDisclaimerBody.
  ///
  /// In en, this message translates to:
  /// **'Player is an open-source client for publicly available music sources and the Soulseek peer-to-peer network. It does not host, store, or stream copyrighted content from its own servers: audio is requested directly from third-party services or peers.\n\nThe app is not affiliated with Muzmo, SoundCloud, Soulseek, Genius, or their rightsholders. You are responsible for complying with the laws and terms of service that apply to you.'**
  String get aboutDisclaimerBody;

  /// No description provided for @aboutSectionLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get aboutSectionLinks;

  /// No description provided for @aboutSourceCode.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get aboutSourceCode;

  /// No description provided for @aboutReportIssue.
  ///
  /// In en, this message translates to:
  /// **'Report Issue'**
  String get aboutReportIssue;

  /// No description provided for @aboutSectionDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get aboutSectionDetails;

  /// No description provided for @searchPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Search...'**
  String get searchPlaceholder;

  /// No description provided for @searchRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecent;

  /// No description provided for @searchClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get searchClearAll;

  /// No description provided for @searchStartTyping.
  ///
  /// In en, this message translates to:
  /// **'Start typing to search'**
  String get searchStartTyping;

  /// No description provided for @searchSearchingPeers.
  ///
  /// In en, this message translates to:
  /// **'Searching peers…'**
  String get searchSearchingPeers;

  /// No description provided for @searchCantReachAnySource.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach any source{summary}. Check your network or proxy settings.'**
  String searchCantReachAnySource(String summary);

  /// No description provided for @searchSomeSourcesFailed.
  ///
  /// In en, this message translates to:
  /// **'Some sources couldn\'t be reached. Results may be incomplete.'**
  String get searchSomeSourcesFailed;

  /// No description provided for @searchNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches found. Try another query.'**
  String get searchNoMatches;

  /// No description provided for @searchTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get searchTryAgain;

  /// No description provided for @searchNetworkSettings.
  ///
  /// In en, this message translates to:
  /// **'Network settings'**
  String get searchNetworkSettings;

  /// No description provided for @searchSourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{name}, unavailable'**
  String searchSourceUnavailable(String name);

  /// No description provided for @searchSourceFailedSemantics.
  ///
  /// In en, this message translates to:
  /// **'{name}, last search failed ({reason}). Select to retry.'**
  String searchSourceFailedSemantics(String name, String reason);

  /// No description provided for @searchSourceFailedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Last search failed. Select the source to retry.'**
  String get searchSourceFailedTooltip;

  /// No description provided for @sourceTimedOut.
  ///
  /// In en, this message translates to:
  /// **'timed out'**
  String get sourceTimedOut;

  /// No description provided for @sourceNetworkError.
  ///
  /// In en, this message translates to:
  /// **'network error'**
  String get sourceNetworkError;

  /// No description provided for @sourceHttpCode.
  ///
  /// In en, this message translates to:
  /// **'HTTP {code}'**
  String sourceHttpCode(String code);

  /// No description provided for @sourceInitError.
  ///
  /// In en, this message translates to:
  /// **'could not initialize'**
  String get sourceInitError;

  /// No description provided for @sourceFailureTooltip.
  ///
  /// In en, this message translates to:
  /// **'Last search failed: {reason}. Select the source to retry.'**
  String sourceFailureTooltip(String reason);

  /// No description provided for @sourceFailureTimeoutEmpty.
  ///
  /// In en, this message translates to:
  /// **'The source did not respond in time.'**
  String get sourceFailureTimeoutEmpty;

  /// No description provided for @sourceFailureNetworkEmpty.
  ///
  /// In en, this message translates to:
  /// **'The source could not be reached over the network.'**
  String get sourceFailureNetworkEmpty;

  /// No description provided for @sourceFailureHttpEmpty.
  ///
  /// In en, this message translates to:
  /// **'The source returned HTTP {code}.'**
  String sourceFailureHttpEmpty(String code);

  /// No description provided for @sourceFailureInitEmpty.
  ///
  /// In en, this message translates to:
  /// **'The source could not initialize its session or client ID.'**
  String get sourceFailureInitEmpty;

  /// No description provided for @play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get play;

  /// No description provided for @playFolder.
  ///
  /// In en, this message translates to:
  /// **'Play folder'**
  String get playFolder;

  /// No description provided for @trackCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No tracks} =1{1 track} other{{count} tracks}}'**
  String trackCount(int count);

  /// No description provided for @orderSaved.
  ///
  /// In en, this message translates to:
  /// **'Order saved'**
  String get orderSaved;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @removeCoverImage.
  ///
  /// In en, this message translates to:
  /// **'Remove cover image'**
  String get removeCoverImage;

  /// No description provided for @setCoverImage.
  ///
  /// In en, this message translates to:
  /// **'Set cover image'**
  String get setCoverImage;

  /// No description provided for @exportPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Export playlist'**
  String get exportPlaylist;

  /// No description provided for @shareLink.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get shareLink;

  /// No description provided for @cacheAllTracks.
  ///
  /// In en, this message translates to:
  /// **'Cache all tracks'**
  String get cacheAllTracks;

  /// No description provided for @deletePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist'**
  String get deletePlaylist;

  /// No description provided for @nothingToCache.
  ///
  /// In en, this message translates to:
  /// **'Nothing to cache'**
  String get nothingToCache;

  /// No description provided for @cachingAlreadyRunning.
  ///
  /// In en, this message translates to:
  /// **'Caching is already running'**
  String get cachingAlreadyRunning;

  /// No description provided for @cachingFailed.
  ///
  /// In en, this message translates to:
  /// **'Caching failed'**
  String get cachingFailed;

  /// No description provided for @cachingCancelled.
  ///
  /// In en, this message translates to:
  /// **'Caching cancelled — {done} of {total} saved'**
  String cachingCancelled(int done, int total);

  /// No description provided for @playlistCached.
  ///
  /// In en, this message translates to:
  /// **'Playlist cached: {downloaded} downloaded, {already} already cached'**
  String playlistCached(int downloaded, int already);

  /// No description provided for @playlistCachedWithUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Playlist cached: {downloaded} downloaded, {already} already cached, {unavailable} unavailable'**
  String playlistCachedWithUnavailable(
    int downloaded,
    int already,
    int unavailable,
  );

  /// No description provided for @cachedWithErrors.
  ///
  /// In en, this message translates to:
  /// **'Cached with errors: {failed} of {total} failed'**
  String cachedWithErrors(int failed, int total);

  /// No description provided for @playlistExported.
  ///
  /// In en, this message translates to:
  /// **'Playlist exported'**
  String get playlistExported;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed'**
  String get exportFailed;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @renamePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Rename Playlist'**
  String get renamePlaylist;

  /// No description provided for @renamePlaylistSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a new title for this collection'**
  String get renamePlaylistSubtitle;

  /// No description provided for @playlistNameHint.
  ///
  /// In en, this message translates to:
  /// **'Playlist name...'**
  String get playlistNameHint;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @sortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// No description provided for @playlistDeleted.
  ///
  /// In en, this message translates to:
  /// **'Playlist deleted'**
  String get playlistDeleted;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @shuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get shuffle;

  /// No description provided for @reorderTracks.
  ///
  /// In en, this message translates to:
  /// **'Reorder tracks'**
  String get reorderTracks;

  /// No description provided for @nothingFound.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get nothingFound;

  /// No description provided for @noTracksYet.
  ///
  /// In en, this message translates to:
  /// **'No tracks yet.\nFind some via Search 🔍'**
  String get noTracksYet;

  /// No description provided for @removeFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get removeFromPlaylist;

  /// No description provided for @findReplacement.
  ///
  /// In en, this message translates to:
  /// **'Find replacement'**
  String get findReplacement;

  /// No description provided for @youtubeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{artist} · YouTube unavailable'**
  String youtubeUnavailable(String artist);

  /// No description provided for @replaceTrackTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace \"{title}\"'**
  String replaceTrackTitle(String title);

  /// No description provided for @replacementHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to preview · Long press to replace'**
  String get replacementHint;

  /// No description provided for @searchFailed.
  ///
  /// In en, this message translates to:
  /// **'Search failed: {error}'**
  String searchFailed(String error);

  /// No description provided for @noResultsFound.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get noResultsFound;

  /// No description provided for @useThisTrack.
  ///
  /// In en, this message translates to:
  /// **'Use this track'**
  String get useThisTrack;

  /// No description provided for @sortByDate.
  ///
  /// In en, this message translates to:
  /// **'By date'**
  String get sortByDate;

  /// No description provided for @sortByTitle.
  ///
  /// In en, this message translates to:
  /// **'By title'**
  String get sortByTitle;

  /// No description provided for @sortByArtist.
  ///
  /// In en, this message translates to:
  /// **'By artist'**
  String get sortByArtist;

  /// No description provided for @sortManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get sortManual;

  /// No description provided for @playlistSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search in playlist'**
  String get playlistSearchHint;

  /// No description provided for @noTrack.
  ///
  /// In en, this message translates to:
  /// **'No track'**
  String get noTrack;

  /// No description provided for @lyricsSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching for lyrics…'**
  String get lyricsSearching;

  /// No description provided for @lyricsInstrumentalTitle.
  ///
  /// In en, this message translates to:
  /// **'Instrumental'**
  String get lyricsInstrumentalTitle;

  /// No description provided for @lyricsInstrumentalBody.
  ///
  /// In en, this message translates to:
  /// **'This track has no lyrics.'**
  String get lyricsInstrumentalBody;

  /// No description provided for @lyricsLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load lyrics'**
  String get lyricsLoadFailedTitle;

  /// No description provided for @lyricsCheckConnection.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get lyricsCheckConnection;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @lyricsNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get lyricsNotFoundTitle;

  /// No description provided for @lyricsNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found for this track.'**
  String get lyricsNotFoundBody;

  /// No description provided for @lyricsDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get lyricsDone;

  /// No description provided for @lyricsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add lyrics'**
  String get lyricsAdd;

  /// No description provided for @lyricsResync.
  ///
  /// In en, this message translates to:
  /// **'Resync'**
  String get lyricsResync;

  /// No description provided for @lyricsSync.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get lyricsSync;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @undoStamp.
  ///
  /// In en, this message translates to:
  /// **'Undo stamp'**
  String get undoStamp;

  /// No description provided for @instrumentalBreak.
  ///
  /// In en, this message translates to:
  /// **'Instrumental break'**
  String get instrumentalBreak;

  /// No description provided for @lyricsSyncSemantics.
  ///
  /// In en, this message translates to:
  /// **'{text}, tap when this line starts'**
  String lyricsSyncSemantics(String text);

  /// No description provided for @lyricsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save lyrics: {error}'**
  String lyricsSaveFailed(String error);

  /// No description provided for @changeAlbum.
  ///
  /// In en, this message translates to:
  /// **'Change album'**
  String get changeAlbum;

  /// No description provided for @restoreOriginal.
  ///
  /// In en, this message translates to:
  /// **'Restore original'**
  String get restoreOriginal;

  /// No description provided for @dateEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get dateEarlier;

  /// No description provided for @dateToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get dateToday;

  /// No description provided for @dateYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get dateYesterday;

  /// No description provided for @dateLong.
  ///
  /// In en, this message translates to:
  /// **'{month} {day}, {year}'**
  String dateLong(String month, int day, int year);

  /// No description provided for @monthJanuary.
  ///
  /// In en, this message translates to:
  /// **'January'**
  String get monthJanuary;

  /// No description provided for @monthFebruary.
  ///
  /// In en, this message translates to:
  /// **'February'**
  String get monthFebruary;

  /// No description provided for @monthMarch.
  ///
  /// In en, this message translates to:
  /// **'March'**
  String get monthMarch;

  /// No description provided for @monthApril.
  ///
  /// In en, this message translates to:
  /// **'April'**
  String get monthApril;

  /// No description provided for @monthMay.
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get monthMay;

  /// No description provided for @monthJune.
  ///
  /// In en, this message translates to:
  /// **'June'**
  String get monthJune;

  /// No description provided for @monthJuly.
  ///
  /// In en, this message translates to:
  /// **'July'**
  String get monthJuly;

  /// No description provided for @monthAugust.
  ///
  /// In en, this message translates to:
  /// **'August'**
  String get monthAugust;

  /// No description provided for @monthSeptember.
  ///
  /// In en, this message translates to:
  /// **'September'**
  String get monthSeptember;

  /// No description provided for @monthOctober.
  ///
  /// In en, this message translates to:
  /// **'October'**
  String get monthOctober;

  /// No description provided for @monthNovember.
  ///
  /// In en, this message translates to:
  /// **'November'**
  String get monthNovember;

  /// No description provided for @monthDecember.
  ///
  /// In en, this message translates to:
  /// **'December'**
  String get monthDecember;

  /// No description provided for @downloadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get downloadsTitle;

  /// No description provided for @downloadsFind.
  ///
  /// In en, this message translates to:
  /// **'Find in downloads'**
  String get downloadsFind;

  /// No description provided for @downloadsFailedLoad.
  ///
  /// In en, this message translates to:
  /// **'Failed to load downloads'**
  String get downloadsFailedLoad;

  /// No description provided for @downloadsFailedPause.
  ///
  /// In en, this message translates to:
  /// **'Failed to pause download'**
  String get downloadsFailedPause;

  /// No description provided for @downloadsFailedResume.
  ///
  /// In en, this message translates to:
  /// **'Failed to resume download'**
  String get downloadsFailedResume;

  /// No description provided for @downloadsFailedCancel.
  ///
  /// In en, this message translates to:
  /// **'Failed to cancel download'**
  String get downloadsFailedCancel;

  /// No description provided for @downloadsFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t retry this download'**
  String get downloadsFailedRetry;

  /// No description provided for @downloadsFailedClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear failed downloads'**
  String get downloadsFailedClearFailed;

  /// No description provided for @downloadsRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from downloads'**
  String get downloadsRemove;

  /// No description provided for @downloadsRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from downloads'**
  String get downloadsRemoved;

  /// No description provided for @downloadsFailedRemove.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove'**
  String get downloadsFailedRemove;

  /// No description provided for @downloadsClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear downloads'**
  String get downloadsClearTitle;

  /// No description provided for @downloadsClearBody.
  ///
  /// In en, this message translates to:
  /// **'All downloaded and cached tracks, including Soulseek downloads, will be deleted.\nThis action cannot be undone.'**
  String get downloadsClearBody;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @downloadsCleared.
  ///
  /// In en, this message translates to:
  /// **'Downloads cleared'**
  String get downloadsCleared;

  /// No description provided for @downloadsFailedClear.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear downloads'**
  String get downloadsFailedClear;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloading;

  /// No description provided for @failed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get failed;

  /// No description provided for @downloadsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No downloads yet'**
  String get downloadsEmptyTitle;

  /// No description provided for @downloadsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Played and downloaded tracks will appear here'**
  String get downloadsEmptyBody;

  /// No description provided for @cacheTitle.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get cacheTitle;

  /// No description provided for @cacheAudioSection.
  ///
  /// In en, this message translates to:
  /// **'Audio Cache'**
  String get cacheAudioSection;

  /// No description provided for @cacheArtworkSection.
  ///
  /// In en, this message translates to:
  /// **'Artwork Cache'**
  String get cacheArtworkSection;

  /// No description provided for @cacheLyricsSection.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Cache'**
  String get cacheLyricsSection;

  /// No description provided for @cacheCachedTracks.
  ///
  /// In en, this message translates to:
  /// **'Cached tracks'**
  String get cacheCachedTracks;

  /// No description provided for @cacheCachedArtwork.
  ///
  /// In en, this message translates to:
  /// **'Cached artwork'**
  String get cacheCachedArtwork;

  /// No description provided for @cacheCachedLyrics.
  ///
  /// In en, this message translates to:
  /// **'Cached lyrics'**
  String get cacheCachedLyrics;

  /// No description provided for @cacheClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all cache'**
  String get cacheClearAll;

  /// No description provided for @fileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No files} =1{1 file} other{{count} files}}'**
  String fileCount(int count);

  /// No description provided for @unlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get unlimited;

  /// No description provided for @noLimit.
  ///
  /// In en, this message translates to:
  /// **'no limit'**
  String get noLimit;

  /// No description provided for @sizeLimit.
  ///
  /// In en, this message translates to:
  /// **'Size limit'**
  String get sizeLimit;

  /// No description provided for @sizeLimitFor.
  ///
  /// In en, this message translates to:
  /// **'{title} size limit'**
  String sizeLimitFor(String title);

  /// No description provided for @sizeOf.
  ///
  /// In en, this message translates to:
  /// **'of {limit}'**
  String sizeOf(String limit);

  /// No description provided for @cacheClearAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear audio cache?'**
  String get cacheClearAudioTitle;

  /// No description provided for @cacheClearAudioBody.
  ///
  /// In en, this message translates to:
  /// **'All cached tracks from every source, including Soulseek downloads, will be deleted. They will be re-downloaded on next play.'**
  String get cacheClearAudioBody;

  /// No description provided for @cacheAudioCleared.
  ///
  /// In en, this message translates to:
  /// **'Audio cache cleared'**
  String get cacheAudioCleared;

  /// No description provided for @cacheClearArtworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear artwork cache?'**
  String get cacheClearArtworkTitle;

  /// No description provided for @cacheClearArtworkBody.
  ///
  /// In en, this message translates to:
  /// **'All cached artwork will be deleted. They will be re-downloaded on next view.'**
  String get cacheClearArtworkBody;

  /// No description provided for @cacheArtworkCleared.
  ///
  /// In en, this message translates to:
  /// **'Artwork cache cleared'**
  String get cacheArtworkCleared;

  /// No description provided for @cacheClearLyricsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear lyrics cache?'**
  String get cacheClearLyricsTitle;

  /// No description provided for @cacheClearLyricsBody.
  ///
  /// In en, this message translates to:
  /// **'Downloaded lyrics will be deleted. They will be downloaded again the next time a track is opened. Your edited lyrics are kept.'**
  String get cacheClearLyricsBody;

  /// No description provided for @cacheLyricsCleared.
  ///
  /// In en, this message translates to:
  /// **'Lyrics cache cleared'**
  String get cacheLyricsCleared;

  /// No description provided for @cacheClearAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all cache?'**
  String get cacheClearAllTitle;

  /// No description provided for @cacheClearAllBody.
  ///
  /// In en, this message translates to:
  /// **'All cached tracks, artwork and lyrics will be deleted. This cannot be undone.'**
  String get cacheClearAllBody;

  /// No description provided for @cacheAllCleared.
  ///
  /// In en, this message translates to:
  /// **'All cache cleared'**
  String get cacheAllCleared;

  /// No description provided for @cacheFailedClearAudio.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear audio cache'**
  String get cacheFailedClearAudio;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @streaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming'**
  String get streaming;

  /// No description provided for @backupTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get backupTitle;

  /// No description provided for @backupExport.
  ///
  /// In en, this message translates to:
  /// **'Export everything'**
  String get backupExport;

  /// No description provided for @backupExportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save playlists, history and settings'**
  String get backupExportSubtitle;

  /// No description provided for @backupExported.
  ///
  /// In en, this message translates to:
  /// **'Backup exported'**
  String get backupExported;

  /// No description provided for @backupExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String backupExportFailed(String error);

  /// No description provided for @backupImport.
  ///
  /// In en, this message translates to:
  /// **'Import everything'**
  String get backupImport;

  /// No description provided for @backupImportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Restore playlists, history and settings'**
  String get backupImportSubtitle;

  /// No description provided for @backupRestored.
  ///
  /// In en, this message translates to:
  /// **'Data restored successfully'**
  String get backupRestored;

  /// No description provided for @backupImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String backupImportFailed(String error);

  /// No description provided for @networkTitle.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get networkTitle;

  /// No description provided for @proxySection.
  ///
  /// In en, this message translates to:
  /// **'Proxy'**
  String get proxySection;

  /// No description provided for @connectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get connectionLabel;

  /// No description provided for @proxyDirectDescription.
  ///
  /// In en, this message translates to:
  /// **'Uses a direct connection or the system HTTP proxy, if one is configured.'**
  String get proxyDirectDescription;

  /// No description provided for @proxyRemoteDescription.
  ///
  /// In en, this message translates to:
  /// **'Search and metadata only. Audio and images may load directly.'**
  String get proxyRemoteDescription;

  /// No description provided for @hostField.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get hostField;

  /// No description provided for @portField.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get portField;

  /// No description provided for @usernameOptional.
  ///
  /// In en, this message translates to:
  /// **'Username (optional)'**
  String get usernameOptional;

  /// No description provided for @passwordOptional.
  ///
  /// In en, this message translates to:
  /// **'Password (optional)'**
  String get passwordOptional;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @saving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get saving;

  /// No description provided for @resetting.
  ///
  /// In en, this message translates to:
  /// **'Resetting…'**
  String get resetting;

  /// No description provided for @resetToDirect.
  ///
  /// In en, this message translates to:
  /// **'Reset to direct connection'**
  String get resetToDirect;

  /// No description provided for @checking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get checking;

  /// No description provided for @check.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get check;

  /// No description provided for @proxyKeystoreNote.
  ///
  /// In en, this message translates to:
  /// **'The password is kept in the system keystore together with this proxy profile and is not included in backups. After importing a backup on another device, enter the password again.'**
  String get proxyKeystoreNote;

  /// No description provided for @networkSaved.
  ///
  /// In en, this message translates to:
  /// **'Network settings saved'**
  String get networkSaved;

  /// No description provided for @networkCouldNotLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load network settings'**
  String get networkCouldNotLoad;

  /// No description provided for @networkCouldNotSave.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save proxy settings on this device'**
  String get networkCouldNotSave;

  /// No description provided for @networkCouldNotReset.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reset proxy settings'**
  String get networkCouldNotReset;

  /// No description provided for @resetProxyTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset proxy?'**
  String get resetProxyTitle;

  /// No description provided for @resetProxyBody.
  ///
  /// In en, this message translates to:
  /// **'The proxy is disabled and the saved address, username and password are removed. Sources use a direct connection or the system HTTP proxy.'**
  String get resetProxyBody;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @directPasswordKeptNotice.
  ///
  /// In en, this message translates to:
  /// **'Direct connection is active, but the old password could not be removed from the system keystore.'**
  String get directPasswordKeptNotice;

  /// No description provided for @directRestored.
  ///
  /// In en, this message translates to:
  /// **'Proxy disabled'**
  String get directRestored;

  /// No description provided for @directRestoredPasswordKept.
  ///
  /// In en, this message translates to:
  /// **'Proxy disabled; saved password remains'**
  String get directRestoredPasswordKept;

  /// No description provided for @directSaveFirst.
  ///
  /// In en, this message translates to:
  /// **'No proxy: save a proxy first'**
  String get directSaveFirst;

  /// No description provided for @appliedDirect.
  ///
  /// In en, this message translates to:
  /// **'Applied: no proxy'**
  String get appliedDirect;

  /// No description provided for @appliedProxy.
  ///
  /// In en, this message translates to:
  /// **'Applied: {type}'**
  String appliedProxy(String type);

  /// No description provided for @proxyTypeDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get proxyTypeDirect;

  /// No description provided for @proxyDirectConnection.
  ///
  /// In en, this message translates to:
  /// **'Direct connection'**
  String get proxyDirectConnection;

  /// No description provided for @validationHost.
  ///
  /// In en, this message translates to:
  /// **'Enter a proxy host, for example 127.0.0.1'**
  String get validationHost;

  /// No description provided for @validationPort.
  ///
  /// In en, this message translates to:
  /// **'Port must be between 1 and 65535'**
  String get validationPort;

  /// No description provided for @validationUsernameOrClear.
  ///
  /// In en, this message translates to:
  /// **'Enter a username or clear the password'**
  String get validationUsernameOrClear;

  /// No description provided for @validationHttpColon.
  ///
  /// In en, this message translates to:
  /// **'HTTP Basic username cannot contain a colon'**
  String get validationHttpColon;

  /// No description provided for @validationSocks5Password.
  ///
  /// In en, this message translates to:
  /// **'SOCKS5 password cannot be empty when a username is set'**
  String get validationSocks5Password;

  /// No description provided for @validationLineBreaks.
  ///
  /// In en, this message translates to:
  /// **'Username and password cannot contain line breaks'**
  String get validationLineBreaks;

  /// No description provided for @validationSocks5TooLong.
  ///
  /// In en, this message translates to:
  /// **'SOCKS5 username and password must be 255 bytes or shorter'**
  String get validationSocks5TooLong;

  /// No description provided for @checkReachable.
  ///
  /// In en, this message translates to:
  /// **'Checked: the proxy and SoundCloud responded (HTTP {code}).'**
  String checkReachable(String code);

  /// No description provided for @checkTargetHttp.
  ///
  /// In en, this message translates to:
  /// **'Checked: the proxy works, but SoundCloud returned HTTP {code}.'**
  String checkTargetHttp(String code);

  /// No description provided for @check407.
  ///
  /// In en, this message translates to:
  /// **'The proxy rejected the credentials (HTTP 407).'**
  String get check407;

  /// No description provided for @checkSocks502.
  ///
  /// In en, this message translates to:
  /// **'The SOCKS5 proxy could not reach SoundCloud. Check its address and credentials.'**
  String get checkSocks502;

  /// No description provided for @checkProxyHttp.
  ///
  /// In en, this message translates to:
  /// **'The proxy returned HTTP {code}.'**
  String checkProxyHttp(String code);

  /// No description provided for @checkTunnelHttp.
  ///
  /// In en, this message translates to:
  /// **'The proxy tunnel opened, but SoundCloud returned HTTP {code}.'**
  String checkTunnelHttp(String code);

  /// No description provided for @checkNoResponse.
  ///
  /// In en, this message translates to:
  /// **'Check failed: no response through the proxy.'**
  String get checkNoResponse;

  /// No description provided for @sourcesMirrorUrl.
  ///
  /// In en, this message translates to:
  /// **'Mirror URL'**
  String get sourcesMirrorUrl;

  /// No description provided for @sourcesInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid http(s) URL, for example {url}'**
  String sourcesInvalidUrl(String url);

  /// No description provided for @sourcesSaved.
  ///
  /// In en, this message translates to:
  /// **'Mirror saved. New searches use this address.'**
  String get sourcesSaved;

  /// No description provided for @sourcesSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the mirror on this device'**
  String get sourcesSaveFailed;

  /// No description provided for @sourcesResetDone.
  ///
  /// In en, this message translates to:
  /// **'Default mirror restored'**
  String get sourcesResetDone;

  /// No description provided for @sourcesResetFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reset the mirror'**
  String get sourcesResetFailed;

  /// No description provided for @sourcesDescription.
  ///
  /// In en, this message translates to:
  /// **'Used for search and for resolving stream URLs. Default: {url}. Cached results are not affected.'**
  String sourcesDescription(String url);

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear History'**
  String get historyClearTitle;

  /// No description provided for @historyClearBody.
  ///
  /// In en, this message translates to:
  /// **'Remove all listening history?\nThis action cannot be undone.'**
  String get historyClearBody;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No listening history yet'**
  String get historyEmpty;

  /// No description provided for @historySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Played before?'**
  String get historySearchHint;

  /// No description provided for @historyLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load history:\n{error}'**
  String historyLoadFailed(String error);

  /// No description provided for @historySourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Source unavailable for this track'**
  String get historySourceUnavailable;

  /// No description provided for @historyRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get historyRemove;

  /// No description provided for @licensesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load licenses: {error}'**
  String licensesLoadFailed(String error);

  /// No description provided for @licensesGplSection.
  ///
  /// In en, this message translates to:
  /// **'GPL-3.0'**
  String get licensesGplSection;

  /// No description provided for @licensesApplicationLibraries.
  ///
  /// In en, this message translates to:
  /// **'Application libraries'**
  String get licensesApplicationLibraries;

  /// No description provided for @licensesTransitive.
  ///
  /// In en, this message translates to:
  /// **'Transitive dependencies'**
  String get licensesTransitive;

  /// No description provided for @licensesPlatform.
  ///
  /// In en, this message translates to:
  /// **'Platform & engine'**
  String get licensesPlatform;

  /// No description provided for @licensesNothingMatchesQuery.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches \"{query}\".'**
  String licensesNothingMatchesQuery(String query);

  /// No description provided for @licensesCouldNotOpen.
  ///
  /// In en, this message translates to:
  /// **'Could not open {url}'**
  String licensesCouldNotOpen(String url);

  /// No description provided for @licensesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search packages or licenses'**
  String get licensesSearchHint;

  /// No description provided for @licensesNothingMatches.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches.'**
  String get licensesNothingMatches;

  /// No description provided for @licensesNoWarranty.
  ///
  /// In en, this message translates to:
  /// **'Comes with no warranty.'**
  String get licensesNoWarranty;

  /// No description provided for @licensesNoText.
  ///
  /// In en, this message translates to:
  /// **'No license text is registered for this package.'**
  String get licensesNoText;

  /// No description provided for @writeHere.
  ///
  /// In en, this message translates to:
  /// **'Write here...'**
  String get writeHere;

  /// No description provided for @createPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Create Playlist'**
  String get createPlaylist;

  /// No description provided for @evokeNewFeelings.
  ///
  /// In en, this message translates to:
  /// **'Evoke new feelings'**
  String get evokeNewFeelings;

  /// No description provided for @writeYourMood.
  ///
  /// In en, this message translates to:
  /// **'Write your mood...'**
  String get writeYourMood;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @reportBuildFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to build report: {error}'**
  String reportBuildFailed(String error);

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @updateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get updateChecking;

  /// No description provided for @updateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are up to date'**
  String get updateUpToDate;

  /// No description provided for @updateCurrentVersion.
  ///
  /// In en, this message translates to:
  /// **'Current version: {version}'**
  String updateCurrentVersion(String version);

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Update check failed'**
  String get updateCheckFailed;

  /// No description provided for @updateNoNotes.
  ///
  /// In en, this message translates to:
  /// **'No release notes were provided.'**
  String get updateNoNotes;

  /// No description provided for @updateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update {version}'**
  String updateTitle(String version);

  /// No description provided for @updateInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed: {version}'**
  String updateInstalled(String version);

  /// No description provided for @updateDownloadingPercent.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent}%'**
  String updateDownloadingPercent(int percent);

  /// No description provided for @updateStartingDownload.
  ///
  /// In en, this message translates to:
  /// **'Starting download...'**
  String get updateStartingDownload;

  /// No description provided for @updateLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get updateLater;

  /// No description provided for @updateBetaBanner.
  ///
  /// In en, this message translates to:
  /// **'This is a beta release: bugs and instability are possible'**
  String get updateBetaBanner;

  /// No description provided for @updatePermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Allow installation from this source, then tap “Install”.'**
  String get updatePermissionRequired;

  /// No description provided for @updateActionOpenRelease.
  ///
  /// In en, this message translates to:
  /// **'Open release page'**
  String get updateActionOpenRelease;

  /// No description provided for @updateActionInstallBeta.
  ///
  /// In en, this message translates to:
  /// **'Install (beta)'**
  String get updateActionInstallBeta;

  /// No description provided for @updateActionInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get updateActionInstall;

  /// No description provided for @updateActionDownloadInstallBeta.
  ///
  /// In en, this message translates to:
  /// **'Download and install (beta)'**
  String get updateActionDownloadInstallBeta;

  /// No description provided for @updateActionDownloadInstall.
  ///
  /// In en, this message translates to:
  /// **'Download and install'**
  String get updateActionDownloadInstall;

  /// No description provided for @updateWindowsReady.
  ///
  /// In en, this message translates to:
  /// **'Downloaded. Tap “Install”: the app will close and restart updated.'**
  String get updateWindowsReady;

  /// No description provided for @updateAndroidReady.
  ///
  /// In en, this message translates to:
  /// **'Downloaded. If the installer did not open, allow installation from this source and tap “Install”.'**
  String get updateAndroidReady;

  /// No description provided for @updateUnpacking.
  ///
  /// In en, this message translates to:
  /// **'Unpacking update…'**
  String get updateUnpacking;

  /// No description provided for @updateOpeningInstaller.
  ///
  /// In en, this message translates to:
  /// **'Opening installer…'**
  String get updateOpeningInstaller;

  /// No description provided for @updateRestarting.
  ///
  /// In en, this message translates to:
  /// **'Restarting…'**
  String get updateRestarting;

  /// No description provided for @updateManualBody.
  ///
  /// In en, this message translates to:
  /// **'No write access to the app folder. Download {asset} from the release page and unpack it over the installed version.'**
  String updateManualBody(String asset);

  /// No description provided for @trackAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get trackAddToPlaylist;

  /// No description provided for @trackPlayNext.
  ///
  /// In en, this message translates to:
  /// **'Play Next'**
  String get trackPlayNext;

  /// No description provided for @volume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get off;

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {error}'**
  String downloadFailed(String error);

  /// No description provided for @queued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get queued;

  /// No description provided for @queuedAtPeer.
  ///
  /// In en, this message translates to:
  /// **'Queued at peer'**
  String get queuedAtPeer;

  /// No description provided for @connectingToPeer.
  ///
  /// In en, this message translates to:
  /// **'Connecting to peer…'**
  String get connectingToPeer;

  /// No description provided for @paused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get paused;

  /// No description provided for @deleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete: {error}'**
  String deleteFailed(String error);

  /// No description provided for @endOfSong.
  ///
  /// In en, this message translates to:
  /// **'End of track'**
  String get endOfSong;

  /// No description provided for @minutesLeft.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min left'**
  String minutesLeft(int minutes);

  /// No description provided for @lessThanMinuteLeft.
  ///
  /// In en, this message translates to:
  /// **'<1 min left'**
  String get lessThanMinuteLeft;

  /// No description provided for @cached.
  ///
  /// In en, this message translates to:
  /// **'Cached'**
  String get cached;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @availableOffline.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get availableOffline;

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get sleepTimer;

  /// No description provided for @editInfo.
  ///
  /// In en, this message translates to:
  /// **'Edit info'**
  String get editInfo;

  /// No description provided for @renamed.
  ///
  /// In en, this message translates to:
  /// **'Renamed'**
  String get renamed;

  /// No description provided for @artistAndTitle.
  ///
  /// In en, this message translates to:
  /// **'Artist and title'**
  String get artistAndTitle;

  /// No description provided for @editLyrics.
  ///
  /// In en, this message translates to:
  /// **'Edit lyrics'**
  String get editLyrics;

  /// No description provided for @edited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get edited;

  /// No description provided for @text.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get text;

  /// No description provided for @details.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get details;

  /// No description provided for @openFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get openFolder;

  /// No description provided for @downloadingPercent.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {percent}%'**
  String downloadingPercent(int percent);

  /// No description provided for @downloadingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get downloadingEllipsis;

  /// No description provided for @unknownError.
  ///
  /// In en, this message translates to:
  /// **'unknown error'**
  String get unknownError;

  /// No description provided for @lyricsEditorLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load lyrics. You can add text manually.'**
  String get lyricsEditorLoadFailed;

  /// No description provided for @lyricsEditorNotFound.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found. You can add text manually.'**
  String get lyricsEditorNotFound;

  /// No description provided for @lyricsEditorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save lyrics: {error}'**
  String lyricsEditorSaveFailed(String error);

  /// No description provided for @lyricsUnsyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsync lyrics?'**
  String get lyricsUnsyncTitle;

  /// No description provided for @lyricsUnsyncBody.
  ///
  /// In en, this message translates to:
  /// **'All line timings will be cleared. The text will be kept.'**
  String get lyricsUnsyncBody;

  /// No description provided for @lyricsUnsyncAction.
  ///
  /// In en, this message translates to:
  /// **'Unsync'**
  String get lyricsUnsyncAction;

  /// No description provided for @lyricsResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset lyrics?'**
  String get lyricsResetTitle;

  /// No description provided for @lyricsResetBody.
  ///
  /// In en, this message translates to:
  /// **'Your edits will be deleted. Lyrics will be downloaded again.'**
  String get lyricsResetBody;

  /// No description provided for @lyricsResetAction.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get lyricsResetAction;

  /// No description provided for @lyricsUnsyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to unsync: {error}'**
  String lyricsUnsyncFailed(String error);

  /// No description provided for @lyricsResetFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to reset: {error}'**
  String lyricsResetFailed(String error);

  /// No description provided for @lyricsDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get lyricsDiscardTitle;

  /// No description provided for @lyricsDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Your lyrics edits will be lost.'**
  String get lyricsDiscardBody;

  /// No description provided for @lyricsDiscardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get lyricsDiscardAction;

  /// No description provided for @lyricsKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get lyricsKeepEditing;

  /// No description provided for @lyricsResetMenu.
  ///
  /// In en, this message translates to:
  /// **'Reset lyrics'**
  String get lyricsResetMenu;

  /// No description provided for @lyricsPasteHint.
  ///
  /// In en, this message translates to:
  /// **'Paste lyrics here. Each line becomes one lyric line.'**
  String get lyricsPasteHint;

  /// No description provided for @lyricsLineCount.
  ///
  /// In en, this message translates to:
  /// **'Lines timed: {timed}'**
  String lyricsLineCount(int timed);

  /// No description provided for @lyricsSaveSync.
  ///
  /// In en, this message translates to:
  /// **'Save & sync'**
  String get lyricsSaveSync;

  /// No description provided for @lyricsUnsyncButton.
  ///
  /// In en, this message translates to:
  /// **'Unsync lyrics'**
  String get lyricsUnsyncButton;

  /// No description provided for @sleepTimerTitle.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get sleepTimerTitle;

  /// No description provided for @minutesShort.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String minutesShort(int minutes);

  /// No description provided for @set.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get set;

  /// No description provided for @cachingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Caching \"{name}\"'**
  String cachingPlaylist(String name);

  /// No description provided for @cancelling.
  ///
  /// In en, this message translates to:
  /// **'Cancelling…'**
  String get cancelling;

  /// No description provided for @findPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Find playlist'**
  String get findPlaylist;

  /// No description provided for @failedToLoad.
  ///
  /// In en, this message translates to:
  /// **'Failed to load'**
  String get failedToLoad;

  /// No description provided for @addedToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Added to playlist'**
  String get addedToPlaylist;

  /// No description provided for @addedToPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Added to {count} playlists'**
  String addedToPlaylists(int count);

  /// No description provided for @noPlaylistsYet.
  ///
  /// In en, this message translates to:
  /// **'No playlists yet'**
  String get noPlaylistsYet;

  /// No description provided for @newPlaylist.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get newPlaylist;

  /// No description provided for @playlistName.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get playlistName;

  /// No description provided for @myPlaylist.
  ///
  /// In en, this message translates to:
  /// **'My playlist'**
  String get myPlaylist;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @queue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get queue;

  /// No description provided for @lyricsToggle.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get lyricsToggle;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get moreActions;

  /// No description provided for @songCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 tracks} =1{1 track} other{{count} tracks}}'**
  String songCount(int count);

  /// No description provided for @repeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get repeat;

  /// No description provided for @queueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Queue is empty'**
  String get queueEmpty;

  /// No description provided for @source.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get source;

  /// No description provided for @duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get duration;

  /// No description provided for @output.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get output;

  /// No description provided for @bitrate.
  ///
  /// In en, this message translates to:
  /// **'Bitrate'**
  String get bitrate;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'unavailable'**
  String get unavailable;

  /// No description provided for @wireless.
  ///
  /// In en, this message translates to:
  /// **'Wireless'**
  String get wireless;

  /// No description provided for @wired.
  ///
  /// In en, this message translates to:
  /// **'Wired'**
  String get wired;

  /// No description provided for @titleCannotBeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Title cannot be empty'**
  String get titleCannotBeEmpty;

  /// No description provided for @saveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save: {error}'**
  String saveFailed(String error);

  /// No description provided for @originalRestored.
  ///
  /// In en, this message translates to:
  /// **'Original info restored'**
  String get originalRestored;

  /// No description provided for @resetFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to reset: {error}'**
  String resetFailed(String error);

  /// No description provided for @editTrackInfo.
  ///
  /// In en, this message translates to:
  /// **'Edit track info'**
  String get editTrackInfo;

  /// No description provided for @artist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get artist;

  /// No description provided for @titleField.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get titleField;

  /// No description provided for @fromFilename.
  ///
  /// In en, this message translates to:
  /// **'From filename'**
  String get fromFilename;

  /// No description provided for @use.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get use;

  /// No description provided for @resetToOriginal.
  ///
  /// In en, this message translates to:
  /// **'Reset to original'**
  String get resetToOriginal;

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed'**
  String get importFailed;

  /// No description provided for @importComplete.
  ///
  /// In en, this message translates to:
  /// **'Import complete'**
  String get importComplete;

  /// No description provided for @importAdded.
  ///
  /// In en, this message translates to:
  /// **'Added: {count}'**
  String importAdded(int count);

  /// No description provided for @importFromLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Import from link'**
  String get importFromLinkTitle;

  /// No description provided for @pasteShareLink.
  ///
  /// In en, this message translates to:
  /// **'Paste a shared playlist link'**
  String get pasteShareLink;

  /// No description provided for @shareLinkHint.
  ///
  /// In en, this message translates to:
  /// **'https://…/p/…'**
  String get shareLinkHint;

  /// No description provided for @importAction.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get importAction;

  /// No description provided for @importPlaylistTitle.
  ///
  /// In en, this message translates to:
  /// **'Import playlist?'**
  String get importPlaylistTitle;

  /// No description provided for @playlistShareSummary.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" · {count, plural, =1{1 track} other{{count} tracks}}'**
  String playlistShareSummary(String name, int count);

  /// No description provided for @playlistAdded.
  ///
  /// In en, this message translates to:
  /// **'Playlist \"{name}\" added'**
  String playlistAdded(String name);

  /// No description provided for @shareFailed.
  ///
  /// In en, this message translates to:
  /// **'Share failed'**
  String get shareFailed;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard'**
  String get linkCopied;

  /// No description provided for @linkCopiedExpires.
  ///
  /// In en, this message translates to:
  /// **'Link copied — expires {expiry} (local time)'**
  String linkCopiedExpires(String expiry);

  /// No description provided for @linkExpires.
  ///
  /// In en, this message translates to:
  /// **'Link expires {expiry} (local time)'**
  String linkExpires(String expiry);

  /// No description provided for @dateShort.
  ///
  /// In en, this message translates to:
  /// **'{day} {month} {year}'**
  String dateShort(int day, String month, int year);

  /// No description provided for @monthShortJan.
  ///
  /// In en, this message translates to:
  /// **'Jan'**
  String get monthShortJan;

  /// No description provided for @monthShortFeb.
  ///
  /// In en, this message translates to:
  /// **'Feb'**
  String get monthShortFeb;

  /// No description provided for @monthShortMar.
  ///
  /// In en, this message translates to:
  /// **'Mar'**
  String get monthShortMar;

  /// No description provided for @monthShortApr.
  ///
  /// In en, this message translates to:
  /// **'Apr'**
  String get monthShortApr;

  /// No description provided for @monthShortMay.
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get monthShortMay;

  /// No description provided for @monthShortJun.
  ///
  /// In en, this message translates to:
  /// **'Jun'**
  String get monthShortJun;

  /// No description provided for @monthShortJul.
  ///
  /// In en, this message translates to:
  /// **'Jul'**
  String get monthShortJul;

  /// No description provided for @monthShortAug.
  ///
  /// In en, this message translates to:
  /// **'Aug'**
  String get monthShortAug;

  /// No description provided for @monthShortSep.
  ///
  /// In en, this message translates to:
  /// **'Sep'**
  String get monthShortSep;

  /// No description provided for @monthShortOct.
  ///
  /// In en, this message translates to:
  /// **'Oct'**
  String get monthShortOct;

  /// No description provided for @monthShortNov.
  ///
  /// In en, this message translates to:
  /// **'Nov'**
  String get monthShortNov;

  /// No description provided for @monthShortDec.
  ///
  /// In en, this message translates to:
  /// **'Dec'**
  String get monthShortDec;

  /// No description provided for @downloadingTrack.
  ///
  /// In en, this message translates to:
  /// **'Downloading \"{title}\"…'**
  String downloadingTrack(String title);

  /// No description provided for @downloadStarted.
  ///
  /// In en, this message translates to:
  /// **'Download started'**
  String get downloadStarted;

  /// No description provided for @savedForOffline.
  ///
  /// In en, this message translates to:
  /// **'Saved for offline'**
  String get savedForOffline;

  /// No description provided for @playNext.
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get playNext;

  /// No description provided for @addToQueue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get addToQueue;

  /// No description provided for @addToPlaylistEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist…'**
  String get addToPlaylistEllipsis;

  /// No description provided for @removeDownload.
  ///
  /// In en, this message translates to:
  /// **'Remove download'**
  String get removeDownload;

  /// No description provided for @downloadPaused.
  ///
  /// In en, this message translates to:
  /// **'Download paused'**
  String get downloadPaused;

  /// No description provided for @downloadStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Download status unavailable'**
  String get downloadStatusUnavailable;

  /// No description provided for @sleepTimerEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer…'**
  String get sleepTimerEllipsis;

  /// No description provided for @willPlayNext.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" will play next'**
  String willPlayNext(String title);

  /// No description provided for @addedToQueue.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" added to queue'**
  String addedToQueue(String title);

  /// No description provided for @couldNotLoadPlaylistsWithError.
  ///
  /// In en, this message translates to:
  /// **'Could not load playlists: {error}'**
  String couldNotLoadPlaylistsWithError(String error);

  /// No description provided for @nameField.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get nameField;

  /// No description provided for @deletePlaylistConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String deletePlaylistConfirm(String name);

  /// No description provided for @clearQueue.
  ///
  /// In en, this message translates to:
  /// **'Clear queue'**
  String get clearQueue;

  /// No description provided for @clearQueueBody.
  ///
  /// In en, this message translates to:
  /// **'Playback will stop and all tracks will be removed from the queue.'**
  String get clearQueueBody;

  /// No description provided for @playNow.
  ///
  /// In en, this message translates to:
  /// **'Play now'**
  String get playNow;

  /// No description provided for @removeFromQueue.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get removeFromQueue;

  /// No description provided for @trackColumn.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get trackColumn;

  /// No description provided for @noTrackPlaying.
  ///
  /// In en, this message translates to:
  /// **'No track playing'**
  String get noTrackPlaying;

  /// No description provided for @boost.
  ///
  /// In en, this message translates to:
  /// **'Boost'**
  String get boost;

  /// No description provided for @changeCover.
  ///
  /// In en, this message translates to:
  /// **'Change cover'**
  String get changeCover;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @lessThanMinuteShort.
  ///
  /// In en, this message translates to:
  /// **'<1 min'**
  String get lessThanMinuteShort;

  /// No description provided for @transferIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get transferIdle;

  /// No description provided for @transferConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get transferConnecting;

  /// No description provided for @transferSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get transferSearching;

  /// No description provided for @transferPrebuffered.
  ///
  /// In en, this message translates to:
  /// **'Prebuffered'**
  String get transferPrebuffered;

  /// No description provided for @transferCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get transferCompleted;

  /// No description provided for @transferCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get transferCancelled;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @peerOffline.
  ///
  /// In en, this message translates to:
  /// **'Peer offline'**
  String get peerOffline;

  /// No description provided for @peerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Peer unreachable'**
  String get peerUnreachable;

  /// No description provided for @queuedAtPeerNoReply.
  ///
  /// In en, this message translates to:
  /// **'Queued at peer · no reply'**
  String get queuedAtPeerNoReply;

  /// No description provided for @queuedAtPeerPlace.
  ///
  /// In en, this message translates to:
  /// **'Queued at peer · #{place}'**
  String queuedAtPeerPlace(int place);

  /// No description provided for @pinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinned;

  /// No description provided for @unpinned.
  ///
  /// In en, this message translates to:
  /// **'Unpinned'**
  String get unpinned;

  /// No description provided for @pinFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update pin status'**
  String get pinFailed;

  /// No description provided for @cacheFileRemoved.
  ///
  /// In en, this message translates to:
  /// **'Cache file removed'**
  String get cacheFileRemoved;

  /// No description provided for @removeCacheFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove cache file'**
  String get removeCacheFileFailed;

  /// No description provided for @cleanedUpFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No files cleaned up} =1{Cleaned up 1 file} other{Cleaned up {count} files}}'**
  String cleanedUpFiles(int count);

  /// No description provided for @cleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Cleanup failed'**
  String get cleanupFailed;

  /// No description provided for @clearSoulseekCacheTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all Soulseek cache?'**
  String get clearSoulseekCacheTitle;

  /// No description provided for @clearSoulseekCacheBody.
  ///
  /// In en, this message translates to:
  /// **'This will permanently remove all cached Soulseek files from this device. Pinned files will also be removed.'**
  String get clearSoulseekCacheBody;

  /// No description provided for @removedFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No files removed} =1{Removed 1 file} other{Removed {count} files}}'**
  String removedFiles(int count);

  /// No description provided for @soulseekCacheTitle.
  ///
  /// In en, this message translates to:
  /// **'Soulseek cache'**
  String get soulseekCacheTitle;

  /// No description provided for @noCachedFiles.
  ///
  /// In en, this message translates to:
  /// **'No cached files'**
  String get noCachedFiles;

  /// No description provided for @downloadedSoulseekHere.
  ///
  /// In en, this message translates to:
  /// **'Downloaded Soulseek files will appear here'**
  String get downloadedSoulseekHere;

  /// No description provided for @cleanupLru.
  ///
  /// In en, this message translates to:
  /// **'Cleanup (LRU)'**
  String get cleanupLru;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// No description provided for @incomplete.
  ///
  /// In en, this message translates to:
  /// **'incomplete'**
  String get incomplete;

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @loadingFullFolder.
  ///
  /// In en, this message translates to:
  /// **'Loading full folder…'**
  String get loadingFullFolder;

  /// No description provided for @peerUnavailableMatchesOnly.
  ///
  /// In en, this message translates to:
  /// **'Peer unavailable — matched files only'**
  String get peerUnavailableMatchesOnly;

  /// No description provided for @matches.
  ///
  /// In en, this message translates to:
  /// **'Matches'**
  String get matches;

  /// No description provided for @restOfFolder.
  ///
  /// In en, this message translates to:
  /// **'Rest of folder'**
  String get restOfFolder;

  /// No description provided for @soulseekEnterCredentials.
  ///
  /// In en, this message translates to:
  /// **'Enter username and password'**
  String get soulseekEnterCredentials;

  /// No description provided for @soulseekRetrying.
  ///
  /// In en, this message translates to:
  /// **'Retrying ({attempt}/{max})…'**
  String soulseekRetrying(int attempt, int max);

  /// No description provided for @soulseekConnectedCredsNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Connected, but credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.'**
  String get soulseekConnectedCredsNotSaved;

  /// No description provided for @soulseekConnectFailedDefault.
  ///
  /// In en, this message translates to:
  /// **'Connect failed'**
  String get soulseekConnectFailedDefault;

  /// No description provided for @soulseekConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection failed: {message}'**
  String soulseekConnectionFailed(String message);

  /// No description provided for @soulseekSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get soulseekSaved;

  /// No description provided for @soulseekCredsNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.'**
  String get soulseekCredsNotSaved;

  /// No description provided for @soulseekGenerateTitle.
  ///
  /// In en, this message translates to:
  /// **'Generate new account?'**
  String get soulseekGenerateTitle;

  /// No description provided for @soulseekGenerateBody.
  ///
  /// In en, this message translates to:
  /// **'The current username and password will be replaced by a new random Soulseek account and the app will reconnect.'**
  String get soulseekGenerateBody;

  /// No description provided for @soulseekGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get soulseekGenerate;

  /// No description provided for @soulseekAccountGeneratedNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Account generated, but credentials couldn\'t be saved on this device. See Advanced → Storage diagnostics.'**
  String get soulseekAccountGeneratedNotSaved;

  /// No description provided for @soulseekAccountCreated.
  ///
  /// In en, this message translates to:
  /// **'Account {username} created. Connecting…'**
  String soulseekAccountCreated(String username);

  /// No description provided for @soulseekDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get soulseekDisconnected;

  /// No description provided for @soulseekDisconnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Disconnect failed'**
  String get soulseekDisconnectFailed;

  /// No description provided for @soulseekClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear credentials?'**
  String get soulseekClearTitle;

  /// No description provided for @soulseekClearBody.
  ///
  /// In en, this message translates to:
  /// **'Your Soulseek username and password will be permanently removed from this device. You will need to enter them again to reconnect.'**
  String get soulseekClearBody;

  /// No description provided for @soulseekCredsCleared.
  ///
  /// In en, this message translates to:
  /// **'Credentials cleared'**
  String get soulseekCredsCleared;

  /// No description provided for @soulseekClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear credentials'**
  String get soulseekClearFailed;

  /// No description provided for @listenerPort.
  ///
  /// In en, this message translates to:
  /// **'Listener port'**
  String get listenerPort;

  /// No description provided for @listenerPortSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Port for incoming peer connections (1–65535)'**
  String get listenerPortSubtitle;

  /// No description provided for @soulseekUnavailableWindowsTitle.
  ///
  /// In en, this message translates to:
  /// **'Soulseek components are missing'**
  String get soulseekUnavailableWindowsTitle;

  /// No description provided for @soulseekUnavailableAndroidTitle.
  ///
  /// In en, this message translates to:
  /// **'Soulseek is unavailable on this platform'**
  String get soulseekUnavailableAndroidTitle;

  /// No description provided for @soulseekUnavailableWindowsBody.
  ///
  /// In en, this message translates to:
  /// **'The soulseek folder was not found next to the app. Build the app with tools/build_windows.ps1.'**
  String get soulseekUnavailableWindowsBody;

  /// No description provided for @soulseekUnavailableAndroidBody.
  ///
  /// In en, this message translates to:
  /// **'This feature requires the native Soulseek plugin which runs only on Android and Windows.'**
  String get soulseekUnavailableAndroidBody;

  /// No description provided for @accountSection.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSection;

  /// No description provided for @soulseekNoSignup.
  ///
  /// In en, this message translates to:
  /// **'No sign-up needed: Soulseek registers any free username and password on first connect. Generate a ready account below or pick your own.'**
  String get soulseekNoSignup;

  /// No description provided for @soulseekLargerHidden.
  ///
  /// In en, this message translates to:
  /// **'Larger files are hidden from search results'**
  String get soulseekLargerHidden;

  /// No description provided for @advancedSection.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get advancedSection;

  /// No description provided for @soulseekOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get soulseekOnline;

  /// No description provided for @soulseekAsAccount.
  ///
  /// In en, this message translates to:
  /// **'as {name}'**
  String soulseekAsAccount(String name);

  /// No description provided for @soulseekSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get soulseekSigningIn;

  /// No description provided for @soulseekOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get soulseekOffline;

  /// No description provided for @soulseekDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get soulseekDisconnect;

  /// No description provided for @soulseekConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get soulseekConnect;

  /// No description provided for @soulseekStateDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get soulseekStateDisconnected;

  /// No description provided for @soulseekStateConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get soulseekStateConnecting;

  /// No description provided for @soulseekStateConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get soulseekStateConnected;

  /// No description provided for @soulseekStateReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get soulseekStateReconnecting;

  /// No description provided for @soulseekStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection failed'**
  String get soulseekStateFailed;

  /// No description provided for @soulseekP2PBody.
  ///
  /// In en, this message translates to:
  /// **'Soulseek is a peer-to-peer network: you download directly from other users, and your shared folder is visible to them.'**
  String get soulseekP2PBody;

  /// No description provided for @soulseekNoticeBody.
  ///
  /// In en, this message translates to:
  /// **'Soulseek support includes a modified version of Soulseek.NET. It is not maintained by, endorsed by, or affiliated with the Soulseek.NET project or its authors.'**
  String get soulseekNoticeBody;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @generateAccount.
  ///
  /// In en, this message translates to:
  /// **'Generate account'**
  String get generateAccount;

  /// No description provided for @saveAndReconnect.
  ///
  /// In en, this message translates to:
  /// **'Save and reconnect'**
  String get saveAndReconnect;

  /// No description provided for @losslessOnly.
  ///
  /// In en, this message translates to:
  /// **'Lossless only'**
  String get losslessOnly;

  /// No description provided for @losslessFormats.
  ///
  /// In en, this message translates to:
  /// **'FLAC, WAV, ALAC, APE, WV'**
  String get losslessFormats;

  /// No description provided for @formats.
  ///
  /// In en, this message translates to:
  /// **'Formats'**
  String get formats;

  /// No description provided for @searchTimeout.
  ///
  /// In en, this message translates to:
  /// **'Search timeout'**
  String get searchTimeout;

  /// No description provided for @searchTimeoutSemantics.
  ///
  /// In en, this message translates to:
  /// **'Search timeout, seconds'**
  String get searchTimeoutSemantics;

  /// No description provided for @maxFileSize.
  ///
  /// In en, this message translates to:
  /// **'Max file size'**
  String get maxFileSize;

  /// No description provided for @playWhileDownloading.
  ///
  /// In en, this message translates to:
  /// **'Play while downloading'**
  String get playWhileDownloading;

  /// No description provided for @playWhileDownloadingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Start before the download finishes'**
  String get playWhileDownloadingSubtitle;

  /// No description provided for @parallelDownloads.
  ///
  /// In en, this message translates to:
  /// **'Parallel downloads'**
  String get parallelDownloads;

  /// No description provided for @activeCount.
  ///
  /// In en, this message translates to:
  /// **'{count} active'**
  String activeCount(int count);

  /// No description provided for @internalStorageDefault.
  ///
  /// In en, this message translates to:
  /// **'Internal storage (default)'**
  String get internalStorageDefault;

  /// No description provided for @showLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get showLess;

  /// No description provided for @showMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get showMore;

  /// No description provided for @sharedFolder.
  ///
  /// In en, this message translates to:
  /// **'Shared folder'**
  String get sharedFolder;

  /// No description provided for @sharedFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Soulseek shares files from the internal storage directory of the app. On Android, this is the app\'s private storage area. Downloaded files are cached here and available for sharing with other Soulseek users.'**
  String get sharedFolderBody;

  /// No description provided for @storageDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Storage diagnostics'**
  String get storageDiagnostics;

  /// No description provided for @storageDiagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Report for the developer if credentials fail to save. Contains no passwords.'**
  String get storageDiagnosticsSubtitle;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send this report to the developer'**
  String get diagnosticsSubtitle;

  /// No description provided for @diagnosticsShareSubject.
  ///
  /// In en, this message translates to:
  /// **'Player: secure storage diagnostics'**
  String get diagnosticsShareSubject;

  /// No description provided for @clearAccountData.
  ///
  /// In en, this message translates to:
  /// **'Clear account data'**
  String get clearAccountData;

  /// No description provided for @soulseekDownloadsSemantics.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Soulseek download} other{{count} Soulseek downloads}}'**
  String soulseekDownloadsSemantics(int count);

  /// No description provided for @playbackError.
  ///
  /// In en, this message translates to:
  /// **'Playback error: {error}'**
  String playbackError(String error);

  /// No description provided for @proxySemantics.
  ///
  /// In en, this message translates to:
  /// **'{label} proxy'**
  String proxySemantics(String label);

  /// No description provided for @languageSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the language on this device'**
  String get languageSaveFailed;

  /// No description provided for @peerCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 peers} =1{1 peer} other{{count} peers}}'**
  String peerCount(int count);

  /// No description provided for @unknownArtist.
  ///
  /// In en, this message translates to:
  /// **'Unknown artist'**
  String get unknownArtist;

  /// No description provided for @betaBadge.
  ///
  /// In en, this message translates to:
  /// **'BETA'**
  String get betaBadge;

  /// No description provided for @licenseThirdPartyNotices.
  ///
  /// In en, this message translates to:
  /// **'Third-party notices'**
  String get licenseThirdPartyNotices;

  /// No description provided for @licenseModifiedNotice.
  ///
  /// In en, this message translates to:
  /// **'Modified-version notice'**
  String get licenseModifiedNotice;

  /// No description provided for @licenseUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get licenseUnknown;

  /// No description provided for @proxyDirectSemantics.
  ///
  /// In en, this message translates to:
  /// **'Direct connection'**
  String get proxyDirectSemantics;

  /// No description provided for @errorNotValidJson.
  ///
  /// In en, this message translates to:
  /// **'Not a valid JSON file'**
  String get errorNotValidJson;

  /// No description provided for @errorUnexpectedJson.
  ///
  /// In en, this message translates to:
  /// **'Unexpected JSON structure'**
  String get errorUnexpectedJson;

  /// No description provided for @errorNotPlaylistBackup.
  ///
  /// In en, this message translates to:
  /// **'This file is not a playlist backup'**
  String get errorNotPlaylistBackup;

  /// No description provided for @errorNoPlaylistsInFile.
  ///
  /// In en, this message translates to:
  /// **'No playlists found in file'**
  String get errorNoPlaylistsInFile;

  /// No description provided for @errorNoValidPlaylists.
  ///
  /// In en, this message translates to:
  /// **'No valid playlists in file ({skipped} skipped)'**
  String errorNoValidPlaylists(int skipped);

  /// No description provided for @errorUnsupportedBackupVersion.
  ///
  /// In en, this message translates to:
  /// **'Unsupported backup version: {version} (max supported: {max})'**
  String errorUnsupportedBackupVersion(String version, int max);

  /// No description provided for @errorNotFullBackup.
  ///
  /// In en, this message translates to:
  /// **'Not a full backup file'**
  String get errorNotFullBackup;

  /// No description provided for @errorShareEmpty.
  ///
  /// In en, this message translates to:
  /// **'Playlist is empty - nothing to share'**
  String get errorShareEmpty;

  /// No description provided for @errorShareTooMany.
  ///
  /// In en, this message translates to:
  /// **'Playlist has too many tracks to share (max {max})'**
  String errorShareTooMany(int max);

  /// No description provided for @errorShareTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Playlist is too large to share'**
  String get errorShareTooLarge;

  /// No description provided for @errorShareInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'Share server returned an invalid response'**
  String get errorShareInvalidResponse;

  /// No description provided for @errorShareEmptyResponse.
  ///
  /// In en, this message translates to:
  /// **'Share server returned an empty response'**
  String get errorShareEmptyResponse;

  /// No description provided for @errorShareNotLink.
  ///
  /// In en, this message translates to:
  /// **'This is not a playlist link'**
  String get errorShareNotLink;

  /// No description provided for @errorShareNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Sharing by link is not configured'**
  String get errorShareNotConfigured;

  /// No description provided for @errorShareNotFound.
  ///
  /// In en, this message translates to:
  /// **'Playlist not found - the link may be broken or expired'**
  String get errorShareNotFound;

  /// No description provided for @errorShareRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many shares - try again in a minute'**
  String get errorShareRateLimited;

  /// No description provided for @errorShareUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Share server is temporarily unavailable - try again later'**
  String get errorShareUnavailable;

  /// No description provided for @errorShareServerStatus.
  ///
  /// In en, this message translates to:
  /// **'Share server error ({status})'**
  String errorShareServerStatus(String status);

  /// No description provided for @errorShareReach.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the share server'**
  String get errorShareReach;

  /// No description provided for @errorUpdateHttp.
  ///
  /// In en, this message translates to:
  /// **'Update server returned HTTP {code}'**
  String errorUpdateHttp(String code);

  /// No description provided for @errorUpdateNoReleases.
  ///
  /// In en, this message translates to:
  /// **'Update server returned no published releases'**
  String get errorUpdateNoReleases;

  /// No description provided for @errorUpdateNoAsset.
  ///
  /// In en, this message translates to:
  /// **'The newest release does not contain {asset}'**
  String errorUpdateNoAsset(String asset);

  /// No description provided for @errorUpdateNoTag.
  ///
  /// In en, this message translates to:
  /// **'The newest release has no version tag'**
  String get errorUpdateNoTag;

  /// No description provided for @errorUpdateManifestHttp.
  ///
  /// In en, this message translates to:
  /// **'version.json returned HTTP {code}'**
  String errorUpdateManifestHttp(String code);

  /// No description provided for @errorUpdateSchema.
  ///
  /// In en, this message translates to:
  /// **'Unsupported version.json schema {schema}'**
  String errorUpdateSchema(String schema);

  /// No description provided for @errorUpdateManifestNoVersion.
  ///
  /// In en, this message translates to:
  /// **'version.json has no version'**
  String get errorUpdateManifestNoVersion;

  /// No description provided for @errorUpdateEmptyPackage.
  ///
  /// In en, this message translates to:
  /// **'The downloaded update package is empty'**
  String get errorUpdateEmptyPackage;

  /// No description provided for @errorUpdateMissingExe.
  ///
  /// In en, this message translates to:
  /// **'The update package does not contain {file}'**
  String errorUpdateMissingExe(String file);

  /// No description provided for @errorUpdateUnpack.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unpack the update package'**
  String get errorUpdateUnpack;

  /// No description provided for @errorUpdateUnsupported.
  ///
  /// In en, this message translates to:
  /// **'In-app installation is available only on Android and Windows'**
  String get errorUpdateUnsupported;

  /// No description provided for @errorUpdateActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download or install the update'**
  String get errorUpdateActionFailed;

  /// No description provided for @errorProxyRead.
  ///
  /// In en, this message translates to:
  /// **'Could not read network settings'**
  String get errorProxyRead;

  /// No description provided for @errorProxyPasswordUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Stored proxy password is unavailable'**
  String get errorProxyPasswordUnavailable;

  /// No description provided for @errorProxyPasswordMissing.
  ///
  /// In en, this message translates to:
  /// **'Proxy password is missing; enter it again'**
  String get errorProxyPasswordMissing;

  /// No description provided for @errorProxyPasswordOther.
  ///
  /// In en, this message translates to:
  /// **'Saved password belongs to another proxy; enter it again'**
  String get errorProxyPasswordOther;

  /// No description provided for @errorProxySocks5Password.
  ///
  /// In en, this message translates to:
  /// **'SOCKS5 password cannot be empty; enter it again'**
  String get errorProxySocks5Password;

  /// No description provided for @errorProxyStart.
  ///
  /// In en, this message translates to:
  /// **'Could not start the proxy; using Direct'**
  String get errorProxyStart;

  /// No description provided for @errorSearchNoResponse.
  ///
  /// In en, this message translates to:
  /// **'{source}: no response in {seconds} s'**
  String errorSearchNoResponse(String source, int seconds);

  /// No description provided for @errorSoulseekKicked.
  ///
  /// In en, this message translates to:
  /// **'Disconnected: this account signed in from another device'**
  String get errorSoulseekKicked;

  /// No description provided for @backupSaveDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Save backup'**
  String get backupSaveDialogTitle;

  /// No description provided for @backupPlaylistSubject.
  ///
  /// In en, this message translates to:
  /// **'Player playlists backup'**
  String get backupPlaylistSubject;

  /// No description provided for @backupFullSubject.
  ///
  /// In en, this message translates to:
  /// **'Player full backup'**
  String get backupFullSubject;

  /// No description provided for @previousTrack.
  ///
  /// In en, this message translates to:
  /// **'Previous track'**
  String get previousTrack;

  /// No description provided for @nextTrack.
  ///
  /// In en, this message translates to:
  /// **'Next track'**
  String get nextTrack;

  /// No description provided for @rewind5.
  ///
  /// In en, this message translates to:
  /// **'Rewind 5 seconds'**
  String get rewind5;

  /// No description provided for @forward5.
  ///
  /// In en, this message translates to:
  /// **'Forward 5 seconds'**
  String get forward5;

  /// No description provided for @mute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmute;

  /// No description provided for @cacheChannelName.
  ///
  /// In en, this message translates to:
  /// **'Playlist caching'**
  String get cacheChannelName;

  /// No description provided for @cacheChannelDescription.
  ///
  /// In en, this message translates to:
  /// **'Progress of playlist caching'**
  String get cacheChannelDescription;

  /// No description provided for @cacheNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Caching \"{name}\"'**
  String cacheNotificationTitle(String name);

  /// No description provided for @cacheNotificationProgress.
  ///
  /// In en, this message translates to:
  /// **'{completed} / {total} · {title}'**
  String cacheNotificationProgress(int completed, int total, String title);

  /// No description provided for @cacheNotificationCancelled.
  ///
  /// In en, this message translates to:
  /// **'Caching cancelled'**
  String get cacheNotificationCancelled;

  /// No description provided for @cacheNotificationDone.
  ///
  /// In en, this message translates to:
  /// **'Playlist cached'**
  String get cacheNotificationDone;

  /// No description provided for @cacheNotificationErrors.
  ///
  /// In en, this message translates to:
  /// **'Caching finished with errors'**
  String get cacheNotificationErrors;

  /// No description provided for @cacheNotificationBody.
  ///
  /// In en, this message translates to:
  /// **'{downloaded} downloaded, {cached} already cached'**
  String cacheNotificationBody(int downloaded, int cached);

  /// No description provided for @cacheNotificationBodyWithErrors.
  ///
  /// In en, this message translates to:
  /// **'{downloaded} downloaded, {cached} already cached, {failed} failed'**
  String cacheNotificationBodyWithErrors(
    int downloaded,
    int cached,
    int failed,
  );

  /// No description provided for @trackMenu.
  ///
  /// In en, this message translates to:
  /// **'Track menu'**
  String get trackMenu;

  /// No description provided for @secondsShort.
  ///
  /// In en, this message translates to:
  /// **'s'**
  String get secondsShort;

  /// No description provided for @millisecondsShort.
  ///
  /// In en, this message translates to:
  /// **'ms'**
  String get millisecondsShort;

  /// No description provided for @appearancePlayerLayout.
  ///
  /// In en, this message translates to:
  /// **'Player layout'**
  String get appearancePlayerLayout;

  /// No description provided for @appearancePlayerLayoutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Screen opened from the mini player'**
  String get appearancePlayerLayoutSubtitle;

  /// No description provided for @playerLayoutShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get playerLayoutShow;

  /// No description provided for @playerLayoutScrollUp.
  ///
  /// In en, this message translates to:
  /// **'Scroll up'**
  String get playerLayoutScrollUp;

  /// No description provided for @playerLayoutScrollDown.
  ///
  /// In en, this message translates to:
  /// **'Scroll down'**
  String get playerLayoutScrollDown;

  /// No description provided for @playerLayoutSaved.
  ///
  /// In en, this message translates to:
  /// **'Layout applied'**
  String get playerLayoutSaved;

  /// No description provided for @playerLayoutSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the layout'**
  String get playerLayoutSaveFailed;

  /// No description provided for @playerLayoutLyricsPanel.
  ///
  /// In en, this message translates to:
  /// **'Lyrics panel'**
  String get playerLayoutLyricsPanel;

  /// No description provided for @playerLayoutMiniArtwork.
  ///
  /// In en, this message translates to:
  /// **'Mini artwork'**
  String get playerLayoutMiniArtwork;

  /// No description provided for @playerLayoutTrackSemantics.
  ///
  /// In en, this message translates to:
  /// **'Seek'**
  String get playerLayoutTrackSemantics;

  /// No description provided for @playerLayoutMoreLabel.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get playerLayoutMoreLabel;

  /// No description provided for @playerLayoutUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get playerLayoutUndo;

  /// No description provided for @playerLayoutRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get playerLayoutRedo;

  /// No description provided for @layoutElapsedValue.
  ///
  /// In en, this message translates to:
  /// **'Elapsed {time}'**
  String layoutElapsedValue(String time);

  /// No description provided for @layoutRemainingValue.
  ///
  /// In en, this message translates to:
  /// **'Left {time}'**
  String layoutRemainingValue(String time);

  /// No description provided for @layoutDurationValue.
  ///
  /// In en, this message translates to:
  /// **'Duration {time}'**
  String layoutDurationValue(String time);

  /// No description provided for @layoutRepeatOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get layoutRepeatOff;

  /// No description provided for @layoutRepeatAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get layoutRepeatAll;

  /// No description provided for @layoutRepeatOne.
  ///
  /// In en, this message translates to:
  /// **'One'**
  String get layoutRepeatOne;

  /// No description provided for @layoutAlignLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get layoutAlignLeft;

  /// No description provided for @layoutAlignCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get layoutAlignCenter;

  /// No description provided for @layoutAlignRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get layoutAlignRight;

  /// No description provided for @layoutAlignTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get layoutAlignTop;

  /// No description provided for @layoutAlignMiddle.
  ///
  /// In en, this message translates to:
  /// **'Middle'**
  String get layoutAlignMiddle;

  /// No description provided for @layoutAlignBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get layoutAlignBottom;

  /// No description provided for @layoutOverflowScroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get layoutOverflowScroll;

  /// No description provided for @layoutOverflowEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Ellipsis'**
  String get layoutOverflowEllipsis;

  /// No description provided for @layoutElementArtwork.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get layoutElementArtwork;

  /// No description provided for @layoutElementTitle.
  ///
  /// In en, this message translates to:
  /// **'Track title'**
  String get layoutElementTitle;

  /// No description provided for @layoutElementArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get layoutElementArtist;

  /// No description provided for @layoutElementPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous track'**
  String get layoutElementPrevious;

  /// No description provided for @layoutElementPlayPause.
  ///
  /// In en, this message translates to:
  /// **'Play / pause'**
  String get layoutElementPlayPause;

  /// No description provided for @layoutElementNext.
  ///
  /// In en, this message translates to:
  /// **'Next track'**
  String get layoutElementNext;

  /// No description provided for @layoutElementRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get layoutElementRepeat;

  /// No description provided for @layoutElementLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get layoutElementLyrics;

  /// No description provided for @layoutElementQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get layoutElementQueue;

  /// No description provided for @layoutElementMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get layoutElementMore;

  /// No description provided for @layoutElementTrack.
  ///
  /// In en, this message translates to:
  /// **'Progress track'**
  String get layoutElementTrack;

  /// No description provided for @layoutElementMarker.
  ///
  /// In en, this message translates to:
  /// **'Position marker'**
  String get layoutElementMarker;

  /// No description provided for @layoutElementElapsed.
  ///
  /// In en, this message translates to:
  /// **'Elapsed time'**
  String get layoutElementElapsed;

  /// No description provided for @layoutElementRemaining.
  ///
  /// In en, this message translates to:
  /// **'Duration / remaining'**
  String get layoutElementRemaining;

  /// No description provided for @layoutArtworkSquare.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get layoutArtworkSquare;

  /// No description provided for @layoutArtworkFrame.
  ///
  /// In en, this message translates to:
  /// **'In frame'**
  String get layoutArtworkFrame;

  /// No description provided for @layoutArtworkCard.
  ///
  /// In en, this message translates to:
  /// **'Rounded card'**
  String get layoutArtworkCard;

  /// No description provided for @layoutArtworkCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get layoutArtworkCircle;

  /// No description provided for @layoutTitleLargeCenter.
  ///
  /// In en, this message translates to:
  /// **'Large centered'**
  String get layoutTitleLargeCenter;

  /// No description provided for @layoutTitleCompactLeft.
  ///
  /// In en, this message translates to:
  /// **'Compact left'**
  String get layoutTitleCompactLeft;

  /// No description provided for @layoutTitleTwoLines.
  ///
  /// In en, this message translates to:
  /// **'Two lines'**
  String get layoutTitleTwoLines;

  /// No description provided for @layoutArtistCenter.
  ///
  /// In en, this message translates to:
  /// **'Centered'**
  String get layoutArtistCenter;

  /// No description provided for @layoutArtistCompactLeft.
  ///
  /// In en, this message translates to:
  /// **'Compact left'**
  String get layoutArtistCompactLeft;

  /// No description provided for @layoutArtistSecondary.
  ///
  /// In en, this message translates to:
  /// **'Secondary line'**
  String get layoutArtistSecondary;

  /// No description provided for @layoutNavDarkCircle.
  ///
  /// In en, this message translates to:
  /// **'Dark circle'**
  String get layoutNavDarkCircle;

  /// No description provided for @layoutNavOutlineSquare.
  ///
  /// In en, this message translates to:
  /// **'Outlined square'**
  String get layoutNavOutlineSquare;

  /// No description provided for @layoutNavAccentSquare.
  ///
  /// In en, this message translates to:
  /// **'Accent square'**
  String get layoutNavAccentSquare;

  /// No description provided for @layoutNavFilledSquare.
  ///
  /// In en, this message translates to:
  /// **'Filled circle'**
  String get layoutNavFilledSquare;

  /// No description provided for @layoutNavArrowBare.
  ///
  /// In en, this message translates to:
  /// **'Bare arrow'**
  String get layoutNavArrowBare;

  /// No description provided for @layoutPlayCapsule.
  ///
  /// In en, this message translates to:
  /// **'Horizontal capsule'**
  String get layoutPlayCapsule;

  /// No description provided for @layoutPlayCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get layoutPlayCircle;

  /// No description provided for @layoutPlayTallCapsule.
  ///
  /// In en, this message translates to:
  /// **'Tall capsule'**
  String get layoutPlayTallCapsule;

  /// No description provided for @layoutPlayBare.
  ///
  /// In en, this message translates to:
  /// **'Without backing'**
  String get layoutPlayBare;

  /// No description provided for @layoutPlayAccentSquare.
  ///
  /// In en, this message translates to:
  /// **'Accent square'**
  String get layoutPlayAccentSquare;

  /// No description provided for @layoutControlIconOnly.
  ///
  /// In en, this message translates to:
  /// **'Icon only'**
  String get layoutControlIconOnly;

  /// No description provided for @layoutRepeatCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get layoutRepeatCircle;

  /// No description provided for @layoutRepeatOutlineSquare.
  ///
  /// In en, this message translates to:
  /// **'Outlined square'**
  String get layoutRepeatOutlineSquare;

  /// No description provided for @layoutRepeatPill.
  ///
  /// In en, this message translates to:
  /// **'Mode capsule'**
  String get layoutRepeatPill;

  /// No description provided for @layoutLyricsQuotesCircle.
  ///
  /// In en, this message translates to:
  /// **'Quotes circle'**
  String get layoutLyricsQuotesCircle;

  /// No description provided for @layoutLyricsOutline.
  ///
  /// In en, this message translates to:
  /// **'Outlined icon'**
  String get layoutLyricsOutline;

  /// No description provided for @layoutLyricsPill.
  ///
  /// In en, this message translates to:
  /// **'Lyrics capsule'**
  String get layoutLyricsPill;

  /// No description provided for @layoutQueueWidePill.
  ///
  /// In en, this message translates to:
  /// **'Wide capsule'**
  String get layoutQueueWidePill;

  /// No description provided for @layoutQueueCompactCircle.
  ///
  /// In en, this message translates to:
  /// **'Compact circle'**
  String get layoutQueueCompactCircle;

  /// No description provided for @layoutQueuePill.
  ///
  /// In en, this message translates to:
  /// **'Queue capsule'**
  String get layoutQueuePill;

  /// No description provided for @layoutMoreCircleDots.
  ///
  /// In en, this message translates to:
  /// **'Dots circle'**
  String get layoutMoreCircleDots;

  /// No description provided for @layoutMoreOutlineSquare.
  ///
  /// In en, this message translates to:
  /// **'Outlined square'**
  String get layoutMoreOutlineSquare;

  /// No description provided for @layoutMorePill.
  ///
  /// In en, this message translates to:
  /// **'More capsule'**
  String get layoutMorePill;

  /// No description provided for @layoutTrackSplitBar.
  ///
  /// In en, this message translates to:
  /// **'Split bar'**
  String get layoutTrackSplitBar;

  /// No description provided for @layoutTrackThinLine.
  ///
  /// In en, this message translates to:
  /// **'Thin line'**
  String get layoutTrackThinLine;

  /// No description provided for @layoutTrackFilledCapsule.
  ///
  /// In en, this message translates to:
  /// **'Filled capsule'**
  String get layoutTrackFilledCapsule;

  /// No description provided for @layoutTrackSegments.
  ///
  /// In en, this message translates to:
  /// **'Segments'**
  String get layoutTrackSegments;

  /// No description provided for @layoutTrackWave.
  ///
  /// In en, this message translates to:
  /// **'Wave'**
  String get layoutTrackWave;

  /// No description provided for @layoutTrackTicks.
  ///
  /// In en, this message translates to:
  /// **'Ticks'**
  String get layoutTrackTicks;

  /// No description provided for @layoutMarkerBar.
  ///
  /// In en, this message translates to:
  /// **'Vertical bar'**
  String get layoutMarkerBar;

  /// No description provided for @layoutMarkerDot.
  ///
  /// In en, this message translates to:
  /// **'Dot'**
  String get layoutMarkerDot;

  /// No description provided for @layoutMarkerRing.
  ///
  /// In en, this message translates to:
  /// **'Ring'**
  String get layoutMarkerRing;

  /// No description provided for @layoutMarkerCapsule.
  ///
  /// In en, this message translates to:
  /// **'Short capsule'**
  String get layoutMarkerCapsule;

  /// No description provided for @layoutMarkerTouchOnly.
  ///
  /// In en, this message translates to:
  /// **'On touch only'**
  String get layoutMarkerTouchOnly;

  /// No description provided for @layoutTimeCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get layoutTimeCompact;

  /// No description provided for @layoutTimeLabeled.
  ///
  /// In en, this message translates to:
  /// **'With label'**
  String get layoutTimeLabeled;

  /// No description provided for @layoutTimeDuration.
  ///
  /// In en, this message translates to:
  /// **'Full duration'**
  String get layoutTimeDuration;

  /// No description provided for @layoutTimeRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get layoutTimeRemaining;

  /// No description provided for @layoutTimePill.
  ///
  /// In en, this message translates to:
  /// **'Time in capsule'**
  String get layoutTimePill;

  /// No description provided for @layoutTitleBadge.
  ///
  /// In en, this message translates to:
  /// **'Title on backing'**
  String get layoutTitleBadge;

  /// No description provided for @layoutLyricsPanelCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact lyrics'**
  String get layoutLyricsPanelCompact;

  /// No description provided for @layoutTrackAmplitude.
  ///
  /// In en, this message translates to:
  /// **'Audio waveform'**
  String get layoutTrackAmplitude;

  /// No description provided for @playerEditorBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get playerEditorBack;

  /// No description provided for @playerEditorCancelAll.
  ///
  /// In en, this message translates to:
  /// **'Discard all changes'**
  String get playerEditorCancelAll;

  /// No description provided for @playerEditorAllUndone.
  ///
  /// In en, this message translates to:
  /// **'All changes discarded'**
  String get playerEditorAllUndone;

  /// No description provided for @playerEditorZones.
  ///
  /// In en, this message translates to:
  /// **'Zones'**
  String get playerEditorZones;

  /// No description provided for @playerEditorThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get playerEditorThemes;

  /// No description provided for @playerEditorDefaultLayout.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get playerEditorDefaultLayout;

  /// No description provided for @playerEditorMyLayout.
  ///
  /// In en, this message translates to:
  /// **'My layout'**
  String get playerEditorMyLayout;

  /// No description provided for @playerEditorApplyLayout.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get playerEditorApplyLayout;

  /// No description provided for @playerEditorNoSavedLayouts.
  ///
  /// In en, this message translates to:
  /// **'Press Done to save this layout'**
  String get playerEditorNoSavedLayouts;

  /// No description provided for @playerEditorZoneArtwork.
  ///
  /// In en, this message translates to:
  /// **'Artwork'**
  String get playerEditorZoneArtwork;

  /// No description provided for @playerEditorZoneData.
  ///
  /// In en, this message translates to:
  /// **'Track info'**
  String get playerEditorZoneData;

  /// No description provided for @playerEditorZoneControls.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get playerEditorZoneControls;

  /// No description provided for @playerEditorZoneSlider.
  ///
  /// In en, this message translates to:
  /// **'Slider'**
  String get playerEditorZoneSlider;

  /// No description provided for @playerEditorZoneBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom buttons'**
  String get playerEditorZoneBottom;

  /// No description provided for @playerEditorPresetIconOnly.
  ///
  /// In en, this message translates to:
  /// **'No background'**
  String get playerEditorPresetIconOnly;

  /// No description provided for @playerEditorPrevPreset.
  ///
  /// In en, this message translates to:
  /// **'Previous style'**
  String get playerEditorPrevPreset;

  /// No description provided for @playerEditorNextPreset.
  ///
  /// In en, this message translates to:
  /// **'Next style'**
  String get playerEditorNextPreset;

  /// No description provided for @playerEditorMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get playerEditorMoveUp;

  /// No description provided for @playerEditorMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get playerEditorMoveDown;

  /// No description provided for @playerEditorGestureHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a zone to select, tap again to edit, hold to move'**
  String get playerEditorGestureHint;

  /// No description provided for @playerEditorZonesHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a zone to add it to the scene'**
  String get playerEditorZonesHint;

  /// No description provided for @playerEditorAllZonesAdded.
  ///
  /// In en, this message translates to:
  /// **'All zones are already on the scene'**
  String get playerEditorAllZonesAdded;

  /// No description provided for @playerEditorDeleteZone.
  ///
  /// In en, this message translates to:
  /// **'Delete zone'**
  String get playerEditorDeleteZone;

  /// No description provided for @playerEditorDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get playerEditorDiscardTitle;

  /// No description provided for @playerEditorDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'The draft layout will be lost. The saved layout stays as it is.'**
  String get playerEditorDiscardBody;

  /// No description provided for @playerEditorKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get playerEditorKeepEditing;

  /// No description provided for @playerEditorLayoutName.
  ///
  /// In en, this message translates to:
  /// **'Layout name'**
  String get playerEditorLayoutName;

  /// No description provided for @playerEditorSampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Midnight in the City (Extended Mix)'**
  String get playerEditorSampleTitle;

  /// No description provided for @playerEditorSampleArtist.
  ///
  /// In en, this message translates to:
  /// **'The Paper Lights'**
  String get playerEditorSampleArtist;

  /// No description provided for @playerEditorZoneLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get playerEditorZoneLyrics;

  /// No description provided for @playerEditorResize.
  ///
  /// In en, this message translates to:
  /// **'Resize'**
  String get playerEditorResize;

  /// No description provided for @playerEditorRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get playerEditorRemove;

  /// No description provided for @playerEditorResetSize.
  ///
  /// In en, this message translates to:
  /// **'Reset size'**
  String get playerEditorResetSize;

  /// No description provided for @playerEditorFocusHint.
  ///
  /// In en, this message translates to:
  /// **'Move button to empty space to relocate it.'**
  String get playerEditorFocusHint;

  /// No description provided for @playerEditorGridSnap.
  ///
  /// In en, this message translates to:
  /// **'Snap to grid'**
  String get playerEditorGridSnap;

  /// No description provided for @playerEditorNavButtons.
  ///
  /// In en, this message translates to:
  /// **'Previous / next'**
  String get playerEditorNavButtons;

  /// No description provided for @playerEditorTimeStyle.
  ///
  /// In en, this message translates to:
  /// **'Time style'**
  String get playerEditorTimeStyle;

  /// No description provided for @playerEditorTimeMode.
  ///
  /// In en, this message translates to:
  /// **'Time display'**
  String get playerEditorTimeMode;

  /// No description provided for @playerEditorAlign.
  ///
  /// In en, this message translates to:
  /// **'Alignment'**
  String get playerEditorAlign;

  /// No description provided for @playerEditorOverflow.
  ///
  /// In en, this message translates to:
  /// **'Long title'**
  String get playerEditorOverflow;

  /// No description provided for @playerEditorAutoHeight.
  ///
  /// In en, this message translates to:
  /// **'Auto height'**
  String get playerEditorAutoHeight;

  /// No description provided for @playerEditorFixedHeight.
  ///
  /// In en, this message translates to:
  /// **'Fixed height'**
  String get playerEditorFixedHeight;

  /// No description provided for @playerEditorGrowWide.
  ///
  /// In en, this message translates to:
  /// **'Wider'**
  String get playerEditorGrowWide;

  /// No description provided for @playerEditorGrowNarrow.
  ///
  /// In en, this message translates to:
  /// **'Narrower'**
  String get playerEditorGrowNarrow;

  /// No description provided for @playerEditorGrowTall.
  ///
  /// In en, this message translates to:
  /// **'Taller'**
  String get playerEditorGrowTall;

  /// No description provided for @playerEditorGrowShort.
  ///
  /// In en, this message translates to:
  /// **'Shorter'**
  String get playerEditorGrowShort;

  /// No description provided for @playerEditorScenePlayer.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get playerEditorScenePlayer;

  /// No description provided for @playerEditorSceneLyrics.
  ///
  /// In en, this message translates to:
  /// **'With lyrics'**
  String get playerEditorSceneLyrics;

  /// No description provided for @playerEditorSaveAsNew.
  ///
  /// In en, this message translates to:
  /// **'Save as new'**
  String get playerEditorSaveAsNew;

  /// No description provided for @playerEditorPresetPills.
  ///
  /// In en, this message translates to:
  /// **'Capsules'**
  String get playerEditorPresetPills;

  /// No description provided for @playerEditorPresetOutline.
  ///
  /// In en, this message translates to:
  /// **'Outlined'**
  String get playerEditorPresetOutline;

  /// No description provided for @playerEditorPresetCircles.
  ///
  /// In en, this message translates to:
  /// **'Circles'**
  String get playerEditorPresetCircles;

  /// No description provided for @playerEditorAddNewButtons.
  ///
  /// In en, this message translates to:
  /// **'Add new buttons'**
  String get playerEditorAddNewButtons;

  /// No description provided for @playerEditorAddElements.
  ///
  /// In en, this message translates to:
  /// **'Add elements'**
  String get playerEditorAddElements;

  /// No description provided for @playerEditorAllButtonsAdded.
  ///
  /// In en, this message translates to:
  /// **'All buttons are already on the layout'**
  String get playerEditorAllButtonsAdded;

  /// No description provided for @playerEditorClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all zones'**
  String get playerEditorClearAll;

  /// No description provided for @playerEditorEmptyCanvas.
  ///
  /// In en, this message translates to:
  /// **'No zones on the layout'**
  String get playerEditorEmptyCanvas;

  /// No description provided for @playerEditorAddZoneAction.
  ///
  /// In en, this message translates to:
  /// **'Add zones'**
  String get playerEditorAddZoneAction;

  /// No description provided for @playerEditorMissingPlayPause.
  ///
  /// In en, this message translates to:
  /// **'Add the Play / pause button before saving'**
  String get playerEditorMissingPlayPause;

  /// No description provided for @playerEditorMissingLyricsPanel.
  ///
  /// In en, this message translates to:
  /// **'Add the Lyrics zone before saving'**
  String get playerEditorMissingLyricsPanel;

  /// No description provided for @layoutElementShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get layoutElementShuffle;

  /// No description provided for @layoutElementSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get layoutElementSleepTimer;

  /// No description provided for @layoutElementDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get layoutElementDetails;

  /// No description provided for @layoutElementAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get layoutElementAddToPlaylist;

  /// No description provided for @layoutElementEditLyrics.
  ///
  /// In en, this message translates to:
  /// **'Edit lyrics'**
  String get layoutElementEditLyrics;

  /// No description provided for @layoutElementDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get layoutElementDownload;

  /// No description provided for @layoutActionCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get layoutActionCircle;

  /// No description provided for @layoutActionOutlineSquare.
  ///
  /// In en, this message translates to:
  /// **'Outlined square'**
  String get layoutActionOutlineSquare;

  /// No description provided for @layoutActionPill.
  ///
  /// In en, this message translates to:
  /// **'Capsule'**
  String get layoutActionPill;

  /// No description provided for @playerLayoutDamagedNotice.
  ///
  /// In en, this message translates to:
  /// **'The saved layout is damaged. Initial is open; other layouts are still available.'**
  String get playerLayoutDamagedNotice;

  /// No description provided for @playerLayoutDamagedNamed.
  ///
  /// In en, this message translates to:
  /// **'Layout \"{name}\" is damaged. Initial is open; other layouts are still available.'**
  String playerLayoutDamagedNamed(String name);

  /// No description provided for @playerLayoutMissingActiveNotice.
  ///
  /// In en, this message translates to:
  /// **'The selected layout was not found. Initial is open.'**
  String get playerLayoutMissingActiveNotice;

  /// No description provided for @playerLayoutUnsupportedVersion.
  ///
  /// In en, this message translates to:
  /// **'The saved layout uses a newer format version. Showing the default layout.'**
  String get playerLayoutUnsupportedVersion;

  /// No description provided for @playerLayoutReadFailedNotice.
  ///
  /// In en, this message translates to:
  /// **'Could not read saved layouts. Initial is open.'**
  String get playerLayoutReadFailedNotice;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
