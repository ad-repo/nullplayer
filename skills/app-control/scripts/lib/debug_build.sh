# shellcheck shell=bash
# Quitting the debug build and saving or restoring its defaults domain, shared by the app-control
# scripts that run it. It reads no path, so it can be sourced from any directory; it defines no state of its own.
#
#   stop_pids <pid>...                 SIGTERM, up to 10 s for them to exit, then SIGKILL. Empty args are ignored.
#   quit_matching <pattern>            quit every process matching the pgrep -f pattern, re-polling until none remain
#   quit_debug_build                   quit_matching DEBUG_BUILD_PGREP: every running debug build (never the installed app)
#   DEBUG_BUILD_PGREP / SWIFTPM_BUILD_PGREP   the pgrep -f patterns those match, for callers that list pids
#   save_debug_defaults <file>         export the debug domain to <file>
#   restore_debug_defaults <file>      delete the domain, then import <file> (import alone merges)

DEBUG_DEFAULTS_DOMAIN=NullPlayer   # never com.nullplayer.app
DEBUG_BUILD_PGREP='/\.build/.*/debug/NullPlayer( |$)'   # the app, not a test bundle (NullPlayerPackageTests.xctest)
SWIFTPM_BUILD_PGREP='/\.build/.*/NullPlayer( |$)'   # any SwiftPM configuration, never the installed app (kill_build_run.sh matches the same)

stop_pids() {
  [ -n "$*" ] || return 0
  kill "$@" 2>/dev/null || true   # one may already be gone; callers run under set -e
  for _ in $(seq 40); do
    ps -p "$(IFS=,; echo "$*")" >/dev/null 2>&1 || return 0
    sleep 0.25
  done
  kill -9 "$@" 2>/dev/null || true
  sleep 0.5
}

quit_matching() {
  # Re-polls pgrep rather than trusting the first list: a process started while another is still
  # quitting is stopped too, and survivors after 10 s are SIGKILLed, so nothing writes the domain after this returns.
  local pattern="$1" p live signalled="" _
  for _ in $(seq 40); do
    live=$(pgrep -f "$pattern") || return 0
    for p in $live; do
      case " $signalled " in *" $p "*) ;; *) kill "$p" 2>/dev/null || true; signalled="$signalled $p" ;; esac
    done
    sleep 0.25
  done
  pkill -9 -f "$pattern" 2>/dev/null || true
  sleep 0.5
}

quit_debug_build() { quit_matching "$DEBUG_BUILD_PGREP"; }

save_debug_defaults() { defaults export "$DEBUG_DEFAULTS_DOMAIN" "$1"; }

restore_debug_defaults() {
  defaults delete "$DEBUG_DEFAULTS_DOMAIN" 2>/dev/null
  defaults import "$DEBUG_DEFAULTS_DOMAIN" "$1"
}
