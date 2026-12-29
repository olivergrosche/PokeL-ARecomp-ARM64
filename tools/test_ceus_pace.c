// Simulate Ceus's NVN presentation path with a deterministic timer and no GPU.
// Skip import registration so the compiler can discard unrelated NVN entry points.
#include <assert.h>
#include "../runtime/nvn/nvn.h"
#undef NVN
#define NVN(name) static void name(Cpu *c)
#include "../runtime/nvn/objects.c"

extern bool rt_ceus_is_60fps(void);
extern uint64_t rt_ceus_frame_dt_ns(uint32_t slot, uint64_t default_ns);

Settings g_settings;
__thread uint64_t g_blocked_ns;
static uint64_t now = 1000000000ull, oversleep, presents;
uint64_t plat_now_ns(void) { return now; }
void plat_sleep_until_ns(uint64_t t) { assert(t > now); now = t + oversleep; }
const char *settings_res_name(int mode) { (void)mode; return "test"; }
uint64_t renderer_present_count(void) { return presents; }
uint64_t rq_current_item(void) { return 0; }
uint64_t renderer_fence_seq(void) { return presents; }
void backend_present(NvnTexture *tex) { (void)tex; ++presents; }
void backend_texture_destroyed(NvnTexture *tex) { (void)tex; }

static uint64_t texture, window;
static void present(uint64_t work, uint64_t late, uint64_t expected) {
    Cpu cpu = {0};
    cpu.x[1] = (uintptr_t)&window;
    const uint64_t before = now, count = presents, blocked = g_blocked_ns;
    now += work;
    oversleep = late;
    nvnQueuePresentTexture(&cpu);
    assert(presents == count + 1);
    assert(now - before == expected);
    assert(g_blocked_ns - blocked == expected - work);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    const int interval = atoi(argv[1]);
    const uint64_t step = 33333334ull;
    assert(CEUS_VSYNCS_PER_FRAME == 2);
    assert(!rt_ceus_is_60fps());
    for (int slot = 0; slot < 4; ++slot) {
        assert(rt_ceus_frame_dt_ns(slot, 0) == step);
        assert(rt_ceus_frame_dt_ns(slot, 16666667ull) == step);
        assert(rt_ceus_frame_dt_ns(slot, step) == step);
    }

    Cpu cpu = {0};
    uint64_t builder[5] = {0}, textures[] = {(uintptr_t)&texture};
    cpu.x[0] = (uintptr_t)builder;
    nvnWindowBuilderSetDefaults(&cpu);
    cpu.x[1] = interval;
    nvnWindowBuilderSetPresentInterval(&cpu);
    nvnWindowBuilderGetPresentInterval(&cpu);
    assert(cpu.x[0] == 2);
    builder[2] = 1;
    builder[3] = (uintptr_t)textures;
    builder[4] = (uint32_t)interval;  // even a malformed builder must not bypass the cap
    cpu.x[0] = (uintptr_t)&window;
    cpu.x[1] = (uintptr_t)builder;
    nvnWindowInitialize(&cpu);
    assert(HOST(NvnWindow, &window)->interval == 2);
    cpu.x[0] = (uintptr_t)&window;
    cpu.x[1] = interval;
    nvnWindowSetPresentInterval(&cpu);
    nvnWindowGetPresentInterval(&cpu);
    assert(cpu.x[0] == 2);

    present(0, 0, 0);
    for (int mode = 0; mode < 3; ++mode) {
        g_settings.vsync = mode;
        const uint64_t start = now;
        for (int i = 0; i < 300; ++i) {
            present(1000000, 300000, step + 300000);
            present(1000000, 300000, step);
            present(1000000, 0, step - 300000);
            present(step + 1000000, 0, step + 1000000);
            for (int j = 0; j < 3; ++j) present(1000000, 0, step - 325000);
            present(1000000, 0, step - 25000);
        }
        assert(now - start == 2400 * step);
        for (int i = 0; i < 10; ++i) {
            present(0, step - 1, step * 2 - 1);  // preempted inside timer wait
            present(0, 0, step);
            present(250000000, 0, 250000000);    // shader or loading stall
            present(0, 0, step);
        }
    }
    free((void *)(uintptr_t)window);
    printf("Ceus interval %d: all three VSync modes passed (%llu presents)\n", interval, (unsigned long long)presents);
    return 0;
}
