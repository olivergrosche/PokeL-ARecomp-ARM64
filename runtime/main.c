// Ceus entry: load modules, set up the kernel, run nn::init::Start on the main thread.
#include <SDL3/SDL.h>
#include <stdbool.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>

#include "game_addresses.h"
#include "gamelib.h"
#include "paths.h"
#include "settings.h"
#include "hle.h"
#include "kernel.h"
#include "rando.h"
#include "platform.h"
#include "gamebuild.h"  // (gamelib_old_cpu)
#include <stdio.h>
#if defined(__x86_64__) || defined(__i386__)
#include <cpuid.h>
#endif
#ifdef __APPLE__
#include <sys/sysctl.h>
#endif

const char *g_romfs_dir;

// The player's machine at the top of the log: what a slow or broken run report needs first (the CPU runs the
// recompiled game code; the GPU line comes from runtime/nvn/vulkan/device.c). No user or machine names, no paths.
static void cpu_name(char *buf, size_t size) {
    snprintf(buf, size, "unknown CPU");
#if defined(__x86_64__) || defined(__i386__)
    unsigned r[12], top = __get_cpuid_max(0x80000000, NULL);
    if (top >= 0x80000004) {
        for (unsigned i = 0; i < 3; i++) __get_cpuid(0x80000002 + i, &r[4 * i], &r[4 * i + 1], &r[4 * i + 2], &r[4 * i + 3]);
        char s[49];
        memcpy(s, r, 48);
        s[48] = 0;
        char *p = s;
        while (*p == ' ') p++;
        snprintf(buf, size, "%s", p);
    }
#elif defined(__APPLE__)
    size_t n = size;
    if (sysctlbyname("machdep.cpu.brand_string", buf, &n, NULL, 0) != 0) snprintf(buf, size, "Apple CPU");
#else
    FILE *f = fopen("/proc/cpuinfo", "r");
    char line[256];
    while (f && fgets(line, sizeof line, f))
        if (!strncmp(line, "model name", 10) || !strncmp(line, "Model", 5)) {
            char *v = strchr(line, ':');
            if (v) { v += 1 + (v[1] == ' '); v[strcspn(v, "\n")] = 0; snprintf(buf, size, "%s", v); break; }
        }
    if (f) fclose(f);
#endif
}
static void log_system(void) {
    extern const char *rt_version(void);  // runtime/ui/launcher.mm
    char cpu[128], os[160];
    cpu_name(cpu, sizeof cpu);
    plat_os_name(os, sizeof os);
    char feat[96] = "";
#if defined(__x86_64__)
    snprintf(feat, sizeof feat, ", AVX2 %s FMA %s BMI2 %s -> game code for x86-64-%s",
             __builtin_cpu_supports("avx2") ? "yes" : "no", __builtin_cpu_supports("fma") ? "yes" : "no",
             __builtin_cpu_supports("bmi2") ? "yes" : "no", gamelib_old_cpu() ? "v2" : "v3");
#endif
    LOG("[system] Ceus %s | %s | CPU: %s (%d threads%s) | RAM %d GB\n", rt_version(), os, cpu,
        SDL_GetNumLogicalCPUCores(), feat, (SDL_GetSystemRAM() + 512) / 1024);
#ifdef _WIN32
    plat_run_begin();
#endif
}

// rtld normally passes these to nn::init::Start: run every module's init/fini arrays.
static void run_array(Cpu *c, uint64_t arr, uint64_t size) {
    for (uint64_t i = 0; i < size / 8; i++) {
        uint64_t fn = ((uint64_t *)arr)[i];
        if (fn) guest_call(c, fn);
    }
}

// nn::init::Start calls x2 right after nnosInitialize and x3 after nninitStartup, just before
// nnMain: SDK constructors run early, the game's run once nninitStartup has set up its heap.
// rtld runs a module's DT_INIT, which registers it (and its TLS template) with musl via
// __nnmusl_init_dso and then runs its init_array; fall back to the array if there is no DT_INIT.
static void module_init(Cpu *c, Module *m) {
    LOG("init %s (DT_INIT %llx, %llu init_array entries)\n", m->name, m->init, m->init_array_sz / 8);
    if (m->init) guest_call(c, m->init);
    else run_array(c, m->init_array, m->init_array_sz);
}

static void rtld_init_sdk(Cpu *c) { module_init(c, &g_modules[1]); }
static void rtld_init_main(Cpu *c) {  // (the subsdkN first: main depends on them)
    for (int i = 2; i < g_nmodules; i++) module_init(c, &g_modules[i]);
    module_init(c, &g_modules[0]);
}
static void rtld_fini(Cpu *c) { (void)c; LOG("nnMain returned\n"); }

// Claim the guest address range before anything else can map there. The host allocator places
// regions at random addresses in the same window; on a collision, re-exec for a fresh layout.
// CEUS_REEXEC_FORCE=1 (test): the first process skips the reservation once and starts again, as when the range is
// taken (the new process has CEUS_REEXEC set and reserves normally).
#define REEXEC_FORCED "forced by CEUS_REEXEC_FORCE"
__attribute__((constructor(101))) static void reserve_guest_space(void) {
    const char *force = getenv("CEUS_REEXEC_FORCE");
    bool forced = force && *force && strcmp(force, "0") && !getenv("CEUS_REEXEC");
    if (forced) setenv("CEUS_REEXEC_WHY", REEXEC_FORCED, 1);
    else if (plat_reserve_guest(GUEST_LO, GUEST_HI)) return;
    else setenv("CEUS_REEXEC_WHY", "", 0);  // (the platform may have said what holds the range; else nothing more)
    const char *tries = getenv("CEUS_REEXEC");
    int n = tries ? atoi(tries) : 0;
    if (n >= 20) {
        fprintf(stderr, "FATAL: guest address range %llx-%llx is not free\n", GUEST_LO, GUEST_HI);
        exit(1);
    }
    char buf[16];
    snprintf(buf, sizeof buf, "%d", n + 1);
    setenv("CEUS_REEXEC", buf, 1);
    plat_exec(NULL);
    perror("re-exec");
    exit(1);
}

// ------------------------------------------------------------------ boot / in-place reboot
// Switching seeds (or vanilla) and going back to the start screen reboot the game inside this process: the window,
// GPU device, settings and shader caches stay. rt_request_reboot (menu, any thread) makes ui_run return on the
// main thread, which then: stops every guest thread (kernel_stop_threads: each unwinds at its next svc / HLE call /
// wait), resets the renderer (textures, address-keyed caches) and all per-boot host state (RT_ON_RESET hooks:
// services, HLE features, seed data, audio), empties the kernel, wipes guest memory, and boots again.
static _Atomic int g_reboot;
void rt_request_reboot(int kind) {
    LOG("[reboot] requested (%s)\n", kind == RT_REBOOT_TITLE ? "Dittobyte Launcher" : "boot");
    g_reboot = kind;
}
int rt_reboot_requested(void) { return g_reboot; }

// CEUS_REBOOT_AT=<frame>:<seed | vanilla | title>[,...] (test): at that presented frame, switch to the seed /
// vanilla in place, or return to the launcher.
// Frames count on across reboots. Called by the presenter every frame.
void reboot_test_frame(uint64_t frame) {
    static const char *next;
    static int init;
    if (!init) { init = 1; next = getenv("CEUS_REBOOT_AT"); }
    long at;
    char what[128];
    if (!next || !*next || sscanf(next, "%ld:%127[^,]", &at, what) != 2 || (long)frame < at) return;
    next = strchr(next, ',');
    if (next) next++;
    if (!strcmp(what, "title")) { rt_request_reboot(RT_REBOOT_TITLE); return; }
    // (a test run: the next boot's seed without saving it - ceus.ini is the player's choice)
    strlcpy(g_settings.rando_seed, strcmp(what, "vanilla") ? what : "", sizeof g_settings.rando_seed);
    unsetenv("CEUS_RANDO_SEED");
    rt_request_reboot(RT_REBOOT_GAME);
}

#ifdef __APPLE__
extern const ResetFn __start_resets[] __asm__("section$start$__DATA$__rt_reset");
extern const ResetFn __stop_resets[] __asm__("section$end$__DATA$__rt_reset");
#elif defined(__linux__)
extern const ResetFn __start_resets[], __stop_resets[];  // (ELF: defined by the linker)
#else
// PE/COFF: .rst$a < .rst$m (entries, hle.h) < .rst$z (the linker sorts by the text after '$')
__attribute__((section(".rst$a"), used)) static const ResetFn __start_resets[1];
__attribute__((section(".rst$z"), used)) static const ResetFn __stop_resets[1];
#endif

void backend_reset(void);             // renderer: GPU idle, game textures and address-keyed caches dropped
void backend_guest_memory_reset(void);  // renderer: guest memory was replaced (re-wrap the heap)
void backend_clear_window(void);      // a black frame while the game is down
void backend_quit(void);              // quitting: the render thread stopped, the GPU idle, caches kept (before exit())

static void reboot_idle(void) {  // (main thread, while guest threads stop) keep the window alive
    SDL_Event e;
    while (SDL_PollEvent(&e))
        if (e.type == SDL_EVENT_QUIT) { LOG("window closed\n"); backend_quit(); exit(0); }
}

static void teardown(void) {
    uint64_t t0 = plat_now_ns();
    kernel_stop_threads(reboot_idle);
    backend_clear_window();
    backend_reset();
    const ResetFn *start = __start_resets, *stop = __stop_resets;
    __asm__("" : "+r"(start), "+r"(stop));  // separate objects: keep the compiler from reasoning about them
    int n = 0;
    for (const ResetFn *p = start; p < stop; p++)
        if (*p) { (*p)(); n++; }
    kernel_reset();
    if (!plat_reset_guest(GUEST_LO, GUEST_HI)) FATAL("cannot reset guest memory\n");
    backend_guest_memory_reset();
    g_nmodules = 0;
    g_reboot = RT_REBOOT_NONE;
    LOG("[reboot] game torn down in %llums (%d reset hooks)\n", (unsigned long long)((plat_now_ns() - t0) / 1000000), n);
}

static void boot(const char *root) {
    char exefs[1024], romfs[1024], npdm_path[1024];
    snprintf(exefs, sizeof exefs, "%s/exefs", root);
    snprintf(romfs, sizeof romfs, "%s/romfs", root);
    snprintf(npdm_path, sizeof npdm_path, "%s/main.npdm", exefs);
    if (!g_romfs_dir) g_romfs_dir = strdup(romfs);

#ifdef __linux__
    {   // the window and graphics device first (normally made by the start screen or ui_run), so the guest heap can be
        // the driver's memory before any game thread runs (runtime/nvn/vulkan/exec.c backend_guest_heap_prepare)
        extern void ui_window_init(void);
        extern void backend_guest_heap_prepare(bool uses_heap_window);
        ui_window_init();
        // The program ID in g_game_is_la is not set until after kernel_init.
        backend_guest_heap_prepare(game_files_are_la(root));
    }
#endif
    char why[512];
    if (!game_version_select(root, why, sizeof why)) FATAL("%s\n", why);  // (the address table: game_addresses.h)
    if (!gamelib_load(root, why, sizeof why)) FATAL("%s\n", why);
    loader_load(exefs);
    rando_boot();  // the chosen seed's data patches go into the freshly loaded module
    { extern void settings_load(void); settings_load(); }
    kernel_init();
    dispatch_init();

    uint32_t stack_size = 0x100000;
    int prio = 44;
    FILE *f = fopen(npdm_path, "rb");
    if (f) {
        uint8_t meta[0x80];
        if (fread(meta, 1, sizeof meta, f) == sizeof meta && !memcmp(meta, "META", 4)) {
            prio = meta[0xE];
            stack_size = *(uint32_t *)(meta + 0x1C);
            g_system_resource_size = *(uint32_t *)(meta + 0x14);
            uint8_t aci0[0x18];  // the program ID: ACI0 (offset at META+0x70) +0x10
            if (!fseek(f, *(uint32_t *)(meta + 0x70), SEEK_SET) && fread(aci0, 1, sizeof aci0, f) == sizeof aci0 &&
                !memcmp(aci0, "ACI0", 4))
                g_program_id = *(uint64_t *)(aci0 + 0x10);
        }
        fclose(f);
    }
    g_game_is_la = g_program_id == 0x01006BB00C6F0000ull;
    if (!g_game_is_la) LOG("[ceus] Pokémon Legends: Arceus native runtime active\n");
    if (!g_game_is_la) { extern void ceus_cheats_boot(void); ceus_cheats_boot(); }  // (runtime/ceus_cheats.c: code cheats' writes in the image)
    { extern void discord_presence_start(void); discord_presence_start(); }  // (runtime/discord_presence.c: its own thread)
    LOG("main thread: prio %d, stack 0x%x, program 0x%016llx\n", prio, stack_size, (unsigned long long)g_program_id);

    // nn::init::Start(thread_handle, args_region, init_sdk, init_main); newer SDKs (19: Pokémon Legends Z-A) add a
    // third callback, run after nnMain returns (the modules' finalizers: nothing to do here)
    uint64_t start = loader_find_symbol("_ZN2nn4init5StartEmmPFvvES2_");
    if (!start) start = loader_find_symbol("_ZN2nn4init5StartEmmPFvvES2_S2_");
    if (!start) FATAL("nn::init::Start not found\n");
    uint64_t init_fn = hle_register("<rtld_init_sdk>", rtld_init_sdk);
    uint64_t fini_fn = hle_register("<rtld_init_main>", rtld_init_main);
    uint64_t exit_fn = hle_register("<rtld_fini>", rtld_fini);
    KThread *t = kernel_create_main_thread(start, stack_size, prio);
    kernel_run_main(t, t->handle, 0, init_fn, fini_fn, exit_fn);
}

// The log's first line after the log's own: this build and the machine, for bug reports. Nothing that identifies the
// player (platform.h plat_system_info). Once per session: a restart of this process (the start screen re-executing
// itself for the game) appends to the same log and inherits CEUS_INFO_LOGGED.
static void log_startup_info(void) {
    if (getenv("CEUS_INFO_LOGGED")) return;
    setenv("CEUS_INFO_LOGGED", "1", 1);
    extern const char *ceus_version(void);  // runtime/ui/launcher.mm
    PlatSysInfo si = {0};
    plat_system_info(&si);
    char cores[96] = "";
    if (si.cores > 0) {
        int n = snprintf(cores, sizeof cores, " %d cores", si.cores);
        if (si.cores_detail[0]) n += snprintf(cores + n, sizeof cores - n, " (%s)", si.cores_detail);
        if (si.threads > si.cores) snprintf(cores + n, sizeof cores - n, " / %d threads", si.threads);
    } else if (si.threads > 0) snprintf(cores, sizeof cores, " %d threads", si.threads);
    unsigned long long tenths = (si.ram * 10 + (1ull << 29)) >> 30;  // (GB to a tenth; whole when it is: 64 GB, 14.5 GB)
    char ram[32] = "RAM unknown";
    if (si.ram && tenths % 10) snprintf(ram, sizeof ram, "%llu.%llu GB RAM", tenths / 10, tenths % 10);
    else if (si.ram) snprintf(ram, sizeof ram, "%llu GB RAM", tenths / 10);
    fprintf(stderr, "[info] Ceus %s, %s, %s%s, %s%s%s\n", ceus_version(), si.os[0] ? si.os : "unknown OS",
            si.cpu[0] ? si.cpu : "unknown CPU", cores, ram, si.package ? ", " : "", si.package ? si.package : "");
}

// A direct launch hands control to Dittobyte. Never search the current directory or PATH.
static bool start_launcher(const char *path) {
    if (!path) return false;
#ifdef _WIN32
    if (!SDL_isalpha(path[0]) || path[1] != ':' || (path[2] != '\\' && path[2] != '/')) return false;
#else
    if (path[0] != '/') return false;
#endif
    const char *args[] = {path, NULL};
    SDL_Process *launcher = SDL_CreateProcess(args, false);
    if (!launcher) return false;
    SDL_DestroyProcess(launcher);
    return true;
}

static int open_launcher(void) {
    if (start_launcher(getenv("CEUS_LAUNCHER"))) return 0;
    char path[4096] = "";
#ifdef _WIN32
    const char *name = "Recompia.exe";
    if (!plat_exe_path(path, sizeof path)) path[0] = 0;
    char *sep = strrchr(path, '\\');
#else
    const char *name = "Recompia.AppImage";
    const char *app = getenv("APPIMAGE");
    if (app && *app == '/') SDL_strlcpy(path, app, sizeof path);
    else if (!plat_exe_path(path, sizeof path)) path[0] = 0;
    char *sep = strrchr(path, '/');
#endif
    if (sep) {
        // Dittobyte refreshes the marker alongside this executable when it moves or installs an update.
        sep[1] = 0;
        if (SDL_strlcat(path, "Dittobyte.path", sizeof path) < sizeof path) {
            FILE *f = fopen(path, "rb");
            if (f) {
                char target[4096];
                size_t n = fread(target, 1, sizeof target, f);
                fclose(f);
                if (n && n < sizeof target && !memchr(target, 0, n)) {
                    target[n] = 0;
                    const char *base = strrchr(target, '/');
#ifdef _WIN32
                    if (!base) base = strrchr(target, '\\');
#endif
                    if (base && !SDL_strcasecmp(base + 1, name) && start_launcher(target)) return 0;
                }
            }
        }
        sep[1] = 0;
        if (SDL_strlcat(path, name, sizeof path) < sizeof path && start_launcher(path)) return 0;
    }
    const char *url = "https://github.com/Dittobyte/launcher/releases/latest";
    fprintf(stderr, "Start Ceus from Dittobyte Launcher. Download it at %s\n", url);
    if (!SDL_OpenURL(url)) SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Ceus",
        "Start Ceus from Dittobyte Launcher. Download it at https://github.com/Dittobyte/launcher/releases/latest", NULL);
    return 1;
}

int main(int argc, char **argv) {
#if !(defined(_WIN32) && defined(__aarch64__))  // (the ARM64 build has no launcher: it starts the game, GameHub passes no arguments)
    if (argc == 1 && !getenv("DITTOBYTE_LAUNCHER") && !getenv("CEUS_INPUT") &&
        !getenv("CEUS_HOST_INPUT") && !getenv("CEUS_NO_LAUNCHER")) return open_launcher();
#endif

    // The launcher reads JSON or progress from stdout. Do not redirect those commands to the session log.
    enum { PLAY, PREPARE, STATUS, PARTY, DELETE_GAME, CANCEL } mode = PLAY;
    bool rebuild = false;
    const char *root = "extracted";
    static char arg_root[4096];
    const char *game = NULL, *update = NULL, *keys = NULL, *title_keys = NULL;
    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        if (!strcmp(arg, "--prepare")) mode = PREPARE;
        else if (!strcmp(arg, "--status")) mode = STATUS;
        else if (!strcmp(arg, "--party")) mode = PARTY;
        else if (!strcmp(arg, "--cancel-prepare")) mode = CANCEL;
        else if (!strcmp(arg, "--delete-game")) mode = DELETE_GAME;
        else if (!strcmp(arg, "--rebuild")) rebuild = true;
        else if (!strncmp(arg, "--game=", 7)) game = arg + 7;
        else if (!strncmp(arg, "--update=", 9)) update = arg + 9;
        else if (!strncmp(arg, "--keys=", 7)) keys = arg + 7;
        else if (!strncmp(arg, "--title-keys=", 13)) title_keys = arg + 13;
        else if (*arg != '-') root = realpath(arg, arg_root) ? arg_root : arg;
        else if (strcmp(arg, "--play")) { fprintf(stderr, "Unknown Ceus option: %s\n", arg); return 2; }
    }
    if (mode != PLAY && strcmp(root, "extracted")) return 2;
    if (rebuild && mode != PREPARE) return 2;
    if ((mode == DELETE_GAME || mode == CANCEL) && (argc != 2 || !getenv("CEUS_DATA") || !*getenv("CEUS_DATA")))
        return 2;
    rt_detect_launcher_data();
    plat_init(mode != PLAY);
    log_startup_info();
    if (getenv("CEUS_REEXEC")) {  // (reserve_guest_space started this process again)
        const char *why = getenv("CEUS_REEXEC_WHY"), *n = getenv("CEUS_REEXEC");
        if (!why) LOG("[boot] started again (try %s) (CEUS_REEXEC set by the caller)\n", n);
        else if (!strcmp(why, REEXEC_FORCED)) LOG("[boot] started again (try %s): %s\n", n, why);
        else LOG("[boot] started again (try %s): the guest address range was in use%s%s\n", n, *why ? ": " : "", why);
    }
#ifdef _WIN32
    setvbuf(stderr, NULL, _IONBF, 0);  // the Windows CRT treats _IOLBF as full buffering
#else
    setvbuf(stderr, NULL, _IOLBF, 0);
#endif
    // Dittobyte polls these commands during setup. Avoid writing configuration or refreshing prompt assets.
    const char *data = getenv("CEUS_DATA");
    if ((mode == STATUS || mode == PARTY || mode == CANCEL) && data && *data) {
        if (chdir(data) != 0) return 1;
    } else rt_paths_init();
    if (mode == STATUS) {
        extern int launcher_status(const char *root);
        return launcher_status(root);
    }
    if (mode == PARTY) {
        extern int launcher_party(void);
        return launcher_party();
    }
    if (mode == DELETE_GAME) return rt_remove_game_files("extracted") ? 0 : 1;
    if (mode == CANCEL) {
        FILE *marker = fopen(".ceus-cancel", "ab");
        return marker && fclose(marker) == 0 ? 0 : 1;
    }
    log_system();
    if (mode == PREPARE) {
        extern int launcher_prepare(const char *root, const char *game, const char *update, const char *keys,
                                    const char *title_keys);
        if (rebuild) return launcher_prepare(root, NULL, NULL, NULL, NULL);
        return launcher_prepare(root, game, update, keys, title_keys);
    }
    if (!getenv("CEUS_INPUT") && !getenv("CEUS_HOST_INPUT")) {
        extern void launcher_prompts_kick(const char *root);
        launcher_prompts_kick(root);
    }
    for (;;) {
        boot(root);
        int kind = ui_run();
        teardown();
        if (kind == RT_REBOOT_TITLE) return 0;  // Return to the Dittobyte launcher.
    }
}
