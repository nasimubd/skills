#!/usr/bin/env bash
# Shared setup for plugins/war-room/tests/test-*.sh (this file is not a test itself).
# Every external program is a fake that records its arguments: the tests never touch the
# real iTerm2, Claude sessions, fonts, profiles or the person's folders. bash 3.2.
set -euo pipefail

T_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
WR="$T_ROOT/bin/war-room"
T_TMP="$(mktemp -d "${TMPDIR:-/tmp}/war-room-test.XXXXXX")"
T_TMP="$(cd "$T_TMP" && pwd -P)"
trap 'rm -rf "$T_TMP"' EXIT

export WAR_ROOM_STATE_DIR="$T_TMP/state"
export WAR_ROOM_CONFIG_DIR="$T_TMP/config"
export WAR_ROOM_DATA_DIR="$T_TMP/data"
export WAR_ROOM_PROJECTS_DIR="$T_TMP/projects"
export WAR_ROOM_CLAUDE_SETTINGS="$T_TMP/no-settings.json"
export WAR_ROOM_PROFILE_DIR="$T_TMP/profiles"
export WAR_ROOM_FONT_DIR="$T_TMP/fonts"
export WAR_ROOM_SHIM_DIR="$T_TMP/bin"
export WAR_ROOM_CLAUDE="$T_ROOT/tests/fakes/claude"
export WAR_ROOM_OSASCRIPT="$T_ROOT/tests/fakes/osascript"
export WAR_ROOM_PYTHON="$T_ROOT/tests/fakes/python"
export WAR_ROOM_BACKEND=windows
export WAR_ROOM_SUMMARY_WAIT=6
export FAKE_LOG="$T_TMP/calls.log"
export FAKE_ITERM_STATE="$T_TMP/iterm.state"
export FAKE_CLAUDE_JSON="$T_TMP/agents.json"
export FAKE_TABS="$T_TMP/tabs.json"
export NO_COLOR=1
export SHELL=/bin/zsh
mkdir -p "$WAR_ROOM_PROJECTS_DIR"
: >"$FAKE_LOG"; : >"$FAKE_ITERM_STATE"; echo '[]' >"$FAKE_CLAUDE_JSON"; echo '{"rows":[]}' >"$FAKE_TABS"

PASS=0; FAIL=0; T_NAME="$(basename "$0")"
pass() { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then pass; else fail "$d"; fi; }
expect_code() { # CODE DESC cmd...
  local want=$1 d=$2 rc=0; shift 2
  "$@" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$want" ]; then pass; else fail "$d (wanted exit $want, got $rc)"; fi
}
contains() { case $2 in *"$3"*) pass ;; *) fail "$1 — missing: $3" ;; esac; }
lacks() { case $2 in *"$3"*) fail "$1 — found: $3" ;; *) pass ;; esac; }
finish() { echo "$T_NAME: $PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]; }

# A git repository with one commit, ready to be a war-room item.
make_repo() {
  local d="$T_TMP/$1"
  git init -q "$d"
  git -C "$d" -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "initial"
  printf '%s' "$d"
}
commit_in() { git -C "$1" -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "$2"; }
id_for() { "$WR" list | awk -v p="$1" '$NF == p {print $1}'; }
session_of() { jq -R 'fromjson?' "$WAR_ROOM_STATE_DIR/journal.jsonl" | jq -rs --arg id "$1" '[.[] | select(.item == $id and (.type == "item.added" or .type == "item.session"))] | last | .data.session'; }
give_transcript() { mkdir -p "$WAR_ROOM_PROJECTS_DIR/p"; : >"$WAR_ROOM_PROJECTS_DIR/p/$1.jsonl"; }
