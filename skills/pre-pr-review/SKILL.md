---
name: pre-pr-review
description: The procedure every PR goes through before it opens and through its CodeRabbit rounds after; it first asks the user for human-in-the-loop or full automation. Use as soon as the user sets full automation for a task, even before any code is written, to ask whether the change gets a changelog entry (§ 0); before opening any PR, after opening one, or when the user asks for a fresh-agent review or to triage or implement review findings.
---

# Pre-PR Review

Every PR is preceded by a code-quality review of the whole branch, and a PR whose description lacks
the **Code quality review** section below is not ready to open. Once it is open, CodeRabbit's review
goes through the same loop for one or two rounds (§ 5), and then, if the user has allowed auto
merge, the author agent merges it (§ 6). The review's lens is the
`thermo-nuclear-code-quality-review` skill; this skill is the process around it. The rest of the PR
description (issue, evidence, proof of testing, a How to test comment) is
`CONTRIBUTING.md` § *Required PR Description*.

Terms: the *author agent* is the agent that wrote the change; *the user* is the person opening the
PR.

## 0. Ask for the mode

When this skill starts, ask the user (AskUserQuestion in Claude Code) which mode to run, unless
the user already declared one in this task. A mode can be declared at any point, including at the
start of the task, before any code is written ("full automation", "fully automated"); it then holds
when this skill is reached, with no question asked.

- **Full automation**: fresh implementer agents decide and fix the findings, the author agent
  judges and may overrule them (§ 2), and nothing waits on the user until the PR is ready.
- **Human-in-the-loop (HIL)**: every finding goes to the user to accept or reject (§ 2).

The question has no default: if the user does not answer, ask again rather than choosing a mode.
The mode holds for the whole skill, the pre-PR review and every CodeRabbit round, unless the user
changes it. Neither mode authorizes the merge (§ 6).

**Full automation: ask about the changelog now.** As soon as the user sets full automation, whether in
answer to this question or at the start of the task, ask whether the change gets a `CHANGELOG.md`
entry (§ 3a), unless they already said. Nothing waits on the user later, so this is the only time to
ask. This question has no default either. In HIL it is asked in § 3a.

## 1. Run the review in a fresh agent

The author agent never runs the review itself: it reads its own change through the decisions it
already made and talks itself out of the findings. Run it in a fresh agent with no context from
writing the change: in Claude Code, a new subagent (not a fork, which inherits the conversation) or
a new session; with another tool, a new chat.

Give it only the `thermo-nuclear-code-quality-review` skill and the scope: the whole branch against
`origin/main` (`git fetch origin` first, never local `main`), plus uncommitted changes. Give no
account of what the change does or why it was built that way. It reviews only and changes nothing.

## 2. Decide what gets addressed

### HIL: the user decides

Hand every finding to the user exactly as returned, applying none of them. The user accepts or
rejects each one; only then does the author agent fix the accepted ones.

### Full automation: the implementer decides, the author agent may overrule

1. **The implementer decides and fixes.** Start a second fresh agent, a new subagent and not a fork,
   as the reviewer was. Give it the findings verbatim, with no commentary and no hint of which ones
   you expect to be wrong, and this brief: check each claim against the code and the platform (a
   finding can be mistaken), accept or reject each one with a reason, and implement only the
   accepted ones. It leaves its changes uncommitted, does not launch the GUI, and finishes with a
   build and the change's targeted tests passing. Its report gives one line per finding:
   ACCEPTED or REJECTED, the reason, and the files changed.
2. **The author agent judges the decisions.** Read every decision against the code, including the
   accepted ones. Where you disagree, overrule: revert an accepted fix you judge wrong, or implement
   a rejected finding you judge right, and write down why. Loose ends the implementer found but left
   alone (a stale cross-reference, say) are the author agent's call too: fix them, or log them as a
   `tasks/` row. Every overrule goes in the PR description (§ 4) and in the report to the user.
3. **The author agent tests the result** (§ 3). Code the author agent wrote in an overrule is
   verified on screen even if it looks headless; that call is the author's own, so it is not left to
   the author's judgment. Its evidence goes in the PR description.

## 3. Test the fixes

Whoever implemented them, the author agent tests the fixed branch before it is committed. A long
check that comes back unusable is not re-run until its cause is fixed (CLAUDE.md § *Rules*: never
re-run a long operation to get around a bad first run; fix the cause first).

- Review the fix diff line by line.
- Run the full suite.
- Re-run the live checks the original change was verified with, in the debug build (`app-control`;
  `live-ui-testing` for screen-only defects), and compare against the numbers measured before the
  fixes.
- Verify on screen, not by reasoning, any accepted finding that changes visible drawing, compositing
  or visible behaviour. A finding that changes only headless behaviour has no visible effect for a
  screen check to show: the author agent instead runs the non-screen check that exercises it (the
  targeted test, or a CLI run through `cli`), and names it in the PR.

Then commit, with the review fixes in their own commit.

## 3a. The changelog entry

No PR opens until its changelog entry is written or the user has said it needs none. The release notes
are taken from `CHANGELOG.md`, so a feature missing there is missing from its release notes.

1. **Look for the entry** in the branch's own diff, branch plus uncommitted changes:
   `git diff origin/main -- CHANGELOG.md`.
2. **Get the user's answer.** In HIL, prompt the user (AskUserQuestion in Claude Code) with the proposed
   wording, or the entry already there: add it, change it, or no entry. Suggest no entry for a change
   users can't notice (tests, a refactor, agent docs), but the user decides. In full automation use the
   answer from § 0 and don't ask again.
3. **Place it under `## Unreleased`**, in `### New features` or `### Fixes and improvements`, the two
   headings that section uses. First run `git show origin/main:CHANGELOG.md | grep -m1 '^## '`. If main's
   top section is a released version, main has stamped its Unreleased, so merge `origin/main` in before
   writing, as its own commit separate from the review fixes, even if the branch already has an
   `## Unreleased`. An entry still uncommitted blocks that merge (Git refuses a merge over local
   `CHANGELOG.md` changes), so commit it first, merge, then move it under `## Unreleased`. Then add
   `## Unreleased` above that release if there is none, and move any entry already written under a
   stale heading into it. Group skin fixes under that family's `####` heading, and use another section
   only if the user names it.
4. **Word it.** Write one short sentence saying what the user can do or see now, with the issue number.
   - No lists of skins, no before-and-after, no detail the issue already has.
   - If an entry there already covers it, add the issue number to that entry instead of a new bullet.
5. **Record it in the PR description**: the entry's wording, or that the user said none is needed.

If a later fix, a CodeRabbit round's included, changes what the entry describes, update the entry in
the same push.

## 4. The PR description's Code quality review section

- That the review was run on this branch by a fresh agent, not the author agent.
- Every finding it returned, each with its decision: accepted and fixed (what changed), or rejected
  and why.
- The mode from § 0, and in full automation the § 2 decisions and overrules as § 2 records them.

## 5. CodeRabbit's review, after the PR opens

CodeRabbit reviews every PR once it opens and again on each push. Its comments are findings like
the reviewer's, and `CONTRIBUTING.md` § *Comment Resolution* requires every one answered before the
PR merges. They go through the same loop for **at most two rounds**:

- **Round 1** covers the pass on the PR as opened. If it is clean (no comments, or every comment
  rejected, so nothing is pushed), the round is the last.
- **Round 2** runs only if round 1 churned, that is pushed fixes: it covers CodeRabbit's pass on
  that push. Its fixes are tested by the author agent (§ 3), not by a third CodeRabbit pass.
  Re-reviewing each fix push never ends, because every pass finds something new in the wording it
  just asked for.

Each round runs these steps.

1. **Wait for the review.** Poll `gh pr checks <N>` until the `CodeRabbit` check leaves `pending`.
   `Review completed` means it is in. `Review rate limited` means nothing was reviewed: wait and
   comment `@coderabbitai review` to ask again, rather than treating silence as approval. Wait with
   a long interval (minutes), not a tight loop.
2. **Collect every comment, verbatim, across all pages.** Both REST endpoints return 30 items per
   page by default, so every `gh api` call here takes `--paginate`. The inline comments are
   `gh api --paginate repos/<owner>/<repo>/pulls/<N>/comments`, author `coderabbitai[bot]`. The
   nitpicks and "outside diff range" comments CodeRabbit puts in its review body are
   `gh api --paginate repos/<owner>/<repo>/pulls/<N>/reviews`. The REST comments carry no resolved
   state, so take the unresolved threads from GraphQL, `reviewThreads` with `isResolved == false`,
   paginated with `gh api graphql --paginate` and an `$endCursor` variable. Skip its walkthrough
   summary, which asks for nothing. Record the id of every comment and review collected, so round 2
   can skip the ones round 1 handled: resolved threads drop out of GraphQL, but REST review bodies
   and "outside diff range" items have no resolved state and would come back.
3. **Decide** (§ 2) in the mode from § 0. In full automation each round's implementer is a **new**
   fresh agent, not one that handled earlier findings: it gets the round's CodeRabbit comments
   verbatim with the § 2 brief. In round 2, collect only comments whose ids are not on the list
   from step 2, which are the ones the push added.
4. **Test** (§ 3), then commit the fixes in their own commit and push. If every comment was
   rejected there is nothing to commit or push; make no empty commit.
5. **Answer every thread.** Reply to each CodeRabbit comment with its decision: fixed in `<sha>`
   with what changed, or not changed and why, with the evidence. Then resolve the thread. A
   decision the author agent overruled says so in the reply.
6. **Record it in the PR description:** a **CodeRabbit review** section after *Code quality review*,
   listing every comment with its round and decision, in the § 4 format.

After round 1, a push starts round 2. After round 2, the push makes CodeRabbit review again. That
last pass is not acted on: the CodeRabbit review section lists it as unacted, with its check and
any threads it raised. It is the one pass that may still be pending or unanswered at merge (§ 6).

## 6. Merge

The author agent merges the PR only when the user has said, in this task, that auto merge is
allowed. Nothing else authorizes it: not a request to start this skill, not full automation
(which covers the review, the fixes and the CodeRabbit rounds), and not a request to open a PR.
Without that authorization, stop once the PR is ready, report that state, and wait. With it, the
author agent merges the PR itself once all of these hold.

- The CodeRabbit rounds (§ 5) are done: every thread raised up to the end of round 2, and any
  human's, is answered and resolved. The pass after round 2 is exempt; it is listed in the PR.
- `gh pr checks <N>` shows no failing check, and no pending check except CodeRabbit's pass on the
  last push (§ 5).
- The PR description has its *Code quality review* and *CodeRabbit review* sections, and the How to
  test comment is posted.
- The changelog entry is in the PR, or the PR says the user chose none (§ 3a).
- `gh pr view <N> --json mergeable,mergeStateStatus` reports it mergeable. If `main` moved and the
  branch conflicts, merge `origin/main` in, re-run § 3's suite, and push.

Merge with a merge commit, as the repo's history does: `gh pr merge <N> --merge`. Leave the branch in
place; deleting remote branches is the user's call. Report the merge commit. A human review that
asks for changes, or an unresolved disagreement with the user, stops the merge until the user says.

### Several PRs at once

When a batch of PRs from one base has to land together:

- **Read each head's `CodeRabbit` check, not the PR's description.** Two descriptions in the
  2026-12-23 batch said "no new comments" where the check said `Review rate limited`.
- **Settle the order first**: what the others need (scripts, tooling) goes first, and what moves
  shared test helpers last.
- **Resolve the whole chain before merging any**: in a spare worktree, merge each branch in order onto
  the result of the one before. Conflicts, and merges that are clean but don't build, all show up at
  once, and a later PR's tests can run while an earlier one lands.
- **Merge only what was tested.** Straight before merging, `git fetch origin` and check
  `git merge-base --is-ancestor origin/main <sha>`: `--match-head-commit` pins the PR's head, not
  `main`, so if `main` has moved, merge it in and test again. Then
  `gh pr merge <N> --merge --match-head-commit <sha>` (`--admin` only if the user allowed it), fetch,
  and confirm that `origin/main^{tree}` equals the tested commit's tree. If it doesn't, something
  landed between the check and the merge, which nothing here prevents: stop the batch and tell the user.
