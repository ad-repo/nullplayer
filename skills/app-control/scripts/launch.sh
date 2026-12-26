#!/bin/bash
# The one way to launch the debug build on a given skin. Prints one verified line and exits
# 0 (PASS) or 1 (FAIL). Usage:
#
#   skills/app-control/scripts/launch.sh <skin> [--no-play] [--restore] [--log <path>] [-- <extra app args>]
#
#   <skin>  a path or bare installed name:   corona   aquamp   "2222-cPro__Bento"   /abs/x.wmz
#           or a bundled family skin:        modern:NeonWave   metal:"Brushed Steel"
#           or an installed Audion face:     audion:AppleClassic   audion:"Black Bar"
#           or an installed Sonique skin:    sonique:BlueEyes      (DEBUG; -soniqueSkinMode mid|small after --)
#           or an installed Plexamp skin:    plexamp:wheel   plexamp:ipod-nano-4th-generation   (DEBUG)
#           or a Plexamp skin by path:       /abs/x.plexampskin   /abs/folder/skin.json   (DEBUG; imported)
#           or an installed AIMP skin:       aimp:"28_Kenwood_KX-800"   /abs/AIMPSkins/x.acs4
#           or cube mode with its saved faces: cube
#
# The family (and so -uiMode) comes from the extension: .wsz/.whsz classic, .wal winampModern,
# .wmz wmp, .acs/.acs2/.acs3/.acs4/.acs5 aimp (installed only: the app imports AIMP skins from its menu). Nothing needs restoring afterwards: restoration is disabled with a *launch argument*
# (NSArgumentDomain), never a `defaults write`, so the user's saved Save State on Quit choice is untouched.
# Compact Mode is pinned off the same way.
# NULLPLAYER_PLAY set by the caller (a file, a .cue, or a :-separated list) replaces the default
# `music` playlist.
# --restore leaves session restoration to the saved setting — only for testing restoration itself,
# and restoration may then put the saved skin back, which the confirm below will catch.
set -euo pipefail
. "$(dirname "$0")/lib/debug_build.sh"   # sourced before the cd below, which it must follow
cd "$(dirname "$0")/../../.."

SKIN="${1:?usage: launch.sh <skin> [--no-play] [--restore] [--log <path>] [-- <app args>]}"; shift
PLAY=1; RESTORE=0; LOG=/tmp/np.log; EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --no-play) PLAY=0; shift ;;
    --restore) RESTORE=1; shift ;;
    --log) LOG="$2"; shift 2 ;;
    --) shift; EXTRA=("$@"); break ;;
    *) echo "launch.sh: unknown option $1" >&2; exit 2 ;;
  esac
done

SUPPORT="$HOME/Library/Application Support/NullPlayer"
D=$DEBUG_DEFAULTS_DOMAIN   # the debug build's defaults domain; never com.nullplayer.app

# --- resolve <skin> to a family and a file --------------------------------------------------
FAMILY=""; FILE=""; NAME=""
# The installed AIMP file the app loads for a name: compared literally (a quoted right-hand side is
# no pattern, so a `[` in a name is a `[`) and without regard to case, `.acs5` ahead of `.acs4`,
# `.acs3`, `.acs`, `.acs2` (AIMPSkinImporter.fileExtensions). No process per file. Empty for none.
aimp_file_for() {
  local name="$1" ext candidate
  shopt -s nocasematch
  for ext in acs5 acs4 acs3 acs acs2; do
    for candidate in "$SUPPORT/AIMPSkins"/*; do
      [[ -f "$candidate" && "${candidate##*/}" == "$name.$ext" ]] && { shopt -u nocasematch; echo "$candidate"; return; }
    done
  done
  shopt -u nocasematch
}
case "$SKIN" in
  cube)     FAMILY=cube; NAME=cube ;;
  modern:*) FAMILY=modern; NAME="${SKIN#modern:}" ;;
  metal:*)  FAMILY=metal;  NAME="${SKIN#metal:}" ;;
  audion:*) FAMILY=audion; NAME="${SKIN#audion:}"; FILE="$SUPPORT/AudionFaces/$NAME"
            [ -f "$FILE/index.json" ] || { echo "LAUNCH FAIL: no installed Audion face '$NAME' (no $FILE/index.json)"; exit 1; } ;;
  aimp:*)   FAMILY=aimp; NAME="${SKIN#aimp:}"
            FILE=$(aimp_file_for "$NAME")
            [ -n "$FILE" ] || { echo "LAUNCH FAIL: no installed AIMP skin '$NAME' (no $SUPPORT/AIMPSkins/$NAME.acs|acs2|acs3|4|5)"; exit 1; }
            # The installed spelling, which the app matches exactly: the lookup ignores case, so
            # `aimp:soot` finds Soot.acs5 and must select `Soot`.
            NAME=$(basename "${FILE%.*}") ;;
  sonique:*) FAMILY=sonique; NAME="${SKIN#sonique:}"; FILE="$SUPPORT/SoniqueSkins/$NAME.sgf"
            [ -f "$FILE" ] || { echo "LAUNCH FAIL: no installed Sonique skin '$NAME' (no $FILE)"; exit 1; } ;;
  plexamp:*) FAMILY=plexamp; NAME="${SKIN#plexamp:}"; FILE="$SUPPORT/PlexampSkins/$NAME.plexampskin"
            [ -f "$FILE" ] || FILE="$SUPPORT/PlexampSkins/$NAME.json"
            [ -f "$FILE" ] || { echo "LAUNCH FAIL: no installed Plexamp skin '$NAME' (no $SUPPORT/PlexampSkins/$NAME.plexampskin|json)"; exit 1; } ;;
  /*)       FILE="$SKIN" ;;
  *)  # "corona" matches any family; "corona.wmz" pins one. Never guess between families.
      case "$SKIN" in *.wsz|*.whsz|*.wal|*.wmz|*.acs|*.acs[2345]|*.WSZ|*.WAL|*.WMZ|*.ACS|*.ACS[2345]) PAT="$SKIN" ;; *) PAT="$SKIN.*" ;; esac
      # A family folder that was never created makes find exit 1; under set -e that ended the script
      # silently, so its matches are read regardless.
      MATCHES=$(find "$SUPPORT/Skins" "$SUPPORT/WinampModernSkins" "$SUPPORT/WMPSkins" "$SUPPORT/AIMPSkins" \
                  -maxdepth 1 -type f -iname "$PAT" 2>/dev/null || true)
      # Not installed: the .wal test corpus (gold+silver), which the app's skin menu does not list.
      [ -n "$MATCHES" ] || MATCHES=$(find "$SUPPORT/WinampModernCorpus/gold" "$SUPPORT/WinampModernCorpus/silver" \
                  -maxdepth 1 -type f -iname "$PAT" 2>/dev/null || true)
      if [ "$(printf '%s' "$MATCHES" | grep -c .)" -gt 1 ]; then
        echo "LAUNCH FAIL: '$SKIN' is ambiguous — add the extension or pass the path:"
        printf '  %s\n' "$MATCHES"; exit 1
      fi
      FILE="$MATCHES" ;;
esac
if [ -z "$FAMILY" ]; then
  [ -f "$FILE" ] || { echo "LAUNCH FAIL: no installed skin matches '$SKIN'"; exit 1; }
  case "$(echo "${FILE##*.}" | tr '[:upper:]' '[:lower:]')" in
    wsz|whsz) FAMILY=classic ;;
    wal)      FAMILY=winampModern ;;
    wmz)      FAMILY=wmp ;;
    # A Plexamp skin by path (`.plexampskin`, or a `skin.json`): imported by -plexampSkinPath below.
    plexampskin|json) FAMILY=plexamp ;;
    acs|acs2|acs3|acs4|acs5)
      [ "$(dirname "$FILE")" = "$SUPPORT/AIMPSkins" ] \
        || { echo "LAUNCH FAIL: AIMP skins launch installed only — import $FILE from the skin menu first"; exit 1; }
      # The app selects by name: another file of the name it prefers (`X.acs5` beside `X.acs4`) is
      # what would load, so the file asked for cannot be confirmed.
      LOADS=$(aimp_file_for "$(basename "${FILE%.*}")")
      [ "$LOADS" = "$FILE" ] \
        || { echo "LAUNCH FAIL: $(basename "$LOADS") is installed beside $(basename "$FILE") and is what loads for that name"; exit 1; }
      FAMILY=aimp ;;
    *) echo "LAUNCH FAIL: unknown skin extension: $FILE"; exit 1 ;;
  esac
  NAME=$(basename "${FILE%.*}")
fi

# --- quit first, THEN write: a running instance can write its own skin back ------------------
# Any SwiftPM build of NullPlayer, never the installed app (its executable is also `NullPlayer`).
quit_matching "$SWIFTPM_BUILD_PGREP"   # re-polled: a build started during the quit is stopped too

ARGS=(-uiMode "$FAMILY")
# Compact Mode is restored from its own saved flag, not from Save State: left on, the launch hides
# every regular window and the Dock icon and leaves only a status item (2026-11-28).
[ "$RESTORE" = 1 ] || ARGS+=(-rememberStateEnabled NO -compactModeEnabled NO)
ENVS=()
case "$FAMILY" in
  classic)
    defaults delete $D lastClassicSkinPath 2>/dev/null || true
    ENVS+=(NULLPLAYER_SKIN="$FILE") ;;
  winampModern)
    ARGS+=(-winampModernSkinPath "$FILE") ;;
  wmp)
    if [ "$(dirname "$FILE")" = "$SUPPORT/WMPSkins" ]; then
      defaults write $D wmpSkinName -string "$NAME"
    else
      ARGS+=(-wmpSkinPath "$FILE")        # not installed yet: import it
    fi
    defaults delete $D wmpSkinViewID 2>/dev/null || true ;;   # the app rewrites it once the skin renders
  modern|metal)
    defaults write $D "${FAMILY}SkinName" -string "$NAME" ;;
  audion)
    ARGS+=(-audionFacePath "$FILE") ;;
  aimp)
    # Selected by name like Sonique: written, so the skin menu still switches away from it.
    defaults write $D aimpSkinName -string "$NAME" ;;
  sonique)
    # Written, not passed as a launch argument: an argument pins the selection for the whole
    # session, so picking another skin from the menu silently reloads this one.
    defaults write $D soniqueSkinName -string "$NAME" ;;
  plexamp)
    if [ "$(dirname "$FILE")" = "$SUPPORT/PlexampSkins" ]; then
      # Written, as Sonique's: an argument would pin the selection for the whole session.
      defaults write $D plexampSkinName -string "$NAME"
    else
      ARGS+=(-plexampSkinPath "$FILE")    # not installed yet: import it (DEBUG)
    fi ;;
esac

if [ "$PLAY" = 1 ] && [ -z "${NULLPLAYER_PLAY:-}" ]; then   # a caller's own file (e.g. a .cue) wins
  scripts/testdata.sh ensure >/dev/null
  MUSIC=("$(scripts/testdata.sh path music)"/*.mp3)
  ENVS+=(NULLPLAYER_PLAY="$(IFS=:; echo "${MUSIC[*]}")")
fi

# --- build + launch the debug build through the front door ------------------------------------
env ${ENVS[@]+"${ENVS[@]}"} ./scripts/kill_build_run.sh --debug --log "$LOG" \
  -- "${ARGS[@]}" ${EXTRA[@]+"${EXTRA[@]}"} >"$LOG.build" 2>&1 \
  || { echo "LAUNCH FAIL: build failed — tail $LOG.build"; tail -5 "$LOG.build"; exit 1; }
PID=$(pgrep -nf "$SWIFTPM_BUILD_PGREP" || true)

# --- confirm the skin actually loaded (every one of these fails silently otherwise) -----------
confirmed() {
  case "$FAMILY" in
    classic)      [ "$(defaults read $D lastClassicSkinPath 2>/dev/null)" = "$FILE" ] ;;
    winampModern) grep -qF "WinampModern surfaces [$(basename "$FILE")]" "$LOG" ;;
    wmp)          [ "$(defaults read $D wmpSkinName 2>/dev/null)" = "$NAME" ] \
                    && defaults read $D wmpSkinViewID >/dev/null 2>&1 ;;
    # Selected by folder name, but the log prints skin.json's meta.name, which can differ
    # ("Bubblegum Retro" loads as 'BubblegumRetro'): match the loaded directory instead.
    modern)       grep -F "ModernSkinLoader: Loaded skin '" "$LOG" | grep -qF "/$NAME" ;;
    metal)        grep -qF "Loaded built-in metal skin '$NAME'" "$LOG" ;;
    audion)       grep -qF "AudionFace: loaded '$NAME'" "$LOG" ;;
    # The log writes the name decomposed (NFD: Pure Black (пульсирующий TC)); the argument is NFC.
    # The log may write the file name decomposed (NFD, as the file system returns it): both forms match.
    aimp)         needle="AIMPSkin: loaded '$(basename -- "$FILE")'"
                  grep -qF -e "$needle" -e "$(iconv -f UTF-8 -t UTF-8-MAC <<< "$needle")" "$LOG" ;;
    sonique)      grep -qF "SoniqueSkin: loaded '$NAME.sgf'" "$LOG" ;;
    plexamp)      grep -qF "PlexampSkin: loaded '$(basename -- "$FILE")'" "$LOG" ;;
    # All six faces: a cube with a face missing (a skin not installed) is not a passing launch.
    cube)         grep -qF "Cube: loaded 6 faces" "$LOG" ;;
  esac
}
for _ in $(seq 60); do
  kill -0 "$PID" 2>/dev/null || { echo "LAUNCH FAIL: app exited — see $LOG"; exit 1; }
  if confirmed; then
    echo "LAUNCH PASS: $FAMILY skin '$NAME'  pid $PID  log $LOG"
    exit 0
  fi
  sleep 0.5
done
echo "LAUNCH FAIL: $FAMILY skin '$NAME' not confirmed after 30s  pid $PID  log $LOG"
exit 1
