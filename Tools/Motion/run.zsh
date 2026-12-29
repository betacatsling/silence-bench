#!/bin/zsh
set -eu
cd "${0:a:h}/../.."
out=$1
width=$2
height=$3
screen=$4
appearance=${5:-light}
case "$appearance" in
  light|dark) ;;
  *) echo "Expected light or dark" >&2; exit 2 ;;
esac
profile=${6:-classic}
case "$profile" in
  classic|ember|lily|rosefall|crayon) theme=$profile ;;
  fit|fill) theme=crayon ;;
  *) echo "Unknown theme or image layout: $profile" >&2; exit 2 ;;
esac
mkdir -p "$out"
print -r -- "$profile" > "$out/theme"
print -r -- "$appearance" > "$out/appearance"
home=$(mktemp -d "$PWD/.build/qa.XXXXXXXX")
dest="$home/MotionQA.app"
python3 Tools/Motion/fixture.py "$home"
# Exercise the bundled illustrations without installing any local overrides.
if [[ "$profile" == fit || "$profile" == fill ]]; then
  art="$home/Library/Application Support/FolioQA/Themes"
  mkdir -p "$art"
  cp Resources/AppIcon.png "$art/Custom.png"
  fit=NO
  if [[ "$profile" == fit ]]; then fit=YES; fi
  backgroundArgs=(-useCustomBackground YES -fitBackground "$fit")
else
  backgroundArgs=()
fi
ditto ".build/Silence Bench.app" "$dest"
plutil -replace CFBundleIdentifier -string "local.SilenceBench.Motion.${home:t}.FolioQA" "$dest/Contents/Info.plist"
codesign --force --sign - "$dest"
FOLIO_TEST_WINDOW="$width,$height,$screen" CFFIXED_USER_HOME="$home" "$dest/Contents/MacOS/Folio" -SUEnableAutomaticChecks NO -uiLanguage zh -wordListWidth 246 -appearance "$appearance" -benchTheme "$theme" "${backgroundArgs[@]}" > "$out/app.log" 2>&1 &
pid=$!
cleanup_motion_test() {
  kill -TERM "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  /usr/bin/find "$home" -depth -delete
}
trap cleanup_motion_test EXIT
if [[ "${7:-}" == --measure ]]; then
  .build/motion-timing "$pid" "$width" "$height" "$screen" "$out"
else
  .build/motion-record "$pid" "$width" "$height" "$screen" "$out"
fi
