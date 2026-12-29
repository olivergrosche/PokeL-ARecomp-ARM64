// Ceus advances the world once per frame. Keep every clock slot and the host's
// presentation schedule on the same fixed step, including with VSync disabled.
#include <stdlib.h>

#include "../hle.h"
#include "../settings.h"
#include "../nvn/pace.h"

// Keep the ABI used by previously generated game code.
bool g_za_frame_hook = true;  // handheld sizing and native GPU counters
uint32_t rt_frame_steps(uint32_t interval) { return interval; }
int32_t rt_za_frame_cfg(int32_t cfg) { return cfg; }
bool rt_ceus_is_60fps(void) { return false; }

// Game time handed out (slot 0: once per game frame), for pace_report's speed check
static _Atomic uint64_t g_game_time_ns, g_game_frames;
_Atomic uint64_t g_fg_presents;  // (runtime/nvn/vulkan/device.c: frame generation's in-between frames shown)
uint64_t rt_ceus_frame_dt_ns(uint32_t slot, uint64_t default_ns) {
    (void)default_ns;
    const uint64_t dt = CEUS_FRAME_NS;
    if (slot == 0) g_game_time_ns += dt, g_game_frames++;
    return dt;
}

static void pace_report(void) {
    static int every = -1;
    if (every < 0) every = ENV("CEUS_SPEED_LOG") ? atoi(ENV("CEUS_SPEED_LOG")) : 10;
    static const char *const vs[] = {"off (mailbox)", "on", "off (immediate)"};
    const char *vsync = vs[g_settings.vsync >= 0 && g_settings.vsync < 3 ? g_settings.vsync : 0];
    static struct { int vsync, aspect, fov, res; } last = {-1, -1, -1, -1};
    if (last.vsync != g_settings.vsync || last.aspect != g_settings.aspect || last.fov != g_settings.fov ||
        last.res != g_settings.res_mode) {
        if (last.vsync >= 0)
            LOG("[settings] changed: vsync %s, aspect %s, fov %d, resolution %s\n", vsync,
                g_settings.aspect == ASPECT_ORIGINAL ? "16:9" : "unlocked", g_settings.fov, settings_res_name(g_settings.res_mode));
        last.vsync = g_settings.vsync, last.aspect = g_settings.aspect, last.fov = g_settings.fov, last.res = g_settings.res_mode;
    }
    if (!every) return;
    extern uint64_t renderer_present_count(void);
    static uint64_t t0, gt0, gf0, pc0, fg0;
    uint64_t now = plat_now_ns(), gt = g_game_time_ns, gf = g_game_frames, pc = renderer_present_count(), fg = g_fg_presents;
    if (!t0 || now < t0) { t0 = now, gt0 = gt, gf0 = gf, pc0 = pc, fg0 = fg; return; }
    if (now - t0 < (uint64_t)every * 1000000000ull) return;
    double wall = (double)(now - t0) / 1e9, game = (double)(gt - gt0) / 1e9, ratio = game / wall;
    uint64_t frames = gf - gf0;
    double drawn = (double)(pc - pc0) / wall, shown = (double)(pc - pc0 + fg - fg0) / wall;
    LOG("[speed] %.0f s: game time %.2fx real time%s (%llu game frames, %.1f ms each), %.1f fps drawn, %.1f fps on screen, "
        "clock 30 fps (fixed dt), present interval %d (paced), vsync %s\n", wall, ratio,
        !frames ? " (clock not running: loading / start screen)" : ratio > 1.15 ? " <- FASTER than real time" :
        ratio < 0.85 ? " <- slow motion" : "",
        (unsigned long long)frames, frames ? (double)(gt - gt0) / 1e6 / (double)frames : 0.0, drawn, shown,
        CEUS_VSYNCS_PER_FRAME, vsync);
    t0 = now, gt0 = gt, gf0 = gf, pc0 = pc, fg0 = fg;
}

// Keep Zonith's absolute slots, but repay a small missed deadline over several
// frames. Limit the correction to 0.325 ms per slot so a 1 ms overrun doesn't
// immediately produce a 1 ms short frame. Don't add normal timer jitter to
// every slot. A stall, even inside the wait, restarts from the actual wake.
void pace_present(void) {
    extern __thread uint64_t g_blocked_ns;
    static uint64_t slot, due;
    pace_report();
    uint64_t now = plat_now_ns();
    if (due > now && due - now <= CEUS_FRAME_NS) {
        const uint64_t start = now;
        plat_sleep_until_ns(due);
        now = plat_now_ns();
        g_blocked_ns += now - start;
    } else {
        due = now;
    }
    if (!slot || now < slot || now - slot > 2000000ull) slot = due = now;
    slot += CEUS_FRAME_NS;
    due += CEUS_FRAME_NS - 325000ull;
    if (due < slot) due = slot;
}
