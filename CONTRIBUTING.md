# Contributing to Ceus

## Reporting bugs

Follow the [reporting guide](docs/guide.md#reporting-a-bug) and open a [Ceus issue](https://github.com/Dittobyte/Ceus/issues).
Include the Ceus and Dittobyte Launcher versions, operating system, CPU, GPU, driver, steps to reproduce, and expected and observed results.
For visual problems, include a screenshot, window size and aspect ratio. Review logs for personal paths before sharing.

## Working on Ceus

Start a branch from `main` and target `main` with your pull request. Keep each change focused and describe how you tested it.
Match the surrounding code and explain non-obvious behavior in comments. Keep paths and personal information out of commits.

**Never commit or attach game files, console keys, extracted assets, saves or generated game code.**
Use your own copy of the game with update **1.1.1** for local testing. See the [Windows](docs/BUILD-windows.md) and [Linux](docs/linux.md) build notes.

## Project layout

- `tools/gen.py` translates ARM64 to C in `generated/`. Generation checks the original instructions at patch sites.
- `runtime/kernel.c`, `runtime/loader.c` and `runtime/services/` implement OS services.
- `runtime/hle/` contains host-side hooks. Check game-specific addresses before changing these.
- `runtime/nvn/` handles graphics commands, shader translation and the Vulkan renderer.
- `runtime/ui/` contains the in-game menu and setup code.

## Testing your change

Use a scratch data directory for testing and keep backups of saves. Check the result in game for changes that affect rendering or gameplay.
Set `CEUS_VK_VALIDATION=1` for Vulkan validation logging or `CEUS_VK_VALIDATION_STOP=1` to fail on the first validation error with the Khronos layer installed.

`python tools/test_save.py` exercises the production save handlers against temporary files, without game data.

Build-cache regression tests use synthetic inputs and the production scheduler:
`python tools/test_build_cache.py` and `python tools/test_gamebuild_resume.py`.
On Windows, also run `python tools/test_windows_processes.py` to check independent
helper process trees, descendant cleanup and crash exit codes. `CC` / `CXX` select
the native compiler (defaults: `clang` / `clang++`). For a release smoke test,
cancel a real game-code build after some objects finish, resume it, inspect the
reused/compiled counts in the log, and launch the resulting game library.

## License

By contributing, you agree that your contributions are licensed under the project's [MIT License](LICENSE).
