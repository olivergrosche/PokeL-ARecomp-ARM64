// Run the production boot path and cache reader without a GPU or game files.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "settings.h"
#include "nvn/shader_prep.h"

bool bind_settings_load(const char *key, const char *val) { return false; }
void bind_settings_save(FILE *file) {}
int SDL_GetNumLogicalCPUCores(void) { return 8; }
int SDL_GetSystemRAM(void) { return 16384; }
const char *ceus_version(void) { return "test"; }
void menu_notice(const char *text, int seconds) {}
int fs_romfs_list(void (*cb)(const char *, uint64_t, uint64_t, void *), void *ud) { return 0; }
long long fs_romfs_pread(void *dst, uint64_t size, uint64_t off) { abort(); }
size_t rt_lz4_decompress(const uint8_t *src, size_t srclen, uint8_t *dst, size_t dstlen) { abort(); }

static int begins, ends, submitted, pending, cancel, cancel_after_one, local;
bool renderer_prepare_begin(void) { begins++; return true; }
bool renderer_prepare(const ShaderRec *r, const ShaderBlob *vs, const ShaderBlob *fs) {
    assert(vs->size == 8 && !memcmp(vs->code, &r->vs, 8));
    if (r->kind == 'G') assert(fs->size == 8 && !memcmp(fs->code, &r->fs, 8));
    if (r->samplers[3]) local++;
    submitted++;
    pending = 3;
    if (cancel_after_one) cancel = 1;
    return true;
}
int renderer_prepare_pending(void) { return pending ? pending-- : 0; }
void renderer_prepare_end(void) { assert(!pending); ends++; }

static void stage(FILE *f, uint64_t hash) {
    ShaderCodeHdr h = {hash, 8, 8, 0, 0};
    assert(fwrite(&h, sizeof h, 1, f) == 1 && fwrite(&hash, 8, 1, f) == 1);
}

int main(int argc, char **argv) {
    assert(argc == 4);
    settings_load();
    g_gpu_vendor = (unsigned)strtoul(argv[1], NULL, 16);
    int preload = atoi(argv[2]);
    cancel_after_one = !strcmp(argv[3], "cancel");
    bool cold = !strcmp(argv[3], "cold");
    FILE *f = fopen(SHADER_CODE_FILE, "wb");
    assert(f);
    char *data = strdup(shader_prep_shipped_list());
    int total = 0;
    ShaderRec extra = {0};
    for (char *line = strtok(data, "\n"); line; line = strtok(NULL, "\n")) {
        ShaderRec r;
        assert(shader_rec_parse(line, &r));
        char roundtrip[2048];
        shader_rec_format(&r, roundtrip, sizeof roundtrip);
        assert(!strcmp(line, roundtrip));
        if (!cold) {
            stage(f, r.vs);
            if (r.kind == 'G') stage(f, r.fs);
        }
        if (r.kind == 'G') extra = r;
        total++;
    }
    free(data);
    fclose(f);
    assert(total && extra.vs);
    for (int i = 0; i < 4; i++) extra.samplers[i] = UINT32_MAX - i;
    char line[2048];
    shader_rec_format(&extra, line, sizeof line);
    ShaderRec parsed;
    assert(shader_rec_parse(line, &parsed) && !memcmp(extra.samplers, parsed.samplers, sizeof extra.samplers));
    assert(!shader_rec_parse("G vs=1 fs=2 samplers=1,2,3", &parsed));
    f = fopen("cache/shader_seen.txt", "wb");
    assert(f);
    fputs(line, f);  // no trailing newline, as after an interrupted write
    fclose(f);
    if (cancel_after_one) {
        shader_prep_run("romfs", NULL, &cancel);
        assert(cancel && submitted == 1);
    } else {
        shader_prep_boot("romfs");
        assert(submitted == (preload && !cold ? total + 1 : 0));
        assert(local == (preload && !cold));
    }
    assert(begins == preload && ends == begins && !pending);
    printf("%d shipped records, %d queued, %d local, %d outstanding\n", total, submitted, local, pending);
}
