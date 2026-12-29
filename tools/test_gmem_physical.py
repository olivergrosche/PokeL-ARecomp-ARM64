"""Exercise Linux guest-memory selection before the game sets its program ID."""
import os
from pathlib import Path
import shlex
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
runtime = root / "runtime"
addresses = (runtime / "game_addresses.c").read_text()
vk = (runtime / "nvn/vulkan/exec.c").read_text()
main = (runtime / "main.c").read_text()
boot = main[main.index("static void boot("):main.index("if (!game_version_select(root")]
call = next(line for line in boot.splitlines() if line.strip().startswith("backend_guest_heap_prepare("))

# Stub the two candidate backends. A placed HEAP_MAX mapping would suppress
# the smaller physical import even though they cover different addresses.
harness = r'''
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define __linux__ 1
#define LOG(...) ((void)0)
static bool gmem_userptr, gmem_dmabuf, gc_lazy;
static struct { int dev, host_import; struct { int vendorID; } props; }
    g_vk = {1, 1, {0x1002}};
static void guest_heap_dmabuf(void) { gmem_dmabuf = true; }
static void gmem_chunk_shift(void) {}
static void plat_write_tracking_off(const char *reason) {}
''' + addresses[addresses.index("static bool is_la_program"):addresses.index("bool game_version_select(")] + (
    vk[vk.index("void backend_guest_heap_prepare("):vk.index("static uint64_t gmem_tried;")]
) + r'''
int main(int argc, char **argv) {
    const char *root = argv[1];
''' + call + r'''
    bool heap = atoi(argv[2]);
    assert(gmem_dmabuf == heap);
    assert(gmem_userptr == !heap);
}
'''

with tempfile.TemporaryDirectory(prefix="ceus-physical-") as tmp:
    folder = Path(tmp)
    src = folder / "physical.c"
    src.write_text(harness)
    exe = folder / ("physical.exe" if os.name == "nt" else "physical")
    subprocess.run(shlex.split(os.environ.get("CC", "clang")) +
                   ["-std=gnu11", str(src), "-o", str(exe)], check=True)
    (folder / "exefs").mkdir()
    env = {k: v for k, v in os.environ.items() if not k.startswith("CEUS_")}
    for pid, heap in [(0x01001F5010DFA000, 0), (0x01006BB00C6F0000, 1)]:
        meta = bytearray(0x98)
        meta[:4] = b"META"
        struct.pack_into("<I", meta, 0x70, 0x80)
        meta[0x80:0x84] = b"ACI0"
        struct.pack_into("<Q", meta, 0x90, pid)
        (folder / "exefs/main.npdm").write_bytes(meta)
        subprocess.run([exe, folder, str(heap)], check=True, env=env)
    print("PASS: physical shader memory on Ceus, heap mapping on legacy titles")
