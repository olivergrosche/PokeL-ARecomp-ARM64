<p align="center">
  <img src="assets/icon.png" alt="Ceus" width="96">
</p>

# Ceus guide

[Setup and updates](#setup-and-updates) · [Requirements](#requirements) · [Controls](#controls) · [FAQ](#faq)

> [!CAUTION]
> ## 🔊 Known issues in this version
>
> **1. Audio hiss.** Background music plays and most sounds are normal in towns, the field and battles, but the game's sound comes out quieter than it should. Turning the volume up brings out a **hiss**, heard most clearly in quiet scenes and on the **title screen**, whose soft music is buried under it.
>
> **2. Grey boxes on big titles.** When a large title leaves the screen (area names, *Strong Style* / *Agile Style* moves), **grey rectangles flash** where the text was, then disappear. The text itself reads correctly.


**Ceus** turns *Pokémon Legends: Arceus* Nintendo Switch code into a native 64-bit Windows and Linux program.
The game's ARM64 machine code is translated ahead-of-time (AOT) into C and compiled natively for x86-64. The Nintendo Switch OS kernel, filesystem, audio and Maxwell NVN graphics are reimplemented directly on top of Vulkan.

**No emulator runs while you play.** The game executes natively on your CPU and GPU.

> [!IMPORTANT]
> **You need your own copy of the game with update 1.1.1.** Ceus does not bundle any game code, ROMs, assets, textures or encryption keys. To import game packages, you also need `prod.keys` from your own console.

---

## Features

### Performance & Engine
- **Frame rate**. Ceus caps gameplay at 30 FPS, including when you start with `--play`. At 60 FPS, food can [disappear before wild Pokémon eat it](https://github.com/Dittobyte/Ceus/issues/9), and dialogue and menus can run too fast. Dittobyte Launcher shows **60 FPS** and **Frame generation** as disabled. Ceus ignores older settings that enabled them.
- **VSync**. Use FIFO to synchronize with the display, Mailbox for lower latency or immediate presentation if you accept possible screen tearing. The 30 FPS gameplay cap applies in every mode.
- **Internal Resolution Scaling**: From 25% up to 4x native 1080p (4K UHD) with Dynamic Resolution scaling, plus a **720p (Switch handheld)** option, the default of the *Light* profile, for Steam Deck, integrated GPUs and entry-level cards.
- **CPU / GPU overlap (automatic)**: the CPU builds the next frame while the GPU draws the current one. It is turned off automatically on CPUs with 8 threads or fewer and on AMD GPUs, where it crashed in the past (override in **F1 > Advanced Video > Compatibility**, or with `CEUS_GPU_OVERLAP=1` / `0`).
- **High Core-Count Scaling (Intel Xeon & Multi-Core CPUs)**: Dynamic worker thread scaling (up to 8 parallel texture deswizzling threads on 16-24+ thread CPUs) to reduce texture streaming stalls.
- **Dedicated GPU Memory Unlocking (Intel Arc & High-VRAM GPUs)**: Full 3.1 GB physical pool unlocked for GPUs with dedicated VRAM (such as the 12 GB Intel Arc B580 Battlemage), preventing memory thrashing.

### Graphics & Upscaling
- **Separated Options Menu**: Open **F1 > Video** for display, resolution and VSync options. **Advanced Video** includes upscaling, shadows, lighting and reflections.
- **Native In-Engine Draw Distance**: Adjustable entity and vegetation rendering radius in C code without external mods (*Standard 1x*, *High 2.5x*, *Ultra 4x*). Wild Pokémon and NPC spawn distance up to 150m, trees visible up to 800m.
- **Hisui Color Enhancement & Tonemapper**: High-fidelity Vulkan presentation post-processing filters (*Hisui Vibrant* and *Hisui Cinematic*) removing the washed-out gray haze with zero CPU overhead.
- **Intel XeSS (Xe Super Sampling)**: AI neural upscaling accelerated by hardware XMX engines on Intel Arc GPUs (Ultra Performance to Native AA).
- **AMD FidelityFX FSR 1, FSR 2 (temporal)**, and **SMAA** anti-aliasing.
- **AMD FSR 3.1 (temporal) — 🧪 Experimental**: **F1 > Advanced Video > Temporal anti-aliasing > AMD FSR 3.1**. More detail in motion and fewer trails than FSR 2. Fast-moving objects can still leave a slight trail (motion is estimated from the camera only).
- **Contrast-Adaptive Sharpening (RCAS)**: Real-time image clarity adjustment.
- **Custom Shading & Lighting**: Screen-space ambient occlusion (XeGTAO), water reflections (SSR), screen-space indirect lighting (SSGI), and high-resolution shadow mapping (up to 4x).
- **HDR Display Output**: scRGB / HDR10 support with peak brightness tuning.
- **HD Texture Pack Loader**: Direct loading from `textures/hd/`.
- **Ultrawide 21:9 / 32:9 (Hor+) — 🧪 Experimental**: with **F1 > Video > Aspect ratio > Unlocked (ultrawide)** the image fills any window shape: wider screens show more of the world at the sides, with no stretching. The window's shape is detected automatically. *Tested on a real 32:9 monitor in the open world, but battles, cutscenes, interiors and menus are not fully tested yet — bugs may occur* (objects popping in at the screen edges, effects or UI out of place). Please report them in [issue #1](https://github.com/Dittobyte/Ceus/issues/1). *Original 16:9* keeps the game's framing with side bars.

- **HUD that follows the world in ultrawide** ([#15](https://github.com/Dittobyte/Ceus/issues/15)): the capture reticle, the "!" over a Pokémon that saw you, speech bubbles and map markers now sit on the Pokémon or place they mark at 21:9 / 32:9; the rest of the HUD stays in its 16:9 layout.

- **Field of view slider**: **F1 > Video > Field of view** (45–90) widens the game's own camera. Scenery, particles, torch fire, Pokémon eyes and alert marks and the damage vignette all follow it, and the title screen keeps its framing.

### Cheats — 🧪 Experimental
- Atmosphere cheat files for version 1.1.1 (`AEE8F150DDA1B5A8.txt`, or a whole `atmosphere` folder) go in the `cheats` folder inside the Ceus data folder. **F1 > Cheats** lists them with a switch each.
- Ceus keeps recognized 60 FPS cheats and cheats that conflict with its built-in patches disabled, even if previously enabled.
- **Cheats that change values** (money, items...) work at once. **Code cheats** (catch rate...) change the game's code: restart through Dittobyte after changing one to rebuild the game code.
- A cheat can break a save or crash the game: keep a backup (`save/backups/`) and turn cheats off before reporting a bug.

### Stability
- **Shader loading**. Choose a mode in Dittobyte under **Ceus → Settings → Video** or in the game under **F1 → Advanced Video → Compatibility**. Changes take effect the next time you start Ceus.
  - **Auto** (default) uses Quick Play on AMD GPUs and Preload all on other GPUs.
  - **Quick Play** starts sooner and loads shaders as you play. You may notice brief pauses when effects first appear.
  - **Preload all** spends more time at startup preparing known shaders from the installed set and your local cache. Effects missing from both can still cause a hitch.
- **Performance tip:** overlays that hook into the game (RivaTuner / MSI Afterburner, OBS game capture, Discord overlay...) cost a lot here: on the test machine closing them cut the worst camera-turn hitch from 244 ms to 82 ms ([#10](https://github.com/Dittobyte/Ceus/issues/10)).
- **Command lists are protected from being overwritten**: the game hands its command memory out again much sooner than this port can translate it. Lists are now kept in the port's own memory until they are translated. This fixed the crashes in Jubilife's Floaro Main Street ([#7](https://github.com/Dittobyte/Ceus/issues/7), [#12](https://github.com/Dittobyte/Ceus/issues/12)).
- **Offline network service**: features that try to go online (for example *Connect to the internet* in the menu) are told the Switch is offline instead of crashing the game.
- **Diagnostic log**: `logs/Ceus.log` shows game speed vs real time (`[speed]`, every 10 s) and every setting changed in game (`[settings] changed`), which helps with bug reports.

### Saves & Safety
- **Automatic Save Backup Rotation**: Creates timestamped backups in `save/backups/main_YYYYMMDD_HHMMSS.bak` whenever the game commits save data, retaining the 10 most recent copies.

### Controls & Input
- Any modern gamepad via SDL3: Xbox, DualShock 4, DualSense, Nintendo Switch Pro Controller, Steam Deck.
- **Button icons that follow your bindings**: Xbox and PlayStation icons show the button you actually press, whether your controller is mapped by position (Switch layout) or by letter (`bind_pad_a = south`: Xbox A / cross confirms). Changes apply from the next start.
- Full Keyboard & Mouse support with smooth mouse-directed camera and customizable keybindings.
- Dynamic controller button glyphs matching your active controller layout.

---

## Supported Version

| Game | Title ID | Target Version | `main` Build ID |
|---|---|---|---|
| **Pokémon Legends: Arceus** | `01001F5010DFA000` | **1.1.1** (update v262144) | `AEE8F150DDA1B5A8` |

---

## Requirements

| Component | Minimum | Recommended |
|---|---|---|
| **Operating System** | Windows 10/11 64-bit or Linux x86-64 (glibc 2.35+) | Windows 11 / Modern Linux |
| **Processor** | x86-64 with AVX2 (4 Cores). CPUs with only AVX1 (e.g. Xeon v2 / X79, Sandy / Ivy Bridge) also work: the game code is compiled in a compatibility mode, automatically and a little slower | Intel Xeon E5 / Core i5/i7/i9 or AMD Ryzen (8+ Cores) |
| **Graphics Card** | GPU with Vulkan 1.2 (1.3 recommended) and an up-to-date driver (4 GB VRAM) | **Intel Arc B580 (12 GB)** / RTX 3060+ / RX 6600+ |
| **System Memory** | 8 GB RAM | 16 GB+ RAM |
| **Storage** | ~12 GB free, plus temporary space for compressed packages | SSD / NVMe |

Ceus supports x86-64 Windows and Linux. ARM64 and Android are unsupported.

## Setup and updates

1. Open Dittobyte Launcher, select **Ceus** and click **Install**.
2. Put these three files together in one folder. Ceus handles compressed packages during setup, so you can mix formats without converting anything.
   - Base game (`.nsp`, `.xci`, `.nsz` or `.xcz`)
   - **1.1.1** update (`v262144`, `.nsp` or `.nsz`)
   - `prod.keys` from your console

   If you already extracted the game with update **1.1.1** applied, use the folder containing both `exefs/` and `romfs/` instead.
3. Select **Choose game files** in Dittobyte, pick that folder and click **Set up**. Allow 10–25 minutes for the first build, depending on your CPU.
4. Click **Play**.

For NSZ or XCZ imports, leave enough extra space on the Ceus data drive for the uncompressed contents of the packages during setup.

Dittobyte checks for releases at startup and every 30 minutes. Close the game and click **Update** when a new release is available.
Some changes to the compiler require another build.

After setup you can skip the launcher with `Ceus.exe --play` on Windows or `./Ceus.AppImage --play` on Linux.
Run the executable in the installed version folder to use the same saves and settings.

Dittobyte keeps your Ceus data in `ceus/data/` under the launcher's local data directory. It passes this path to Ceus as `CEUS_DATA`.
Your `save/` folder, `ceus.ini` settings, mods, cheats and logs live there, separate from the versioned installation.

## FAQ

- **The sound is quiet or I hear hiss on the title screen.** Adjust **F1 → Audio → Volume** gradually. The default is 300%. A limiter controls loud peaks, but boosting the volume can also make [background hiss](https://github.com/Dittobyte/Ceus/issues/17) more noticeable.
- **Grey boxes around *Strong / Agile Style* text.** Known issue ([#26](https://github.com/Dittobyte/Ceus/issues/26)). If the text itself has a **dark rectangle behind it**, that comes from a translation mod's image, not from Ceus: disable the mod and compare.
- **Turn off Discord status (when available):** **F1 > Game > Discord status**.
- **Where are the logs?** Open **Ceus → About → Logs** in Dittobyte. The latest session is `Ceus.log`.
- **The game won't start / the graphics driver crashed.** Update your graphics card's driver from the vendor's site (NVIDIA / AMD / Intel), not Windows Update: old drivers are the most common cause. Then delete the `cache` folder in the Ceus data folder and try again.
- **The game code build failed.** Turn code cheats off (F1 > Cheats) and try again; check there are ~4 GB free. If it keeps failing, open an issue with the newest log.

## Reporting a Bug

1. In Dittobyte Launcher, open **Ceus → About → Save logs**. Review the ZIP for personal information before sharing it.
2. Choose **Report a bug** and describe what happened, the steps to reproduce it and your hardware. Include the ZIP if relevant. Press **F10** for a screenshot.
3. Turn off cheats and list any mods you use. Never attach game files or keys.

## Controls

| Keyboard | Action | Gamepad |
|---|---|---|
| W / A / S / D | Move player | Left Stick |
| Mouse Movement | Camera control | Right Stick |
| Left Click | Throw Pokéball / Attack (ZR) | ZR |
| Right Click | Aim (ZL) | ZL |
| Space / Shift | Dodge Roll / Sprint (Y / B) | Y / B |
| F1 / Esc | Settings Menu | + / − |
| F10 | Save Screenshot (`screenshots/`) | - |
| F11 | Fullscreen toggle | - |
