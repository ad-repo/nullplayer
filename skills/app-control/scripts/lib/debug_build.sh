# shellcheck shell=bash
# Quitting the debug build and saving or restoring its defaults domain, shared by the app-control
# scripts that run it. It reads no path, so it can be sourced from any directory; it defines no state of its own.
#
#   stop_pids <pid>...                 SIGTERM, up to 10 s for them to exit, then SIGKILL. Empty args are ignored.
#   quit_debug_build                   stop_pids on every running debug build (never the installed app)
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

quit_debug_build() {
  # shellcheck disable=SC2046  # one pid per word, by design
  stop_pids $(pgrep -f "$DEBUG_BUILD_PGREP")
}

save_debug_defaults() { defaults export "$DEBUG_DEFAULTS_DOMAIN" "$1"; }

restore_debug_defaults() {
  defaults delete "$DEBUG_DEFAULTS_DOMAIN" 2>/dev/null
  defaults import "$DEBUG_DEFAULTS_DOMAIN" "$1"
}
