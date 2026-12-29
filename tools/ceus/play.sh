#!/bin/bash
# Ceus com o teclado: setas = d-pad, Enter = A, Backspace = B, P = Plus, M = Minus (WASD = analógico, K/J/L/I = A/B/X/Y)
# log em tools/ceus/play.log, screenshot a cada 120 quadros em Ceus/build/frame_*.png
# roda sob o gdb (hang.gdb): num travamento, `kill -INT $(pgrep -x ceus)` põe os stacks de todas as threads no log
S=$(cd "$(dirname "$0")" && pwd)
cd "$S/../.." || exit 1
rm -f build/frame_*.png
export CEUS_SETTINGS=$S/ceus.ini CEUS_SCREENSHOT_EVERY=${SHOT:-120} CEUS_WAIT_DUMP=${WAIT:-10} CEUS_PROF_SVC=1 CEUS_SKIP_WHY=1 LD_LIBRARY_PATH=$PWD/build/deps/lib
gdb -q -batch -x $S/hang.gdb --args ./build/ceus extracted --play > $S/play.log 2>&1
echo "rc=$?"
