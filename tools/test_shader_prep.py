"""Exercise real INI resolution and shader preparation against synthetic stage data."""
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    (work / "cache").mkdir()
    exe = work / ("shader-test.exe" if os.name == "nt" else "shader-test")
    subprocess.run([sys.executable, "tools/file_to_c_string.py", "variants",
                    "runtime/nvn/shader_variants.txt", str(work / "shader_variants.inc")], cwd=ROOT, check=True)
    subprocess.run(shlex.split(os.environ.get("CC", "clang")) + [
        "-std=gnu11", "-O1", "-Iruntime", "-Iruntime/nvn", "-I" + str(work),
        "runtime/settings.c", "runtime/cosmetic_colour.c", "runtime/nvn/shader_prep.c",
        "runtime/nvn/shader_seen.c", "tools/test_shader_prep.c", "-o", str(exe), "-pthread", "-lm"
    ], cwd=ROOT, check=True)
    env = {k: v for k, v in os.environ.items() if not k.startswith("CEUS_")}
    for vendor, setting, preload, case in [
        ("10de", "", 1, "warm"), ("1002", "auto", 0, "warm"),
        ("10de", "off", 0, "warm"), ("1002", "on", 1, "warm"),
        ("10de", "on", 1, "cold"), ("10de", "on", 1, "cancel"),
    ]:
        (work / "ceus.ini").write_text(f"gpu_prepare_shaders = {setting}\n" if setting else "")
        subprocess.run([str(exe), vendor, str(preload), case], env=env, cwd=work, check=True)
