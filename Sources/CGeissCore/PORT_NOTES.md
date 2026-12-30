# Geiss Upstream Port Notes

Developer-only running log for the Geiss port. Not shipped in the .app.

## Upstream commit pinned

- Repo: https://github.com/geissomatik/geiss
- HEAD SHA at vendor time: `816f3f6a5ca70592da7583be70c06f6e3425d306`
- License: BSD-3-Clause (see `LICENSE` in this directory)

## Phase 4 closeout

### Architecture decision: `upstream/main.cpp` excluded from the build

The plan's literal phase-4 exit criterion is "all upstream files compile". The
port deviates: `upstream/main.cpp` (9557 lines, ~85% Win32 dialog procs /
registry I/O / Winamp DLL entry / DirectDraw setup / screensaver shell)
remains in the tree but excluded from compilation in `Package.swift`.

The platform-neutral subset of `main.cpp` — `FX_Init`, `FX_Pick_Random_Mode`,
`FX_Fini`, `GenerateChunkOfNewMap`, `RenderFX`, `GetWaveData`, `RenderDots`,
`RenderWave`, plus all of `Effects.h` and the palette routines from `video.h`
— is in the build via `upstream_port/geiss_port.cpp` (which `#include`s
`Effects.h` directly and contains line-for-line ports of the orchestration
functions).

Why not gate `main.cpp` itself with `#ifdef` blocks: the Win32 surface is
interleaved with the visual code throughout the file (e.g. the frame loop in
`render1` calls `lpDDSPrimary->Flip` mid-function; the auto-mode-switch logic
sits inside `WindowProc2`'s message pump). Carving it cleanly with `#ifdef`s
would still produce a translation unit that does nothing useful on macOS and
would obscure rather than clarify the actual port. The port-file approach
keeps the visual algorithms 1:1 with upstream and keeps the macOS-specific
plumbing in one place.

License compliance is preserved: `upstream/main.cpp` retains its BSD-3
copyright header and is shipped with the source (per the licence's
redistribution clause); compilation status is not a licence requirement.

### Cast audit

`grep -nE '\(int\s*\*\)|\(BYTE\s*\*\)|\(DWORD\s*\*\)' upstream/* upstream_port/*`:

- `proc_map.cpp:73,128,145,147` — inside the `#if 0`-gated MSVC asm
  dispatcher. Dead code in the build.
- `geiss_port.cpp:1580` — the active write
  `*((int *)(DATA_FX2 + A_offset + 4)) = R_offset_rel * bytewidth;` inside
  `GenerateChunkOfNewMap`. `DATA_FX2` is allocated 16-byte-aligned in
  `FX_Init`; `A_offset = ((long)y*FXW + (long)x) * 8` is always a multiple of
  8, so `A_offset + 4` is a multiple of 4. ARM64 4-byte alignment is satisfied.
  Strict-aliasing UB is intentional and matches upstream MSVC behaviour;
  `Package.swift` sets `-fno-strict-aliasing` to make the alias well-defined
  for the compiler.
- `main.cpp:5181,5208` — file excluded from build; not compiled.
- `video.h:400` — gated under `#if (GRFX==1)` (=0 in this port); not compiled.

No alignment hazards on ARM64.

### `__cxa_throw` link check

`nm -u .build/.../CGeissCore.build/*.o */upstream*/*.o | grep -E '__cxa_throw|__cxa_allocate_exception'` returns empty. No C++ exception machinery is
referenced; `-fcxx-exceptions` is *not* set in `Package.swift`'s `cxxSettings`
and does not need to be added. (Phase 1's plan flagged this as a check to
perform after the first build — confirmed clean.)

### Phase 4 exit-criterion status

| Criterion | Status |
|---|---|
| `swift build` green with all upstream visual code in the build | ✅ |
| `upstream/main.cpp` literally compiled | ⚠️ deliberately excluded; see above |
| `PORT_NOTES.md` asm-blocks annotated with replacements | ✅ |
| App launches → switches engine → renders something Geiss-like, no crash, no GL error, no blank output | ✅ verified via `Tests/NullPlayerAppTests/GeissEngineSmokeTests.swift` (10/10 runs pass; full 64-test suite green) |
| Cast audit clean on ARM64 | ✅ |
| `__cxa_throw` not linked → `-fcxx-exceptions` not required | ✅ |

## Phase status

- Phase 1: complete (stub engine, protocol seam, no upstream code in build).
- Phase 2: complete — vendored upstream verbatim into `Sources/CGeissCore/upstream/`,
  added `exclude: ["upstream"]` in `Package.swift` so nothing here is compiled yet,
  and recorded the audit below. **No upstream files were modified.**
- Phase 3 (this file): complete — Win32-shell files deleted from `upstream/`;
  remaining files have all `<windows.h>`, `<ddraw.h>`, `<dsound.h>`, `<vis.h>`,
  etc. include directives stripped (replaced with `// PORT(phase3): stripped …`
  marker comments — angle brackets are intentionally absent so the exit-criterion
  grep stays clean); all three `GetTickCount()` calls in `main.cpp` rewritten
  to `geiss_now_ms()`; `helper.cpp` rewritten with POSIX (`sysctlbyname` on
  Apple, `sysconf` elsewhere) replacing `GetLogicalProcessorInformation`;
  `geiss_now_ms()` and a `GeissAudioState` struct (replacing Winamp `vis.h`'s
  host audio buffers) added in `GeissCore.cpp`; `GeissCore_addPCM` /
  `GeissCore_setSpectrum` now populate `GeissAudioState`. **Upstream files
  remain excluded from the build** — phase 4 wires them in. The body deletions
  for dialog procs, registry I/O, and Winamp plugin entry described in the
  plan's Phase-3 work list are deferred to phase 4 as part of the
  compile-and-fix walk; only the strict exit-criterion grep is enforced now
  (`<windows.h>|<ddraw.h>|GetTickCount` → no hits).
- Phase 4 closeout (this commit): adds smoke-test verification and the
  audit / annotation work the plan calls for in the phase-4 exit
  criteria.
  * `GeissCore.h` / `GeissCore.cpp` gain a `GeissCore_diag` accessor that
    reports the engine's mode/effect state for tests and live debugging
    (`GeissCoreDiag` struct: active_mode, new_mode, y_map_pos,
    frames_this_mode, effects[9], gXC/gYC, iDispBits, FXW/FXH).
  * `Tests/NullPlayerAppTests/GeissEngineSmokeTests.swift` exercises the
    full lifecycle — `GeissCore_create` → `addPCM` → `setSpectrum` →
    `render` × N → `palette` → `destroy` — and asserts that the indexed
    framebuffer accumulates non-zero pixels and the palette is
    populated. Also verifies `GeissCore_nextEffect` advances the active
    mode within 60 frames. 10/10 runs pass; the full 64-test suite is
    green.
  * Asm-block annotations in this file now read "replaced by C in
    Process_Map" (or "gated out with DDraw blit path") for every
    block — phase 4 plan exit criterion satisfied.
  * Cast audit done — only one live cast, documented as relying on
    `-fno-strict-aliasing` and 4-byte-aligned on ARM64 by construction.
  * `__cxa_throw` link check done — empty; `-fcxx-exceptions` not
    needed.
  * Architecture decision documented: `upstream/main.cpp` stays in tree
    but excluded from compilation; the platform-neutral subset is in
    the build via `geiss_port.cpp`'s ports + `#include "Effects.h"`.
- Phase 5: audio path correctness implementation is in
  `VisualizationGLView.updatePCM`.
  * Swift computes a Winamp-host-style 256-bin magnitude spectrum from the
    512-sample mono PCM buffer with Accelerate (`vDSP_fft_zrip`). The FFT
    setup, Hann window, split-complex buffers, and magnitude buffer are
    allocated once per `VisualizationGLView` and reused.
  * Magnitudes are normalized into `[0, 1]` with `2/N` scaling plus a
    square-root response curve so quiet treble remains visible without
    clipping bass peaks. `projectMPCMGain` is applied before the FFT so
    the existing audio-sensitivity control affects Geiss too.
  * Spectrum pushes happen from the audio callback only when Geiss is the
    active engine. The push uses `engineLock.try()` to avoid blocking
    the audio thread behind render/engine-swap work; if the lock is
    busy, Geiss keeps its previous host spectrum until the next callback.
    `GeissEngine.setSpectrum` then takes the existing `coreLock`, so the
    C core still has one serialization point.
  * PCM waveform data remains delivered through `GeissCore_addPCM`;
    `geiss_port_set_pcm` takes the left and right channels as unsigned
    bytes (`128 == silence`) and stores them as the signed samples Geiss
    reads (#1345; it was a mono mix, stored biased).
    It also marks the host sound state active or silent from incoming PCM.
    Silent frames fade the indexed framebuffer toward black instead of
    running Geiss's autonomous effect loop; playback-idle clears the
    Swift-side PCM/spectrum snapshots so stale audio cannot keep the
    visualization alive.
- Phase 4c-8: the `GeissCore_*` C ABI is now wired through
  the port. `GeissCore.cpp`'s phase-1 stub bodies are replaced with calls
  into the real engine:
  * `GeissCore_create(w,h)` → sets FXW/FXH/FX_YCUT_*, calls
    `geiss_port_init_module()`, then `FX_Init()` (allocates VS1/VS2/
    DATA_FX, populates modeInfo[], runs the initial rush-map loop).
  * `GeissCore_destroy` → `FX_Fini()`.
  * `GeissCore_resize` → `FX_Fini()` + reset geometry + `FX_Init()`.
  * `GeissCore_addPCM` / `_setSpectrum` → `geiss_port_set_pcm` /
    `geiss_port_set_spectrum`.
  * `GeissCore_render(core, indexBuf)` faithfully reproduces upstream
    `render1()` (main.cpp:3756): RenderFX → Process_Map(VS1, VS2) →
    GetWaveData → RenderDots(VS2) → RenderWave(VS2) → swap VS1↔VS2 →
    `memcpy(indexBuf, VS1, FXW*FXH)`. After the frame, advance the
    warp-map generation by one chunk via `GenerateChunkOfNewMap(false,0)`;
    if `y_map_pos` transitions to -1 (chunk applied), invoke
    `FX_Pick_Random_Mode()` so the visualization auto-cycles through
    modes — same role upstream's GeissProc thread played.
  * `GeissCore_palette` → `geiss_port_get_palette`.
  * `GeissCore_nextEffect` / `_prevEffect` set `new_mode` directly and
    rush-map a regen.
  * `GeissCore_randomEffect` → `FX_Pick_Random_Mode()` + rush.
  * `GeissCore_currentEffectName` formats `"Mode N"` into a per-core
    static buffer.
  Geometry helper `geiss_set_geometry(w,h)` sets `FX_YCUT` to a one-pixel
  guard so NullPlayer's direct framebuffer display fills resizable windows
  instead of preserving upstream's large top/bottom mask band. The exit grep
  audit preserves all upstream variables. `swift build` green; `GeissEngine.swift`
  is unchanged — it already drove the C ABI correctly through phase 1.
- Phase 4c-7: direct ports of `FX_Random_Palette`,
  `PutPalette`, `CrankPal` from upstream `video.h:1390-1645`.
  * `CrankPal` is the float→float curve evaluator; ports verbatim.
  * `FX_Random_Palette` generates the next palette into `ape2[]`, either
    by replaying one of the 4 FX-style monotone REMAP/REMAP2/REMAP3 LUTs
    or by blending three CrankPal curves with the current `gamma`.
    `iBlendsLeftInPal` is reset to 18 so the next 18 frames cross-fade
    `ape[]` → `ape2[]`.
  * `PutPalette` runs the per-frame cross-fade. Upstream's
    `lpDDPal->SetEntries(...)` (gated under `#if (GRFX==1)`) is replaced
    by a copy from `apetemp[]` into a port-owned 256×4 RGBA buffer
    `s_geiss_palette_rgba`. `geiss_port_get_palette(out)` returns a
    snapshot of that buffer; `GeissCore_palette` will route through it
    in 4c-8. Geiss's `PALETTEENTRY` uses `peRed/peBlue/peGreen` (not the
    Win32 standard `peRed/peGreen/peBlue`); the port preserves that
    ordering for fidelity but swaps `peGreen` and `peBlue` when packing
    into RGBA so the Swift-side `GeissEngine` shader sees true RGB.
- Phase 4c-6: direct ports of `GetWaveData`, `RenderDots`,
  `RenderWave`, `RenderFX` from upstream main.cpp:7948-9481.
  * `GetWaveData` implements only the PLUGIN branch (DirectSound capture
    is not in the build path); reads `g_this_mod->waveformData` /
    `spectrumData` for level-trigger, smoothing, centroid normalisation,
    and FFT-based fourier analysis (`g_power[]`, `g_power_smoothed[]`).
  * `RenderDots` is the audio-driven dot-bursts (NUCLIDE effect).
  * `RenderWave` covers all 7 waveform-render modes verbatim, plus beat
    detection (`bBeatMode`/`bBigBeat` thresholds) and slide-shift
    triggering.
  * `RenderFX` is the per-frame effect dispatcher — calls ShadeBobs,
    Two_Chasers, Solid_Line, One_Dotty_Chaser, Nuclide, Grid,
    Drop_Solar_Particles* (all already compiled via Effects.h),
    Diminish_Center, plus PutPalette via the iBlendsLeftInPal blend
    pipeline.
  * `geiss_port_set_pcm` / `geiss_port_set_spectrum` populate the
    Winamp-stub module's audio arrays (8-bit unsigned, biased by 128 per
    Winamp vis convention) — `GeissCore.cpp` will delegate
    `GeissCore_addPCM` / `GeissCore_setSpectrum` through these in 4c-8.
  * `geiss_port_init_module` wires `g_this_mod = &s_geiss_stub_module`.
  * `AdjustRateToFPS` (upstream main.cpp:548) lands as an inline helper.
- Phase 4c-5: direct port of `GenerateChunkOfNewMap`
  (upstream `main.cpp:4312-5411`). The function builds DATA_FX2
  incrementally — one row of pixels per call — until a full frame's
  worth of warp-map weights + per-pixel cumulative-delta lookat offsets
  is written. When the chunk completes (`y_map_pos` reaches
  `(FXH-FX_YCUT)*FXW`) DATA_FX and DATA_FX2 swap so the new map takes
  effect on the next `Process_Map` invocation. All 25 modes (1–25) and
  the rotation-dither / custom-motion-vector branches are preserved
  verbatim. Win32-only call sites (`Get/WritePrivateProfileString`)
  survive but route through no-op stubs in `win_compat.h`. The
  cumulative-delta lookat offset write
  `*((int *)(DATA_FX2 + A_offset + 4)) = R_offset_rel * bytewidth;`
  relies on `-fno-strict-aliasing` (set in `Package.swift`'s
  cxxSettings) — same behaviour as upstream MSVC.
- Phase 4c-4: direct ports of `FX_Init`,
  `FX_Pick_Random_Mode`, `FX_Fini` from upstream `main.cpp:3869-4304`. The
  CModeInfo class (upstream `main.cpp:1258-1330`) and the
  `mode_motion_dampened` / `rotation_dither` / `custom_motion_vectors`
  arrays land here verbatim. The Win32 `GetWindowsPath` and `finiObjects`
  calls are replaced with no-op port helpers; `delete` calls in upstream
  `FX_Fini` are corrected to `free()` to pair with `FX_Init`'s `malloc`
  (the upstream code's `delete malloc-buffer` mismatch was undefined
  behaviour that happened to work on MSVC). The 16-byte alignment fix-up
  uses `uintptr_t` instead of upstream's `unsigned long` (which is 32-bit
  on Win64 but 64-bit on macOS — the original cast worked accidentally).
  REMAP / REMAP2 / REMAP3 pointers are wired to `_REMAP_VALUES[0..512]`
  early in `FX_Init` (upstream relies on `doInit()` to do this; the macOS
  port has no `doInit`).
- Phase 4c-3: `upstream/Effects.h` is now compiled directly
  into the build via `geiss_port.cpp`'s `#include`. ~1000 lines of real
  Geiss visual algorithms (`ShadeBobs`, `Diminish_Center`,
  `Drop_Solar_Particles_320`, `Drop_Solar_Particles`, `Solid_Line`,
  `Two_Chasers`, `Nuclide`, `Neutrons`, `One_Dotty_Chaser`, `Mode6Edges`,
  `Grid`, `DoCrystals`, `LoadPreset`, `SavePreset`, `LoadCustomMsg`)
  link cleanly. The file's full set of upstream globals (FXW/FXH/VS1/VS2/
  effect[]/mode/gXC/gYC/floatframe/intframe/center_dwindle/old_palette/…)
  is defined in `geiss_port.cpp` mirroring the upstream main.cpp 540–1330
  range. `PLUGIN=1` is defined so PLUGIN-conditional branches take the
  Winamp-vis path; `GRFX=0` is defined so DirectDraw blit paths in
  upstream code are gated out. `win_compat.h` gains lowercase `far` /
  `near` defines for 16-bit-memory-model leftovers (`unsigned char far *`
  parameters in `Solid_Line` etc.). Provisional stubs for
  `FX_Random_Palette` / `PutPalette` / `CrankPal` / `GenerateChunkOfNewMap`
  keep the link clean — real ports land in 4c-5 / 4c-7.
- Phase 4c-1+2: introduces the port scaffolding for
  preserving the *real* Geiss visual algorithms on macOS without trying to
  carve up upstream/main.cpp's 9557 lines of mixed Win32 + visual code.
  New files:
  * `include/win_compat.h` — typedefs (BOOL/BYTE/DWORD/LONG/HWND/HFONT/etc.),
    calling-convention macro stubs (WINAPI/CALLBACK/__cdecl/__forceinline/
    __declspec/FAR/PASCAL), helper macros (RGB, TEXT, _T, MAKEINTRESOURCE,
    min/max), inline no-op stubs for Win32 APIs the kept-but-non-rendering
    code paths reference (SetCursor, OutputDebugString, MessageBox,
    Get/WritePrivateProfileString, GetWindowText, GetCursorPos).
  * `include/winamp_vis_stub.h` — minimal API-compatible
    `winampVisModule`/`winampVisHeader` so upstream declarations parse.
  * `upstream_port/geiss_port.cpp` — owner of every global the upstream
    visual code expects (FXW, FXH, FX_YCUT_*, DATA_FX, VS1, VS2, iDispBits,
    slider1, bMMX, bBypassAssembly, core_clock_time, initial_map_offset).
    Currently only provides the global-definition site; subsequent
    sub-phases (4c-3..4c-8) include `upstream/Effects.h` directly into
    this translation unit and add ports of FX_Init / GenerateChunkOfNewMap /
    RenderFX / GetWaveData / RenderDots / RenderWave / FX_Random_Palette /
    PutPalette / CrankPal.
  Build wiring: `Package.swift` adds `headerSearchPath("upstream_port")`,
  drops `GEISS_PHASE_4B_STUBS` (geiss_port.cpp is now the authoritative
  global-definition site), and `proc_map.cpp`'s phase-4b stub block is
  removed. `upstream/main.cpp` stays excluded from the build but in tree —
  BSD-3 source-redistribution + canonical reference for the ports.
- Phase 4b: `upstream/proc_map.cpp` now compiles. The 24
  inline-`__asm` naked-function blocks (the runtime-pasted x86-32 dispatcher)
  are gated behind `#if 0`. `Process_Map` is rewritten as a portable C
  bilinear-blend warp — a direct port of the upstream `bBypassAssembly`
  fallback the original code already shipped (just commented out).
  `proc_map.cpp` defines stub globals (`FXW`, `FXH`, `DATA_FX`, etc.) under
  `#ifdef GEISS_PHASE_4B_STUBS`; the define is set in `Package.swift`'s
  `cxxSettings` and will be removed when `main.cpp` joins the build in a
  later sub-phase. Asm-block annotations from the phase-2 audit can now read
  "replaced by portable C in `Process_Map`" for all 18 `_proc_map_*` blocks
  and the 3 in-body filter passes; the 6 `video.h` MMX blocks are still
  pending (they'll be deleted with the surrounding DDraw-blit code).
  Header-include case fixed: `"proc_map.h"` → `"Proc_map.h"` to match the
  on-disk filename and silence clang's `-Wnonportable-include-path`.
- Phase 4a: `upstream/helper.cpp` is now in the compile set
  (`Package.swift` narrows the `exclude` list from `["upstream"]` to just
  `main.cpp`, `proc_map.cpp`, `LICENSE`, `README.md`). `helper.h` is on the
  internal header search path via `cxxSettings: [.headerSearchPath("upstream")]`.
  This is the proof-of-build for upstream files; the real engine wiring waits
  on subsequent sub-phases.
- Phase 4b–4z: pending — upstream `main.cpp` Win32-body deletion, `proc_map.cpp`
  asm rewrite (24 blocks → portable C dispatcher), `video.h` MMX/blit prune,
  effect-core wiring through the C ABI, then first real Geiss render.

## File classification

Each upstream file is marked KEEP (effect core, will be ported in phase 3+) or
DELETE-IN-PHASE-3 (Win32 shell — Winamp plugin glue, screensaver entry points,
DirectDraw / DirectSound / DirectInput, Win32 dialogs, registry, MFC, CPU
detection, Win32 resource scripts).

| File | Class | Notes |
|---|---|---|
| `main.cpp` | KEEP (heavy strip) | 9557 lines. Contains the frame loop, palette/beat/effect-switch logic that we need, but also Win32 shell, dialogs, registry, Winamp plugin entry. Phase 3 strips Win32 includes and dialog/reg/Winamp-entry function bodies; keeps frame/palette/beat code. |
| `Effects.h` | KEEP | 1069 lines of pure effect routines. No `__asm`, no Win32. Should compile under clang nearly as-is (audit casts in phase 4). |
| `proc_map.cpp` | KEEP (asm rewrite) | Per-pixel transformation engine. 24 `__asm` blocks (see "Asm blocks" below) — must be replaced with portable C in phase 4. |
| `Proc_map.h` | KEEP | Includes `<time.h>` only; no Win32. Should compile clean. |
| `video.h` | KEEP (asm rewrite) | Effect routines with 6 MMX/`__asm` blocks (memcpy/blit variants). Replace with portable C in phase 4. |
| `helper.cpp` | KEEP (strip) | Utility helpers; pulls in `<windows.h>`, `<malloc.h>`, `<tchar.h>`. Strip Win32 / use plain C runtime in phase 3. |
| `helper.h` | KEEP | No Win32 in the header itself. |
| `DEFINES.H` | KEEP | Pure `#define`s; review for any Win-typedef leaks. |
| `Sysstuff.h` | DELETE-IN-PHASE-3 | CPU detection, MMX `emms`, `__try`/SEH, `<dinput.h>`. Replace any required helpers (CPU feature flags) with stubs returning the macOS truth — Apple Silicon has no MMX. 22 Win32 hits, 4 `__asm` blocks. |
| `SOUND.CPP` / `SOUND.H` | DELETE-IN-PHASE-3 | DirectSound *input* (audio capture). NullPlayer supplies PCM via `GeissCore_addPCM`; no replacement needed. |
| `outsound.cpp` / `outsound.h` | DELETE-IN-PHASE-3 | DirectSound *output*. Not used — NullPlayer owns audio out. |
| `VIS.H` | DELETE-IN-PHASE-3 | Winamp 2 vis SDK header. Replaced by our own `GeissAudioState` in phase 3. |
| `GETDXVER.H` | DELETE-IN-PHASE-3 | DirectX version probe (`<dinput.h>`). |
| `CPU_MHZ.H`, `CPU_TYPE.H`, `CYRIX.H` | DELETE-IN-PHASE-3 | x86 CPU detection. Irrelevant on Apple Silicon. |
| `AFXRES.H` | DELETE-IN-PHASE-3 | MFC resource header. |
| `resource.h` | DELETE-IN-PHASE-3 | Win32 .rc resource IDs. |
| `LICENSE` | KEEP | Required by BSD-3 redistribution; also bundled in phase 8. |
| `README.md` | KEEP | Upstream docs; useful reference. |

## Asm blocks

All 33 `__asm` hits (file:line). Phase 4 will replace each with portable C and
annotate the new function name here. **Format**: `<file>:<line>` — `<original snippet>`.

### `proc_map.cpp` (24 blocks — per-pixel map dispatch + filter MMX)

The 18 `_proc_map_*` naked-function blocks formed a hand-rolled function-table
dispatch (each `__declspec(naked)` and falling through into the next via
address arithmetic). Phase 4b gated them all behind `#if 0` and replaced the
runtime with a plain C inner loop in `Process_Map` (8-bit and 32-bit paths
separately). The 3 in-body filter-pass `__asm` blocks went the same way —
their surrounding code paths are no longer reached because `Process_Map_Asm`
itself is gated out (the C `Process_Map` is the active implementation).

- `proc_map.cpp:147` `_return_baby` — replaced by C: `Process_Map` returns
  through normal stack unwind.
- `proc_map.cpp:163-355` `_proc_map_8bit_part01..09` — replaced by C: 8-bit
  branch of `Process_Map` (port lives in `proc_map.cpp` post-`#if 0` block).
- `proc_map.cpp:362-578` `_proc_map_32bit_part01..09` — replaced by C: 32-bit
  branch of `Process_Map`.
- `proc_map.cpp:653`, `:718`, `:730` (filter / MMX) — gated out with the rest
  of `Process_Map_Asm`; the active `Process_Map` does not run a separate
  filter/smoothing pass (Geiss's smoothing is the bilinear blend itself,
  which is preserved).

### `video.h` (6 blocks — MMX memcpy/blit variants)

These were MMX-accelerated copies from the 8-bit indexed framebuffer onto the
16/24/32-bit DirectDraw surface. The macOS port outputs the indexed framebuffer
verbatim through `GeissCore_render`'s `indexBuf` argument and the GL
indexed-texture + palette-LUT fragment shader in `GeissEngine.swift`; the DDraw
blit path is dead code (gated by `#if (GRFX==1)`, defined as 0 in
`geiss_port.cpp`). The `__asm` blocks therefore have no replacement — the
operation they performed does not happen on macOS. `video.h` itself stays in
the tree (BSD-3 source-redistribution; canonical reference) but no part of it
is `#include`d by `geiss_port.cpp`.

- `video.h:489`, `:544`, `:680`, `:753`, `:833`, `:960` — gated out with the
  DDraw blit path; no portable-C replacement.

### `Sysstuff.h` (4 blocks — CPU/MMX detection, RDTSC)

File deleted in phase 3. Replacements:
- CPU-feature detection (`bMMX`) — defaulted to `false` in `geiss_port.cpp`.
- RDTSC timing — replaced by `mach_absolute_time` via `geiss_now_ms()`.

- `Sysstuff.h:47`, `:62`, `:84`, `:137` — file removed.

## Win32 / DDraw / Winamp symbols

Per-file count of hits for `GetTickCount|RegOpen|LoadString|HWND|HINSTANCE|DirectDraw|IDirectDraw|<windows.h>|<ddraw.h>|<dsound.h>|<dinput.h>|<mmsystem.h>|<commctrl.h>|<shellapi.h>|<regstr.h>|<tchar.h>|<vis.h>` (case-insensitive on the angle-bracket includes):

| File | Hits | Phase 3 disposition |
|---|---|---|
| `main.cpp` | 99 | Strip Win32 includes (lines 498, 499, 506, 524, 525, 532, 533, 536, 537), `vis.h` include (line 592), and dialog/registry/Winamp-entry function bodies. Replace 3 `GetTickCount()` calls (lines 1587, 1594, 1638) with `geiss_now_ms()` (defined in `GeissCore.cpp` via `mach_absolute_time`). |
| `Sysstuff.h` | 22 | File deleted. |
| `GETDXVER.H` | 19 | File deleted. |
| `helper.cpp` | 2 | Drop `<windows.h>`, `<tchar.h>`; replace `_T(...)` macros with plain literals. |
| `outsound.h` | 2 | File deleted. |
| `VIS.H` | 2 | File deleted. |
| `proc_map.cpp` | 1 | Drop `<ddraw.h>` and `<memoryapi.h>`. |
| `outsound.cpp` | 1 | File deleted. |
| `SOUND.CPP` | 1 | File deleted. |

`main.cpp` line refs for the most disruptive symbols:

- `#include <windows.h>` — line 498
- `#include <regstr.h>` — line 499
- `#include <mmsystem.h>` — line 506
- `#include <windowsx.h>` — line 524
- `#include <ddraw.h>` — line 525
- `#include <mmreg.h>` — line 532
- `#include <dsound.h>` — line 533
- `#include <commctrl.h>` — line 536
- `#include <shellapi.h>` — line 537
- `#include "vis.h"` — line 592
- `GetTickCount()` — lines 1587, 1594, 1638

## Phase-3 deletion list (canonical)

Delete these files outright in phase 3:

- `Sysstuff.h`
- `SOUND.CPP`, `SOUND.H`
- `outsound.cpp`, `outsound.h`
- `VIS.H`
- `GETDXVER.H`
- `CPU_MHZ.H`, `CPU_TYPE.H`, `CYRIX.H`
- `AFXRES.H`
- `resource.h`

## Phase-3 strip-but-keep list

These remain in the build set after phase 3 but with Win32 surface removed:

- `main.cpp` — strip Win32 includes; remove dialog procs, registry I/O, Winamp plugin entry, screensaver `WinMain`; keep frame/palette/beat/effect-switch code. Route `GetTickCount` → `geiss_now_ms()`.
- `helper.cpp`, `helper.h` — strip `<windows.h>`/`<tchar.h>`/`<malloc.h>`.
- `proc_map.cpp`, `Proc_map.h` — strip `<ddraw.h>`/`<memoryapi.h>`; asm blocks remain (replaced in phase 4).
- `video.h` — Win32-clean already, but the DDraw blit code paths around the asm blocks become dead and should be pruned in phase 4 alongside the asm rewrite.
- `Effects.h`, `DEFINES.H` — keep as-is, audit only.
