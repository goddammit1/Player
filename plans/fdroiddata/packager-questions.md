# F-Droid packaging questions

Title: Player (io.github.goddammit1.player): .NET/Mono, Flutter toolchain and signing questions

Player is a GPL-3.0 Android music player. Soulseek is integrated into search and playback. Player can start playing a peer's track while its transfer is still in progress. This feature uses a Kotlin/JNI bridge and a vendored fork of Soulseek.NET.

We have rebuilt the bridge AAR from source in an isolated Linux environment with a locked NuGet restore for all three ABIs. Builds in different directories produced the same AAR SHA-256 `2f4119c5…9ad2`. A full unsigned Linux APK from the store configuration weighs 158,800,757 bytes, includes all three ABIs, and contains the corresponding assembly stores. The store configuration removes the installer permission and update FileProvider.

- [Source](https://github.com/goddammit1/Player)
- [Draft fdroiddata recipe](https://github.com/goddammit1/Player/blob/c7eb30c/plans/fdroiddata/metadata/io.github.goddammit1.player.yml)
- [Build notes and evidence](https://github.com/goddammit1/Player/blob/c7eb30c/plans/evidence/fdroid-linux-apk.txt)
- [Toolchain and package provenance](https://github.com/goddammit1/Player/blob/c7eb30c/soulseek-wrapper/PROVENANCE.md)

1. Can the buildserver provision the pinned .NET SDK and Microsoft.Android workload and Mono runtime packs listed in the provenance file? What sources, license records, or source-build steps would you require for the Java and native runtime components? Note that .NET 9 left support in November 2026. We keep 9.0.312 and Mono 9.0.23 as the verified baseline and plan a .NET 10 LTS run; is an EOL runtime acceptable for the first build, or should we migrate before submission?
2. The bridge performs a single locked restore against ten hash-pinned NuGet packages in a local feed. Would you accept that feed in the source checkout, or prefer a separately provisioned feed? The draft removes the upstream Windows AAR before scanning and builds the Linux AAR during the build phase. We can adapt the scanner inputs to the agreed dependency sources.
3. What is the preferred provisioning path for Flutter 3.41.6, Android platforms 34/35/36, build-tools 35.0.0 and 36.0.0, NDK 28.2.13676358 and CMake 3.22.1? The AAR build uses platform 35 and build-tools 35.0.0. The full APK build also needs 34/36 for Gradle and the Flutter plugins. For the Flutter and Gradle dependencies, which build phase or cache should the recipe use?
4. Would you start with F-Droid signing for this app? Same-path Linux APK builds match, but moving the source directory changes the Dart AOT image and six GNU build IDs. If developer signing is viable, which buildserver paths should we reproduce, and would you prefer a path-normalization patch before attempting verification? Developer signing would let existing GitHub users update in place.
5. Are there catalog constraints on a universal APK of this size? How should we declare the optional and required external network integrations, including Soulseek, once the final store source list is fixed? Should that include the NonFreeNet anti-feature because Soulseek is a proprietary network?
