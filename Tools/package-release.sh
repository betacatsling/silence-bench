#!/bin/zsh
# Produce the standard arm64 release and its signed Sparkle feed. Never export the signing key.
set -eu
cd "${0:a:h}/.."
[[ $(uname -m) == arm64 ]] || { echo 'Release packaging requires Apple Silicon' >&2; exit 1; }
./check.sh
./build.sh release
name=$(plutil -extract CFBundleDisplayName raw Info.plist)
app=".build/$name.app"
plist="$app/Contents/Info.plist"
field() { plutil -extract "$1" raw "$plist"; }
version=$(field CFBundleShortVersionString)
build=$(field CFBundleVersion)
account=io.github.betacatsling.Folio
[[ $(field CFBundleIdentifier) == "$account" ]] || exit 1
tools=(.build/artifacts/*/Sparkle/bin)
bin="$tools[1]"
[[ $("$bin/generate_keys" --account "$account" -p) == "$(field SUPublicEDKey)" ]] || {
  echo 'Missing or mismatched Sparkle key in Keychain.' >&2
  exit 1
}
out=".build/releases/$version"
mkdir -p "$out"
file="silence-bench-$version-macOS-arm64.zip"
ditto -c -k --norsrc --keepParent "$app" "$out/$file"
signature=$("$bin/sign_update" --account "$account" -p "$out/$file")
"$bin/sign_update" --account "$account" --verify "$out/$file" "$signature"
cat > "$out/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$name</title>
    <sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
    <item>
      <title>$name $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(field LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <enclosure url="https://github.com/betacatsling/silence-bench/releases/download/v$version/$file"
        type="application/octet-stream" length="$(stat -f%z "$out/$file")" sparkle:edSignature="$signature" />
    </item>
  </channel>
</rss>
XML
"$bin/sign_update" --account "$account" "$out/appcast.xml"
"$bin/sign_update" --account "$account" --verify "$out/appcast.xml"
(cd "$out"; shasum -a 256 "$file" appcast.xml > SHA256SUMS)
echo "Release files: $out"
