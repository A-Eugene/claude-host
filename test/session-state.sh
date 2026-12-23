#!/usr/bin/env bash
# Checks that a session's state follows Claude Code's own status file, and that
# the screen is read only when that file does not exist yet.
set -uo pipefail
crew="$(dirname "$0")/../bin/claude-host"
source <(sed -n '/^sess_activity() {/,/^}/p' "$crew")
fail() { echo "FAIL: $*"; exit 1; }
HOME=$(mktemp -d); trap 'rm -rf "$HOME"' EXIT
mkdir -p "$HOME/.claude/sessions"
declare -A PID_OF_SESS=([A]=1)
SCREEN="" BOX=""
tmux() { printf '%s\n' "$SCREEN"; }
input_box() { echo "$BOX"; }
expect() {      # $1=status in the file, or none  $2=state
  rm -f "$HOME/.claude/sessions/1.json"
  [ "$1" = none ] || printf '{"pid":1,"name":"a \\"status\\":\\"busy\\"","status":"%s"}' "$1" > "$HOME/.claude/sessions/1.json"
  local got; got=$(sess_activity A)
  [ "$got" = "$2" ] || fail "status $1, screen '$SCREEN', box '$BOX': $got, not $2"
}

expect busy working
expect waiting dialog
expect shell waiting
expect idle idle
SCREEN=$'the footer says esc to interrupt\nEnter to confirm, Esc to cancel\n  auto mode on'
expect idle idle
expect none idle
SCREEN=$'Trust this repository?\n enter to confirm · esc to cancel'
expect none dialog
SCREEN='auto mode on · esc to interrupt'
expect none working
BOX="half a prompt"
expect idle draft
expect shell draft
expect busy working
BOX="<<no-input-box>>"
expect idle idle
[ "$(sess_activity B)" = stopped ] || fail "a session with no claude is not stopped"
echo "ok: session state"
