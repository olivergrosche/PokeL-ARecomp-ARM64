#!/bin/bash
# Windows: Ceus com o teclado (setas = d-pad, Enter = A, Backspace = B, P = Plus, M = Minus; WASD = analógico,
# K/J/L/I = A/B/X/Y). Log em tools/ceus/play.log, SHOT=<n>: screenshot a cada n quadros em build/frame_*.png (custa um engasgo)
S=$(cd "$(dirname "$0")" && pwd)
cd "$S/../.." || exit 1
# EXE=build/o1/Ceus.exe also takes that build's game library
[ -n "$EXE" ] && [ -z "$CEUS_GAME_LIB" ] && export CEUS_GAME_LIB="$PWD/$(dirname "$EXE")/ceusgame.dll"
export PATH="/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH"
rm -f build/frame_*.png
export CEUS_SETTINGS=$S/ceus.ini CEUS_SCREENSHOT_EVERY=${SHOT:-0} CEUS_WAIT_DUMP=${WAIT:-10} CEUS_PROF_SVC=1 CEUS_SKIP_WHY=1
./${EXE:-build/Ceus.exe} extracted --play > "$S/play.log" 2>&1
echo "rc=$?"
