# Building Ceus on Linux (x86-64)

Dittobyte Launcher installs `Ceus.AppImage` from `Ceus-X.Y.Z-linux-x86_64.tar.gz` and sets `CEUS_DATA` to a persistent directory for the game.
See the [player guide](guide.md) for setup and driver requirements.

## Dependencies

On Ubuntu or Debian, install the development tools and SDL3 dependencies with

    sudo apt install clang lld cmake ninja-build nasm pkg-config python3-venv curl git patchelf dotnet-sdk-8.0 \
        libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxss-dev libxfixes-dev libxtst-dev \
        libxkbcommon-dev libwayland-dev wayland-protocols libdecor-0-dev libegl-dev libdrm-dev libgbm-dev \
        libpulse-dev libasound2-dev libpipewire-0.3-dev libdbus-1-dev libudev-dev libibus-1.0-dev libvulkan-dev

SDL3 3.4, an LGPL-only FFmpeg, shaderc and the Vulkan / VMA headers are not taken from the system: `build-linux.sh`
builds them once from pinned, hash-checked sources into `build/linux/x86_64/deps` (`tools/linux/build_deps.sh`).
The system packages above are what SDL3's backends are compiled against; `build-linux.sh` checks them first and
prints the `apt install` line for whatever is missing. `dotnet-sdk-8.0` is only needed for the AppImage (ceusimport is
published self-contained, so players need no .NET); `patchelf` likewise.

## Build

Run from the repository root.

```sh
bash tools/ceus/build-linux.sh
bash tools/ceus/dist-linux.sh
```

The first script builds the native runtime. The second produces the launcher package in `build/dist/`.
Use a compatible build host because the AppImage depends on the host glibc version.
For local game-code tests, `GAME=1 JOBS=3 bash tools/ceus/build-linux.sh` also compiles from your own `extracted/` directory.
Lower `JOBS` if compilation runs out of memory. Keep `extracted/`, `generated/` and keys out of the release.

## Troubleshooting
- `'__declspec' attributes are not enabled` building FSR 2: `-DFFX_GCC` (Makefile, Linux only).
- `Couldn't find dependency package for XSCRNSAVER` building SDL3: the system headers above (`libxss-dev`, and the
  audio / udev ones, without which SDL3 builds with no sound).
- `-lvulkan` not found: `libvulkan-dev` (the loader's unversioned name; the loader itself is always the system's).
- A black screenshot in a test run: a fade between scenes (the log shows about one draw per frame there).
