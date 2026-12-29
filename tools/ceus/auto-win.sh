#!/bin/bash
# Windows (Git Bash) version of auto.sh: IN="quadro:BOTÃO:duração,..." (CEUS_INPUT), T=timeout s, SHOT=, EXTRA env
# vars go straight through (ex.: CEUS_DEBUG_FRAME=800). Sem gdb/timeout do MSYS (travam a janela): roda o .exe
# direto e o encerra com taskkill após T s ou 25 s sem quadros novos. Log em tools/ceus/auto.log, quadros em build/frame_*.png
S=$(cd "$(dirname "$0")" && pwd)
cd "$S/../.." || exit 1
# EXE=build/o1/Ceus.exe also takes that build's game library
[ -n "$EXE" ] && [ -z "$CEUS_GAME_LIB" ] && export CEUS_GAME_LIB="$PWD/$(dirname "$EXE")/ceusgame.dll"
export PATH="/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH"
rm -f build/frame_*.png build/pass_*.png
# tests play on a scratch copy of the save (the game autosaves): build/testsave, fresh from save/ each run
# (TESTSAVE_KEEP=1: carry on from the previous run's scratch save)
[ -z "$TESTSAVE_KEEP" ] && { rm -rf build/testsave; mkdir -p build/testsave; cp -r save/save_0 build/testsave/; }
export CEUS_SAVE_DIR=$PWD/build/testsave
export CEUS_SETTINGS=$S/ceus.ini CEUS_INPUT="$IN" CEUS_KBD_AUTO=Teste CEUS_SCREENSHOT_EVERY=${SHOT:-60} CEUS_WAIT_DUMP=10 CEUS_PROF_SVC=1 \
    CEUS_SKIP_WHY=1
./${EXE:-build/Ceus.exe} extracted --play > "$S/auto.log" 2>&1 &
G=$!
start=$SECONDS; last=""; stuck=0
while kill -0 $G 2>/dev/null; do
    sleep 5
    if [ $((SECONDS - start)) -ge ${T:-300} ]; then echo "timeout ${T:-300}s"; break; fi
    [ $((SECONDS - start)) -lt 40 ] && continue
    cur=$(grep -a "^\[vk\] t=" "$S/auto.log" | tail -1 | cut -c1-30)
    if [ "$cur" = "$last" ]; then stuck=$((stuck+5)); else stuck=0; last="$cur"; fi
    if [ $stuck -ge 25 ]; then echo "HANG em: $cur"; break; fi
done
taskkill //F //IM Ceus.exe > /dev/null 2>&1
wait $G 2>/dev/null
echo "fim: $(grep -a '^\[vk\] t=' "$S/auto.log" | tail -1 | cut -c1-40)"; grep -a -m3 "FATAL\|EXCEPTION\|access violation" "$S/auto.log"
ls build/frame_*.png 2>/dev/null | tail -1
