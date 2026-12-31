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
| `qualify [level]` | route 5 | a verdict on the level, with what stands in its way; no engine change |
| `develop <row or level>` | routes 1 to 6 for that work, the user deciding | a PR |
| `auto` | the same for the lowest open level, unattended | a PR ready to merge, or merged if allowed |
| `auto all` | `auto`, level after level, one PR each | nothing left, or a stop |

A question about both, "what's missing and are we qualified", runs routes 1 and 5. Neither needs a debug build; route 4 does.

### Before an `auto` run

1. Run route 1, so the questions can name the work.
2. Ask everything in one go; nothing is asked later:
   - `pre-pr-review`'s two questions for full automation: the changelog entry, and whether merging is allowed;
   - that the run may open, resize and pause Plexamp and launch NullPlayer, with the Mac awake, unlocked and not in use;
   - if the level needs a newer Plexamp, that the run may update it, with Beta Updates on if only a beta has the level;
     if Plexamp can't do that itself, the user installs it before the run starts (`harness.md` § *Updating Plexamp*);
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
2. Read each new changelog entry in full, and for a node it touches the node's row in `skins.md`: `gaps` reads a node's
   keys from prose and can miss one. The scripts find names, not meaning: a behaviour changed under an old name
   shows only here.

```bash
skills/merge-qualification/scripts/preflight.sh | grep -E 'debug-build|oracle-plexamp'
python3 -I skills/plexamp-compatibility/scripts/compat.py drift
python3 -I skills/plexamp-compatibility/scripts/compat.py gaps --status missing
swift test --filter PlexampReferenceSkinTests
```

**Confirm it took:** a `CURRENT` or `DRIFT` line and a `GAPS` line. Exit 2 means the check was not made; report that, never "no changes".

| Status | Means |
|---|---|
| `missing` | the engine's source never names it |
| `unproven` | named in the source, in no reference skin; it may do nothing (`opens` did, P47) |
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

**Confirm it took:** `ACCEPT reviewed=<version>`, then `CURRENT … entries=0 changed=none`.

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
6. File any difference left as a row that says `**Level <n> bug.**`. A cell the test measures also goes in `known` in
   `PlexampReferenceSkinTests.swift` with that row; closing the row while the cell is still wrong fails `qualify`.

**Confirm it took:** the reference tests pass with nothing new in `known`, and `gaps` shows the level's names as `covered`.

## Route 5. Qualify

Use after route 4, after Plexamp was updated, and before saying that NullPlayer supports a level. `reviewed` in
`state.json` says only what was read; `target` is the level being built to; `qualified` holds the verdicts.

1. Capture the reference skins in Plexamp, and run their tests, keeping both outputs. The capture resizes Plexamp's
   window and leaves it at 960x640; the Oracle skin is put back.
2. Ask for the verdict. It is worked out from those outputs, the spec, the source and the backlog: never edit it by hand.

```bash
E=$(mktemp -d); G=skills/plexamp-skin-guide/scripts
PLEXAMP_ORACLE_CORPUS="$PWD/$G/probes" PLEXAMP_ORACLE_SIZES=960x640 $G/oracle_capture.sh "$E/plexamp" $(cd $G/probes && ls l[0-9]*.json | sed 's/\.json//') | tee "$E/capture.log"
swift test --filter PlexampReferenceSkinTests > "$E/test.log" 2>&1
python3 -I skills/plexamp-compatibility/scripts/compat.py qualify --evidence "$E"
```

**Confirm it took:** a `QUALIFY level=… plexamp=… verdict=…` line. `yes` needs every skin good in both players, a skin
of the level itself, and nothing `missing` or `unproven` at or below it (a name the spec gives no level counts at every one).
`no` prints what is in the way: each is a row, or becomes one. An unproven name is cleared by a cell in a reference skin, or
by the user declining it (route 2). Exit 2 means no verdict; a log older than the code or the skins is refused.

**An open bug doesn't fail a level.** The verdict lists it under `open`. A bug fails it only when its row says
`**Blocks qualification**`: a skin won't load, a control doesn't work, or content can't be seen or read. Propose the mark and
let the user decide; `auto` sets it and says so in its report.

A level is called supported only on a `yes`, naming its open bugs. A PR that closes one row of a level needs a verdict no worse than before, not a `yes`.

## Route 6. Ship

Use when route 4 holds and route 5 has given its verdict.

1. Close the row into the archive, and update `format.md` and the table in `plexamp-skin-guide` § *What a key does here*.
2. Move `target`, `format.md` and the decision record to the next level only when the present one is qualified.
3. Run `pre-pr-review` from its § 0, in the mode already chosen; then `merge-qualification` if merging is allowed.

**Confirm it took:** the PR has its **Code quality review** section and gives the `QUALIFY` line.

## The report

End every run with: the spec's version and ours; gaps by level; rows filed, closed and stopped, with the reasons; the
`QUALIFY` line and what stands in its way; and what was not checked.
