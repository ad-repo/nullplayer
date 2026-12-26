# Plexamp skins backlog archive

Closed entries moved out of [`PLEXAMP_TASKS.md`](../../tasks/PLEXAMP_TASKS.md) so the live backlog stays a
list of work that is still open. Every row below is preserved **verbatim**, including the evidence it
was closed on. The next free number is in the live backlog's header.

## Closed

| ID | Item | Closed on |
|---|---|---|
| P38 | **Lucid draws only its cover.** A gallery skin (2026-12-26; all rights reserved, its author Evan). Its 708-line program reads the cover (`skin.art` over a 64x128 grid) to choose its colours: rendered with the oracle fixture at 960x640 for 90 frames, its `ink` is `#00000000` on every frame but the second (`#bfffffff`), `cardA` stays 0 and `cvW` 0, so its texts are drawn transparent and its card never shows. The cover itself lays out since `"aspectRatio": "art"` sizes a box. No capture from Plexamp yet: wearing it there for one needs the user's say | 2026-12-26. An `out` variable was cleared every frame, and Lucid sets `ink` only as its colours change. `out` values are now kept until set again, which the spec's own `oneAlbum` example and Tracer's `tapT = press ? 0.0 : tapT + realDt` both need. Of 98 corpus programs run 240 frames each way, only Lucid's and Tracer's values differ; Tracer, Amp, Canon, Cassette, Glass and Wheel score the same against Plexamp. Lucid's player and queue draw at 960x640, its ink `#bfffffff`; not compared with Plexamp, as there is no capture. (`cardA` is 0 by design with its card at the side.) |
