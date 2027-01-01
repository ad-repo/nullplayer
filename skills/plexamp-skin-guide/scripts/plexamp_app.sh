#!/bin/bash
# Prints the one Plexamp.app the oracle means: $PLEXAMP_APP, else the only copy in /Applications or ~/Applications.
# Exit 2 when there is no copy or two: whichever one LaunchServices would pick is not the one the capture reads.
set -u
if [ -n "${PLEXAMP_APP:-}" ]; then echo "$PLEXAMP_APP"; exit 0; fi
copies=()
for p in /Applications/Plexamp.app ~/Applications/Plexamp.app; do [ -d "$p" ] && copies+=("$p"); done
case ${#copies[@]} in
  1) echo "${copies[0]}" ;;
  0) echo "no Plexamp.app in /Applications or ~/Applications (or PLEXAMP_APP)" >&2; exit 2 ;;
  *) echo "two Plexamp.app copies (${copies[*]}): set PLEXAMP_APP to the one the oracle uses" >&2; exit 2 ;;
esac
