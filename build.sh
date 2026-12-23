#!/bin/zsh
# Usage: ./build.sh [release|debug] [--voices]
set -eu
cd "${0:a:h}"
cfg=${1:-release}
case "$cfg" in release|debug) ;; *) echo "Expected release or debug" >&2; exit 2;; esac
voices=${2:-}
if [[ -n "$voices" && "$voices" != --voices ]]; then echo 'Unknown build option' >&2; exit 2; fi
if [[ "$voices" == --voices && ( ! -e Vendor/Speech/voices/US/model.onnx || ! -e Vendor/Speech/voices/GB/model.onnx || ! -e Vendor/Speech/lib/libsherpa-onnx-c-api.dylib || ! -e Vendor/Speech/c-api.h ) ]]; then
  python3 Tools/fetch_voices.py
fi
swift build -c "$cfg" -j 4
bin=$(swift build -c "$cfg" --show-bin-path)
app=".build/词页.app"
stage=$(mktemp -d .build/folio.XXXXXXXX)
trap 'if [[ -d "$stage" ]]; then /usr/bin/find "$stage" -depth -delete; fi' EXIT
contents="$stage/词页.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$bin/Folio" "$contents/MacOS/"
if [[ "$cfg" == release ]]; then strip -S "$contents/MacOS/Folio"; fi
# Keep the upstream signature on Sparkle and remove build-machine search paths.
mkdir -p "$contents/Frameworks"
artifacts=(.build/artifacts/*/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework)
ditto --norsrc "$artifacts[1]" "$contents/Frameworks/Sparkle.framework"
cp "$artifacts[1]/../../../LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
exe="$contents/MacOS/Folio"
rpaths=()
while IFS= read -r rpath; do
  case "$rpath" in
    /usr/lib/swift|@executable_path/../Frameworks) ;;
    *) rpaths+=(-delete_rpath "$rpath");;
  esac
done < <(otool -l "$exe" | awk '/cmd LC_RPATH/{getline; getline; sub(/^ *path /,""); sub(/ \(offset .*/,""); print}')
install_name_tool "${rpaths[@]}" -add_rpath @executable_path/../Frameworks "$exe"
cp Info.plist "$contents/"
if [[ -n "${FOLIO_BUNDLE_ID:-}" ]]; then
  plutil -replace CFBundleIdentifier -string "$FOLIO_BUNDLE_ID" "$contents/Info.plist"
fi
cp Resources/{Dictionary.json,WordNet.sqlite,Article.css,*-LICENSE.txt} "$contents/Resources/"
ditto --norsrc Tools/MDict "$contents/Resources/MDict"
swift Tools/Icon.swift
iconutil -c icns .build/Folio.iconset -o "$contents/Resources/Folio.icns"
if [[ "$voices" == --voices ]]; then
  mkdir -p "$contents/Frameworks"
  cp Vendor/Speech/lib/{libonnxruntime.1.23.2,libsherpa-onnx-c-api}.dylib "$contents/Frameworks/"
  for lib in "$contents"/Frameworks/*.dylib; do codesign --force --sign - "$lib"; done
  ditto --norsrc Vendor/Speech/voices "$contents/Resources/Voices"
  ditto --norsrc Vendor/Speech/licenses "$contents/Resources/Voices/Licenses"
  cp Vendor/Speech/SOURCES.md "$contents/Resources/Voices/"
  clang -O2 -mmacosx-version-min=15.0 -IVendor/Speech Tools/Pronounce.c -LVendor/Speech/lib -lsherpa-onnx-c-api \
    -Wl,-rpath,@executable_path/../Frameworks -o "$contents/MacOS/Pronounce"
  codesign --force --sign - "$contents/MacOS/Pronounce"
fi
codesign --force --sign - "$stage/词页.app"
codesign --verify --deep --strict "$stage/词页.app"
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$stage/词页.app" "$app"
echo "$PWD/$app"
