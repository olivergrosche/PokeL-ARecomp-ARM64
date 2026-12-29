// Synthetic PCM only. Build with clang -std=c11 -Iruntime tools/test_audio_output.c -lm
#include "audio_output.h"
#include <assert.h>
#include <stdio.h>

#ifdef TEST_SDL
// Add -DTEST_SDL -lSDL3 to check actual queue behavior without a sound card.
#include <SDL3/SDL.h>
static void stream_levels(void) {
    SDL_AudioSpec spec = {SDL_AUDIO_F32, 2, 48000};
    SDL_AudioStream *stream = SDL_CreateAudioStream(&spec, &spec);
    assert(stream);
    AudioGain gain = {0};
    float samples[480], out[960];
    for (int pass = 0; pass < 2; ++pass) {
        for (int i = 0; i < 480; ++i) samples[i] = .125f;
        audio_gain(&gain, samples, 240, 2, 48000, pass ? .5f : 3);
        assert(SDL_PutAudioStreamData(stream, samples, sizeof(samples)));
    }
    assert(SDL_GetAudioStreamQueued(stream) == sizeof(out));
    assert(SDL_GetAudioStreamData(stream, out, sizeof(out)) == sizeof(out));
    for (int i = 0; i < 480; ++i) assert(out[i] == .375f);
    for (int i = 480; i < 960; i += 2) {
        assert(out[i] == out[i + 1] && out[i] < out[i - 1]);
        assert(out[i - 1] - out[i] < .0014f);
    }
    assert(out[959] == .0625f);
    assert(SDL_PutAudioStreamData(stream, samples, sizeof(samples)));
    assert(SDL_ClearAudioStream(stream) && SDL_GetAudioStreamQueued(stream) == 0);
    SDL_DestroyAudioStream(stream);
    puts("SDL float stream, live gain separation and flush passed");
}
#endif

static void levels(void) {
    AudioGain s = {0};
    float quiet[] = {0, -1.0f / 32768, 1.0f / 32768, .01f};
    audio_gain(&s, quiet, 2, 2, 48000, 3);
    assert(quiet[0] == 0 && quiet[1] == -3.0f / 32768 && quiet[2] == 3.0f / 32768);
    assert(fabsf(quiet[3] - .03f) < 1e-6f);
    s = (AudioGain){0};
    float full[] = {-1, .999f};
    audio_gain(&s, full, 1, 2, 48000, 1);
    assert(full[0] == -1 && full[1] == .999f);
}

static void volume_change(void) {
    AudioGain s = {0};
    float start = .1f;
    audio_gain(&s, &start, 1, 1, 48000, .5f);
    float previous = start;
    for (int pass = 0; pass < 2; ++pass) {
        float target = pass ? 0 : 3;
        for (int i = 0; i < 240; ++i) {
            float sample = .1f;
            audio_gain(&s, &sample, 1, 1, 48000, target);
            assert(fabsf(sample - previous) < .0013f);
            assert(pass ? sample < previous : sample > previous);
            previous = sample;
        }
        assert(previous == .1f * target);
    }
}

static void peaks(void) {
    AudioGain s = {0};
    float pulse[6] = {-1, .5f, -.25f, 0, .25f, 1};
    audio_gain(&s, pulse, 1, 6, 48000, 8);
    assert(fabsf(pulse[0] + .9f) < 1e-6f);
    assert(pulse[1] * 2 == pulse[5] && pulse[2] == -pulse[4] && pulse[3] == 0);
    float silence[7200] = {0};
    audio_gain(&s, silence, 1200, 6, 48000, 8);
    for (int i = 0; i < 5; ++i) audio_gain(&s, silence, 1200, 6, 48000, 8);
    assert(fabsf(s.envelope - expf(-1)) < .0003f);
    for (int i = 0; i < 7200; ++i) assert(silence[i] == 0);
    float sustained[240];
    for (int i = 0; i < 240; ++i) sustained[i] = 1;
    audio_gain(&s, sustained, 240, 1, 48000, 1);
    assert(sustained[239] == 1);
}

int main(void) {
#ifdef TEST_SDL
    stream_levels();
#endif
    levels();
    volume_change();
    peaks();
    assert(audio_queue_bytes(48000, 2, 48000, 512, 64) == 3072 * 8);
    assert(audio_queue_bytes(48000, 2, 44100, 512, 0) == 1115 * 8);
    assert(audio_queue_bytes(24000, 6, 48000, 512, 0) == 512 * 24);
    assert(audio_queue_bytes(48000, 1, 0, 0, 0) == 2048 * 4);
    puts("Audio levels, ramps, linked peaks, release and queue timing passed");
}
