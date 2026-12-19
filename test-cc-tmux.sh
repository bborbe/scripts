#!/usr/bin/env bash
#
# Tests for the CC_TMUX gate in cc-env.sh / cc-private-tunnel and for cc-reattach.
#
# Usage: bash test-cc-tmux.sh   (exit 0 = all pass)
#
# The gate is exercised with a stub `tmux` first on PATH: the TTY path runs
# under `script` (util-linux on Linux, BSD `script` on macOS), the non-TTY
# path runs in the current shell.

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

have_pty=yes
command -v script >/dev/null 2>&1 || have_pty=no

run_pty() { # run_pty <shell-command-string>
	if script -q -c true /dev/null >/dev/null 2>&1; then
		script -q -c "$1" /dev/null >/dev/null 2>&1
	else
		script -q /dev/null bash -c "$1" >/dev/null 2>&1
	fi
}

# --- stubs -----------------------------------------------------------------

stub="$scratch/stub"
mkdir -p "$stub" "$scratch/empty"

cat > "$stub/tmux" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$STUB_OUT"
exit 0
EOF
chmod +x "$stub/tmux"

# --- gate ------------------------------------------------------------------

# Sources cc-env.sh with CC_TMUX=0 (so the gate does not fire at source time),
# then optionally calls the gate directly with CC_TMUX=1 and the stub first.
cat > "$scratch/gate-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
CC_TMUX=0
# shellcheck disable=SC1091
source "$1/cc-env.sh"
if [ "${CALL_GATE:-0}" = 1 ]; then
	export CC_TMUX=1
	unset TMUX
	PATH="$2:$PATH"
	export PATH
	_cc_tmux_gate "a b" 'c$d' 'e;f'
fi
echo AFTER
EOF

# Sources cc-env.sh with the given CC_TMUX ("unset" leaves it unset) and no
# TMUX; the gate runs at source time. $3 is an optional PATH prefix.
cat > "$scratch/source-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
if [ "${2:-}" = "unset" ]; then
	unset CC_TMUX
else
	export CC_TMUX="${2:-}"
fi
unset TMUX
PATH="${3:-}:$PATH"
export PATH
# shellcheck disable=SC1091
source "$1/cc-env.sh"
echo AFTER
EOF

echo "CC_TMUX gate:"

check "cc-env.sh calls the gate at source time" "$(grep -c '^_cc_tmux_gate "\$@"$' "$here/cc-env.sh")" "1"
check "cc-env.sh forces OSC 8 hyperlinks inside tmux" "$(grep -c '^export FORCE_HYPERLINK=1$' "$here/cc-env.sh")" "1"

if [ "$have_pty" = yes ]; then
	# default on (TTY): tmux receives one shell-quoted command string that round-trips
	rm -f "$scratch/stub.out"
	export STUB_OUT="$scratch/stub.out"
	run_pty "CALL_GATE=1 bash '$scratch/gate-probe.sh' '$here' '$stub'"
	unset STUB_OUT
	check "default on re-execs tmux new-session" "$(sed -n '1,3p' "$scratch/stub.out" 2>/dev/null | tr '\n' ' ')" "new-session -A -s "
	session_name="$(sed -n '4p' "$scratch/stub.out" 2>/dev/null)"
	case "$session_name" in
	cc-*) session_ok=yes ;;
	*) session_ok=no ;;
	esac
	check "session name is cc-<pid>" "$session_ok" "yes"
	cmd="$(sed -n '5p' "$scratch/stub.out" 2>/dev/null)"
	eval "set -- $cmd"
	check "command string round-trips arg with space" "${2:-}" "a b"
	check "command string round-trips arg with \$" "${3:-}" 'c$d'
	check "command string round-trips arg with ;" "${4:-}" 'e;f'
	check "command string starts with the launcher" "${1:-}" "$scratch/gate-probe.sh"

	# source-time default-on path, where the stub wins over any real tmux
	resolved="$(PATH="$stub:$PATH" CC_TMUX=0 bash -c '
		# shellcheck disable=SC1091
		source "$1/cc-env.sh"; command -v tmux' _ "$here" 2>/dev/null || true)"
	if [ "$resolved" = "$stub/tmux" ]; then
		rm -f "$scratch/stub.out"
		export STUB_OUT="$scratch/stub.out"
		run_pty "bash '$scratch/source-probe.sh' '$here' unset '$stub'"
		unset STUB_OUT
		check "source-time default-on re-execs tmux" "$([ -e "$scratch/stub.out" ] && echo called || echo skipped)" "called"
	else
		printf '  skip source-time default-on probe — real tmux shadows the stub (%s)\n' "${resolved:-none}"
	fi

	# CC_TMUX=0 opts out: no tmux call
	rm -f "$scratch/stub.out"
	export STUB_OUT="$scratch/stub.out"
	run_pty "bash '$scratch/source-probe.sh' '$here' 0"
	unset STUB_OUT
	check "CC_TMUX=0 does not re-exec tmux" "$([ -e "$scratch/stub.out" ] && echo called || echo skipped)" "skipped"

	# TMUX set (already inside tmux): no nesting
	rm -f "$scratch/stub.out"
	cat > "$scratch/nest-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
CC_TMUX=0
# shellcheck disable=SC1091
source "$1/cc-env.sh"
export CC_TMUX=1
export TMUX=/tmp/tmux-0/default,1,0
PATH="$2:$PATH"
export PATH
_cc_tmux_gate "inside"
echo AFTER
EOF
	export STUB_OUT="$scratch/stub.out"
	run_pty "bash '$scratch/nest-probe.sh' '$here' '$stub'"
	unset STUB_OUT
	check "TMUX set does not nest" "$([ -e "$scratch/stub.out" ] && echo called || echo skipped)" "skipped"
else
	printf '  skip PTY-dependent gate checks — no script(1) available\n'
fi

# no tmux on PATH: skipped
rm -f "$scratch/stub.out"
notmux="$(STUB_OUT="$scratch/stub.out" bash -c '
	CC_TMUX=0
	# shellcheck disable=SC1091
	source "$1/cc-env.sh"
	export CC_TMUX=1
	unset TMUX
	PATH="$2"
	export PATH
	_cc_tmux_gate "notmux" && echo AFTER
' _ "$here" "$scratch/empty" 2>/dev/null | tail -1)"
check "tmux missing skips the gate" "$notmux" "AFTER"

# no TTY: skipped (plain shell, not a pty)
rm -f "$scratch/stub.out"
notty="$(STUB_OUT="$scratch/stub.out" bash -c '
	CC_TMUX=0
	# shellcheck disable=SC1091
	source "$1/cc-env.sh"
	export CC_TMUX=1
	unset TMUX
	PATH="$2:$PATH"
	export PATH
	_cc_tmux_gate "notty" </dev/null && echo AFTER
' _ "$here" "$stub" 2>/dev/null | tail -1)"
check "no TTY skips the gate" "$notty" "AFTER"

check "cc-private-tunnel carries the same gate" "$(grep -c 'exec tmux new-session -A -s "cc-\$\$" "\$_cc_cmd"' "$here/cc-private-tunnel")" "1"

# --- cc-reattach -----------------------------------------------------------

rt="$scratch/rt"
mkdir -p "$rt"
cat > "$rt/tmux" <<'EOF'
#!/usr/bin/env bash
if [ "${RT_TMUX_FAIL:-0}" = 1 ]; then
	echo "error connecting to /tmp/tmux-0/default (Permission denied)" >&2
	exit 1
fi
if [ "${RT_NO_SESSIONS:-0}" = 1 ]; then
	echo "no server running on /tmp/tmux-0/default" >&2
	exit 1
fi
printf '%s\n' "${RT_SESSIONS:-s1}"
EOF
chmod +x "$rt/tmux"
cat > "$rt/wezterm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$RT_LOG"
if [ "${RT_SPAWN_FAIL:-0}" = 1 ]; then
	exit 1
fi
printf '42\n'
EOF
chmod +x "$rt/wezterm"

echo "cc-reattach:"

rm -f "$scratch/rt.log"
rt_out="$(RT_LOG="$scratch/rt.log" RT_SESSIONS="s1
s2" PATH="$rt:$PATH" bash "$here/cc-reattach" 2>&1)"
check "two sessions spawn two tabs" "$(wc -l < "$scratch/rt.log" | tr -d ' ')" "2"
check "first spawn attaches exact session s1" "$(sed -n '1p' "$scratch/rt.log")" "cli spawn -- $rt/tmux attach -t =s1"
check "second spawn attaches exact session s2" "$(sed -n '2p' "$scratch/rt.log")" "cli spawn -- $rt/tmux attach -t =s2"
case "$rt_out" in
*"cc-reattach: s1 -> pane 42"*"cc-reattach: s2 -> pane 42"*) out_ok=yes ;;
*) out_ok=no ;;
esac
check "prints session -> pane lines" "$out_ok" "yes"

rm -f "$scratch/rt.log"
rt_empty="$(RT_LOG="$scratch/rt.log" RT_NO_SESSIONS=1 PATH="$rt:$PATH" bash "$here/cc-reattach" 2>&1; echo "rc=$?")"
check "no server exits 0 with message" "$rt_empty" "cc-reattach: no tmux sessions to reattach
rc=0"
check "no server spawns no tab" "$([ -e "$scratch/rt.log" ] && echo called || echo skipped)" "skipped"

rm -f "$scratch/rt.log"
rt_err="$(RT_LOG="$scratch/rt.log" RT_TMUX_FAIL=1 PATH="$rt:$PATH" bash "$here/cc-reattach" 2>&1; echo "rc=$?")"
case "$rt_err" in
*"tmux ls failed"*"rc=1") err_ok=yes ;;
*) err_ok=no ;;
esac
check "tmux ls failure exits 1" "$err_ok" "yes"

rm -f "$scratch/rt.log"
rt_fail="$(RT_LOG="$scratch/rt.log" RT_SESSIONS="s1" RT_SPAWN_FAIL=1 PATH="$rt:$PATH" bash "$here/cc-reattach" >/dev/null 2>&1; echo "rc=$?")"
check "spawn failure exits 1" "$rt_fail" "rc=1"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
