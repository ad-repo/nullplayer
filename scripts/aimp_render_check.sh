#!/bin/bash
# The full suite and a before/after render of every installed AIMP skin, from one build:
#
#   scripts/aimp_render_check.sh <outdir>                      # the "before" side: the renders alone
#   scripts/aimp_render_check.sh <outdir> <before outdir>      # tests and renders, then the comparison
#
# Capture "before" in a worktree of the base (scripts/baseline_worktree.sh). For a chain of branches,
# each one's outdir is the next one's "before". Renders go to <outdir>/png and logs beside them;
# AIMP_SKIN=<file or folder> renders something smaller than the corpus. The whole corpus and the suite
# take about 5 minutes and every core.
#
# After the one build, the AIMP tests, the other tests and the renders run at once. That needs
# --ignore-lock: SwiftPM otherwise queues them on .build's lock, one after another. It is safe only
# because --skip-build writes nothing there, so don't build this tree while it runs.
#
# Exit 0: everything passed and no image changed. 1: a test failed or an image changed (png_diff.py
# lists them). 2: the run proves nothing (no build, a crashed or partial render, a used outdir).
set -u
out="${1:?usage: aimp_render_check.sh <outdir> [<before outdir>]}"; before="${2:-}"
mkdir -p "$out" && out="$(cd "$out" && pwd)" || exit 2
[ -z "$(ls -A "$out")" ] || { echo "$out is not empty: old renders would count as this run's" >&2; exit 2; }
if [ -n "$before" ]; then
    before="$(cd "$before" 2>/dev/null && pwd)" && [ -n "$(ls -A "$before/png" 2>/dev/null)" ] \
        || { echo "no renders in $2/png" >&2; exit 2; }
fi
cd "$(dirname "$0")/.." || exit 2
source scripts/lib/swiftpm.sh
swift build --build-tests ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"} > "$out/build.log" 2>&1 \
    || { grep 'error:' "$out/build.log" | sort -u | head -20; echo "BUILD FAIL: $out/build.log" >&2; exit 2; }

run() { swift test --skip-build --ignore-lock ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"} "$@"; }
mkdir "$out/png"
AIMP_SKIN="${AIMP_SKIN:-$HOME/Library/Application Support/NullPlayer/AIMPSkins}" \
    AIMP_RENDER_OUT="$out/png" AIMP_RENDER_STATE=playing \
    run --filter AIMPRenderDumpTests/testSweepsSkinOrCorpus > "$out/render.log" 2>&1 & render=$!
failed=0
if [ -n "$before" ]; then
    run --filter 'NullPlayerAppTests\.AIMP' > "$out/aimp.log" 2>&1 & aimp=$!
    run --skip 'NullPlayerAppTests\.AIMP' > "$out/rest.log" 2>&1 & rest=$!
    wait $aimp || failed=1
    wait $rest || failed=1
    for part in aimp rest; do
        echo "$part: $(grep -E 'Executed [0-9]+ tests?' "$out/$part.log" | tail -1 | xargs)"
        grep -hE 'error: -\[|Test Case .* failed' "$out/$part.log" | sort -u
    done
fi
wait $render || { echo "RENDER FAIL: $out/render.log" >&2; exit 2; }
grep '^RENDERED' "$out/render.log" || { echo "RENDER FAIL, nothing rendered: $out/render.log" >&2; exit 2; }
[ -z "$before" ] || python3 scripts/png_diff.py "$before/png" "$out/png" || failed=1
exit $failed
