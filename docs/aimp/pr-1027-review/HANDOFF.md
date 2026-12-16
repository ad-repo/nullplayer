# Handoff: fix PR #1027's S1 and S2 review findings

You are taking over the review fixes for **PR #1027** (`feature/aimp-skins` into `main`: AIMP skins
ship in release builds), https://github.com/ad-repo/nullplayer/pull/1027, issue #1026.

## Your work

1. **`S1-critical.md`**: ten critical findings. A hostile skin can hang or exhaust the app, or a
   tool can destroy user data. Do these first.
2. **`S2-high.md`**: Part A, fourteen real bugs, then fix. Part B lists S2 findings the
   maintainer already decided: change nothing there.

Every finding in both docs was checked against the code by a fresh agent on 2026-12-16 at
`71256c64`. Each entry records what held and what the verifier corrected, so trust the doc's
corrected wording over the reviewer's original. Line numbers drift by a line or two; re-read the code.

Everything below S2 (S3 and S4) is already logged: `tasks/AIMP_TASKS.md` rows 134–139 (block 15),
additions to rows 12, 16 and 42, and `tasks/MISC_TASKS.md` M128. It is not part of this handoff.

## Where the evidence is

`findings/` holds each reviewer's text, with file:line evidence, and the verdicts:

| Label in the docs | File |
|---|---|
| `pr#n` | `findings/0-pr-wide.md` |
| `script#n` | `findings/1-script.md` |
| `layout#n` | `findings/2-layout.md` |
| `paint#n` | `findings/3-painting.md` |
| `load#n` | `findings/4-loading.md` |
| `win#n` | `findings/5-windows.md` |
| `testA#n` | `findings/6-tests-a.md` |
| `testB#n` | `findings/7-tests-b-scripts.md` |

`findings/verified-ranked.tsv`: one row per finding (202 kept, 1 wrong): id, verdict
(CONFIRMED / PARTLY / WRONG), severity (S1–S4), reach, reason.

## State of the branch

- `feature/aimp-skins` is pushed, and PR #1027 is open and mergeable. The AIMP debug-only gate is
  removed (`b0f3404c`), the CHANGELOG has one AIMP entry plus the shared-change bullets, and the
  README lists AIMP.
- Two pre-PR code-quality review rounds are recorded in the PR description. CodeRabbit skipped
  the PR (351 files against its 100-file limit, and the subscription is cancelled), so there is no
  CodeRabbit round.
- After these fixes the PR description needs a section for this review, listing each S1 and S2
  item and what was done.

## How the maintainer works

- **Read first:** `CLAUDE.md`, then `skills/aimp-skin-guide/SKILL.md` (including *Do not
  over-measure*). For screen-only checks, `skills/live-ui-testing` and `skills/app-control`.
- **Ask before** committing, pushing, posting to GitHub, or running a whole-corpus sweep. A sweep
  limited to the affected skins (a few minutes) is fine. Say what you'll run and how long it takes.
- **No implementer or reviewer agents** unless the maintainer asks for one.
- **Prove each fix:**
  - a test that fails without it;
  - for a render change, before and after renders of the affected skins compared against the
    AIMP 5.40 captures in `~/Library/Application Support/NullPlayer/AIMPOracle/pairs/2026-12-11-corpus/`;
  - for a visible change, a live check in the debug build.
- **Changing code shared with other skin families** needs the maintainer's permission. Name the
  families and what changes for each.
- **CHANGELOG:** AIMP is unreleased, so AIMP fixes add no bullet. Edit the single "New: AIMP skins"
  entry only if what it says changes.
- **Never** delete captures or clips on your own judgement. Never chain `rm -rf` into a compound
  command.

## Hazard while S2 item 1 is open

`skills/app-control/scripts/launch.sh` runs `pkill -x NullPlayer`, which also quits the user's
installed `/Applications/NullPlayer.app`. Until it's fixed, check that no installed NullPlayer is
running before using `launch.sh`, or ask the maintainer. The same applies to the skin-screenshot
scripts (S2 item 2).

## Useful instruments

- **Render probe:** `AIMP_SKIN=<file or folder of symlinks> AIMP_RENDER_OUT=<dir> swift test
  --filter AIMPRenderDumpTests/testSweepsSkinOrCorpus`. Add `AIMP_RENDER_ITEMS=1` or
  `AIMP_RENDER_TARGETS=1` for layout and targets (`skills/aimp-skin-guide/reference/harness.md`).
- **Before/after builds:** `git worktree add --detach <dir> <commit>`, copy `Frameworks/` in with
  `rsync -a --ignore-existing` (a symlink doesn't work), then `swift build`.
- **Live debug build:** `skills/app-control/scripts/launch.sh 'aimp:<skin>'`, driven through the
  MCP server (`skills/mcp-server/scripts/mcp-call.sh`).
