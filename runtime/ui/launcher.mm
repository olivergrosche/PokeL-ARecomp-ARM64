// Headless Ceus setup and readiness checks for the Dittobyte launcher.
// The launcher owns the UI and updates. Keep stdout machine-readable for --status and --prepare.
#include <cstdio>
#include <cstring>
#include <SDL3/SDL.h>
#include <ctype.h>
#include <dirent.h>
#include <filesystem>
#include <string>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <vector>
#include <algorithm>
#include <atomic>

extern "C" {
#include "platform.h"
#include "paths.h"
#include "gamebuild.h"
#include "gamelib.h"
#include "romfs_build.h"
#include "settings.h"
#include "input_bind.h"
#include "xbox_attack_layout.h"
}

#ifndef CEUS_VERSION
#define CEUS_VERSION "v0.29.1"
#endif
extern "C" const char *rt_version(void) { return CEUS_VERSION; }
extern "C" const char *ceus_version(void) { return CEUS_VERSION; }

static std::string g_root;  // extracted game: <root>/exefs, <root>/romfs

static bool file_exists(const std::string &p) {
    struct stat st;
    return stat(p.c_str(), &st) == 0;
}

// The main module's build id (false: no such file)
static bool read_build_id(const std::string &main_path, uint8_t id[8]) {
    FILE *f = fopen(main_path.c_str(), "rb");
    if (!f) return false;
    memset(id, 0, 8);
    fseek(f, 0x40, SEEK_SET);
    size_t n = fread(id, 1, 8, f);
    fclose(f);
    return n == 8;
}

static bool build_id_ok(const std::string &main_path) {
    static const uint8_t supported[] = {0xae, 0xe8, 0xf1, 0x50, 0xdd, 0xa1, 0xb5, 0xa8}; // 1.1.1
    uint8_t id[8];
    return read_build_id(main_path, id) && !memcmp(id, supported, sizeof id);
}

static std::string check_copied_files(const std::string &root) {
    if (!build_id_ok(root + "/exefs/main")) return "Missing game or wrong game version";
    if (!file_exists(root + "/romfs.bin") && !file_exists(root + "/romfs")) return "Game data missing";
    return "";
}

// "" = ready to play, else what is wrong
static std::string check_game_files(const std::string &root) {
    std::string why = check_copied_files(root);
    if (why.empty() && !gamelib_present(root.c_str())) return "Game code not built yet";
    return why;
}

extern "C" int launcher_status(const char *root) {
    bool imported = check_copied_files(root).empty();
    bool ready = imported && gamelib_present(root);
    printf("{\"ready\":%s,\"rebuild\":%s}\n", ready ? "true" : "false", imported && !ready ? "true" : "false");
    return 0;
}

static bool is_dir(const std::string &p) {
    struct stat st;
    return stat(p.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

// Pass mixed compressed and uncompressed packages together. ceusimport checks their contents.
static void find_packages(const std::string &dir, int depth, std::vector<std::string> &out) {
    if (depth > 3) return;
    DIR *d = opendir(dir.c_str());
    if (!d) return;
    std::vector<std::string> sub;
    while (struct dirent *e = readdir(d)) {
        std::string n = e->d_name;
        if (n[0] == '.') continue;
        std::string ext = n.size() > 4 ? n.substr(n.size() - 4) : "";
        for (auto &ch : ext) ch = (char)tolower((unsigned char)ch);
        if (is_dir(dir + "/" + n)) sub.push_back(dir + "/" + n);
        else if (ext == ".xci" || ext == ".nsp" || ext == ".xcz" || ext == ".nsz") out.push_back(dir + "/" + n);
    }
    closedir(d);
    std::sort(sub.begin(), sub.end());
    for (auto &s : sub) find_packages(s, depth + 1, out);
}

// The player's keys files, told apart by what is in them, whatever they are named (prod.keys, prod.keys.txt - Windows'
// hidden extensions -, "prod (1).keys", keys.txt...): a file named *.keys / *.key / *.txt (under 1 MB) is
// KEYS_PROD with a header_key line, KEYS_TITLE when its lines are "<rights id> = <title key>" (32 hex digits each).
enum { KEYS_NONE, KEYS_PROD, KEYS_TITLE };
static bool keys_file_name(std::string n) {
    for (auto &ch : n) ch = (char)tolower((unsigned char)ch);
    auto ends = [&](const char *x) { size_t k = strlen(x); return n.size() > k && !n.compare(n.size() - k, k, x); };
    return ends(".keys") || ends(".key") || ends(".txt");
}
static bool hex32(const std::string &s) {
    if (s.size() != 32) return false;
    for (char c : s)
        if (!isxdigit((unsigned char)c)) return false;
    return true;
}
static int keys_kind(const std::string &path) {
    struct stat st;
    if (stat(path.c_str(), &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > (1 << 20)) return KEYS_NONE;
    FILE *f = fopen(path.c_str(), "rb");
    if (!f) return KEYS_NONE;
    std::string s((size_t)st.st_size, 0);
    s.resize(fread(&s[0], 1, s.size(), f));
    fclose(f);
    for (auto &ch : s) ch = (char)tolower((unsigned char)ch);
    if (s.find("header_key") != std::string::npos) return KEYS_PROD;
    int title = 0;
    size_t at = 0;
    while (at < s.size()) {
        size_t end = s.find('\n', at);
        if (end == std::string::npos) end = s.size();
        std::string line;
        for (size_t i = at; i < end; i++)
            if (!isspace((unsigned char)s[i])) line += s[i];
        size_t eq = line.find('=');
        if (eq != std::string::npos && hex32(line.substr(0, eq)) && hex32(line.substr(eq + 1))) title++;
        at = end + 1;
    }
    return title ? KEYS_TITLE : KEYS_NONE;
}

// A keys file of that kind in dir (prod.keys / title.keys first), "" if none. bad: a keys-named file that is neither
// (for the error: the player sees which file was looked at).
static std::string keys_in_dir(const std::string &dir, int kind, std::string *bad) {
    std::string named = dir + (kind == KEYS_PROD ? "/prod.keys" : "/title.keys");
    if (keys_kind(named) == kind) return named;
    DIR *d = opendir(dir.c_str());
    if (!d) return "";
    std::vector<std::string> names;
    while (struct dirent *e = readdir(d))
        if (e->d_name[0] != '.' && keys_file_name(e->d_name)) names.push_back(e->d_name);
    closedir(d);
    std::sort(names.begin(), names.end());
    for (auto &n : names) {
        int k = keys_kind(dir + "/" + n);
        if (k == kind) return dir + "/" + n;
        if (k == KEYS_NONE && bad && bad->empty()) *bad = n;
    }
    return "";
}

// Limit automatic key discovery to the selected directory.
static std::string find_keys(const std::string &src, std::string *bad) {
    std::vector<std::string> stack = {src, src + "/keys"};
    for (int depth = 0; depth < 3; depth++) {
        std::vector<std::string> next;
        for (auto &dir : stack) {
            std::string k = keys_in_dir(dir, KEYS_PROD, bad);
            if (!k.empty()) return k;
            DIR *d = opendir(dir.c_str());
            if (!d) continue;
            while (struct dirent *e = readdir(d)) {
                std::string n = e->d_name;
                if (n[0] != '.' && is_dir(dir + "/" + n)) next.push_back(dir + "/" + n);
            }
            closedir(d);
        }
        std::sort(next.begin(), next.end());
        stack.swap(next);
    }
    return "";
}

// title.keys (only needed for packages without their tickets): next to prod.keys or in the picked folder
static std::string find_title_keys(const std::string &src, const std::string &prod) {
    std::string dir = prod.substr(0, prod.find_last_of("/\\"));
    std::string k = keys_in_dir(dir, KEYS_TITLE, NULL);
    return k.empty() ? keys_in_dir(src, KEYS_TITLE, NULL) : k;
}

static bool cancelled() { return file_exists(".ceus-cancel"); }
static void prep_line(double f, const char *what) {
    // A large extracted dump can report every individual file. Avoid flooding the launcher's event queue.
    static uint64_t last;
    uint64_t now = SDL_GetTicksNS();
    if (last && f > 0 && f < 1 && now - last < 100000000) return;
    last = now;
    printf("progress %.3f %s\n", f < 0 ? 0 : f > 1 ? 1 : f, what);
    fflush(stdout);
}

// ceusimport (tools/ceusimport, shipped as ceusimport/ceusimport.exe) writes <root>/exefs, romfs.bin, aoc/; its progress
// lines ("progress <done> <total>") go to the bar, its last line is the reason when it fails
static bool import_packages(const std::string &dest, const std::vector<std::string> &pkgs, const std::string &keys, const std::string &title_keys,
                            std::string &err) {
    char tool[1100];
    if (!rt_resource("ceusimport/ceusimport" PLAT_EXE_SUFFIX, "build/ceusimport/ceusimport" PLAT_EXE_SUFFIX,
                     tool, sizeof tool)) {
        err = "the game file importer is missing from this copy of Ceus";
        return false;
    }
    std::string log = g_root + "/import.log";
    std::vector<const char *> argv = {tool};
    if (!title_keys.empty()) argv.push_back("--title-keys"), argv.push_back(title_keys.c_str());
    argv.push_back(keys.c_str());
    argv.push_back(dest.c_str());
    for (auto &p : pkgs) argv.push_back(p.c_str());
    argv.push_back(NULL);
    PlatProc p = plat_spawn(argv.data(), log.c_str(), false);
    if (!p) { err = "the game file importer didn't start"; return false; }
    int r;
    char last[512] = "";
    for (;;) {
        r = plat_proc_wait(p, false);
        FILE *f = fopen(log.c_str(), "rb");
        if (f) {  // the newest progress line
            char buf[4096];
            fseek(f, 0, SEEK_END);
            long size = ftell(f);
            fseek(f, size > (long)sizeof buf - 1 ? size - (long)sizeof buf + 1 : 0, SEEK_SET);
            size_t k = fread(buf, 1, sizeof buf - 1, f);
            fclose(f);
            buf[k] = 0;
            while (k && (buf[k - 1] == '\n' || buf[k - 1] == '\r')) buf[--k] = 0;
            char *nl = strrchr(buf, '\n');
            snprintf(last, sizeof last, "%s", nl ? nl + 1 : buf);
            unsigned long long d, t;
            const char *pl = NULL;
            for (const char *q = strstr(buf, "progress "); q; q = strstr(q + 1, "progress ")) pl = q;
            if (pl && sscanf(pl, "progress %llu %llu", &d, &t) == 2 && t)
                prep_line(0.25 * (double)d / (double)t, "Reading your game files");
        }
        if (r >= 0) break;
        if (cancelled()) {
            plat_proc_kill(p);
            err = "Setup cancelled.";
            return false;
        }
        SDL_Delay(100);
    }
    fprintf(stderr, "[setup] ceusimport: exit %d, %s\n", r, last);
    if (r != 0) {
        err = !strncmp(last, "error: ", 7) ? last + 7 : last;
        return false;
    }
    remove(log.c_str());
    return true;
}


// Optional controller prompt generation. Bundled prompts are used by default.
#define PROMPTS_VERSION "4-xbox1"
static std::atomic<bool> g_prompts_busy{false};
static PlatProc g_prompts_proc;  // (the one left running: a newer rebind ends it and starts over)
static std::string prompts_stamp(void) {
    uint64_t h = 0xcbf29ce484222325ull;
    auto mix = [&](const void *p, size_t n) {
        for (size_t i = 0; i < n; i++) h = (h ^ ((const uint8_t *)p)[i]) * 0x100000001b3ull;
    };
    mix(g_bind_pad, sizeof g_bind_pad);
    mix(g_bind_key, sizeof g_bind_key);
    // An imported/replaced game must regenerate its private resources too, even
    // when bindings did not change. Runtime still verifies the actual source bytes.
    for (const char *name : {"/romfs.bin", "/exefs/main"}) {
        struct stat sb;
        uint64_t identity[2] = {0, 0};
        if (!stat((g_root + name).c_str(), &sb)) identity[0] = sb.st_size, identity[1] = sb.st_mtime;
        mix(identity, sizeof identity);
    }
    uint8_t build_id[32] = {0};  // NSO build ID: updates with preserved size/mtime must not reuse old assets
    if (FILE *f = fopen((g_root + "/exefs/main").c_str(), "rb")) {
        if (!fseek(f, 0x40, SEEK_SET)) fread(build_id, 1, sizeof build_id, f);
        fclose(f);
    }
    mix(build_id, sizeof build_id);
    char s[48];
    snprintf(s, sizeof s, "%s-%016llx", PROMPTS_VERSION, (unsigned long long)h);
    return s;
}
// a marker file holding this stamp, and (textures/prompts.tried: "<stamp> <tries>") its count
static bool prompts_marked(const char *path, int *tries = NULL) {
    FILE *f = fopen(path, "rb");
    if (!f) return false;
    char v[48] = "";
    int n = 0;
    bool ok = fscanf(f, "%47s %d", v, &n) >= (tries ? 2 : 1) && prompts_stamp() == v;
    fclose(f);
    if (tries) *tries = ok ? n : 0;
    return ok;
}
// A negative preparation is remembered only for this game/helper stamp. An
// unsupported layout must not make every launch redraw all controller icons.
static bool xbox_layout_wanted(void) {
    int ready = 0;
    if (!prompts_marked(XBOX_ATTACK_STATUS, &ready)) return true;
    if (!ready) return false;
    if (ready != 1) return true;
    uint8_t bytes[XBOX_ATTACK_METADATA_SIZE];
    XboxAttackResource xr;
    FILE *f = fopen(XBOX_ATTACK_METADATA, "rb");
    if (!f) return true;
    bool ok = fread(bytes, 1, sizeof bytes, f) == sizeof bytes && fgetc(f) == EOF && !ferror(f) &&
              xbox_attack_resource(bytes, sizeof bytes, &xr);
    fclose(f);
    struct stat sb;
    return !ok || stat(XBOX_ATTACK_HOST, &sb) || (uint64_t)sb.st_size != xr.arc_size;
}
static bool prompts_tool_on(void) {
    const char *e = getenv("CEUS_PROMPTS");
    return e && *e && strcmp(e, "0");
}
// (3 tries: a game closed before ceusprompts is done may end it with the process)
static bool prompts_wanted(void) {
    if (!prompts_tool_on()) return false;
    char tool[1100];
    int tries = 0;
    prompts_marked("textures/prompts.tried", &tries);
    return rt_resource("ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, "build/helper/ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, tool, sizeof tool) &&
           file_exists(g_root + "/romfs.bin") && !prompts_marked("textures/prompts/.made") && tries < 3;
}
// wait: until made (the setup), else started and left running (a boot, a rebind)
static bool make_prompts(bool wait) {
    char tool[1100];
    if (!prompts_tool_on()) return false;
    if (g_prompts_busy.exchange(true)) return false;
    if (!rt_resource("ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, "build/helper/ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, tool, sizeof tool)) {
        g_prompts_busy = false;
        return false;
    }
    if (g_prompts_proc && plat_proc_wait(g_prompts_proc, false) < 0) plat_proc_kill(g_prompts_proc);  // (made for old bindings)
    g_prompts_proc = 0;
    mkdir("textures", 0755);
    std::string stamp = prompts_stamp();
    int tries = 0;
    prompts_marked("textures/prompts.tried", &tries);
    if (FILE *f = fopen("textures/prompts.tried", "wb")) fprintf(f, "%s %d", stamp.c_str(), tries + 1), fclose(f);
    std::string romfs = g_root + "/romfs.bin";
    const char *ini = getenv("CEUS_SETTINGS");  // (as runtime/settings.c: the bindings the icons name)
    if (!ini || !*ini) ini = "ceus.ini";
    const char *argv[] = {tool, "--romfs", romfs.c_str(), "--settings", ini, "--mods", "mods", "--out", "textures/prompts",
                          "--install", stamp.c_str(), NULL};
    PlatProc p = plat_spawn(argv, "textures/prompts.log", false);
    if (!wait || !p) {
        fprintf(stderr, "[setup] button icons: %s\n", p ? "being made (ceusprompts, textures/prompts.log)" : "ceusprompts didn't start");
        g_prompts_proc = p;
        g_prompts_busy = false;
        return p != 0;
    }
    int r = plat_proc_wait(p, true);
    fprintf(stderr, "[setup] button icons: %s (ceusprompts exit %d; textures/prompts.log)\n", r == 0 ? "made" : "not made", r);
    g_prompts_busy = false;
    return r == 0;
}
// The Xbox battle layout (only with its option on): ceusprompts takes the one battle archive out of the game into
// mods/_XboxAttackLayout before the game mounts the RomFS. Only that archive, not the icons: a second or two.
static void xbox_layout_before_play(void) {
    if (!g_settings.xbox_attack_layout || !xbox_layout_wanted()) return;
    char tool[1100];
    if (!rt_resource("ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, "build/helper/ceusprompts/ceusprompts" PLAT_EXE_SUFFIX, tool, sizeof tool) ||
        !file_exists(g_root + "/romfs.bin"))
        return;
    mkdir("textures", 0755);
    std::string stamp = prompts_stamp(), romfs = g_root + "/romfs.bin";
    const char *argv[] = {tool, "--romfs", romfs.c_str(), "--mods", "mods", "--install", stamp.c_str(),
                          "--xbox-attack-layout-only", NULL};
    PlatProc p = plat_spawn(argv, "textures/xbox-layout.log", false);
    int r = p ? plat_proc_wait(p, true) : -1;
    fprintf(stderr, "[setup] Xbox battle layout: %s (ceusprompts exit %d; textures/xbox-layout.log)\n",
            r == 0 ? "prepared" : "not prepared", r);
}
// runtime/main.c, a set-up copy booting straight into the game: the icons made in the background if they never were,
// or were made for other bindings
extern "C" void launcher_prompts_kick(const char *root) {
    g_root = root;
    settings_load();  // (the bindings: the boot loads them later, runtime/main.c boot)
    xbox_layout_before_play();
    if (prompts_wanted()) make_prompts(false);
}
// runtime/ui/controls_ui.mm, a binding changed (ceus.ini saved): the icons made again for it, from the next start
extern "C" void launcher_prompts_refresh(void) {
    if (!g_root.empty() && prompts_wanted()) make_prompts(false);
}


// Import into a new directory so an invalid dump or cancellation leaves the previous game playable.
// In particular, the importer must never write through hard links to a player's original extracted dump.
namespace fs = std::filesystem;
static bool install_files(const std::string &staged, std::string &err) {
    if (!check_copied_files(staged).empty()) {
        err = "Select Pokémon Legends: Arceus with update 1.1.1 (v262144).";
        return false;
    }
    if (cancelled()) { err = "Setup cancelled."; return false; }
    std::vector<std::string> replaced, installed;
    std::error_code ec;
    const fs::path src = fs::u8path(staged), dst = fs::u8path(g_root);
    for (const char *name : {"exefs", "romfs", "romfs.bin"}) {
        if (fs::exists(dst / name, ec)) {
            fs::rename(dst / name, src / (std::string("old-") + name), ec);
            if (ec) break;
            replaced.emplace_back(name);
        }
        if (fs::exists(src / name, ec)) {
            fs::rename(src / name, dst / name, ec);
            if (ec) break;
            installed.emplace_back(name);
        }
        if (ec) break;
    }
    if (!ec) return true;
    err = "Cannot replace the installed game files: " + ec.message();
    for (const auto &name : installed) fs::rename(dst / name, src / name, ec);
    for (const auto &name : replaced) fs::rename(src / ("old-" + name), dst / name, ec);
    return false;
}

static void copy_progress(uint64_t done, uint64_t total) {
    if (total) prep_line(0.25 * (double)done / (double)total, "Copying the game files");
}

static void prep_build_progress(double f, const char *step) { prep_line(0.25 + 0.7 * f, step ? step : "Compiling the game code"); }

extern "C" int launcher_prepare(const char *root, const char *game, const char *update, const char *keys,
                                const char *title_keys) {
    g_root = root;
    if (g_root != "extracted") {
        puts("Setup requires the Ceus data directory.");
        return 2;
    }
    settings_load();
    remove(".ceus-cancel");
    const bool rebuild = !game || !*game;
    if (rebuild && !check_copied_files(g_root).empty()) {
        puts("Select the folder containing your game, update and prod.keys.");
        return 2;
    }
    if (!rebuild) {
        std::vector<std::string> pkgs;
        std::string prod = keys ? keys : "", src = game;
        const bool extracted = is_dir(src + "/exefs") && is_dir(src + "/romfs");
        if (extracted) {
            if (!build_id_ok(src + "/exefs/main")) {
                puts("Select Pokémon Legends: Arceus with update 1.1.1 (v262144).");
                return 4;
            }
        } else {
            if (is_dir(src)) {
                find_packages(src, 0, pkgs);
                if (pkgs.empty()) {
                    puts("No .nsp, .xci, .nsz or .xcz files found.");
                    return 2;
                }
                std::sort(pkgs.begin(), pkgs.end());
                if (prod.empty()) prod = find_keys(src, nullptr);
            } else {
                pkgs.emplace_back(src);
            }
            if (update && *update) pkgs.emplace_back(update);
            if (prod.empty()) {
                puts("Include prod.keys in your game folder or pass --keys=<path>.");
                return 2;
            }
        }
        mkdir(g_root.c_str(), 0755);
        std::error_code ec;
        const auto expected = fs::current_path(ec) / "extracted";
        if (ec || fs::canonical(g_root, ec) != expected || ec) {
            puts("The installed game must be in the Ceus data directory.");
            return 3;
        }
        std::string staged = g_root + "/.ceus-import-" + std::to_string(SDL_GetTicksNS());
        if (mkdir(staged.c_str(), 0755)) {
            puts("Cannot create a temporary folder in the Ceus data directory.");
            return 3;
        }
        std::string err;
        bool ok;
        if (extracted) {
            prep_line(0, "Copying the game files");
            ok = romfs_copy_tree((src + "/exefs").c_str(), (staged + "/exefs").c_str(), nullptr) &&
                 romfs_copy_tree((src + "/romfs").c_str(), (staged + "/romfs").c_str(), copy_progress);
            if (!ok) err = "Cannot copy the extracted game files.";
        } else {
            prep_line(0, "Reading your game files");
            ok = import_packages(staged, pkgs, prod, title_keys && *title_keys ? title_keys : find_title_keys(src, prod), err);
        }
        if (ok) ok = install_files(staged, err);
        if (ok || (!file_exists(staged + "/old-exefs") && !file_exists(staged + "/old-romfs") &&
                   !file_exists(staged + "/old-romfs.bin"))) plat_remove_tree(staged.c_str());
        if (!ok) {
            printf("Setup failed: %s\n", err.c_str());
            return cancelled() ? 7 : 3;
        }
    }
    prep_line(0.25, "Compiling the game code");
    int cores = SDL_GetNumLogicalCPUCores(), ram_gb = SDL_GetSystemRAM() / 1024;
    int ram_jobs = ram_gb >= 4 ? (ram_gb - 2) / 2 : 1, jobs = cores < ram_jobs ? cores : ram_jobs;
    if (jobs < 1) jobs = 1;
    if (jobs > 10) jobs = 10;
    GameBuildOpts o = {prep_build_progress, jobs, cancelled};
    char why[512] = "";
    if (!gamebuild_run(g_root.c_str(), &o, why, sizeof why)) {
        if (cancelled()) { puts("Compilation cancelled."); return 7; }
        printf("The game code didn't build: %s. Check logs/setup.log and make sure about 4 GB are free.\n",
               why[0] ? why : "build failed");
        return 5;
    }
    std::string missing = check_game_files(g_root);
    if (!missing.empty()) {
        printf("The game files are incomplete: %s\n", missing.c_str());
        return 6;
    }
    if (prompts_wanted()) { prep_line(0.97, "Drawing the button icons"); make_prompts(true); }
    prep_line(1, "Ready to play");
    return 0;
}

// Current party metadata for the launcher. No save data is written.
struct PartyMon { int species, form, level; bool egg, shiny; std::string name; };
static std::vector<PartyMon> g_party;

struct SaveXs {  // the blocks' xorshift32 stream: bytes LSB first, the state advanced popcount(key) times first
    uint32_t s;
    int c = 0;
    static uint32_t adv(uint32_t s) { s ^= s << 2; s ^= s >> 15; s ^= s << 13; return s; }
    explicit SaveXs(uint32_t key) : s(key) { for (int i = __builtin_popcount(key); i > 0; i--) s = adv(s); }
    uint8_t next(void) {
        uint8_t r = (uint8_t)(s >> (c * 8));
        if (c == 3) s = adv(s), c = 0;
        else c++;
        return r;
    }
    uint32_t next32(void) { uint32_t v = next(); v |= next() << 8; v |= next() << 16; return v | (uint32_t)next() << 24; }
};

static uint32_t rd32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

static bool party_block(std::vector<uint8_t> &p, std::vector<uint8_t> &out) {
    static const uint8_t pad[0x7F] = {
        0xA0, 0x92, 0xD1, 0x06, 0x07, 0xDB, 0x32, 0xA1, 0xAE, 0x01, 0xF5, 0xC5, 0x1E, 0x84, 0x4F, 0xE3, 0x53, 0xCA, 0x37,
        0xF4, 0xA7, 0xB0, 0x4D, 0xA0, 0x18, 0xB7, 0xC2, 0x97, 0xDA, 0x5F, 0x53, 0x2B, 0x75, 0xFA, 0x48, 0x16, 0xF8, 0xD4,
        0x8A, 0x6F, 0x61, 0x05, 0xF4, 0xE2, 0xFD, 0x04, 0xB5, 0xA3, 0x0F, 0xFC, 0x44, 0x92, 0xCB, 0x32, 0xE6, 0x1B, 0xB9,
        0xB1, 0x2E, 0x01, 0xB0, 0x56, 0x53, 0x36, 0xD2, 0xD1, 0x50, 0x3D, 0xDE, 0x5B, 0x2E, 0x0E, 0x52, 0xFD, 0xDF, 0x2F,
        0x7B, 0xCA, 0x63, 0x50, 0xA4, 0x67, 0x5D, 0x23, 0x17, 0xC0, 0x52, 0xE1, 0xA6, 0x30, 0x7C, 0x2B, 0xB6, 0x70, 0x36,
        0x5B, 0x2A, 0x27, 0x69, 0x33, 0xF5, 0x63, 0x7B, 0x36, 0x3F, 0x26, 0x9B, 0xA3, 0xED, 0x7A, 0x53, 0x00, 0xA4, 0x48,
        0xB3, 0x50, 0x9E, 0x14, 0xA0, 0x52, 0xDE, 0x7E, 0x10, 0x2B, 0x1B, 0x77, 0x6E};
    static const int width[18] = {0, 0, 0, 1, 0, 0, 0, 0, 1, 2, 4, 8, 1, 2, 4, 8, 4, 8};  // (types 8..17: numbers)
    if (p.size() < 64) return false;
    size_t n = p.size() - 32;
    for (size_t i = 0; i < n; i++) p[i] ^= pad[i % 0x7F];
    for (size_t o = 0; o + 5 <= n;) {
        uint32_t key = rd32(&p[o]);
        o += 4;
        SaveXs x(key);
        uint8_t t = p[o++] ^ x.next();
        uint64_t size;
        if (t == 1 || t == 2) continue;  // (a bool: no data)
        if (t == 4) {  // an object
            if (o + 4 > n) return false;
            size = rd32(&p[o]) ^ x.next32(), o += 4;
        } else if (t == 5) {  // an array of numbers
            if (o + 5 > n) return false;
            uint32_t cnt = rd32(&p[o]) ^ x.next32();
            uint8_t sub = p[o + 4] ^ x.next();
            o += 5;
            if (sub >= 18 || !width[sub]) return false;
            size = (uint64_t)cnt * width[sub];
        } else if (t < 18 && width[t]) size = width[t];
        else return false;  // (a type this doesn't know: the rest can't be walked)
        if (o + size > n) return false;
        if (key == 0x3AA1A9AD) {
            out.resize(size);
            for (uint64_t i = 0; i < size; i++) out[i] = p[o + i] ^ x.next();
            return true;
        }
        o += size;
    }
    return false;
}

static void party_decrypt(uint8_t *d) {  // one slot's first 0x158 bytes, in place
    static const uint8_t pos[96] = {0, 1, 2, 3, 0, 1, 3, 2, 0, 2, 1, 3, 0, 3, 1, 2, 0, 2, 3, 1, 0, 3, 2, 1, 1, 0, 2, 3, 1, 0,
                                    3, 2, 2, 0, 1, 3, 3, 0, 1, 2, 2, 0, 3, 1, 3, 0, 2, 1, 1, 2, 0, 3, 1, 3, 0, 2, 2, 1, 0, 3,
                                    3, 1, 0, 2, 2, 3, 0, 1, 3, 2, 0, 1, 1, 2, 3, 0, 1, 3, 2, 0, 2, 1, 3, 0, 3, 1, 2, 0, 2, 3,
                                    1, 0, 3, 2, 1, 0};
    uint32_t ec = rd32(d), seed = ec;
    for (int i = 8; i < 0x158; i += 2) {
        if (i == 0x148) seed = ec;  // (the party stats: their own run from the same seed)
        seed = 0x41C64E6D * seed + 0x6073;
        uint16_t v = (uint16_t)(d[i] | d[i + 1] << 8) ^ (uint16_t)(seed >> 16);
        d[i] = (uint8_t)v, d[i + 1] = (uint8_t)(v >> 8);
    }
    uint8_t src[0x140];
    memcpy(src, d + 8, sizeof src);
    int sv = (int)((ec >> 13) & 31) % 24;
    for (int b = 0; b < 4; b++) memcpy(d + 8 + 0x50 * b, src + 0x50 * pos[sv * 4 + b], 0x50);
}

static void party_load(void) {
    g_party.clear();
    // (the save the game plays: CEUS_SAVE_DIR, as runtime/services/fs.c, else the data root's - the panel showed
    // another team than the one played when a run pointed the game at a copy)
    const char *sd = getenv("CEUS_SAVE_DIR");
    std::string main_path = sd && *sd ? std::string(sd) + "/save_0/main" : std::string("save/save_0/main");
    FILE *f = fopen(main_path.c_str(), "rb");
    if (!f) return;
    std::vector<uint8_t> p, blk;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (size > 0 && size < (64 << 20)) {
        p.resize(size);
        if (fread(p.data(), 1, size, f) != (size_t)size) p.clear();
    }
    fclose(f);
    if (!party_block(p, blk)) {
        if (!p.empty()) fprintf(stderr, "[launcher] team: no party in %s\n", main_path.c_str());
        return;
    }
    for (size_t i = 0; i + 0x158 <= blk.size() && i < 6 * 0x1E0; i += 0x1E0) {
        uint8_t d[0x158];
        memcpy(d, &blk[i], sizeof d);
        if (!rd32(d)) continue;  // (an empty slot)
        party_decrypt(d);
        PartyMon m;
        m.species = d[8] | d[9] << 8, m.form = d[0x24], m.level = d[0x148];
        m.egg = rd32(d + 0x8C) >> 30 & 1;
        uint32_t pid = rd32(d + 0x1C), id = rd32(d + 0x0C);
        m.shiny = ((pid >> 16) ^ (pid & 0xFFFF) ^ (id >> 16) ^ (id & 0xFFFF)) < 16;
        for (int k = 0; k < 13; k++) {  // the nickname (the species' name when not nicknamed), UTF-16 -> UTF-8
            unsigned c = d[0x58 + 2 * k] | d[0x59 + 2 * k] << 8;
            if (!c) break;
            if (c < 0x80) m.name += (char)c;
            else if (c < 0x800) m.name += (char)(0xC0 | c >> 6), m.name += (char)(0x80 | (c & 63));
            else m.name += (char)(0xE0 | c >> 12), m.name += (char)(0x80 | (c >> 6 & 63)), m.name += (char)(0x80 | (c & 63));
        }
        if (m.species <= 0 || m.species > 1025 || m.level > 100) continue;  // (not a Pokémon: a format this misreads)
        g_party.push_back(m);
    }
}

extern "C" int launcher_party(void) {
    party_load();
    printf("{\"party\":[");
    bool first = true;
    for (const auto &m : g_party) {
        printf("%s{\"species\":%d,\"form\":%d,\"level\":%d,\"shiny\":%s,\"egg\":%s,\"name\":\"",
               first ? "" : ",", m.species, m.form, m.level, m.shiny ? "true" : "false", m.egg ? "true" : "false");
        first = false;
        for (unsigned char c : m.name) {
            if (c == '"' || c == '\\') putchar('\\');
            if (c < 32) printf("\\u%04x", c);
            else putchar(c);
        }
        printf("\"}");
    }
    puts("]}");
    return 0;
}
