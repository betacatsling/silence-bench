# Local speech components

The native arm64 helper in Tools/Pronounce.c uses the C interface of [sherpa-onnx v1.12.31](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v1.12.31), from the osx-arm64-shared-lib release archive. ONNX Runtime 1.23.2 is included in that archive. The matching C header is from the v1.12.31 source tree. The bundled model files come from [Piper models converted for sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models). See each MODEL_CARD and the license texts in licenses. The standard precision model and tokens.txt for each speaker are installed as voices/US and voices/GB. Their identical espeak-ng-data is shared. The model files and libraries are local dependencies for the personal Apple Silicon build.

- [sherpa-onnx-v1.12.31-osx-arm64-shared-lib.tar.bz2](https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.31/sherpa-onnx-v1.12.31-osx-arm64-shared-lib.tar.bz2) — sha256:72b89ea53e138817fc0b86b4adb51409e391f9490d2bf1fea56a3dab60a62f15

- [vits-piper-en_GB-cori-medium.tar.bz2](https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-cori-medium.tar.bz2) — sha256:49c9a5361bbdd95d7ca9687c4de11e5908481f65e7c7c368960df79949fdac2b

- [vits-piper-en_US-amy-medium.tar.bz2](https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-amy-medium.tar.bz2) — sha256:9a5d1fc497f85e8022b785bff5f8105203b1e33099ee6265203efc70b0cb0264
