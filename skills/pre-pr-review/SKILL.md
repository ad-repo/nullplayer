---
name: pre-pr-review
description: The procedure every PR goes through before it opens, and its CodeRabbit rounds after (one if clean, two if the first produced fixes). It first asks the user for human-in-the-loop or full automation. A fresh reviewer agent reviews the whole branch; in human-in-the-loop the user decides which findings to fix, in full automation a second fresh implementer agent decides and fixes and the author agent may overrule it; the author agent tests the result; the PR description records every finding; then CodeRabbit's comments go through the same decide-and-test loop with a new implementer agent each round, and every thread is answered and resolved; then, only when the user has said auto merge is allowed for the task, the author agent merges it. Use before opening any PR, after opening one, or when the user says to have a fresh agent review, triage or implement review findings.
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

- **Full automation** (the default offered first): fresh implementer agents decide and fix the
  findings, the author agent judges and may overrule them (§ 2), and nothing waits on the user
  until the PR is ready.
- **Human-in-the-loop (HIL)**: every finding goes to the user to accept or reject (§ 2).

The mode holds for the whole skill, the pre-PR review and every CodeRabbit round, unless the user
changes it. Neither mode authorizes the merge (§ 6).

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
3. **The author agent tests the result** (§ 3).

## 3. Test the fixes

Whoever implemented them, the author agent tests the fixed branch before it is committed. A long
check that comes back unusable is not re-run until its cause is fixed (CLAUDE.md § *Rules*: never re-run a long operation to get around a bad first run; fix the cause first).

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

## 4. The PR description's Code quality review section

- That the review was run on this branch by a fresh agent, not the author agent.
- Every finding it returned, each with its decision: accepted and fixed (what changed), or rejected
  and why.
- The mode. In full automation: each decision as the implementer gave it, and each one the author
  agent overruled, with why.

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
   summary, which asks for nothing.
3. **Decide** (§ 2), in the mode chosen in § 0. In full automation each round's implementer is a
   **new** fresh agent, not one that handled earlier findings: it gets the round's CodeRabbit
   comments verbatim with the § 2 brief, and the author agent judges and may overrule it the same
   way. In round 2, collect only the comments that pass added.
4. **Test** (§ 3), then commit the fixes in their own commit and push. If every comment was
   rejected there is nothing to commit or push; make no empty commit.
5. **Answer every thread.** Reply to each CodeRabbit comment with its decision: fixed in `<sha>`
   with what changed, or not changed and why, with the evidence. Then resolve the thread. A
   decision the author agent overruled says so in the reply.
6. **Record it in the PR description:** a **CodeRabbit review** section after *Code quality review*,
   listing every comment with its round and decision, in the § 4 format.

After round 1, a push starts round 2. After round 2, the push makes CodeRabbit review again; do
not wait for that pass or act on it.

## 6. Merge

The author agent merges the PR only when the user has said, in this task, that auto merge is
allowed. Nothing else authorizes it: not a request to start this skill, not full automation
(which covers the review, the fixes and the CodeRabbit rounds), and not a request to open a PR.
Without that authorization, stop once the PR is ready, report that state, and wait. With it, the
author agent merges the PR itself once all of these hold.

- The CodeRabbit rounds (§ 5) are done, and every thread it raised, and any human's, is answered
  and resolved.
- `gh pr checks <N>` shows no failing or pending check.
- The PR description has its *Code quality review* and *CodeRabbit review* sections, and the How to
  test comment is posted.
- `gh pr view <N> --json mergeable,mergeStateStatus` reports it mergeable. If `main` moved and the
  branch conflicts, merge `origin/main` in, re-run § 3's suite, and push.

Merge with a merge commit, as the repo's history does: `gh pr merge <N> --merge`. Leave the branch in
place; deleting remote branches is the user's call. Report the merge commit. A human review that
asks for changes, or an unresolved disagreement with the user, stops the merge until the user says.
