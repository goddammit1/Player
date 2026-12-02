/// Compile-time build-channel flags.
///
/// Store builds (F-Droid, RuStore) get updates from the store. They are built
/// with `STORE_BUILD=true`; the matching Gradle property `player.store=true`
/// removes the installer permission and the update FileProvider from the
/// merged manifest. Direct-release builds leave this false.
const bool isStoreBuild = bool.fromEnvironment('STORE_BUILD');
