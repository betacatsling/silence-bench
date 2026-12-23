#!/bin/zsh
set -eu
cd "${0:a:h}/.."
name=$(plutil -extract CFBundleDisplayName raw Info.plist)
app=${1:-"$PWD/.build/$name.app"}
app=${app:a}
temp=$(mktemp -d)
trap 'rm "$temp"/voice*.wav(N); rmdir "$temp"' EXIT
cd "$app/Contents/Resources/Voices"
for dialect in US GB; do
  for rate in 0.83 1.12; do
    print -rn "The water in the glass is cold." | "$app/Contents/MacOS/Pronounce" "$dialect" "$rate" > "$temp/voice$dialect$rate.wav"
  done
done
/usr/bin/python3 - "$temp" <<'PY'
import sys,pathlib,wave,array
root=pathlib.Path(sys.argv[1])
for dialect in ['US','GB']:
    durations=[]
    for rate in ['0.83','1.12']:
        with wave.open(str(root/f'voice{dialect}{rate}.wav')) as wav:
            durations.append(wav.getnframes()/wav.getframerate())
            assert wav.getframerate()==22050 and wav.getnchannels()==1 and wav.getsampwidth()==2
            assert max(array.array('h',wav.readframes(wav.getnframes())))>512
    assert durations[0]>durations[1]>0.5, durations
    print(dialect, [round(v,2) for v in durations])
PY
