#!/usr/bin/env bash
# war-room setup and health. Every setup step is separate, idempotent and prints
# what it changed, so the setup skill can ask the person before each one.

WR_FONT_DIR="${WAR_ROOM_FONT_DIR:-$HOME/Library/Fonts}"
WR_FONT_SOURCE="${WAR_ROOM_FONT_SOURCE:-/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts}"
WR_SHIM_DIR="${WAR_ROOM_SHIM_DIR:-$HOME/.local/bin}"

font_ready() { # SF Mono resolvable by name (CoreText), not just present on disk
  /usr/bin/python3 -I -c '
import ctypes, ctypes.util, sys
ct = ctypes.cdll.LoadLibrary(ctypes.util.find_library("CoreText")); cf = ctypes.cdll.LoadLibrary(ctypes.util.find_library("CoreFoundation"))
cf.CFStringCreateWithCString.restype = ctypes.c_void_p; cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
ct.CTFontCreateWithName.restype = ctypes.c_void_p; ct.CTFontCreateWithName.argtypes = [ctypes.c_void_p, ctypes.c_double, ctypes.c_void_p]
ct.CTFontCopyPostScriptName.restype = ctypes.c_void_p; ct.CTFontCopyPostScriptName.argtypes = [ctypes.c_void_p]
cf.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
buf = ctypes.create_string_buffer(128)
f = ct.CTFontCreateWithName(cf.CFStringCreateWithCString(None, b"SFMono-Regular", 0x08000100), 15.0, None)
cf.CFStringGetCString(ct.CTFontCopyPostScriptName(f), buf, 128, 0x08000100)
sys.exit(0 if buf.value == b"SFMono-Regular" else 1)' >/dev/null 2>&1
}
shim_path() { echo "$WR_SHIM_DIR/war-room"; }

setup_status() {
  local s
  row() { printf '  %-10s %-14s %s\n' "$1" "$2" "$3"; }
  echo "war-room setup: each step is separate; run the one you want (nothing below has changed anything)"
  [ -f "$WR_CONFIG" ] && s="done" || s=missing;            row config "$s" "war-room setup config    settings file $WR_CONFIG"
  python_ready && s="done" || s=missing;                   row python "$s" "war-room setup python    iterm2 package in $WR_DATA_DIR/venv (for tab groups)"
  api_enabled && s="done" || s=missing;                    row api "$s" "(by hand)               iTerm2 > Settings > General > Magic > Enable Python API"
  profile_installed && s="done" || s=missing;              row profile "$s" "war-room setup profile   readable 'War Room' iTerm2 profile (SF Mono 15)"
  font_ready && s="done" || s=missing;                     row font "$s" "war-room setup font      copy SF Mono from Terminal.app into $WR_FONT_DIR"
  [ -x "$(shim_path)" ] && s="done" || s=missing;          row shim "$s" "war-room setup shim      $(shim_path), so 'war-room open' works in any shell (one click)"
}

setup_config() {
  if [ -f "$WR_CONFIG" ]; then echo "config already exists: $WR_CONFIG (unchanged)"; return 0; fi
  ( umask 077; mkdir -p "$WR_CONFIG_DIR" )
  jq -n '{wip_limit:5, summaries:"on", summary_model:"haiku", summary_wait_seconds:150}' | atomic_write_json "$WR_CONFIG"
  echo "wrote $WR_CONFIG"
}

setup_python() {
  local venv="$WR_DATA_DIR/venv"
  if python_ready; then echo "Python environment ready: $(wr_python) (unchanged)"; return 0; fi
  mkdir -p "$WR_DATA_DIR"
  [ -x "$venv/bin/python" ] || /usr/bin/python3 -m venv "$venv" || die 1 "setup python: could not create $venv"
  "$venv/bin/python" -m pip install --quiet --disable-pip-version-check iterm2 || die 1 "setup python: pip could not install the iterm2 package"
  echo "installed the iterm2 package into $venv"
}

setup_profile() {
  mkdir -p "$WR_PROFILE_DIR"
  if [ -f "$WR_PROFILE_FILE" ] && cmp -s "$WR_ROOT/profiles/war-room.json" "$WR_PROFILE_FILE"; then
    echo "profile already installed: $WR_PROFILE_FILE (unchanged)"; return 0
  fi
  cp "$WR_ROOT/profiles/war-room.json" "$WR_PROFILE_FILE"
  echo "installed the 'War Room' iTerm2 profile at $WR_PROFILE_FILE (iTerm2 loads it at once)"
}

setup_font() {
  local f b n=0
  if font_ready; then echo "SF Mono is already usable by iTerm2 (unchanged)"; return 0; fi
  [ -d "$WR_FONT_SOURCE" ] || die 1 "setup font: $WR_FONT_SOURCE not found; choose another font in the War Room profile"
  mkdir -p "$WR_FONT_DIR"
  for f in "$WR_FONT_SOURCE"/SF-Mono-*.otf; do
    [ -f "$f" ] || continue
    b=$(basename "$f")
    [ -e "$WR_FONT_DIR/$b" ] || { cp "$f" "$WR_FONT_DIR/$b"; n=$((n + 1)); }
  done
  echo "copied $n SF Mono file(s) into $WR_FONT_DIR (remove SF-Mono-*.otf there to undo)"
}

setup_shim() {
  local shim; shim=$(shim_path)
  mkdir -p "$WR_SHIM_DIR"
  # The shim finds the installed plugin at run time, so plugin updates never break it.
  cat >"$shim" <<SHIM
#!/bin/sh
# war-room shim (written by 'war-room setup shim'): runs the installed plugin's command.
root=\$(/usr/bin/jq -r '.plugins | to_entries[] | select(.key | startswith("war-room@")) | .value[0].installPath' "\$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null | head -1)
[ -x "\$root/bin/war-room" ] || root="$WR_ROOT"
exec "\$root/bin/war-room" "\$@"
SHIM
  chmod 755 "$shim"
  echo "wrote $shim"
  case ":$PATH:" in *":$WR_SHIM_DIR:"*) ;; *) echo "note: $WR_SHIM_DIR is not on your PATH; add it to ~/.zshrc to type 'war-room' anywhere" ;; esac
}

cmd_setup() {
  case ${1:-} in
    "") setup_status ;;
    config) setup_config ;; python) setup_python ;; profile) setup_profile ;; font) setup_font ;; shim) setup_shim ;;
    *) die 2 "setup: step must be one of config, python, profile, font, shim (or nothing, to see what is missing)" ;;
  esac
}

# ---------------------------------------------------------------------------
# health: one line per check, three states; exit 1 only when something is broken.
# ---------------------------------------------------------------------------
cmd_health() {
  local broken=0 cs v perm bad
  hrow() { printf '%-15s %-28s %s\n' "$1" "$2" "$3"; [ "$1" != broken ] || broken=1; }
  printf '%-15s %-28s %s\n' STATE CHECK DETAIL
  hrow ok "bash" "$BASH_VERSION"
  if command -v jq >/dev/null; then hrow ok "jq" "$(jq --version)"; else hrow broken "jq" "not found"; fi
  if command -v lockf >/dev/null; then hrow ok "lockf (journal lock)" "$(command -v lockf)"; else hrow broken "lockf (journal lock)" "not found"; fi
  if ! command -v "$WR_CLAUDE" >/dev/null 2>&1; then hrow "not configured" "claude CLI" "not found"
  else
    hrow ok "claude CLI" "$("$WR_CLAUDE" --version 2>/dev/null | head -1)"
    cs=$(observe_claude_all)
    case $(printf '%s' "$cs" | jq -r .state) in
      ok) hrow ok "claude agents --json" "$(printf '%s' "$cs" | jq -r '.sessions | length') session(s), expected fields present" ;;
      *) hrow broken "claude agents --json" "$(printf '%s' "$cs" | jq -r .reason)" ;;
    esac
  fi
  if [ ! -d /Applications/iTerm.app ] && [ -z "${WAR_ROOM_OSASCRIPT:-}" ]; then hrow "not configured" "iTerm2" "not installed"
  elif v=$(osa version 2>/dev/null); then hrow ok "iTerm2 (AppleScript)" "version $v"
  else hrow broken "iTerm2 (AppleScript)" "not reachable (is it running?)"; fi
  if api_enabled; then hrow ok "iTerm2 Python API" "enabled"; else hrow "not configured" "iTerm2 Python API" "off: tab groups unavailable, one window per lane instead"; fi
  if python_ready; then hrow ok "Python environment" "$(wr_python)"; else hrow "not configured" "Python environment" "run: war-room setup python"; fi
  if groups_backend; then hrow ok "layout" "tab groups, one per lane"; else hrow ok "layout" "one window per lane (fallback)"; fi
  if profile_installed; then hrow ok "War Room profile" "$WR_PROFILE_FILE"; else hrow "not configured" "War Room profile" "run: war-room setup profile"; fi
  if font_ready; then hrow ok "SF Mono font" "usable"; else hrow "not configured" "SF Mono font" "run: war-room setup font"; fi
  case ${SHELL##*/} in zsh) hrow ok "login shell" "zsh: the resume command is typed for you" ;; *) hrow "not configured" "login shell" "${SHELL##*/}: the resume command is shown, not typed" ;; esac
  if [ -x "$(shim_path)" ]; then hrow ok "shell command" "$(shim_path)"; else hrow "not configured" "shell command" "run: war-room setup shim"; fi
  if [ -f "$WR_CONFIG" ] && ! jq -e . "$WR_CONFIG" >/dev/null 2>&1; then hrow broken "config" "$WR_CONFIG is not valid JSON"
  elif [ -f "$WR_CONFIG" ]; then hrow ok "config" "$WR_CONFIG"; else hrow "not configured" "config" "defaults in use (war-room setup config)"; fi
  if [ ! -d "$WR_STATE_DIR" ]; then hrow "not configured" "state folder" "$WR_STATE_DIR does not exist yet"
  else
    perm=$(stat -f %Lp "$WR_STATE_DIR")
    if [ "$perm" = 700 ]; then hrow ok "state folder" "$WR_STATE_DIR (private, 700)"; else hrow broken "state folder" "$WR_STATE_DIR is $perm, expected 700"; fi
    bad=$(fold_state | jq .bad_lines)
    if [ "$bad" = 0 ]; then hrow ok "journal" "$( [ -f "$WR_JOURNAL" ] && awk 'END {print NR}' "$WR_JOURNAL" || echo 0) event(s), all readable"
    else hrow broken "journal" "$bad unreadable line(s) are skipped"; fi
  fi
  hrow ok "Claude history kept" "$(retention_days) days (cleanupPeriodDays); handoffs outlive it"
  return "$broken"
}
