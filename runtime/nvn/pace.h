// Frame pacing shared by both backends.
#pragma once
#include <stdbool.h>
#include <stdint.h>

// Two ticks of the console's 60 Hz clock, exactly as stored in the game's clock table.
#define CEUS_VSYNCS_PER_FRAME 2
#define CEUS_FRAME_NS (16666667ull * CEUS_VSYNCS_PER_FRAME)
void pace_present(void);  // game thread, before queuing the frame
void pace_frame(void);  // once per presented frame, on the presenting thread
// Ceus passes through the native GPU counters. Only the legacy adaptive controller modifies them.
uint64_t pace_end_counter(const uint64_t *start_entry, const uint64_t *entry, uint64_t value);
bool pace_is_slow(void);
uint64_t pace_frames_over(void);  // (stats) frames over budget since the last call
// Legacy adaptive controller notifications. Neither changes Ceus's fixed cadence.
void pace_hitch(const char *why);
void pace_settings_changed(const char *what);
