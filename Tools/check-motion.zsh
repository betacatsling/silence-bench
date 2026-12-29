#!/bin/zsh
# Replay one movie or record a matrix using disposable QA builds and data.
set -eu
input=${1:-}
if [[ -n "$input" && "$input" != --* ]]; then input=${input:a}; fi
cd "${0:a:h}/.."
mkdir -p .build Preview
compiler=(swiftc -target arm64-apple-macosx15.0 -O -parse-as-library)
if [[ "$input" == --measure ]]; then
  "$compiler[@]" -D MOTION_TIMING Tools/Motion/{Record,Timing}.swift -o .build/motion-timing
  ./build.sh release
  out=$(mktemp -d "$PWD/Preview/Timing.XXXXXXXX")
  echo "Motion measurements: $out"
  exec Tools/Motion/run.zsh "$out" 1150 740 "${2:-0}" light classic --measure
fi
"$compiler[@]" Tools/MotionCheck.swift Tools/Motion/{Check,Sample}.swift -o .build/check-motion
if [[ -d "$input" ]]; then
  movies=("$input"/**/{main,settings}.mp4(N))
  (( ${#movies} > 0 )) || { echo "No recordings in $input" >&2; exit 2; }
  result=0
  for movie in "${movies[@]}"; do
    echo "${movie:h:t}/${movie:t}"
    .build/check-motion "$movie" || result=1
  done
  exit "$result"
elif [[ "$input" != --suite && "$input" != --record && "$input" != --all-themes ]]; then
  exec .build/check-motion "${input:-Preview/SidebarMotion.mp4}"
fi
"$compiler[@]" Tools/Motion/Record.swift -o .build/motion-record
./build.sh release
out=$(mktemp -d "$PWD/Preview/Motion.XXXXXXXX")
echo "Motion recordings: $out"
failures=0
runs=0
run_motion_case() {
  local w=$1 h=$2 display=$3 appearance=$4 profile=$5 folder="$out/$5/display-$3-$1x$2-$4"
  echo "Display $display, ${w}x${h}, $appearance, $profile"
  (( ++runs ))
  if ! Tools/Motion/run.zsh "$folder" "$w" "$h" "$display" "$appearance" "$profile"; then
    echo "Capture failed: $folder" >&2
    (( ++failures ))
    return
  fi
  for movie in "$folder"/{main,settings}.mp4; do
    if ! .build/check-motion "$movie" > "${movie:r}.txt"; then (( ++failures )); fi
    cat "${movie:r}.txt"
  done
}
if [[ "$input" == --suite ]]; then
  # All palettes share the same pane motion. Exercise it once with visible artwork.
  run_motion_case 920 642 0 dark crayon
elif [[ "$input" == --record ]]; then
  run_motion_case "${2:?width}" "${3:?height}" "${4:-0}" "${5:-light}" "${6:-classic}"
else
  .build/motion-record --screens > "$out/screens.txt"
  while read -r display width height hz; do
    if (( width < 920 || height < 642 )); then continue; fi
    for profile in classic ember lily rosefall crayon fit fill; do
      for appearance in light dark; do
        run_motion_case 920 642 "$display" "$appearance" "$profile"
        if (( width >= 1150 && height >= 740 )); then run_motion_case 1150 740 "$display" "$appearance" "$profile"; fi
        if (( width >= 1300 && height >= 800 )); then
          run_motion_case "$(( width < 1660 ? width : 1660 ))" "$(( height < 980 ? height - height % 2 : 980 ))" "$display" "$appearance" "$profile"
        fi
      done
    done
  done < "$out/screens.txt"
fi
echo "$runs window, appearance and theme combinations tested, $failures failed recordings"
(( runs > 0 && failures == 0 ))
