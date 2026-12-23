#!/bin/bash
# The full suite and a before/after render of every installed AIMP skin, from one build:
#
#   scripts/aimp_render_check.sh <outdir>                      # the "before" side: the renders alone
#   scripts/aimp_render_check.sh <outdir> <before outdir>      # tests and renders, then the comparison
#
# It tests the checkout it is run from, so "before" is this same script run inside a worktree of the
# base (scripts/baseline_worktree.sh), even one too old to have it. For a chain of branches,
# each one's outdir is the next one's "before". Renders go to <outdir>/png and logs beside them;
# AIMP_SKIN=<file or folder> renders something smaller than the corpus. The whole corpus and the suite
# take about 5 minutes and every core.
#
# After the one build, the AIMP tests, the other tests and the renders run at once. That needs
# --ignore-lock: SwiftPM otherwise queues them on .build's lock, one after another. It is safe only
# because --skip-build writes nothing there, so don't build this tree while it runs.
#
# Exit 0: everything passed and no image changed. 1: a test failed or an image changed (png_diff.py
# lists them). 2: the run proves nothing (no build, a crashed or empty render, no comparison,
# a used outdir).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
# rendered <outdir>: its RENDERED line. Skins that don't load are normal (793 of 797); none loading,
# or a skin whose other windows failed, is not a capture.
rendered() { [ -n "$(ls -A "$1/png" 2>/dev/null)" ] && grep -E '^RENDERED [1-9][0-9]* of [0-9]+, COMPANIONS_FAILED 0$' "$1/render.log" 2>/dev/null; }
out="${1:?usage: aimp_render_check.sh <outdir> [<before outdir>]}"; before="${2:-}"
mkdir -p "$out" && out="$(cd "$out" && pwd)" || exit 2
[ -z "$(ls -A "$out")" ] || { echo "$out is not empty: old renders would count as this run's" >&2; exit 2; }
if [ -n "$before" ]; then
    before="$(cd "$before" 2>/dev/null && pwd)" && rendered "$before" > /dev/null \
        || { echo "$2 is not a finished capture" >&2; exit 2; }
fi
top="$(git rev-parse --show-toplevel)" && cd "$top" || exit 2
source "$here/lib/swiftpm.sh"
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
rendered "$out" || { echo "RENDER FAIL: $(grep '^RENDERED' "$out/render.log" || echo 'nothing rendered'): $out/render.log" >&2; exit 2; }
if [ -n "$before" ]; then
    python3 "$here/png_diff.py" "$before/png" "$out/png" > "$out/compare.txt"; changed=$?
    cat "$out/compare.txt"
    # Exit 1 alone could also be a missing Pillow or an unreadable image: neither is a comparison.
    grep -qE '^[0-9]+ identical.*, 0 unreadable$' "$out/compare.txt" || { echo "COMPARE FAIL" >&2; exit 2; }
    [ $changed = 0 ] || failed=1
fi
exit $failed
