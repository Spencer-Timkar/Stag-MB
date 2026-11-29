#!/usr/bin/env bash
# Build, Developer ID sign, notarize and staple the macOS universal release ZIP.
# Usage: scripts/release-macos.sh <out-dir>
# Env: STAG_SIGN_IDENTITY (default: first "Developer ID Application" identity),
# STAG_NOTARY_PROFILE (default: stag-notary). JUCE is fetched by CMake.
set -euo pipefail

PRODUCT_SLUG="motion-bands"
PRODUCT_FILE_NAME="Stag-Motion-Bands"
BUNDLE_NAME="Stag Motion Bands"
TARGET="StagMotionBands"
ACTIVATION_URL="https://stag-audio.com/api/v1/activation"

die() { echo "release-macos: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: $0 <out-dir>"
[ "$(uname -s)" = Darwin ] || die "macOS is required"
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)

version=$(sed -nE 's/^project\([A-Za-z]+ VERSION ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' "$root/CMakeLists.txt")
[ -n "$version" ] || die "could not read the project version from CMakeLists.txt"

# Fail closed before building if signing or notarization cannot work.
if [ -n "${STAG_SIGN_IDENTITY:-}" ]; then
  identity=$STAG_SIGN_IDENTITY
else
  identity=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')
fi
[ -n "$identity" ] || die "no 'Developer ID Application' signing identity in the keychain (or set STAG_SIGN_IDENTITY)"
security find-identity -v -p codesigning | grep -F -- "$identity" > /dev/null \
  || die "signing identity '$identity' is not a valid codesigning identity in the keychain"
notary_profile=${STAG_NOTARY_PROFILE:-stag-notary}
xcrun notarytool history --keychain-profile "$notary_profile" > /dev/null 2>&1 \
  || die "notary keychain profile '$notary_profile' is missing or invalid (xcrun notarytool store-credentials $notary_profile)"
echo "Signing identity: $identity"
echo "Notary profile: $notary_profile"

build="$root/cmake-build-release-macos"
rm -rf "$build"
cmake -S "$root" -B "$build" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
  "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
  -DSTAG_LICENSING_ENABLED=ON -DSTAG_LICENSE_ENVIRONMENT=production "-DSTAG_ACTIVATION_URL=$ACTIVATION_URL"
cmake --build "$build" --config Release --parallel \
  --target "${TARGET}_AU" "${TARGET}_VST3" "${TARGET}_Standalone"

release="$build/${TARGET}_artefacts/Release"
name="$PRODUCT_FILE_NAME-$version-Mac"
staging="$build/package/$name"
mkdir -p "$staging"
bundles=("$BUNDLE_NAME.component" "$BUNDLE_NAME.vst3" "$BUNDLE_NAME.app")
cp -R "$release/AU/$BUNDLE_NAME.component" "$release/VST3/$BUNDLE_NAME.vst3" \
  "$release/Standalone/$BUNDLE_NAME.app" "$staging/"

sign() { # sign <path> [entitlements]
  local args=(--force --options runtime --timestamp --sign "$identity")
  [ $# -lt 2 ] || args+=(--entitlements "$2")
  codesign "${args[@]}" "$1"
}

for bundle in "${bundles[@]}"; do
  path="$staging/$bundle"
  xattr -cr "$path"
  # Inner-first: nested code, deepest paths first, then the bundle itself.
  while IFS= read -r nested; do
    sign "$nested"
  done < <(find "$path/Contents" -mindepth 2 \( -name '*.framework' -o -name '*.dylib' -o -name '*.bundle' -o -name '*.appex' -o -name '*.app' -o -name '*.xpc' \) \
    | awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2-)
  if [[ $bundle == *.app ]]; then
    sign "$path" "$root/scripts/Standalone.entitlements"
  else
    sign "$path"
  fi
  codesign --verify --deep --strict --verbose=2 "$path"
  binary="$path/Contents/MacOS/$BUNDLE_NAME"
  archs=$(lipo -archs "$binary")
  for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || die "$bundle is missing $arch (has: $archs)"
  done
  details=$(codesign -dv --verbose=4 "$path" 2>&1)
  grep -q '^Authority=Developer ID Application' <<< "$details" \
    || die "$bundle is not signed with a Developer ID Application identity"
  grep -Eq '^CodeDirectory .*flags=.*\(runtime\)' <<< "$details" \
    || die "$bundle does not have the hardened runtime enabled"
done

cp "$root/packaging/THIRD-PARTY-NOTICES.txt" "$staging/"
cat > "$staging/README.txt" <<EOF
${BUNDLE_NAME} ${version} for Mac (Apple Silicon and Intel), macOS 11 or later.
Developer ID signed and notarized.

AU:         copy "${BUNDLE_NAME}.component" to ~/Library/Audio/Plug-Ins/Components/
VST3:       copy "${BUNDLE_NAME}.vst3" to ~/Library/Audio/Plug-Ins/VST3/
Standalone: copy "${BUNDLE_NAME}.app" to /Applications (optional)

Restart or rescan your DAW, open the plug-in, choose License... and paste the license key
from My tools on https://stag-audio.com. A key activates up to three computers and works
offline after activation.
EOF

# Notarize the signed bundles, staple each one, then build the final ZIP.
notary_zip="$build/$name-notarize.zip"
ditto -c -k --keepParent "$staging" "$notary_zip"
xcrun notarytool submit "$notary_zip" --keychain-profile "$notary_profile" --wait --output-format json \
  > "$build/notary-result.json"
grep -q '"status" *: *"Accepted"' "$build/notary-result.json" \
  || die "notarization was not accepted: $(cat "$build/notary-result.json")"

for bundle in "${bundles[@]}"; do
  xcrun stapler staple "$staging/$bundle"
  xcrun stapler validate "$staging/$bundle"
  codesign --verify --deep --strict "$staging/$bundle"
done
spctl -a -t exec -vv "$staging/$BUNDLE_NAME.app"

filename="$name.zip"
archive="$out/$filename"
rm -f "$archive"
ditto -c -k --keepParent "$staging" "$archive"

# Re-verify what customers will download.
verify="$build/verify"
rm -rf "$verify"
ditto -x -k "$archive" "$verify"
for bundle in "${bundles[@]}"; do
  codesign --verify --deep --strict "$verify/$name/$bundle"
  xcrun stapler validate "$verify/$name/$bundle"
done
spctl -a -t exec -vv "$verify/$name/$BUNDLE_NAME.app"

bytes=$(stat -f %z "$archive")
sha256=$(shasum -a 256 "$archive" | awk '{ print $1 }')
platform="mac-universal"
manifest="$out/$name.json"
cat > "$manifest" <<EOF
{
  "id": "$PRODUCT_SLUG-$version-$platform",
  "product": "$PRODUCT_SLUG",
  "version": "$version",
  "platform": "$platform",
  "label": "Mac",
  "architecture": "Apple Silicon and Intel",
  "formats": "AU · VST3 · Standalone",
  "filename": "$filename",
  "bytes": $bytes,
  "sha256": "$sha256",
  "objectPath": "$PRODUCT_SLUG/$version/$platform/$sha256/$filename",
  "signing": "Developer ID signed and notarized"
}
EOF
echo "Release archive: $archive"
cat "$manifest"
