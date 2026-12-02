#!/usr/bin/env bash
#
# Build soulseek-wrapper.aar on Linux.
#
# This is the POSIX counterpart of build_aar.ps1.  It uses the Linux .NET
# Android workload (Microsoft.Android.Sdk.Linux) and assembles the AAR from
# the per-ABI APKs produced by `dotnet build`, exactly like the Windows script.
# The archive packaging is deterministic (sorted entries, fixed timestamps) and
# does not require `jar`, `zip` or `unzip`.
#
# Usage:
#   ./build_aar.sh
#   ./build_aar.sh --configuration Release --abis arm64-v8a,armeabi-v7a,x64
#   ./build_aar.sh --no-copy
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$SCRIPT_DIR/SoulseekWrapper.csproj"
OUTPUT_AAR="$SCRIPT_DIR/../android/app/libs/soulseek-wrapper.aar"
HELPER="$SCRIPT_DIR/tools/android_archive.py"

CONFIGURATION="Release"
ABIS=("arm64-v8a" "armeabi-v7a" "x64")
COPY_TO_LIBS=1

ANDROID_PACK_VERSION="${ANDROID_PACK_VERSION:-35.0.105}"
MONO_PACK_VERSION="${MONO_PACK_VERSION:-9.0.23}"
API_LEVEL="${API_LEVEL:-35}"
BUILD_TOOLS_VERSION="${BUILD_TOOLS_VERSION:-35.0.0}"

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

while (($#)); do
  case "$1" in
    -c|--configuration)
      CONFIGURATION="${2:?missing value for $1}"; shift 2 ;;
    --abis)
      IFS=',' read -r -a ABIS <<< "${2:?missing value for $1}"; shift 2 ;;
    --no-copy)
      COPY_TO_LIBS=0; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2 ;;
  esac
done

if [[ "$CONFIGURATION" != "Release" && "$CONFIGURATION" != "Debug" ]]; then
  echo "configuration must be Release or Debug" >&2
  exit 2
fi
if ((${#ABIS[@]} == 0)); then
  echo "at least one ABI is required" >&2
  exit 2
fi

rid_for() {
  case "$1" in
    arm64-v8a)   echo "android-arm64" ;;
    armeabi-v7a) echo "android-arm" ;;
    x64)         echo "android-x64" ;;
    *) echo "unsupported ABI: $1" >&2; return 1 ;;
  esac
}

apk_abi_for() {
  case "$1" in
    arm64-v8a)   echo "arm64-v8a" ;;
    armeabi-v7a) echo "armeabi-v7a" ;;
    x64)         echo "x86_64" ;;
    *) echo "unsupported ABI: $1" >&2; return 1 ;;
  esac
}

for abi in "${ABIS[@]}"; do
  rid_for "$abi" >/dev/null
  apk_abi_for "$abi" >/dev/null
done

if [[ -z "${DOTNET_ROOT:-}" ]]; then
  DOTNET_BIN="$(command -v dotnet || true)"
  if [[ -z "$DOTNET_BIN" ]]; then
    echo "dotnet was not found on PATH; install the .NET 9 SDK or set DOTNET_ROOT" >&2
    exit 1
  fi
  DOTNET_ROOT="$(dirname "$(readlink -f "$DOTNET_BIN")")"
fi
export DOTNET_ROOT
export PATH="$DOTNET_ROOT:$PATH"

if [[ -z "${JAVA_HOME:-}" ]]; then
  if command -v java >/dev/null 2>&1; then
    JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")"
  else
    echo "java was not found; install OpenJDK 17 or set JAVA_HOME" >&2
    exit 1
  fi
fi
export PATH="$JAVA_HOME/bin:$PATH"

ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/android-sdk}}"
export ANDROID_HOME
export ANDROID_SDK_ROOT="$ANDROID_HOME"

export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1

require_dir() {
  [[ -d "$1" ]] || { echo "missing directory: $1" >&2; exit 1; }
}
require_file() {
  [[ -f "$1" ]] || { echo "missing file: $1" >&2; exit 1; }
}

require_dir "$SCRIPT_DIR"
require_file "$PROJECT"
require_file "$HELPER"
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 was not found; it is required for deterministic archive packaging" >&2
  exit 1
fi
require_dir "$ANDROID_HOME/platforms/android-$API_LEVEL"
require_dir "$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION"

if ! dotnet workload list 2>/dev/null | awk 'NR > 2 && $1 == "android" { found = 1 } END { exit !found }'; then
  echo "the .NET Android workload is not installed." >&2
  echo "  dotnet workload install android" >&2
  exit 1
fi

SDK_PACK="$DOTNET_ROOT/packs/Microsoft.Android.Sdk.Linux/$ANDROID_PACK_VERSION"
REF_PACK="$DOTNET_ROOT/packs/Microsoft.Android.Ref.35/$ANDROID_PACK_VERSION"
MONO_PACK="$DOTNET_ROOT/packs/Microsoft.NETCore.App.Runtime.Mono.android-arm64/$MONO_PACK_VERSION"

require_dir "$SDK_PACK"
require_dir "$REF_PACK"
require_dir "$MONO_PACK"

MONO_JAR="$REF_PACK/ref/net9.0/mono.android.jar"
JAVA_RUNTIME_JAR="$SDK_PACK/tools/java_runtime_net6.jar"
JAVA_INTEROP_JAR="$SDK_PACK/tools/java-interop.jar"
CRYPTO_JAR="$MONO_PACK/runtimes/android-arm64/native/libSystem.Security.Cryptography.Native.Android.jar"

require_file "$MONO_JAR"
require_file "$JAVA_RUNTIME_JAR"
require_file "$JAVA_INTEROP_JAR"
require_file "$CRYPTO_JAR"

echo "========================================"
echo " soulseek-wrapper AAR build (Linux)"
echo "========================================"
echo "Project:       $PROJECT"
echo "Configuration: $CONFIGURATION"
echo "ABIs:          ${ABIS[*]}"
echo "Output:        $OUTPUT_AAR"
echo
dotnet --version
dotnet workload list | sed -n '1,5p'
echo "Microsoft.Android.Sdk.Linux: $ANDROID_PACK_VERSION"
echo "Microsoft.NETCore.App.Runtime.Mono: $MONO_PACK_VERSION"
echo "Java: $(java -version 2>&1 | awk 'NR == 1 { line = $0 } END { print line }')"
echo "Android SDK: $ANDROID_HOME (platform $API_LEVEL, build-tools $BUILD_TOOLS_VERSION)"
echo

RESTORE_ARGS=()
if [[ -f "$SCRIPT_DIR/NuGet.offline.config" ]]; then
  RESTORE_ARGS+=(--configfile "$SCRIPT_DIR/NuGet.offline.config")
fi

OBJ_ROOT="$SCRIPT_DIR/obj/$CONFIGURATION/net9.0-android"
BIN_ROOT="$SCRIPT_DIR/bin/$CONFIGURATION/net9.0-android"
WORK_DIR="$SCRIPT_DIR/obj/$CONFIGURATION/aar-work"
STAGING_DIR="$WORK_DIR/staging"

rm -rf "$WORK_DIR"
mkdir -p "$STAGING_DIR" "$STAGING_DIR/jni" "$STAGING_DIR/assets"

# The project declares all three Android RIDs, so one locked restore produces a
# RID target for every ABI and leaves packages.lock.json byte-identical.
if [[ -f "$SCRIPT_DIR/packages.lock.json" ]]; then
  echo "[restore] verify packages.lock.json for all RIDs"
  dotnet restore "$PROJECT" "${RESTORE_ARGS[@]}" --locked-mode
else
  echo "[restore] packages.lock.json is missing" >&2
  exit 1
fi

for abi in "${ABIS[@]}"; do
  rid="$(rid_for "$abi")"
  apk_abi="$(apk_abi_for "$abi")"

  echo "[$abi] build"
  # Debug symbols and the SDK's generated resource-designer assembly are the only
  # nondeterministic artifacts in this AAR: the PDB id changes each compile and
  # GenerateResourceDesignerAssembly stamps a wall-clock PE timestamp/MVID. The
  # wrapper exposes no Android resources, so the designer assembly is not needed.
  # With these three switches two clean builds produce the same AAR byte-for-byte.
  dotnet build "$PROJECT" \
    -c "$CONFIGURATION" \
    --no-restore \
    -p:AndroidPackageFormat=aar \
    -p:RuntimeIdentifier="$rid" \
    -p:RuntimeIdentifiers="$rid" \
    -p:AndroidLinkMode=None \
    -p:PublishTrimmed=false \
    -p:RunAOTCompilation=false \
    -p:DebugType=none \
    -p:DebugSymbols=false \
    -p:AndroidUseDesignerAssembly=false

  android_dir="$OBJ_ROOT/$rid/android"
  classes_dir="$android_dir/bin/classes"
  binding_dir="$OBJ_ROOT/$rid/binding/bin/classes"
  manifest="$android_dir/AndroidManifest.xml"
  build_apk="$BIN_ROOT/$rid/soulseek.wrapper.apk"

  require_dir "$classes_dir"
  require_dir "$binding_dir"
  require_file "$manifest"
  require_file "$build_apk"

  if [[ "$abi" == "${ABIS[0]}" ]]; then
    PRIMARY_ANDROID_DIR="$android_dir"
    PRIMARY_CLASSES_DIR="$classes_dir"
    PRIMARY_BINDING_DIR="$binding_dir"
    PRIMARY_MANIFEST="$manifest"
  fi

  echo "[$abi] package jni/$apk_abi"
  mkdir -p "$STAGING_DIR/jni/$apk_abi"
  python3 "$HELPER" extract \
    --archive "$build_apk" \
    --prefix "lib/$apk_abi/" \
    --dest "$STAGING_DIR/jni/$apk_abi" \
    --suffix .so \
    --flatten

  for required in libmonosgen-2.0.so libmonodroid.so libxamarin-app.so; do
    require_file "$STAGING_DIR/jni/$apk_abi/$required"
  done
  if [[ "$CONFIGURATION" == "Release" ]]; then
    require_file "$STAGING_DIR/jni/$apk_abi/libassemblies.$apk_abi.blob.so"
  else
    require_dir "$OBJ_ROOT/$rid/android/assets/$apk_abi"
  fi
  echo "[$abi] $(find "$STAGING_DIR/jni/$apk_abi" -maxdepth 1 -name '*.so' | wc -l) .so file(s)"
done

if [[ -z "${PRIMARY_ANDROID_DIR:-}" ]]; then
  echo "no primary build directory was selected" >&2
  exit 1
fi

echo "[classes] merge ACW and binding classes"
mkdir -p "$WORK_DIR/classes"
cp -a "$PRIMARY_CLASSES_DIR/." "$WORK_DIR/classes/"
cp -a "$PRIMARY_BINDING_DIR/." "$WORK_DIR/classes/"
if [[ -d "$WORK_DIR/classes/soulseek/wrapper" ]]; then
  find "$WORK_DIR/classes/soulseek/wrapper" -maxdepth 1 -type f -name 'R*.class' -delete
fi
if [[ -z "$(find "$WORK_DIR/classes" -name 'ISoulseekEventSink.class' -print -quit)" ]]; then
  echo "ISoulseekEventSink.class is missing from the merged classes" >&2
  exit 1
fi

echo "[classes] merge .NET Android runtime JARs"
for runtime_jar in "$MONO_JAR" "$JAVA_RUNTIME_JAR" "$CRYPTO_JAR" "$JAVA_INTEROP_JAR"; do
  python3 "$HELPER" extract \
    --archive "$runtime_jar" \
    --dest "$WORK_DIR/classes" \
    --exclude-prefix META-INF/
done

echo "[classes] create classes.jar"
python3 "$HELPER" zip \
  --jar \
  --root "$WORK_DIR/classes" \
  --output "$STAGING_DIR/classes.jar"

echo "[assets] copy"
for abi in "${ABIS[@]}"; do
  rid="$(rid_for "$abi")"
  apk_abi="$(apk_abi_for "$abi")"
  assets_dir="$OBJ_ROOT/$rid/android/assets"
  require_dir "$assets_dir"
  if [[ "$CONFIGURATION" == "Release" ]]; then
    find "$assets_dir" -maxdepth 1 -type f -exec cp -p {} "$STAGING_DIR/assets/" \;
  else
    cp -a "$assets_dir/." "$STAGING_DIR/assets/"
    require_dir "$STAGING_DIR/assets/$apk_abi"
  fi
done
require_file "$STAGING_DIR/assets/machine.config"

cp -p "$PRIMARY_MANIFEST" "$STAGING_DIR/AndroidManifest.xml"

# The manifest generator writes the absolute project path into a comment.  It is
# informational only, but it makes otherwise identical AARs differ by build
# directory.  Replace the source root with a stable token before packaging.
python3 - "$STAGING_DIR/AndroidManifest.xml" "$SCRIPT_DIR" <<'PY'
import sys

path, root = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    text = handle.read()
for needle in (root, root.replace("/", "\\")):
    text = text.replace(needle, "soulseek-wrapper")
with open(path, "w", encoding="utf-8", newline="") as handle:
    handle.write(text)
PY

AAR_DIR="$SCRIPT_DIR/bin/$CONFIGURATION"
mkdir -p "$AAR_DIR"
AAR_PATH="$AAR_DIR/soulseek-wrapper.aar"
rm -f "$AAR_PATH"

echo "[aar] package"
python3 "$HELPER" zip \
  --root "$STAGING_DIR" \
  --output "$AAR_PATH"

CHECK_ARGS=()
for abi in "${ABIS[@]}"; do
  CHECK_ARGS+=(--abi "$(apk_abi_for "$abi")")
done
python3 "$HELPER" check-aar --aar "$AAR_PATH" "${CHECK_ARGS[@]}"

if ((COPY_TO_LIBS)); then
  mkdir -p "$(dirname "$OUTPUT_AAR")"
  if ! cp -f "$AAR_PATH" "$OUTPUT_AAR"; then
    echo "cannot replace $OUTPUT_AAR; close Gradle/Android Studio and retry" >&2
    exit 1
  fi
  echo "[copy] $OUTPUT_AAR"
fi

size=$(du -h "$AAR_PATH" | cut -f1)
echo
echo "BUILD COMPLETE"
echo "  AAR:   $AAR_PATH"
echo "  Size:  $size"
echo "  SHA256: $(sha256sum "$AAR_PATH" | cut -d' ' -f1)"
echo "  ABI:   ${ABIS[*]}"
echo
