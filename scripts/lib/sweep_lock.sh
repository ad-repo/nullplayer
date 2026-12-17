#!/bin/bash
# One corpus sweep at a time on this machine. Source it from a sweep script once its arguments are
# checked and a stored run was not served: it waits until no other sweep holds the lock, takes it,
# and releases it on exit.
#
# Why: a sharded sweep takes every core, and two at once (or a sweep beside a live UI check)
# skews the timing-sensitive columns of both, which reads as a corpus of changed rows and gets the
# sweep run again. The lock lives in /tmp, not $TMPDIR, because each agent session has its own
# $TMPDIR and the lock must be machine-wide. A holder that died leaves its pid behind; a dead pid
# is taken over.
SWEEP_LOCK=/tmp/nullplayer-sweep.lock
sweep_lock_waited=0
while ! mkdir "$SWEEP_LOCK" 2>/dev/null; do
    holder=$(cat "$SWEEP_LOCK/pid" 2>/dev/null)
    if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
        rm -f "$SWEEP_LOCK/pid" "$SWEEP_LOCK/cmd"
        rmdir "$SWEEP_LOCK" 2>/dev/null
        continue
    fi
    if [ "$sweep_lock_waited" = 0 ]; then
        echo "$(basename "$0"): waiting for the sweep already running (pid ${holder:-?}: $(cat "$SWEEP_LOCK/cmd" 2>/dev/null))" >&2
        sweep_lock_waited=1
    fi
    sleep 5
done
echo $$ > "$SWEEP_LOCK/pid"
echo "$0 $*" > "$SWEEP_LOCK/cmd"
trap 'rm -f "$SWEEP_LOCK/pid" "$SWEEP_LOCK/cmd"; rmdir "$SWEEP_LOCK" 2>/dev/null' EXIT
