#!/bin/bash
# rodada automática: IN="quadro:BOTÃO:duração,..." (CEUS_INPUT), T=timeout s; nome = Teste
# para sozinha após 25 s sem quadros novos (stacks via gdb no log); log em tools/ceus/auto.log, quadros em build/frame_*.png
S=$(cd "$(dirname "$0")" && pwd)
cd "$S/../.." || exit 1
rm -f build/frame_*.png build/pass_*.png
export CEUS_INPUT="$IN" CEUS_KBD_AUTO=Teste CEUS_SCREENSHOT_EVERY=${SHOT:-60} CEUS_WAIT_DUMP=10 CEUS_PROF_SVC=1 \
    CEUS_SKIP_WHY=1 LD_LIBRARY_PATH=$PWD/build/deps/lib
timeout ${T:-300} gdb -q -batch -x $S/hang.gdb --args ./build/ceus extracted --play > $S/auto.log 2>&1 &
G=$!
sleep 40; last=""; stuck=0
while kill -0 $G 2>/dev/null; do
    cur=$(grep -a "^\[vk\] t=" $S/auto.log | tail -1 | cut -c1-30)
    if [ "$cur" = "$last" ]; then stuck=$((stuck+5)); else stuck=0; last="$cur"; fi
    if [ $stuck -ge 25 ]; then echo "HANG em: $cur"; kill -INT $(pgrep -x ceus); sleep 15; break; fi
    sleep 5
done
wait $G 2>/dev/null
echo "fim: $(grep -a '^\[vk\] t=' $S/auto.log | tail -1 | cut -c1-40)"; grep -a -m3 "FATAL\|received signal SIG[^I]" $S/auto.log
ls build/frame_*.png 2>/dev/null | tail -1
