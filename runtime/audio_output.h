#pragma once

#include <math.h>
#include <stdint.h>

// Apply volume before queueing. SDL stream gain also changes previously queued
// audio, which would otherwise be double-scaled when switching to/from boost.
typedef struct {
    float gain, target, step, envelope;
    uint32_t remaining;
    int initialized;
} AudioGain;

// Interleaved float samples, linked across all channels to preserve the stereo
// image. Ramp live changes over 5 ms and retain the envelope across buffers.
static inline void audio_gain(AudioGain *s, float *samples, uint32_t frames, uint32_t channels,
                              uint32_t rate, float target) {
    if (!isfinite(target) || target < 0) target = 0;
    if (!s->initialized) {
        s->initialized = 1;
        s->gain = s->target = target;
    }
    if (s->target != target) {
        s->target = target;
        s->remaining = rate >= 200 ? rate / 200 : 1;
        s->step = (target - s->gain) / s->remaining;
    }
    const float release = expf(-1.0f / (0.15f * (rate ? rate : 48000)));
    for (uint32_t i = 0; i < frames; ++i, samples += channels) {
        if (s->remaining) s->gain = --s->remaining ? s->gain + s->step : target;
        float peak = 0;
        for (uint32_t c = 0; c < channels; ++c) {
            float level = fabsf(samples[c]);
            if (level > peak) peak = level;
        }
        // Instant attack, 150 ms release. Ease the ceiling from unity to 0.9
        // as boost starts so a full-scale signal doesn't jump at 100%.
        s->envelope = peak > s->envelope ? peak : s->envelope * release + peak * (1 - release);
        float ceiling = s->gain <= 1 ? 1 : s->gain >= 1.1f ? 0.9f : 2 - s->gain;
        // Track the input peak so old boost cannot attenuate the signal
        // after returning to unity or below.
        float scale = s->envelope * s->gain > ceiling ? ceiling / s->envelope : s->gain;
        for (uint32_t c = 0; c < channels; ++c) samples[c] *= scale;
    }
}

// SDL reports queued bytes in the input format, device periods in output frames.
static inline int audio_queue_bytes(uint32_t rate, uint32_t channels, int device_rate,
                                    int period, int floor_ms) {
    if (device_rate <= 0) device_rate = 48000;
    if (period <= 0) period = 1024;
    int64_t frames = (2LL * period * rate + device_rate - 1) / device_rate;
    int64_t floor_frames = floor_ms > 0 ? ((int64_t)floor_ms * rate + 999) / 1000 : 0;
    return (int)((frames > floor_frames ? frames : floor_frames) * channels * sizeof(float));
}
