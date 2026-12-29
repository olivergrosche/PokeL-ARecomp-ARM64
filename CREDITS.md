# Credits

- **[Peiikai](https://github.com/peiikai)**: Creator of [LAS Recomp](https://github.com/peiikai/LASRecomp), who invented the static recompilation architecture, ARM64-to-C ahead-of-time code translation pipeline, fast-memory execution model, and Maxwell-to-SPIR-V shader translation.
- **[Hexveil404](https://github.com/Hexveil404)**: Creator of [PokeZ-ARecomp](https://github.com/Hexveil404/PokeZ-ARecomp), who extended LAS Recomp to modern Pokémon engine architectures, developed custom Switch OS HLE services, and proved that full Switch Pokémon titles can run natively on PC.
- **fabioschmidt01 & Antigravity**: Architecture, Intel Xeon multi-threading, Intel Arc B580 tuning, Intel XeSS integration, HUD decoupling, and the Pokémon Legends: Arceus & Violet ports.
- **[didslima](https://github.com/didslima)**: Ultrawide (21:9 / 32:9) support ([#6](https://github.com/Dittobyte/Ceus/pull/6)): the Hor+ / Vert+ camera fix in the game's own projection builder, the HUD kept in its 16:9 layout, the automated projection tests, and validation on a real 32:9 monitor.
- **[yande111](https://github.com/yande111)**: GPU performance on dedicated graphics cards ([#31](https://github.com/Dittobyte/Ceus/pull/31), [#42](https://github.com/Dittobyte/Ceus/pull/42)): draws reading the game's memory through a device-local copy instead of across PCIe, and a transform feedback mirror sized for the game's skinning arena, with per-draw GPU timings and validation-layer checks.
- **[witcliff-byte](https://github.com/witcliff-byte)**: The NVN alpha test on Vulkan ([#52](https://github.com/Dittobyte/Ceus/pull/52)): the area names and the Strong / Agile Style text reveal with their brush wipe instead of showing as solid boxes (#26).
- **[Thealexbarney](https://github.com/Thealexbarney)** created [LibHac](https://github.com/Thealexbarney/LibHac), which Ceus uses to read game packages and merge the update (BKTR).
- **[oleg-st](https://github.com/oleg-st)** created [ZstdSharp](https://github.com/oleg-st/ZstdSharp), which Ceus uses to decompress NSZ and XCZ packages.
- **[Ryujinx Project](https://github.com/Ryujinx/Ryujinx)**: Exceptional behavioral reference and documentation for Nintendo Switch OS kernel and Maxwell NVN graphics behavior.
- **Open-source libraries**: SDL3, FFmpeg, Dear ImGui, Vulkan Memory Allocator, Shaderc, XeGTAO, AMD FidelityFX, Intel XeSS.
