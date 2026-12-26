---
name: plexamp-skin-guide
description: Plexamp skin family (.plexampskin bundles and skin.json, the Caldera skin format) — where the published spec is, what the corpus uses, the engine's layers (expansion, Yoga layout, the skin language interpreter, SkSL-to-Metal shaders, the Metal renderer), the corpus and the Plexamp-desktop oracle, and the backlog. Use before Plexamp skin work, when a Plexamp skin looks or behaves wrong, or when reading a skin.json.
---

# Plexamp skins

Read this before Plexamp skin work. The family pattern is `skin-subsystem-blueprint`; the locked
decisions are `docs/plexamp/phase-0-decision-record.md`; the backlog is `tasks/PLEXAMP_TASKS.md`.

**The rule for this family:** the format's owner publishes its spec for skin authors, and that spec,
the skins' own files and Plexamp's screen are the evidence. Never decompile, read or run Plexamp's or
the skins site's engine (`canvaskit.wasm`, the engine `skin-lint.mjs` fetches).

Plexamp desktop has a fixed reference, so a sweep diff in this family against the oracle is a defect,
not unclassified (`skin-subsystem-blueprint` § *A sweep diff is unclassified*).

## Where things are

| What | Where |
|---|---|
| the format, what the corpus uses, what was decoded | `reference/format.md` |
| corpus, probe flags, oracle | `reference/harness.md` |
| engine (no AppKit) | `Sources/NullPlayer/PlexampSkin/` |
| window | `Sources/NullPlayer/Windows/PlexampSkin/` |
| NullPlayer's windows' colours | `PlexampSkinPalette`: read from one frame of the skin drawn at 390×760 as it loads; the ground is the player's body, the colour at its sides (`body(of:)`) |

## Symptom → file

| Symptom | Read |
|---|---|
| a skin refuses to load | `reference/format.md` § *Containers*; the decision record § *Loading limits* |
| a node sits in the wrong place or size | `reference/format.md` § *How a skin is built* (layout row) |
| a shader draws wrong or fails to compile | `reference/format.md` § *Decoded* |
| the window stutters, or a frame is slow | `reference/harness.md` § *Frame cost* |

## Debugging a live defect

Read `skills/live-ui-testing` before diagnosing anything that only reproduces on screen, and
`winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*, the reference
implementation of that workflow. This family adds the oracle: wear the same skin in Plexamp desktop
at the same window size and state, and compare its screenshot (`reference/harness.md`).
