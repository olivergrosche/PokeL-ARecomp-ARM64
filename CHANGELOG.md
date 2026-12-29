# Changelog

## [v0.29.1](https://github.com/Dittobyte/Ceus/releases/tag/v0.29.1)

- Fixed blank dialogue boxes and missing scene backgrounds on Linux and SteamOS devices with AMD graphics.
- Ceus now logs font loading and Vulkan memory details to help diagnose missing text and graphics.

## [v0.29.0](https://github.com/Dittobyte/Ceus/releases/tag/v0.29.0)

- Gameplay is capped at 30 FPS to keep feeding, menus and dialogue at their intended speed. Frame generation is disabled.
- Frame pacing now corrects small delays gradually in every VSync mode. Dynamic resolution targets 30 FPS.
- Choose Quick Play to load shaders as you play or Preload all to prepare known shaders before gameplay.
- Set up Ceus directly from an NSZ or XCZ base game and use either an NSP or NSZ update.
- Volume changes are smoother, loud peaks are limited and buffering accounts for your audio device’s sample rate.

### Shader loading

Choose a mode under **F1 → Advanced Video → Compatibility** and restart Ceus. Auto uses Quick Play on AMD GPUs and Preload all elsewhere. Effects missing from the known shader set may still cause a brief pause on first use.

### Compressed game files

Keep the base game, update **1.1.1** and `prod.keys` together in one folder. Leave extra space on the Ceus data drive for temporary files during import. Existing NSP, XCI and extracted installations need no conversion.

## [v0.28.0](https://github.com/Dittobyte/Ceus/releases/tag/v0.28.0)

- Install, set up and update Ceus in Dittobyte Launcher.
- Manage settings, controller bindings, mods and saves from the Ceus tabs.
- View setup logs and export diagnostics from About.
- Game updates keep your saves and settings in a separate data folder.
- After setup, use `--play` to start Ceus directly.

First-time setup requires a Dittobyte Launcher version with Ceus support. If Ceus is missing from your library, keep your current installation until the launcher update arrives.

## [v0.27.3](https://github.com/Dittobyte/Ceus/releases/tag/v0.27.3)

- Fixed rendering of area names and battle style text during transitions.
- Improved recovery from failed builds and damaged game libraries on Windows.
- Enabled Vulkan robustness2 by default on supported AMD GPUs on Linux.
- Flagged cheats that conflict with the built-in 60 FPS mode.

[All releases](https://github.com/Dittobyte/Ceus/releases)
