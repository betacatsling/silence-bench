"""Fetch optional Apple Silicon speech assets. No executable is run from an archive."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "Vendor" / "Speech"
BASE = "https://github.com/k2-fsa/sherpa-onnx/releases/download/"
FILES = {
    "runtime": (BASE + "v1.12.31/sherpa-onnx-v1.12.31-osx-arm64-shared-lib.tar.bz2",
                "72b89ea53e138817fc0b86b4adb51409e391f9490d2bf1fea56a3dab60a62f15"),
    "US": (BASE + "tts-models/vits-piper-en_US-amy-medium.tar.bz2",
           "9a5d1fc497f85e8022b785bff5f8105203b1e33099ee6265203efc70b0cb0264"),
    "GB": (BASE + "tts-models/vits-piper-en_GB-cori-medium.tar.bz2",
           "49c9a5361bbdd95d7ca9687c4de11e5908481f65e7c7c368960df79949fdac2b"),
    "header": ("https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v1.12.31/sherpa-onnx/c-api/c-api.h",
               "3ca64ce5af66d965fb2cd7cabbfc187d88808f4b65015c1439b47014825def25"),
}


def fetch(key, directory):
    url, expected = FILES[key]
    path = directory / key
    subprocess.run(["curl", "-fsSL", "--retry", "3", "--connect-timeout", "15",
                    "--max-time", "600", "-o", path, url], check=True)
    if sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f"Unexpected SHA-256 for {key}")
    print(f"Verified {key}", flush=True)
    return path


def unpack(path, stage):
    key = path.name
    if key == "header":
        shutil.copyfile(path, stage / "c-api.h")
        return
    with tarfile.open(path, "r|bz2") as archive:
        for item in archive:
            if not item.isfile() or ".." in Path(item.name).parts:
                continue
            name = Path(item.name).name
            if key == "runtime" and name in ("libonnxruntime.1.23.2.dylib", "libsherpa-onnx-c-api.dylib"):
                dest = stage / "lib" / name
            elif key == "GB" and "/espeak-ng-data/" in item.name:
                relative = item.name.split("/espeak-ng-data/", 1)[1]
                if Path(relative).is_absolute():
                    raise ValueError("Invalid speech data path")
                dest = stage / "voices" / "espeak-ng-data" / relative
            elif key in ("US", "GB") and (name.endswith(".onnx") or name in ("tokens.txt", "MODEL_CARD")):
                dest = stage / "voices" / key / ("model.onnx" if name.endswith(".onnx") else name)
            else:
                continue
            dest.parent.mkdir(exist_ok=True, parents=True)
            with archive.extractfile(item) as src, dest.open("wb") as target:
                shutil.copyfileobj(src, target)


def main():
    (ROOT / ".build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / ".build") as folder:
        directory = Path(folder)
        stage = directory / "bundle"
        stage.mkdir()
        with ThreadPoolExecutor(max_workers=3) as pool:
            for path in pool.map(lambda key: fetch(key, directory), FILES):
                unpack(path, stage)
        for file in ["lib/libsherpa-onnx-c-api.dylib", "lib/libonnxruntime.1.23.2.dylib",
                     "voices/espeak-ng-data/phontab", "voices/GB/model.onnx", "voices/US/model.onnx"]:
            if not (stage / file).is_file():
                raise ValueError(f"Incomplete speech package: {file}")
        shutil.copytree(stage, OUT, dirs_exist_ok=True)


if __name__ == "__main__":
    main()
