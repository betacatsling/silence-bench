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
mkdir -p "$out"
print -r -- "$appearance" > "$out/appearance"
home=$(mktemp -d "$PWD/.build/qa.XXXXXXXX")
dest="$home/MotionQA.app"
python3 Tools/Motion/fixture.py "$home"
ditto ".build/Silence Bench.app" "$dest"
plutil -replace CFBundleIdentifier -string "local.SilenceBench.Motion.${home:t}.FolioQA" "$dest/Contents/Info.plist"
codesign --force --sign - "$dest"
CFFIXED_USER_HOME="$home" "$dest/Contents/MacOS/Folio" -SUEnableAutomaticChecks NO -uiLanguage zh -wordListWidth 246 -appearance "$appearance" > "$out/app.log" 2>&1 &
pid=$!
cleanup_motion_test() {
  kill -TERM "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  /usr/bin/find "$home" -depth -delete
}
trap cleanup_motion_test EXIT
.build/motion-record "$pid" "$width" "$height" "$screen" "$out"
