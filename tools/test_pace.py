"""Exercise Ceus's fixed 30 FPS clock and NVN presents, then the legacy adaptive controller."""
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
verbose = '-v' in sys.argv
with tempfile.TemporaryDirectory() as directory:
    ceus = Path(directory) / ('ceus-pace-test.exe' if os.name == 'nt' else 'ceus-pace-test')
    subprocess.run(shlex.split(os.environ.get('CC', 'clang')) +
                   ['-std=gnu11', '-O1', '-Iruntime', 'runtime/hle/framepace.c', 'tools/test_ceus_pace.c',
                    '-o', str(ceus)], cwd=ROOT, check=True)
    for interval in ('0', '1', '2', '-1', '999'):
        env = {k: v for k, v in os.environ.items() if not k.startswith('CEUS_')}
        env.update(CEUS_FPS='60', CEUS_FPS60_MIN='0', CEUS_PACE='0', CEUS_DYNAMIC_DT='1',
                   CEUS_PRESENT_INTERVAL=interval, CEUS_FORCE_STEPS='1', CEUS_SPEED_LOG='0')
        subprocess.run([str(ceus), interval], env=env, check=True)

    exe = Path(directory) / ('pace-test.exe' if os.name == 'nt' else 'pace-test')
    subprocess.run(shlex.split(os.environ.get('CC', 'clang')) +
                   ['-std=gnu11', '-O1', '-DPACE_TEST', '-Iruntime', 'runtime/nvn/pace.c', 'tools/test_pace.c', '-lm',
                    '-o', str(exe)], cwd=ROOT, check=True)
    n = int(subprocess.run([str(exe)], check=True, capture_output=True, text=True).stdout)
    failed = 0
    for i in range(n):
        env = {k: v for k, v in os.environ.items() if not k.startswith('CEUS_')}
        r = subprocess.run([str(exe), str(i)], capture_output=True, text=True, env=env)
        print(r.stdout, end='')
        if verbose:
            for line in r.stderr.splitlines():
                if line.startswith('[pace]'):
                    print('   ', line)
            print()
        failed += r.returncode != 0
    print(f'{n - failed} of {n} frame pacing cases passed')
    sys.exit(1 if failed else 0)
