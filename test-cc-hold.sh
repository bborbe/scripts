#!/usr/bin/env bash
#
# Tests for cc_hold_hand_resume in cc-env.sh: a hand-resume (`--resume <uuid>`)
# marks the session held in claude-wrapper's session-holds store before exec,
# a name resume, a plain launch and a supervisor-driven resume
# (CC_SUPERVISOR_RESUME=1) do not, and a failing binary never blocks the launch.
#
# Usage: bash test-cc-hold.sh   (exit 0 = all pass)
#
# The stub is a shell function, never a PATH binary: cc-env.sh prepends
# /opt/homebrew/bin and dedupes it to the front, so a stub dir on PATH would
# lose to the real cask claude-wrapper and write a REAL hold into the live
# session-holds store.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

pass=0
fail=0

check() { # check <description> <got> <want>
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
		printf '  ok   %s\n' "$1"
	else
		fail=$((fail + 1))
		printf '  FAIL %s — got [%s] want [%s]\n' "$1" "$2" "$3"
	fi
}

uuid="17c46f33-bf3c-4334-965d-e33a729c539b"

# --- probe ------------------------------------------------------------------

cat > "$scratch/probe.sh" <<EOF
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
claude-wrapper() {
	if [ "\${STUB_FAIL:-0}" = 1 ]; then
		return 1
	fi
	printf '%s\n' "\$*" >> "\$HOLD_OUT"
}
# shellcheck source=cc-env.sh
source "$here/cc-env.sh"
cc_hold_hand_resume "\$@"
printf '%s' "\${CC_SUPERVISOR_RESUME:-unset}" > "\$HOLD_OUT.env"
EOF
chmod +x "$scratch/probe.sh"

out="$scratch/out"

run_probe() { # run_probe <args...>
	: > "$out"
	HOLD_OUT="$out" bash "$scratch/probe.sh" "$@"
}

run_probe --resume "$uuid"
check "uuid resume writes one hold" "$(wc -l < "$out" | tr -d ' ')" "1"
check "uuid resume holds the right session" \
	"$(cat "$out")" \
	"session-holds hold $uuid --reason operator hand-resume --by operator"

run_probe "--resume=$uuid"
check "equals spelling holds the same session" \
	"$(cat "$out")" \
	"session-holds hold $uuid --reason operator hand-resume --by operator"

run_probe --resume "Fleet Manager"
check "name resume writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"

run_probe --model deepseek-v4-flash-max
check "plain launch writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"

run_probe --resume "$uuid" --continue
check "uuid resume with trailing args still holds once" \
	"$(wc -l < "$out" | tr -d ' ')" "1"

# A fork opens a copy under a new id: the original is not taken over, so it must
# not be held — wherever the flag stands.
run_probe --resume "$uuid" --fork-session
check "fork after the id writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"
run_probe --fork-session --resume "$uuid"
check "fork before the id writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"
run_probe "--resume=$uuid" --fork-session
check "fork with equals spelling writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"

# A supervisor-driven resume (`/supervisor:restart`, `/supervisor:open` resume)
# sets CC_SUPERVISOR_RESUME=1 in the pane's launch command: the wrapper already
# owns that session, so no operator hand-resume hold is written.
: > "$out"
CC_SUPERVISOR_RESUME=1 HOLD_OUT="$out" bash "$scratch/probe.sh" --resume "$uuid"
check "supervisor resume writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"
check "supervisor resume consumes the marker before the child" "$(cat "$out.env")" "unset"
: > "$out"
CC_SUPERVISOR_RESUME=1 HOLD_OUT="$out" bash "$scratch/probe.sh" --resume "$uuid" --continue
check "supervisor resume with trailing args writes no hold" "$(wc -l < "$out" | tr -d ' ')" "0"

# A failing claude-wrapper must never block the launch (fail-open).
: > "$out"
rc=0
STUB_FAIL=1 HOLD_OUT="$out" bash "$scratch/probe.sh" --resume "$uuid" || rc=$?
check "failing claude-wrapper is fail-open" "$rc" "0"
check "failing claude-wrapper records nothing" "$(wc -l < "$out" | tr -d ' ')" "0"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
