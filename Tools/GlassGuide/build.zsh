#!/bin/zsh
set -eu
cd "${0:a:h}/../.."
out="Preview/Silence Bench · 玻璃图鉴.app"
mkdir -p .build Preview
tmp=$(mktemp -d .build/guide.XXXXXX)
trap 'if [[ -d "$tmp" ]]; then /usr/bin/find "$tmp" -depth -delete; fi' EXIT
app="$tmp/GlassGuide.app"
mkdir -p "$app/Contents"/{MacOS,Resources}
swiftc -parse-as-library -target arm64-apple-macosx26.0 -swift-version 6 \
  Sources/Folio/Design/*.swift Sources/Folio/Reading/PaneMotion.swift \
  Sources/Folio/Study/RecallButtonStyle.swift Tools/GlassGuide/Guide.swift -o "$app/Contents/MacOS/GlassGuide"
swift Tools/Icon.swift
iconutil -c icns .build/Folio.iconset -o "$app/Contents/Resources/Folio.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>玻璃图鉴</string>
<key>CFBundleDisplayName</key><string>玻璃图鉴</string>
<key>CFBundleIdentifier</key><string>local.silencebench.GlassGuide</string>
<key>CFBundleExecutable</key><string>GlassGuide</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Folio.icns</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -d "$out" ]]; then mv "$out" "$tmp/old.app"; fi
mv "$app" "$out"
