# Offline NuGet feed for the Soulseek AAR

The Linux AAR build restores only these packages. They are vendored so the
build does not contact nuget.org. Every file is MIT-licensed and comes from
the official NuGet flat container; SHA-256 values are recorded in
[`../PROVENANCE.md`](../PROVENANCE.md).

The feed is consumed by `NuGet.offline.config`, which also redirects the
global packages folder to `../.nuget-packages` (git-ignored). To refresh the
feed, use `../tools/fetch_nuget_feed.sh`; it downloads the exact versions and
verifies their hashes.
