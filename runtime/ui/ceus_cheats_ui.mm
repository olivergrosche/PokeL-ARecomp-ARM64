// F1 > Cheats (Pokémon Legends: Arceus): the cheats found in the cheats folder (runtime/ceus_cheats.c), one toggle each.
// Runtime cheats apply immediately. Ceus rebuilds the game with code cheats on the next launch.
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "imgui.h"
#include "option_rows.h"

extern "C" {
#include "../settings.h"
int ceus_cheats_count(void);
const char *ceus_cheats_name(int i);
bool ceus_cheats_is_code(int i);
bool ceus_cheats_is_master(int i);
bool ceus_cheats_is_bad(int i);
bool ceus_cheats_is_incompatible(int i);
bool ceus_cheats_on(int i);
void ceus_cheats_set(int i, bool on);
void ceus_cheats_load(void);
bool ceus_cheats_code_active(void);
void ceus_cheats_id_suffix(char *out, size_t n);
}

static bool has_nocase(const char *s, const char *w) {  // (no strcasestr on Windows)
    for (; *s; s++) {
        size_t i = 0;
        while (w[i] && s[i] && (s[i] | 32) == (w[i] | 32)) i++;
        if (!w[i]) return true;
    }
    return false;
}

extern "C" void ceus_cheats_draw(float scale) {
    ceus_cheats_load();
    static bool started;  // (the code cheats this game was built with: compared below)
    static char start_suffix[32];
    if (!started) { ceus_cheats_id_suffix(start_suffix, sizeof start_suffix); started = true; }
    opt_begin("##placheats", scale);
    opt_section(UI_TR("Experimental", "Experimental"));
    opt_button(UI_TR("About cheats", "Sobre os cheats"),
               UI_TR("Cheats are experimental. A cheat can break your save or crash the game: back up your "
                     "save (save/backups keeps the last 10) and turn cheats off before reporting a bug.",
                     "Os cheats são experimentais. Um cheat pode estragar o save ou travar o jogo: faça backup "
                     "do save (save/backups guarda os 10 últimos) e desligue os cheats antes de reportar um bug."));
    int n = ceus_cheats_count();
    if (!n) {
        opt_section(UI_TR("No cheats found", "Nenhum cheat encontrado"));
        opt_button(UI_TR("How to add cheats", "Como adicionar cheats"),
                   UI_TR("Put an Atmosphere cheat file for version 1.1.1 (AEE8F150DDA1B5A8.txt), or the whole atmosphere "
                         "folder, inside the \"cheats\" folder in your Ceus data directory, then open this tab again after "
                         "restarting the game.",
                         "Coloque um arquivo de cheats do Atmosphere da versão 1.1.1 (AEE8F150DDA1B5A8.txt), ou a pasta "
                         "atmosphere inteira, dentro da pasta \"cheats\" nos dados do Ceus, e abra esta aba de "
                         "novo depois de reiniciar o jogo."));
        opt_end();
        return;
    }
    char now_suffix[32];
    ceus_cheats_id_suffix(now_suffix, sizeof now_suffix);
    if (strcmp(now_suffix, start_suffix)) {
        opt_section(UI_TR("Restart needed", "Reinício necessário"));
        opt_button(UI_TR("Code cheats changed", "Cheats de código alterados"),
                   UI_TR("Restart Ceus to rebuild the game with your new code cheats. This may take a while.",
                         "Reinicie o Ceus para recompilar o jogo com os novos cheats de código. Isso pode demorar."));
    }
    for (int pass = 0; pass < 2; pass++) {  // runtime cheats first (on at once), then the ones built into the code
        opt_section(pass == 0 ? UI_TR("Cheats (work at once)", "Cheats (funcionam na hora)")
                              : UI_TR("Code cheats (recompile the game)", "Cheats de código (recompilam o jogo)"));
        for (int i = 0; i < n; i++) {
            if (ceus_cheats_is_code(i) != (pass == 1) || ceus_cheats_is_master(i)) continue;
            {   // ("X (off)" / "X Off" / "X - OFF": Atmosphere's way to undo X, writing the original values back. Here
                // turning X off undoes it - the code cheats are rebuilt without it - so these aren't listed)
                const char *nm = ceus_cheats_name(i);
                size_t l = strlen(nm);
                bool off = has_nocase(nm, "(off)") || has_nocase(nm, "- off") || (l > 4 && has_nocase(nm + l - 4, " off"));
                if (off && !ceus_cheats_on(i)) continue;
            }
            char label[128];
            snprintf(label, sizeof label, "%s##c%d", ceus_cheats_name(i), i);
            bool on = ceus_cheats_on(i), bad = ceus_cheats_is_bad(i);
            if (bad) {
                opt_button(label, UI_TR("This cheat uses instructions Ceus's cheat engine doesn't run yet.",
                                        "Este cheat usa instruções que o motor de cheats do Ceus ainda não roda."));
                continue;
            }
            if (ceus_cheats_is_incompatible(i)) {  // (runtime/ceus_cheats.c k_gen_patched: it can't be turned on)
                char inc[160];
                snprintf(inc, sizeof inc, "%s  (%s)##c%d", ceus_cheats_name(i), UI_TR("incompatible", "incompatível"), i);
                opt_button(inc, UI_TR("Disabled because this cheat changes frame pacing or conflicts with Ceus code patches.",
                                      "Desativado porque altera a taxa de quadros ou conflita com modificações do Ceus."));
                continue;
            }
            const char *desc = pass == 0
                ? UI_TR("Turns on or off at once. Its master code (if the file has one) turns on with it.",
                        "Liga ou desliga na hora. O master code do arquivo (se houver) liga junto.")
                : UI_TR("Restart Ceus after changing this cheat to recompile the game.",
                        "Reinicie o Ceus após mudar este cheat para recompilar o jogo.");
            if (opt_toggle(label, &on, false, desc)) ceus_cheats_set(i, on);
        }
    }
    opt_end();
}
