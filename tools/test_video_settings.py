"""Exercise Ceus video settings and cheat migration in a private directory."""
import os
from pathlib import Path
import shlex
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HARNESS = r'''
#include <assert.h>
#include "settings.h"
#include "ceus_cheats.c"

int SDL_GetNumLogicalCPUCores(void) { return 16; }
int SDL_GetSystemRAM(void) { return 32768; }
bool bind_settings_load(const char *key, const char *value) { return false; }
void bind_settings_save(FILE *f) {}
int plat_protect(uint64_t a, uint64_t n, int p) { abort(); }
bool kernel_guest_mapped(uint64_t a, uint64_t n) { abort(); }
uint64_t input_buttons_now(void) { abort(); }
size_t rt_lz4_decompress(const uint8_t *src, size_t n, uint8_t *dst, size_t size) { abort(); }

int main(int argc, char **argv) {
    assert(argc == 2);
    settings_load();
    assert(!g_settings.framegen);
    settings_video_recommend(0x10de, false, 16ull << 30, "GeForce RTX 4090");
    settings_video_apply_recommended();
    assert(settings_video_matches_recommended() && !g_settings.framegen);
    g_gpu_vendor = 0x1002;
    assert(gpu_feature_on(GPU_SHADER_PREP, "CEUS_SHADER_PREP") == (atoi(argv[1]) == GPU_ON));
    g_gpu_vendor = 0x10de;
    assert(gpu_feature_on(GPU_SHADER_PREP, "CEUS_SHADER_PREP") == (atoi(argv[1]) != GPU_OFF));
    settings_save();

    ceus_cheats_load();
    assert(ceus_cheats_count() == 4);
    for (int i = 0; i < 3; i++) {
        assert(ceus_cheats_is_incompatible(i) && !ceus_cheats_on(i));
        ceus_cheats_set(i, true);
        assert(!ceus_cheats_on(i));
    }
    ceus_cheats_set(3, true);
    assert(ceus_cheats_on(3) && !ceus_cheats_on(0));
}
'''


def main():
    defaults = (ROOT / 'tools/ceus/ceus-default.ini').read_text().splitlines()
    for key in ('fps60', 'fps60_lock', 'framegen'):
        assert [line for line in defaults if line.startswith(key + ' ')] == [key + ' = 0']
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        exe = tmp / ('test.exe' if os.name == 'nt' else 'test')
        src = tmp / 'test.c'
        src.write_text(HARNESS)
        runtime = ROOT / 'runtime'
        subprocess.run([*shlex.split(os.environ.get('CC', 'clang')), '-std=gnu11', '-I', runtime,
                        src, runtime / 'settings.c', runtime / 'cosmetic_colour.c', '-o', exe, '-lm'], check=True)
        main_file = tmp / 'extracted/exefs/main'
        main_file.parent.mkdir(parents=True)
        header = bytearray(48)
        struct.pack_into('<4s20xI', header, 0, b'NSO0', 0x3000000)
        main_file.write_bytes(header)
        cheats = tmp / 'cheats'
        cheats.mkdir()
        (cheats / 'test.txt').write_text(
            '{60_FpS}\n04000000 00000080 00000000\n'
            '[FPS-60]\n04000000 00000084 00000000\n'
            '[Renamed]\n04000000 02AA2780 00000000\n'
            '[Ordinary]\n04000000 00000088 00000000\n')
        env = dict(os.environ, CEUS_FPS='60', CEUS_SETTINGS='test.ini', CEUS_VIDEO_PROFILE='ultra')
        env.pop('CEUS_SHADER_PREP', None)
        ini = tmp / 'test.ini'
        for mode, expected in [('auto', 0), ('on', 1), ('off', 2), ('1', 1), ('0', 2)]:
            (cheats / 'enabled.txt').write_text('60_FpS\nFPS-60\nRenamed\n')
            ini.write_text('fps60 = 1\nfps60_lock = 1\nframegen = 1\n'
                           f'gpu_prepare_shaders = {mode}\n')
            subprocess.run([exe, str(expected)], cwd=tmp, env=env, check=True)
            saved = ini.read_text().splitlines()
            for key in ('fps60', 'fps60_lock', 'framegen'):
                assert [line for line in saved if line.startswith(key + ' ')] == [key + ' = 0']
            assert 'gpu_prepare_shaders = ' + ('auto', 'on', 'off')[expected] in saved
        print('PASS: legacy settings, video recommendations, shader modes, and incompatible cheats')


if __name__ == '__main__':
    main()
