---
name: plexamp-compatibility
description: Keeps NullPlayer's Plexamp skins in step with the published Plexamp skin spec and the real Plexamp — finds what the spec changed and what NullPlayer lacks with deterministic scripts, files the tasks, develops an engine level against its own reference skin, updates Plexamp, compares the two players, and takes the work to a PR. Runs with the user deciding or fully automated. Use when asked what changed in the Plexamp spec, where the gaps are, whether Plexamp skins are up to date, to develop a Plexamp engine level or a gap row, to update Plexamp for testing, or to run Plexamp compatibility automatically.
---

# Plexamp compatibility

This skill owns the order, the modes and the stop conditions. Everything else has an owner, and this file only names it.

**Before writing a script or a skill, search `scripts/` and `skills/*/scripts/`.** Use what exists, else extend it;
create only what has no owner. The same holds for a procedure: link to its section, never restate it.

| Need | Owner |
|---|---|
| Spec changes and gaps | `scripts/compat.py` here (`-h` for its commands), with `state.json` |
| What this Mac can test, Plexamp's version and channel | `merge-qualification/scripts/preflight.sh` |
| The engine: which file does what | `plexamp-skin-guide` |
| Reference skins, capturing, comparing and updating Plexamp | `plexamp-skin-guide/reference/harness.md` § *The oracle* and the sections under it |
| Backlog rows | the header of `tasks/PLEXAMP_TASKS.md` |
| A defect in a skin | `skin-triage` |
| Launching and driving NullPlayer; screen-only defects | `app-control`; `live-ui-testing` |
| Code review, PR, CodeRabbit, merge | `pre-pr-review` |
| Behaviour before a merge | `merge-qualification` |

Only Plexamp's screen, its log and its published documents are evidence: never its engine or its code
(`docs/plexamp/phase-0-decision-record.md`).

## Modes

| Asked for | Does | Ends with |
|---|---|---|
| the skill alone, "what's missing" | routes 1 and 2 | a gap report and filed rows; no engine change |
| `develop <row or level>` | routes 1 to 5 for that work, the user deciding | a PR |
| `auto` | the same for the lowest open level, unattended | a PR ready to merge, or merged if allowed |
| `auto all` | `auto`, level after level, one PR each | nothing left, or a stop |

### Before an `auto` run

1. Run route 1, so the questions can name the work.
2. Ask everything in one go; nothing is asked later:
   - `pre-pr-review`'s two questions for full automation: the changelog entry, and whether merging is allowed;
   - that the run may open, resize and pause Plexamp and launch NullPlayer, with the Mac awake, unlocked and not in use;
   - if the level needs a newer Plexamp: that the run may update it on its own channel, or, when only a beta has the
     level, that the user installs the beta before the run starts;
   - `merge-qualification`'s plan, if merging is allowed.
3. Without leave to merge, `auto all` starts each branch from the last one.

### When `auto` stops

It writes the reason in the row, reports it, and goes on only to work that doesn't depend on it.

- The change would alter another skin family or shared behaviour (`CLAUDE.md` § *Rules*).
- It would reopen a locked decision, or needs a product choice (a row says so: "Needs a choice from the user").
- A long check is still unusable after its cause was fixed once.
- A cell still fails after three attempts at it.
- Plexamp can't be brought to the level: the PR may be opened, marked **not verified against Plexamp**; it is
  never merged, and its row stays open.

## Route 1. Find what changed

Use at the start of every run.

1. Check the machine, the spec, the gaps and the reference skins.
2. Read each new changelog entry in full. The scripts find names, not meaning: a behaviour changed under an old name
   shows only here.

```bash
skills/merge-qualification/scripts/preflight.sh | grep -E 'debug-build|oracle-plexamp'
python3 -I skills/plexamp-compatibility/scripts/compat.py drift
python3 -I skills/plexamp-compatibility/scripts/compat.py gaps --status missing
swift test --filter PlexampReferenceSkinTests
```

**Confirm it took:** a `DRIFT` line and a `GAPS` line. Exit 2 means the check was not made; report that, never "no changes".

| Status | Means |
|---|---|
| `missing` | the engine's source never names it |
| `unproven` | named in the source, in no reference skin; it may do nothing (`opens`, P47) |
| `covered` | a reference skin uses it too; its test says whether it is right |
| `declined` | decided against, with the reason in `state.json` |

## Route 2. File it

Use when route 1 shows drift, or a gap no row holds.

1. For each new entry, search the backlog and its archive for the same work, then add a row or extend one: a row for
   each engine level, naming the keys, the Plexamp version that has it, and its reference skin as the exit.
2. In `state.json` give the entry its decision, a list of row numbers and `no effect: <reason>`.
3. Record what will never be done under `declined`, as `<kind> <name>`. That is the user's decision, not the agent's.
4. Accept the newest version. This also refreshes the local copies of the spec.

```bash
python3 -I skills/plexamp-compatibility/scripts/compat.py accept <newest version>
python3 -I skills/plexamp-compatibility/scripts/compat.py drift | tail -1
```

**Confirm it took:** `ACCEPT reviewed=<version>`, then `entries=0 changed=none`.

## Route 3. Write the reference skin

Use before any engine code for a level or a gap.

1. Branch from `origin/main` (`git fetch origin` first).
2. Write `l<level>-<area>.json` from the spec, and see its cells fail here.
3. Bring Plexamp to the version the level needs, then wear the skin in it. A cell Plexamp refuses or shows red is a
   misread spec: fix the cell now, and record what the documents left out in `format.md` § *Decoded*.

The commands are `harness.md` § *The reference skins* and § *Updating Plexamp*.

**Confirm it took:** `ORACLE … bad=0` for the skin in Plexamp, and `PlexampReferenceSkinTests` failing here on the new cells only.

## Route 4. Develop and test

Use once Plexamp has confirmed the skin.

1. Capture the render sweep before the first change (`harness.md` § *The render sweep*).
2. Write the code where `plexamp-skin-guide` puts it, with a unit test for what a picture can't show: sound, a drag,
   a scroll, time.
3. Run the reference tests, the gates of `harness.md` § *The other gates*, and the full suite.
4. Capture the sweep again and compare with `scripts/png_diff.py --summary`. Plexamp is a fixed reference, so a corpus
   skin that changed is explained or it is a defect.
5. Compare the level's skins with Plexamp's captures, then try the change in the debug build.
6. Record the skin under `confirmed` in `state.json`, with Plexamp's version, the date, and the rows of any difference left.

**Confirm it took:** the reference tests pass with nothing new in `known`, and `gaps` shows the level's names as `covered`.

## Route 5. Ship

Use when route 4 holds.

1. Close the row into the archive, and update `format.md` and the table in `plexamp-skin-guide` § *What a key does here*.
2. Move the target level in `format.md` and the decision record only when every row at or below it is closed.
3. Run `pre-pr-review` from its § 0, in the mode already chosen; then `merge-qualification` if merging is allowed.

**Confirm it took:** the PR has its **Code quality review** section and says which Plexamp version it was compared with.

## The report

End every run with: the spec's version and ours; gaps by level; rows filed, closed and stopped, with the reasons; which
skins are confirmed and in which Plexamp; and what was not checked.
