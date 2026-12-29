# Building Ceus on Windows (x86-64)

Use Python 3.12, the .NET 8 SDK, Git Bash and MSYS2 UCRT64. See [the CI workflow](../.github/workflows/build-all.yml) for the full package list.
The UCRT64 toolchain needs Clang, LLD, GCC, binutils, SDL3, Vulkan headers and loader, shaderc, SPIR-V Tools, pkgconf and Vulkan Memory Allocator.
Install make, NASM and diffutils in MSYS2.

## Package

From Git Bash at the repository root, with MSYS2 installed at `C:\msys64`, run

```sh
(
    export PATH="/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH"
    unset INCLUDE LIB LIBPATH
    ZIP=1 bash tools/ceus/dist.sh
)
```

The launcher consumes `build/dist/Ceus-X.Y.Z-win64.zip`. Keep `Ceus.exe` with its DLLs, compiler and setup helpers.
Use Dittobyte Launcher for installation and updates. Its `CEUS_DATA` directory holds writable player data across releases.
Keep game files, generated code and keys out of the package.

## Tests
- `tools/test_translate.sh`: shader translator fuzz (MSL output unchanged, GLSL compiles and validates).
- `tools/test_vk_pipelines.sh`: fuzzed shaders through the backend's compile/reflection into real pipelines.
- `CEUS_VK_VALIDATION=1` with `VK_ADD_LAYER_PATH` pointing at `C:\msys64\ucrt64\bin`: Khronos validation layer.
- Run test windows directly, not under MSYS `timeout` (it stalls the window).
