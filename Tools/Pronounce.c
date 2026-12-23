// Run in the bundled Voices directory. Voice text is read from stdin only.
#include "c-api.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    int us = !strcmp(argv[1], "US");
    if (!us && strcmp(argv[1], "GB")) return 1;
    char text[8193];
    size_t len = fread(text, 1, sizeof(text), stdin);
    if (!len || len >= sizeof(text)) return 2;
    text[len] = 0;
    SherpaOnnxOfflineTtsConfig cfg = {0};
    cfg.model.vits.model = us ? "US/model.onnx" : "GB/model.onnx";
    cfg.model.vits.tokens = us ? "US/tokens.txt" : "GB/tokens.txt";
    cfg.model.vits.data_dir = "espeak-ng-data";
    cfg.model.vits.noise_scale = 0.48f;
    cfg.model.vits.noise_scale_w = 0.48f;
    cfg.model.vits.length_scale = 1.0f;
    cfg.model.num_threads = 2;
    cfg.model.provider = "cpu";
    cfg.max_num_sentences = 1;
    const SherpaOnnxOfflineTts *tts = SherpaOnnxCreateOfflineTts(&cfg);
    if (!tts) return 3;
    SherpaOnnxGenerationConfig options = {0};
    options.silence_scale = 0.8f;
    options.speed = strtof(argv[2], NULL);
    if (!(options.speed >= 0.5f && options.speed <= 1.5f)) return 4;
    const SherpaOnnxGeneratedAudio *wave =
        SherpaOnnxOfflineTtsGenerateWithConfig(tts, text, &options, NULL, NULL);
    if (!wave || wave->n <= 0) return 5;
    size_t size = SherpaOnnxWaveFileSize(wave->n);
    char *bytes = malloc(size);
    if (!bytes) return 6;
    SherpaOnnxWriteWaveToBuffer(wave->samples, wave->n, wave->sample_rate, bytes);
    size_t written = fwrite(bytes, 1, size, stdout);
    free(bytes);
    SherpaOnnxDestroyOfflineTtsGeneratedAudio(wave);
    SherpaOnnxDestroyOfflineTts(tts);
    return written == size ? 0 : 7;
}
