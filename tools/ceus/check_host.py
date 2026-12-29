"""Smoke-test a packaged Ceus host without a display, network or player files."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(executable):
    exe = Path(executable).resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="ceus-host-") as directory:
        root = Path(directory)
        data = root / "player data"
        data.mkdir()
        env = dict(os.environ, CEUS_DATA=str(data), DITTOBYTE_LAUNCHER="1",
                   APPIMAGE_EXTRACT_AND_RUN="1")
        env.pop("NXRT_FS_SAVE_DIR", None)

        def run(*args, code=0):
            result = subprocess.run([str(exe), *args], env=env, cwd=exe.parent,
                                    stdout=subprocess.PIPE, timeout=90)
            if result.returncode != code:
                raise RuntimeError(f"{args} returned {result.returncode}: {result.stdout!r}")
            return result.stdout

        status = json.loads(run("--status"))
        if status.get("ready") is not False or status.get("rebuild") is not False:
            raise RuntimeError(f"Unexpected empty install: {status}")
        if json.loads(run("--party")).get("party") != []:
            raise RuntimeError("Unexpected team in an empty install")
        run("--prepare", "--rebuild", code=2)
        # No keys or game data. Discovery should reach the key check for each package type.
        game = root / "game files"
        nested = game / "base"
        nested.mkdir(parents=True)
        (game / "notes.nsz.txt").touch()
        if b"No .nsp" not in run("--prepare", f"--game={game}", code=2):
            raise RuntimeError("Unexpected package found")
        for ext in ("NSZ", "Xcz", "nsp", "xci"):
            package = nested / f"game.{ext}"
            package.touch()
            if b"Include prod.keys" not in run("--prepare", f"--game={game}", code=2):
                raise RuntimeError(f"Host did not discover {ext}")
            package.unlink()
        run("--cancel-prepare")
        if not (data / ".ceus-cancel").is_file():
            raise RuntimeError("Host ignored CEUS_DATA")
        print("Ceus launcher protocol passed")


if __name__ == "__main__":
    check(sys.argv[1])
