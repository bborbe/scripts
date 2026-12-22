#!/usr/bin/env bash
#
# Tests for the CC_DETACH gate in cc-env.sh / cc-private-tunnel and for cc-reattach.
#
# Usage: bash test-cc-detach.sh   (exit 0 = all pass)
#
# The gate is exercised with a stub `dtach` first on PATH: the TTY path runs
# under `script` (BSD `script` on macOS), the non-TTY path runs in the current
# shell.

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

# stdin is pinned to /dev/null: BSD script(1) refuses to start when its stdin is
# a socket ("tcgetattr/ioctl: Operation not supported on socket"), which is
# what some CI runners and agent shells hand the test.
run_pty() { # run_pty <shell-command-string>
	if script -q -c true /dev/null >/dev/null 2>&1 </dev/null; then
		script -q -c "$1" /dev/null >/dev/null 2>&1 </dev/null
	else
		script -q /dev/null bash -c "$1" >/dev/null 2>&1 </dev/null
	fi
}

# --- stubs -----------------------------------------------------------------

stub="$scratch/stub"
mkdir -p "$stub" "$scratch/empty"

cat > "$stub/dtach" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$STUB_OUT"
exit 0
EOF
chmod +x "$stub/dtach"

# --- gate ------------------------------------------------------------------

# Sources cc-env.sh with CC_DETACH=0 (so the gate does not fire at source time),
# then optionally calls the gate directly with CC_DETACH=1 and the stub first.
cat > "$scratch/gate-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
# shellcheck disable=SC1091
source "$1/cc-env.sh"
if [ "${CALL_GATE:-0}" = 1 ]; then
	export CC_DETACH=1
	unset CC_DETACHED
	PATH="$2:$PATH"
	export PATH
	_cc_detach_gate "a b" 'c$d' 'e;f'
fi
echo AFTER
EOF

# Sources cc-env.sh with the given CC_DETACH ("unset" leaves it unset), the
# given CC_DETACHED ("unset" leaves it unset) and no TMUX; the gate runs at
# source time. $4 is an optional PATH prefix.
cat > "$scratch/source-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
if [ "${2:-}" = "unset" ]; then
	unset CC_DETACH
else
	export CC_DETACH="${2:-}"
fi
if [ "${4:-}" = "set" ]; then
	export CC_DETACHED=1
else
	unset CC_DETACHED
fi
unset TMUX
PATH="${3:-}:$PATH"
export PATH
# shellcheck disable=SC1091
source "$1/cc-env.sh"
echo AFTER
EOF

echo "CC_DETACH gate:"

check "cc-env.sh calls the gate at source time" "$(grep -c '^_cc_detach_gate "\$@"$' "$here/cc-env.sh")" "1"
check "cc-env.sh no longer gates on tmux" "$(grep -c 'tmux new-session' "$here/cc-env.sh")" "0"

if [ "$have_pty" = yes ]; then
	# default on (TTY): dtach receives the argv directly (no shell re-parse)
	rm -f "$scratch/stub.out"
	export STUB_OUT="$scratch/stub.out"
	export CC_DETACH_DIR="$scratch/detach"
	run_pty "CALL_GATE=1 bash '$scratch/gate-probe.sh' '$here' '$stub'"
	unset STUB_OUT
	args=()
	while IFS= read -r line; do args+=("$line"); done < "$scratch/stub.out"
	check "default on re-execs dtach -A" "${args[0]:-} ${args[1]:+set}" "-A set"
	case "${args[1]:-}" in
	"$scratch/detach"/cc-*.sock) sock_ok=yes ;;
	*) sock_ok=no ;;
	esac
	check "socket lives under CC_DETACH_DIR as cc-<pid>.sock" "$sock_ok" "yes"
	check "dtach redraw is winch" "${args[2]:-} ${args[3]:-}" "-r winch"
	check "dtach disables suspend key" "${args[4]:-}" "-z"
	check "dtach passes CC_DETACHED=1 marker" "${args[5]:-} ${args[6]:-}" "env CC_DETACHED=1"
	check "launcher path is the command" "${args[7]:-}" "$scratch/gate-probe.sh"
	check "arg with space passes intact" "${args[8]:-}" "a b"
	check "arg with \$ passes intact" "${args[9]:-}" 'c$d'
	check "arg with ; passes intact" "${args[10]:-}" 'e;f'

	# source-time default-on path, where the stub wins over any real dtach
	resolved="$(PATH="$stub:$PATH" CC_DETACH=0 bash -c '
		# shellcheck disable=SC1091
		source "$1/cc-env.sh"; command -v dtach' _ "$here" 2>/dev/null || true)"
	if [ "$resolved" = "$stub/dtach" ]; then
		rm -f "$scratch/stub.out"
		export STUB_OUT="$scratch/stub.out"
		run_pty "bash '$scratch/source-probe.sh' '$here' unset '$stub'"
		unset STUB_OUT
		check "source-time default-on re-execs dtach" "$([ -e "$scratch/stub.out" ] && echo called || echo skipped)" "called"
	else
		printf '  skip source-time default-on probe — real dtach shadows the stub (%s)\n' "${resolved:-none}"
	fi

	# CC_DETACH=0 opts out: no dtach call
	rm -f "$scratch/stub.out"
	export STUB_OUT="$scratch/stub.out"
	run_pty "bash '$scratch/source-probe.sh' '$here' 0"
	unset STUB_OUT
	check "CC_DETACH=0 does not re-exec dtach" "$([ -e "$scratch/stub.out" ] && echo called || echo skipped)" "skipped"

	# The marker counts only below a real dtach process. `ps` is stubbed so the
	# result does not depend on whether this test itself runs inside dtach.
	stub_ps() { # stub_ps <ancestor comm, or "fail" for an unreadable ps>
		mkdir -p "$scratch/ps"
		cat > "$scratch/ps/ps" <<EOF
#!/usr/bin/env bash
[ "$1" != fail ] || exit 1
/bin/ps -axo pid=,comm= | awk '{print \$1, 999999, "bash"}'
echo "999999 1 $1"
EOF
		chmod +x "$scratch/ps/ps"
	}
	marker_probe() { # marker_probe <ancestor comm|fail> [<marker value>]
		stub_ps "$1"
		bash -c '
			# shellcheck disable=SC1091
			source "$1/cc-dtach.sh"
			PATH="$2:$PATH"
			export CC_DETACHED="$3"
			cc_in_dtach && echo inside || echo outside
		' _ "$here" "$scratch/ps" "${2-1}"
	}
	check "marker below dtach is inside" "$(marker_probe /opt/homebrew/bin/dtach)" "inside"
	check "marker inherited without dtach is outside" "$(marker_probe /Applications/WezTerm.app/Contents/MacOS/wezterm-gui)" "outside"
	check "no marker is outside" "$(marker_probe dtach "")" "outside"
	check "unreadable process table believes the marker" "$(marker_probe fail)" "inside"

	# The gate itself: an inherited marker with no dtach above still re-execs.
	cat > "$scratch/inherited-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
# shellcheck disable=SC1091
source "$1/cc-env.sh"
export CC_DETACH=1 CC_DETACHED=1
PATH="$2:$3:$PATH"
export PATH
_cc_detach_gate
echo AFTER
EOF
	inherited_gate() { # inherited_gate <ancestor comm>
		stub_ps "$1"
		rm -f "$scratch/stub.out"
		export STUB_OUT="$scratch/stub.out"
		run_pty "bash '$scratch/inherited-probe.sh' '$here' '$stub' '$scratch/ps'"
		unset STUB_OUT
		[ -e "$scratch/stub.out" ] && echo called || echo skipped
	}
	check "gate re-execs on an inherited marker" "$(inherited_gate wezterm-gui)" "called"
	check "gate does not nest below dtach" "$(inherited_gate dtach)" "skipped"

	# --- the gate hands the resume decision to cc-sessions --attach ----------

	# Calls the gate with the arguments after the first two. cc-sessions is a
	# stub: it records its arguments and exits FIND_RC (0 attached, 1 nothing
	# live, 3 ambiguous, 2/4 failed). What --attach itself does is covered by
	# test-cc-sessions.sh.
	cat > "$scratch/resume-probe.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
# shellcheck disable=SC1091
source "$1/cc-env.sh"
export CC_DETACH=1
unset CC_DETACHED
PATH="$2:$PATH"
export PATH
_cc_detach_gate "${@:3}"
echo AFTER
EOF
	cat > "$stub/cc-sessions" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FIND_OUT"
exit "${FIND_RC:-1}"
EOF
	chmod +x "$stub/cc-sessions"
	export CC_SESSIONS_BIN="$stub/cc-sessions"
	export FIND_OUT="$scratch/find.out"
	export STUB_OUT="$scratch/stub.out"

	resume_run() { # resume_run <script> <launcher args...> — fills stub.out, find.out, resume.rc
		local script="$1" quoted
		shift
		printf -v quoted '%q ' "$@"
		rm -f "$scratch/stub.out" "$scratch/find.out" "$scratch/resume.rc"
		run_pty "$script $quoted; echo \$? > '$scratch/resume.rc'"
	}
	dtach_called() { [ -e "$scratch/stub.out" ] && echo called || echo skipped; }
	find_args() { tr '\n' ' ' < "$scratch/find.out" 2>/dev/null | sed 's/ $//'; }

	gate="bash '$scratch/resume-probe.sh' '$here' '$stub'"

	export FIND_RC=0
	resume_run "$gate" --resume "my session" -n title
	check "an attached resume starts no second session" "$(dtach_called)" "skipped"
	check "an attached resume exits 0" "$(cat "$scratch/resume.rc")" "0"
	check "the launcher's name and arguments reach cc-sessions --attach" "$(find_args)" "--attach resume-probe.sh --resume my session -n title"

	export FIND_RC=1
	resume_run "$gate" --resume "gone session"
	check "resume of a session that is not live creates one" "$(sed -n '1p' "$scratch/stub.out" 2>/dev/null)" "-A"
	check "the not-live resume keeps its arguments" "$(sed -n '9,10p' "$scratch/stub.out" 2>/dev/null | tr '\n' ' ')" "--resume gone session "

	resume_run "$gate" -n "some title"
	check "a launch without --resume creates a session" "$(sed -n '1p' "$scratch/stub.out" 2>/dev/null)" "-A"

	export FIND_RC=3
	resume_run "$gate" --resume beta
	check "an ambiguous resume starts no session" "$(dtach_called)" "skipped"
	check "an ambiguous resume exits 3" "$(cat "$scratch/resume.rc")" "3"

	export FIND_RC=2
	resume_run "$gate" --resume beta
	check "a failed lookup starts no session" "$(dtach_called)" "skipped"
	check "a failed lookup exits with the lookup's status" "$(cat "$scratch/resume.rc")" "2"

	export FIND_RC=4
	resume_run "$gate" --resume beta
	check "a failed attach starts no session" "$(dtach_called)" "skipped"

	# cc-private-tunnel carries its own copy of the gate (it must not source
	# cc-env.sh); the stub dtach is first on PATH, so the create path ends there.
	# CC_DETACHED is cleared: a test run from inside a dtach session inherits it,
	# and the gate would be skipped and the tunnel's real body would run.
	tunnel="env -u CC_DETACHED CC_DETACH=1 PATH='$stub':\"\$PATH\" bash '$here/cc-private-tunnel'"

	export FIND_RC=0
	resume_run "$tunnel" --resume "my session"
	check "tunnel: an attached resume starts no second session" "$(dtach_called)" "skipped"
	check "tunnel: the arguments reach cc-sessions --attach" "$(find_args)" "--attach cc-private-tunnel --resume my session"

	export FIND_RC=1
	resume_run "$tunnel" --resume "gone session"
	check "tunnel: a not-live resume creates a session" "$(sed -n '1p' "$scratch/stub.out" 2>/dev/null)" "-A"

	export FIND_RC=3
	resume_run "$tunnel" --resume beta
	check "tunnel: an ambiguous resume starts no session" "$(dtach_called)" "skipped"
	check "tunnel: an ambiguous resume exits 3" "$(cat "$scratch/resume.rc")" "3"

	unset CC_SESSIONS_BIN FIND_OUT FIND_RC STUB_OUT
else
	printf '  skip PTY-dependent gate checks — no script(1) available\n'
fi

# no dtach on PATH: skipped
notmux="$(STUB_OUT="$scratch/stub.out" bash -c '
	CC_DETACH=0
	# shellcheck disable=SC1091
	source "$1/cc-env.sh"
	export CC_DETACH=1
	unset CC_DETACHED TMUX
	PATH="$2"
	export PATH
	_cc_detach_gate "notmux" && echo AFTER
' _ "$here" "$scratch/empty" 2>/dev/null | tail -1)"
check "dtach missing skips the gate" "$notmux" "AFTER"

# no TTY: skipped (plain shell, not a pty)
notty="$(STUB_OUT="$scratch/stub.out" bash -c '
	CC_DETACH=0
	# shellcheck disable=SC1091
	source "$1/cc-env.sh"
	export CC_DETACH=1
	unset CC_DETACHED TMUX
	PATH="$2:$PATH"
	export PATH
	_cc_detach_gate "notty" </dev/null && echo AFTER
' _ "$here" "$stub" 2>/dev/null | tail -1)"
check "no TTY skips the gate" "$notty" "AFTER"

check "cc-private-tunnel carries the same gate" "$(grep -c 'exec dtach -A "\$_cc_dir/cc-\$\$.sock" -r winch -z env CC_DETACHED=1 "\$0" "\$@"' "$here/cc-private-tunnel")" "1"

# --- FORCE_HYPERLINK scoping ------------------------------------------------

force_env() { # force_env <TMUX value or "unset">
	bash -c '
		CC_DETACH=0
		if [ "$2" = unset ]; then unset TMUX; else export TMUX="$2"; fi
		unset FORCE_HYPERLINK
		# shellcheck disable=SC1091
		source "$1/cc-env.sh"
		printf "%s" "${FORCE_HYPERLINK:-unset}"
	' _ "$here" "$1"
}
check "FORCE_HYPERLINK is unset outside tmux" "$(force_env unset)" "unset"
check "FORCE_HYPERLINK is 1 inside tmux" "$(force_env /tmp/tmux-501/default,1,0)" "1"

# --- cc-reattach -----------------------------------------------------------

rt="$scratch/rt"
mkdir -p "$rt"
cat > "$rt/dtach" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$rt/dtach"
cat > "$rt/wezterm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$RT_LOG"
if [ "${RT_SPAWN_FAIL:-0}" = 1 ]; then
	exit 1
fi
printf '42\n'
EOF
chmod +x "$rt/wezterm"

mksock() { # mksock <path>
	python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$1"
}

echo "cc-reattach:"

mkdir -p "$scratch/rt-empty"
rt_empty="$(RT_LOG="$scratch/rt.log" CC_DETACH_DIR="$scratch/rt-empty" PATH="$rt:$PATH" bash "$here/cc-reattach" 2>&1; echo "rc=$?")"
check "no sockets exits 0 with message" "$rt_empty" "cc-reattach: no dtach sessions to reattach
rc=0"
check "no sockets spawns no tab" "$([ -e "$scratch/rt.log" ] && echo called || echo skipped)" "skipped"

mkdir -p "$scratch/rt-dir"
mksock "$scratch/rt-dir/cc-111.sock"
mksock "$scratch/rt-dir/cc-222.sock"
printf 'not a socket\n' > "$scratch/rt-dir/cc-333.sock"
rm -f "$scratch/rt.log"
rt_out="$(RT_LOG="$scratch/rt.log" CC_DETACH_DIR="$scratch/rt-dir" PATH="$rt:$PATH" bash "$here/cc-reattach" 2>&1)"
check "two sockets spawn two tabs" "$(wc -l < "$scratch/rt.log" | tr -d ' ')" "2"
check "first spawn attaches cc-111" "$(sed -n '1p' "$scratch/rt.log")" "cli spawn -- $rt/dtach -a $scratch/rt-dir/cc-111.sock -r ctrl_l"
check "second spawn attaches cc-222" "$(sed -n '2p' "$scratch/rt.log")" "cli spawn -- $rt/dtach -a $scratch/rt-dir/cc-222.sock -r ctrl_l"
case "$rt_out" in
*"cc-reattach: cc-111 -> pane 42"*"cc-reattach: cc-222 -> pane 42"*) out_ok=yes ;;
*) out_ok=no ;;
esac
check "prints session -> pane lines" "$out_ok" "yes"

rm -f "$scratch/rt.log"
rt_fail="$(RT_LOG="$scratch/rt.log" RT_SPAWN_FAIL=1 CC_DETACH_DIR="$scratch/rt-dir" PATH="$rt:$PATH" bash "$here/cc-reattach" >/dev/null 2>&1; echo "rc=$?")"
check "spawn failure exits 1" "$rt_fail" "rc=1"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
