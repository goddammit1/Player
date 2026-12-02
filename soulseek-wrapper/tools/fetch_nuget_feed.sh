#!/usr/bin/env bash
#
# Populate and verify the vendored NuGet feed used by build_aar.sh.
# The feed is committed, so this is only needed when rotating a package.
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
FEED_DIR="$SCRIPT_DIR/../nuget-offline"
BASE_URL="https://api.nuget.org/v3-flatcontainer"

mkdir -p "$FEED_DIR"

# id|version|sha256
packages=(
  "microsoft.net.illink.tasks|9.0.14|0b9883c1d687127e71047e1558ab6ab213e8b1c1535435dd8e06efbdb34d97fd"
  "system.text.json|9.0.0|68ce43878a242e70eff78d339a8140cd19aa66b7bcdee401b46388989a6822a9"
  "microsoft.csharp|4.7.0|127927bf646c145ebc9443ddadfe4cf81a55d641e82d3551029294c2e93fa63d"
  "system.memory|4.6.0|3a10042b350ce9e11a1fdf4370668ccf6a452c6feafcde0a556aaa881614385a"
  "netstandard.library|2.0.3|3eb87644f79bcffb3c0331dbdac3c7837265f2cdf58a7bfd93e431776f77c9ba"
  "microsoft.netcore.platforms|1.1.0|15e338d24b5c39b4099389cc612841eb51ff13c07bb4829f97d39b27420e7023"
  "system.buffers|4.6.0|736425805075e8895f066b3960bb1308543f41e2a84baa61d5af6675192afc97"
  "system.numerics.vectors|4.6.0|7ca4b7b964361e647af6f3610c7a8f2d834eb77aa98e25903976431ef444d475"
  "system.runtime.compilerservices.unsafe|6.1.0|372aaaa51707ba6cd2c69b2044382e0f9486c1d50d1c16e8d0e39dccb4c8cc25"
  "microsoft.netcore.app.ref|9.0.23|3c0154c2b9f39e94d4735474b48e574485db325fa9160d052ba163a782763e57"
)

for item in "${packages[@]}"; do
  IFS='|' read -r id version expected <<< "$item"
  file="$FEED_DIR/$id.$version.nupkg"
  if [[ ! -f "$file" ]]; then
    echo "download $id $version"
    curl -fsSL "$BASE_URL/$id/$version/$id.$version.nupkg" -o "$file"
  fi
  actual="$(sha256sum "$file" | cut -d' ' -f1)"
  if [[ "$actual" != "$expected" ]]; then
    echo "hash mismatch for $file: expected $expected, got $actual" >&2
    exit 1
  fi
  echo "ok $id $version"
done

echo "feed ready: $FEED_DIR"
