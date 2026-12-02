# Soulseek AAR provenance

This document records where the binaries used by `build_aar.sh` come from and
which SHA-256 values identify them.  It covers the vendored NuGet feed, the
.NET SDK and Android workload packs, the JDK, and the Android SDK tools.  It
does not decide whether a packager accepts prebuilt toolchain components; that
decision belongs to the packager.

Verified against the Linux build documented in
[`plans/evidence/fdroid-linux-aar.txt`](../plans/evidence/fdroid-linux-aar.txt)
on 2 December 2026.  The resulting AAR is
`2f4119c5f2ced75e57d88804061a2bbb0f177282fd846e1c006ce0a9fb6a9ad2`.

## Vendored NuGet feed

`nuget-offline/` contains the only packages the AAR restore may use.
`NuGet.offline.config` clears all other sources and redirects the global
packages folder to `.nuget-packages/` (git-ignored).  `tools/fetch_nuget_feed.sh`
downloads exactly these versions from the NuGet flat container and verifies
their hashes:

`https://api.nuget.org/v3-flatcontainer/<id>/<version>/<id>.<version>.nupkg`

| Package | Version | SHA-256 | License |
|---|---|---|---|
| Microsoft.NET.ILLink.Tasks | 9.0.14 | `0b9883c1d687127e71047e1558ab6ab213e8b1c1535435dd8e06efbdb34d97fd` | MIT |
| System.Text.Json | 9.0.0 | `68ce43878a242e70eff78d339a8140cd19aa66b7bcdee401b46388989a6822a9` | MIT |
| Microsoft.CSharp | 4.7.0 | `127927bf646c145ebc9443ddadfe4cf81a55d641e82d3551029294c2e93fa63d` | MIT |
| System.Memory | 4.6.0 | `3a10042b350ce9e11a1fdf4370668ccf6a452c6feafcde0a556aaa881614385a` | MIT |
| NETStandard.Library | 2.0.3 | `3eb87644f79bcffb3c0331dbdac3c7837265f2cdf58a7bfd93e431776f77c9ba` | MIT |
| Microsoft.NETCore.Platforms | 1.1.0 | `15e338d24b5c39b4099389cc612841eb51ff13c07bb4829f97d39b27420e7023` | MIT |
| System.Buffers | 4.6.0 | `736425805075e8895f066b3960bb1308543f41e2a84baa61d5af6675192afc97` | MIT |
| System.Numerics.Vectors | 4.6.0 | `7ca4b7b964361e647af6f3610c7a8f2d834eb77aa98e25903976431ef444d475` | MIT |
| System.Runtime.CompilerServices.Unsafe | 6.1.0 | `372aaaa51707ba6cd2c69b2044382e0f9486c1d50d1c16e8d0e39dccb4c8cc25` | MIT |
| Microsoft.NETCore.App.Ref | 9.0.23 | `3c0154c2b9f39e94d4735474b48e574485db325fa9160d052ba163a782763e57` | MIT |

`Microsoft.NETCore.App.Ref` is also present in the offline feed even though
the Android workload supplies its own reference pack, because the locked
restore resolves it explicitly.

## .NET SDK and Android workload

`global.json` pins SDK `9.0.312` with `rollForward: latestPatch` and
`allowPrerelease: false`.

SDK archive:

```
https://builds.dotnet.microsoft.com/dotnet/Sdk/9.0.312/dotnet-sdk-9.0.312-linux-x64.tar.gz
SHA-256 946df4d8eb2209894346b88a2786b44836356c96c0ff976d6dc3a16604a44fb1
```

Workload installation:

```
dotnet workload install android
```

The workload resolved manifest set `9.0.300-manifests.7194f924`:

| Manifest | Version |
|---|---|
| microsoft.net.sdk.android | 35.0.105/9.0.100 |
| microsoft.net.workload.mono.toolchain.current | 9.0.23/9.0.100 |

Packs used by this AAR:

| Pack | Version | SHA-256 of the `.nupkg` in the pack directory |
|---|---|---|
| Microsoft.Android.Sdk.Linux | 35.0.105 | `953b313feab6c30349d7edfefff641f54e0e1fb978e6a7a8fd3d48dda9fe2f78` |
| Microsoft.Android.Ref.35 | 35.0.105 | `e5a1152e1cba434a793b6dc3f60254645006a5c95eecf928e39de96ecf594ecd` |
| Microsoft.Android.Runtime.35.android-arm64 | 35.0.105 | `a0fdd3e994ee9afc8b8ccd928bae450c222288b72de1d2916c0677d5d468f2a9` |
| Microsoft.Android.Runtime.35.android-arm | 35.0.105 | `9017189e3cce70852bb425aa55f3dcd3108f26a3d1c9e920cda0b2cb26d2f564` |
| Microsoft.Android.Runtime.35.android-x64 | 35.0.105 | `306124c65a387acc729b470991ab55cb578b154ed851a883bde78834cf3fd733` |
| Microsoft.NETCore.App.Runtime.Mono.android-arm64 | 9.0.23 | `1c2a65da2cffce28d159d5f26533d7305b6be27bdd084a1db6b0b9ee12ae2542` |
| Microsoft.NETCore.App.Runtime.Mono.android-arm | 9.0.23 | `20c6aff42d0aecfb4b151dc6e4ec2357aac8b574dbc26012d78237e3d285d2f2` |
| Microsoft.NETCore.App.Runtime.Mono.android-x64 | 9.0.23 | `62a5c0a537a5df40fc1052a3a382d6b4f86cb6d24546ad1284a31ea85521930d` |
| Microsoft.NET.Runtime.MonoAOTCompiler.Task | 9.0.23 | `ecdacd764638784343f036347b76327a7dfe54a7e31df5144d5bb7ea3498e55a` |
| Microsoft.NET.Runtime.MonoTargets.Sdk | 9.0.23 | `d863d34de2e44ff4ebe3a5d2e67bc7d3155e9a4f91ea92ea8544736b62a18804` |

Each pack directory also contains `LICENSE.TXT` and
`THIRD-PARTY-NOTICES.TXT`.  The .NET SDK and these packs are MIT-licensed.
The workload install also fetched earlier 8.0.34 Mono/AOT packs and a
`Microsoft.Android.Sdk.Linux 34.0.154` pack for manifest compatibility; the
AAR build does not use them.  `build_aar.sh` fails if
`Microsoft.Android.Sdk.Linux/35.0.105`,
`Microsoft.Android.Ref.35/35.0.105` or
`Microsoft.NETCore.App.Runtime.Mono.android-arm64/9.0.23` is absent.

The install history is kept by the SDK at
`dotnet/metadata/workloads/X64/9.0.300/history/`.  It records the manifest
versions before and after the install and the `workload install android`
command line.

## JDK

```
Eclipse Temurin 17.0.21.1+2
https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse
SHA-256 0b0ac5eab6db6abaec68c9913bcddb31321e5da411c45073d520d9c125e6f7b4
```

License: GPLv2 with Classpath Exception.  The archive was extracted under
`player-build/jdk/jdk-17.0.21.1+2`; the build uses it for Gradle-free AAR
packaging (the .NET Android build itself invokes `java`/`javac`).

## Android SDK

| Component | Version | Source |
|---|---|---|
| Command-line tools | 19.0 (build 13114758) | `https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip` |
| Command-line tools SHA-256 | | `7ec965280a073311c339e571cd5de778b9975026cfcbe79f2b1cdcb1e15317ee` |
| platforms;android-35 | revision 2 | `sdkmanager` from `https://dl.google.com/android/repository/repository2-3.xml` |
| build-tools;35.0.0 | 35.0.0 | same repository |
| platform-tools | 37.0.3 | same repository |

`build_aar.sh` requires `$ANDROID_HOME/platforms/android-35` and
`$ANDROID_HOME/build-tools/35.0.0`.  The Android SDK and command-line tools
are distributed under the Android Software Development Kit License.

## Reproducing the toolchain

A minimal Linux x86_64 provisioner can use:

```
curl -fL https://builds.dotnet.microsoft.com/dotnet/Sdk/9.0.312/dotnet-sdk-9.0.312-linux-x64.tar.gz \
  | tar -xz -C "$DOTNET_ROOT"
curl -fL https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse \
  -o temurin17.tar.gz
curl -fL https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip \
  -o commandlinetools.zip
dotnet workload install android
sdkmanager --install "platforms;android-35" "build-tools;35.0.0" "platform-tools"
```

Then run `build_aar.sh` with `DOTNET_ROOT`, `JAVA_HOME` and `ANDROID_HOME` set.
The build does not contact the network after those components and the vendored
NuGet feed are present; the verified run used `unshare -rn`.

## What is not covered here

- F-Droid's decision on accepting the prebuilt .NET SDK, workload packs, JDK
  and Android SDK.  This file records their origin and hashes so that decision
  can be made on facts.
- The Flutter/Dart side of the APK and the Android Gradle dependencies.  Those
  are covered by `pubspec.lock`, the Gradle files and the release guard
  scripts.
- The Windows AAR.  It is built with `Microsoft.Android.Sdk.Windows` and is a
  different binary; see the comparison in the Linux build evidence.
