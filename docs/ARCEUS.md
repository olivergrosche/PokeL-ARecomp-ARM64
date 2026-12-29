# Pokémon Legends: Arceus in Ceus

See the [guide](guide.md) for setup and updates in Dittobyte Launcher.

> [!IMPORTANT]
> **You need your own copy of the game** (base game and the 1.1.1 update, dumped from your Switch, with your
> `prod.keys` / `title.keys`). Nothing from the game is included here: no code, assets, fonts or saves.

## What works

| | |
|---|---|
| Boot, language menu, intro, name entry | ✅ |
| Obsidian Fieldlands beach, Laventon and the three starters | ✅ |
| Jubilife Village, Galaxy Team HQ, story dialogue | ✅ |
| Characters, dialogue text, exposure / lighting | ✅ |
| Frame rate (Intel Raptor Lake iGPU, 75 % resolution) | ~30 fps |
| Fan translations and other `romfs` mods | ✅ (`mods/<name>/romfs`) |
| Keyboard, controller (SDL3) | ✅ |

## Supported version

| Game | Title ID | Version | `main` build ID |
|---|---|---|---|
| Pokémon Legends: Arceus | `01001F5010DFA000` | **1.1.1** (update v262144) | `AEE8F150DDA1B5A8` |

Other versions are not recognized: the generator and setup tools check the build ID.

## Translations and mods

Mods that replace game files go in `mods/<name>/romfs/`. For example, a fan translation
whose archive contains `01001F5010DFA000/romfs` goes in `mods/<any name>/romfs`. Mods are never bundled: get them from
their authors.

## What changed to make it run

Arceus differs from Z-A in a few places the runtime had assumed fixed:

- **Two extra code modules.** Arceus ships `subsdk0` and `subsdk1`. The loader loads them at `0x700a000000` /
  `0x700b000000`, the generator recompiles them, the game library lists them (`GAMELIB_ABI 2`), and the setup process
  builds them.
- **A 32 GB address-space reservation.** Its main allocator reserves 32 GB in one piece, so the alias region grew to
  48 GB, up to the top of the 39-bit address space.
- **A heap and a physical pool at once.** Z-A has no heap; Link's Awakening has only a heap. Arceus sets a small heap
  and keeps its graphics memory in a 3.1 GB physical pool. The GPU's guest-memory window now takes the larger one.
- **Storage buffers spread lower in that pool.** On integrated GPUs only the top of the pool is imported for shader
  global memory; for a game with a heap that is now the top 1 GB (Arceus's glyph instances and exposure buffers sit
  there). Importing the whole pool fixed the text too, but pinned 3.2 GB and stalled a 7.4 GB machine in swap.
- **A jump table the generator could not resolve.** Its index is loaded through memory before the bounds check; the
  generator's emulation now skips a faulting load there instead of giving up.
- **Services**: `friend:u/a/v` (an offline Switch with no friends).
- **Debugging**: F9's frame dump now captures the whole frame with the render thread on.

## Known issues

- A rare crash in the game's worker threads (an object looked up with an invalid id). Seen once in Galaxy Team HQ,
  not reproduced since.
- One fragment shader with a 64-bit atomic is not translated (`atom size 2`); nothing visible depends on it so far.

## Reporting a problem

Open an issue with `logs/Ceus.log` (or the log printed in the terminal), what you were doing, and a screenshot (F10).
For a hang, the log has a `[hang]` dump; for a crash, a `[crash]` report.
