#!/bin/sh
# Downloads the pinned prebuilt Slang release for this host, verifies its
# SHA-256 against the digests recorded below, and unpacks it into
# vendor/slang-VERSION. Run from native/ (the Makefile does).
set -eu
version=$(cat SLANG_VERSION)
destination="vendor/slang-$version"
[ -f "$destination/include/slang.h" ] && exit 0

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64)   asset="slang-$version-macos-aarch64.tar.gz" ;;
  Darwin-x86_64)  asset="slang-$version-macos-x86_64.tar.gz" ;;
  Linux-x86_64)   asset="slang-$version-linux-x86_64.tar.gz" ;;
  Linux-aarch64)  asset="slang-$version-linux-aarch64.tar.gz" ;;
  MINGW*-x86_64|MSYS*-x86_64|CYGWIN*-x86_64)    asset="slang-$version-windows-x86_64.tar.gz" ;;
  MINGW*-aarch64|MSYS*-aarch64|CYGWIN*-aarch64) asset="slang-$version-windows-aarch64.tar.gz" ;;
  *) echo "slang.cr: no pinned Slang release for $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac

# Digests published with the v2026.21 GitHub release.
case "$asset" in
  slang-2026.21-macos-aarch64.tar.gz) expected=c3d3c959ba3e0c8fdb6c2a5cf6a471ed097ed19c41820af9fb21625779794fb2 ;;
  slang-2026.21-macos-x86_64.tar.gz)  expected=a6bc9ba38c5d3a092ae868595ba9c838663682b3e16de40d5786bd38964970ba ;;
  slang-2026.21-linux-x86_64.tar.gz)  expected=691f9341e5bec099eec97ee30a83bcbef541cee7fe3b4de68a821d42f9506c2f ;;
  slang-2026.21-linux-aarch64.tar.gz) expected=8d5974d27b3d8ce517091482ac154ccc9442b24abb9568e8de739c62f9a638aa ;;
  slang-2026.21-windows-x86_64.tar.gz)  expected=d2f4a1547f38d050aa87168bfd7379ad71aaa0a063c317ab6f727e9d8d901628 ;;
  slang-2026.21-windows-aarch64.tar.gz) expected=b286783ed92d4e6ab22fc17e37ce39d7cac060f4e356fa10f1e2d67486fbb9c4 ;;
  *) echo "slang.cr: no recorded digest for $asset" >&2; exit 1 ;;
esac

work=$(mktemp -d "${TMPDIR:-/tmp}/garnet-slang.XXXXXX")
trap 'rm -rf "$work"' EXIT
url="https://github.com/shader-slang/slang/releases/download/v$version/$asset"
echo "slang.cr: downloading $url" >&2
curl --fail --location --silent --show-error --output "$work/$asset" "$url"
if command -v sha256sum >/dev/null 2>&1; then
  actual=$(sha256sum "$work/$asset" | cut -d' ' -f1)
else
  actual=$(shasum -a 256 "$work/$asset" | cut -d' ' -f1)
fi
if [ "$actual" != "$expected" ]; then
  echo "slang.cr: $asset has SHA-256 $actual, expected $expected" >&2
  exit 1
fi
mkdir -p "$work/unpacked"
tar -xzf "$work/$asset" -C "$work/unpacked"
mkdir -p vendor
rm -rf "$destination"
mv "$work/unpacked" "$destination"
