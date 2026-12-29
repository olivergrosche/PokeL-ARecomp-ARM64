#!/bin/bash
# Ceus release for Windows: build/dist/Ceus-<version>-win64/ (ZIP=1 also creates the .zip). No game code or game files:
# the Ceus runtime reads the player's own .xci / .nsp with their prod.keys (ceusimport/) and recompiles the game on their
# machine (ceusgen/ = tools/gen.py frozen by PyInstaller, zig/ = the compiler, gamelib-src/ = the headers it includes).
# Run from Git Bash with MSYS2 (UCRT64) installed, Python 3.12 (py launcher) and the .NET 8 SDK. Downloads once: zig
# (ziglang.org, hash checked), the generator's Python packages (PyPI), LibHac (NuGet).
# FFmpeg: the LGPL build from tools/build_deps_windows.sh (build/deps-win, made here once; MSYS2's is GPL).
set -euo pipefail
cd "$(dirname "$0")/../.."
unset INCLUDE LIB LIBPATH
UCRT_DIR=""
for candidate in \
  "/d/a/_temp/setup-msys2/msys64/ucrt64/bin" \
  "/d/a/_temp/setup-msys2/ucrt64/bin" \
  "/c/msys64/msys64/ucrt64/bin" \
  "/c/msys64/ucrt64/bin" \
  "/c/hostedtoolcache/windows/msys64/ucrt64/bin"; do
  if [ -x "$candidate/clang.exe" ]; then
    UCRT_DIR="$candidate"
    break
  fi
done
if [ -z "$UCRT_DIR" ]; then
  UCRT_CLANG=$(find /d/a/_temp /c -maxdepth 5 -name "clang.exe" 2>/dev/null | grep -i "ucrt64/bin/clang.exe" | head -n 1 || true)
  [ -n "$UCRT_CLANG" ] && UCRT_DIR=$(dirname "$UCRT_CLANG")
fi
if [ -n "$UCRT_DIR" ]; then
  CLEAN_PATH=$(echo "$PATH" | tr ':' '\n' | grep -v -i "Program Files/LLVM" | grep -v -i "Windows Kits" | tr '\n' ':')
  export PATH="$UCRT_DIR:${UCRT_DIR%/ucrt64/bin}/usr/bin:$CLEAN_PATH"
  echo "Using UCRT64 toolchain at: $UCRT_DIR"
  echo "Clang binary: $(which clang)"
fi
CURL_BIN="curl"
command -v /c/Windows/System32/curl.exe >/dev/null 2>&1 && CURL_BIN="/c/Windows/System32/curl.exe"
TAR_BIN="tar"
command -v /c/Windows/System32/tar.exe >/dev/null 2>&1 && TAR_BIN="/c/Windows/System32/tar.exe"
GENOPT="-O1 -DGUEST_VOLATILE" GENARCH=-march=x86-64-v3  # (the game code's flags: part of the library id)
VERSION=$(bash tools/ceus/version.sh)
PACKAGE="Ceus-$VERSION-win64"
B=build/ceus-dist
D="build/dist/$PACKAGE"

# 1. the compiler (Windows' curl: MSYS2's one rejects TLS-inspecting proxies' certificates)
ZIP_ZIG=build/zig-dl/zig-x86_64-windows-0.17.0.zip
if [ ! -x build/zig/zig.exe ]; then
    mkdir -p build/zig-dl
    [ -f $ZIP_ZIG ] || $CURL_BIN -fsSL --retry 5 --retry-all-errors --retry-delay 2 --retry-connrefused --http1.1 -o $ZIP_ZIG https://ziglang.org/download/0.17.0/zig-x86_64-windows-0.17.0.zip
    bash tools/fetch_zig.sh
fi
# 1b. Intel XeSS SDK (Intel Arc AI upscaling runtime)
if [ ! -f third_party/xess/bin/libxess.dll ]; then
    mkdir -p build/xess-dl
    ZIP_XESS=build/xess-dl/XeSS_SDK_3.0.2.zip
    [ -f "$ZIP_XESS" ] || $CURL_BIN -fsSL --retry 5 --retry-all-errors --retry-delay 2 --retry-connrefused --http1.1 -o "$ZIP_XESS" https://github.com/intel/xess/releases/download/v3.0.2/XeSS_SDK_3.0.2.zip
    $TAR_BIN -xf "$ZIP_XESS" -C third_party/xess
fi

# 2. the generator helper (its own venv: only what gen.py needs, not the randomizer's packages)
PY_CMD="python"
if command -v py >/dev/null 2>&1 && py -3.12 --version >/dev/null 2>&1; then
    PY_CMD="py -3.12"
fi
if [ ! -f build/gen-venv/.ok ]; then
    $PY_CMD -m venv build/gen-venv
    build/gen-venv/Scripts/python.exe -m pip install -q capstone==5.0.9 unicorn==2.1.4 lz4==4.4.5 pyinstaller==6.22.3
    touch build/gen-venv/.ok
fi
USERPROFILE="$(cygpath -w ~)" build/gen-venv/Scripts/python.exe -m PyInstaller --noconfirm --clean --log-level WARN \
    --distpath build/helper --workpath build/pyinstaller tools/ceusgen.spec
build/gen-venv/Scripts/python.exe tools/pe_no_cfg.py build/helper/ceusgen/ceusgen.exe
# 2b. the button icons + opt-in battle layout preparer (ceusprompts + ooz; all resources come from the player's game)
mkdir -p build/ooz
(cd third_party/ooz && g++ -O2 -shared -static -include sys/stat.h -Dmain=ooz_main kraken.cpp bitknit.cpp lzna.cpp \
    ooz_lib.cpp -o ../../build/ooz/ooz.dll -Wl,-u,__mingw_fe_dfl_env)  # (-u: newer MinGW libmingwex needs CRT_fp10 from libmingw32)
if [ ! -f build/prompts-venv/.ok2 ]; then  # (.ok2: texture2ddecoder, the team icons' BC7)
    $PY_CMD -m venv build/prompts-venv
    build/prompts-venv/Scripts/python.exe -m pip install -q pillow==13.0.0 numpy==2.5.4 fonttools==4.67.0 cffsubr==0.4.0 texture2ddecoder==1.0.6 \
        pyinstaller==6.22.3
    touch build/prompts-venv/.ok2
fi
USERPROFILE="$(cygpath -w ~)" build/prompts-venv/Scripts/python.exe -m PyInstaller --noconfirm --clean --log-level WARN \
    --distpath build/helper --workpath build/pyinstaller-prompts tools/ceusprompts.spec
build/helper/ceusprompts/ceusprompts.exe --xbox-attack-layout-version  # refuse a ZIP with an older/incomplete helper
# 3. the LGPL FFmpeg, the exe (release: no console, log in Ceus.log) and zig with its runtime built ahead of time
SRC_FF=build/deps-win/src/ffmpeg-9.0.2.tar.xz
if [ ! -f "$SRC_FF" ]; then
    mkdir -p build/deps-win/src
    for u in "https://ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz" "https://www.ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz"; do
        if curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 --retry-connrefused --http1.1 -o "$SRC_FF.part" "$u"; then
            mv "$SRC_FF.part" "$SRC_FF"
            break
        elif command -v /c/Windows/System32/curl.exe >/dev/null 2>&1 && /c/Windows/System32/curl.exe -fsSL --retry 5 --retry-all-errors --retry-delay 2 --retry-connrefused --http1.1 -o "$SRC_FF.part" "$u" 2>/dev/null; then
            mv "$SRC_FF.part" "$SRC_FF"
            break
        fi
    done
fi
bash tools/build_deps_windows.sh
make -j"$(nproc)" B=$B DEPS="$PWD/build/deps-win" RELEASE=1 GENARCH="$GENARCH" GENOPT="$GENOPT" $B/Ceus.exe
if nm "$B/Ceus.exe" | grep ' f_70' >/dev/null; then
    echo "dist: game code linked into the app" >&2; exit 1
fi
FLAGS=$(make -s --eval='pv: ; @echo $(strip $(filter-out -Iruntime,$(GENFLAGS)))' B=$B GENARCH="$GENARCH" GENOPT="$GENOPT" pv)
bash tools/zig_slim.sh $FLAGS
# 4. the game file importer (self-contained: no .NET needed on the player's machine)
dotnet publish tools/ceusimport -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true \
    -p:EnableCompressionInSingleFile=true -p:DebugType=none -o build/ceusimport > /dev/null

# 4b. the standalone Switch ROM extractor (CeusExtractor)
if [ "${EXTRACTOR:-0}" = 1 ] && [ -d tools/CeusExtractor ]; then  # (set aside for now: EXTRACTOR=1 builds it)
    echo "Publishing CeusExtractor..."
    dotnet publish tools/CeusExtractor/CeusExtractor.csproj -c Release -r win-x64 --self-contained true \
        -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o build/CeusExtractor
fi

# 5. the folder
rm -rf "$D" && mkdir -p "$D/gamelib-src" "$D/ceusimport"
cp $B/Ceus.exe $B/Ceus.dll.a "$D/"
[ "${EXTRACTOR:-0}" = 1 ] && [ -f build/CeusExtractor/CeusExtractor.exe ] && cp build/CeusExtractor/CeusExtractor.exe "$D/"
cp -R build/helper/ceusgen "$D/"
cp -R build/helper/ceusprompts "$D/"
cp third_party/ooz/COPYING "$D/ceusprompts/COPYING-GPLv3.txt"
cp third_party/ooz/README.ZARecomp.md "$D/ceusprompts/README-ooz.md"
cp -R build/zig-slim "$D/zig"
cp build/ceusimport/ceusimport.exe "$D/ceusimport/"
cp runtime/cpu.h runtime/simd.h runtime/simd_fp.h runtime/gamelib.h tools/gamelib_entry.c runtime/hle/hle_symbols.txt \
    "$D/gamelib-src/"
cp docs/icon/icon_1024.png "$D/icon.png"
cp third_party/fonts/Baloo2/Baloo2-SemiBold.ttf "$D/"
cp third_party/fonts/Baloo2/OFL.txt "$D/Baloo2-OFL.txt"
cp README.md LICENSE "$D/"
[ -d textures/prompts ] && mkdir -p "$D/textures" && cp -R textures/prompts "$D/textures/"
mkdir -p "$D/docs"
cp docs/XBOX-ATTACK-LAYOUT.md "$D/docs/"
[ -f third_party/xess/bin/libxess.dll ] && cp third_party/xess/bin/libxess.dll "$D/"
[ -f third_party/xess/bin/libxell.dll ] && cp third_party/xess/bin/libxell.dll "$D/"
cp tools/ceus/ceus-default.ini "$D/ceus-default.ini"  # (not ceus.ini: the first run copies it, runtime/paths.c - a new zip unzipped over an install keeps the player's own)
# (every DLL but Windows' own and the Vulkan loader: also when copies sit next to the exe in $B, a dev setup)
PATH="$PWD/build/deps-win/bin:$PATH" ldd $B/Ceus.exe | awk 'tolower($3) !~ /^\/c\/windows\// && !/vulkan-1/ {print $3}' | sort -u |
    while read -r f; do cp "$f" "$D/"; done
if ls "$D" | grep -iE 'x264|x265|xvid|postproc'; then
    echo "dist: unexpected codec library in the release" >&2; exit 1
fi
du -sh "$D"
if [ "${ZIP:-0}" = 1 ]; then
    (cd build/dist && "$TAR_BIN" -a -cf "$PACKAGE.zip" "$PACKAGE")
    "$TAR_BIN" -tf "$D.zip" | grep -Fx "$PACKAGE/Ceus.exe"
    ls -la "$D.zip"
fi
