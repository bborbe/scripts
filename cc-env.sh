#!/usr/bin/env bash
# Shared environment for the cc-* launchers. Sourced, never executed.
#
# A launcher started from a WezTerm tab runs under `bash -lc` with launchd's
# minimal PATH and never reads ~/.zshrc, so `claude` (~/.local/bin) and the
# tools its hooks, MCP servers and Bash calls need (gh, jq, wezterm,
# vault-cli) were not found. Pin the PATH here so a launcher works the same
# from zsh, `bash -lc`, launchd or a supervisor spawn.

# Keep Claude's TUI in the normal screen buffer instead of the alternate
# screen, so the session's output stays in the tab's scrollback afterwards.
export CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1

# Claude Code gates OSC 8 hyperlinks on terminal detection, and inside tmux it
# sees TERM_PROGRAM=tmux / TERM=tmux-256color — not recognised, so links render
# as plain text. Force hyperlinks on only inside tmux; a session started under
# the dtach gate below talks to Ghostty/WezTerm directly and needs no override.
if [ -n "${TMUX:-}" ]; then
	export FORCE_HYPERLINK=1
fi

CC_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for dir in \
	/usr/local/sbin \
	/usr/local/bin \
	/opt/homebrew/sbin \
	/opt/homebrew/bin \
	"$HOME/.bun/bin" \
	"$HOME/Documents/workspaces/go/bin" \
	"$CC_SCRIPTS_DIR" \
	"$HOME/.local/bin"; do
	case ":$PATH:" in
	*":$dir:"*) ;;
	*) [ -d "$dir" ] && PATH="$dir:$PATH" ;;
	esac
done
export PATH

# Keep pyenv's shims off PATH. On macOS 26 every direct exec of a `#!` script
# leaks ~1 KiB into data.kalloc.1024 (kernel panics 2026-10-17, 11-13, 11-17),
# and a shim call is a chain of them (shim -> pyenv-exec -> pyenv-version-name
# -> ...). `pyenv global` is `system`, so the shims resolve to
# /opt/homebrew/bin/python3 anyway; a script that needs the `claude-scripts`
# venv must call that venv's python by absolute path.
_cc_path_dirs=()
IFS=':' read -r -a _cc_path_dirs <<< "$PATH"
_cc_kept=()
for _cc_dir in "${_cc_path_dirs[@]}"; do
	case "$_cc_dir" in
	"$HOME/.pyenv/shims" | "$HOME/.pyenv/plugins/pyenv-virtualenv/shims") ;;
	*) _cc_kept+=("$_cc_dir") ;;
	esac
done
PATH=$(IFS=':'; printf '%s' "${_cc_kept[*]}")
export PATH
unset _cc_path_dirs _cc_kept _cc_dir

# Homebrew must win. KEEP THIS BLOCK LAST — after every prepend and every filter
# above, or a later write re-orders the PATH again.
#
# The loop above prepends in list order, so its LAST entry (~/.local/bin) ends up
# FIRST. On 2026-12-13 a stale hand-built ~/.local/bin/claude-wrapper shadowed the
# Homebrew cask that way, exec'd scripts/answer-reach.py — which commit 491d0b2ce
# had deleted that morning — and failed silently, so a manager's wrapper
# answer-reach went stale and every headless spawn was refused with
# `reason: answer-path`. The stale binary was the symptom; the order was the cause.
#
# Prepend, then dedupe keeping the FIRST occurrence: that puts Homebrew first and
# drops the duplicates the prepends above leave behind. bash has no `typeset -U`,
# hence the manual pass.
PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
_cc_path_dirs=()
IFS=':' read -r -a _cc_path_dirs <<< "$PATH"
_cc_kept=()
_cc_kept_joined=""
for _cc_dir in "${_cc_path_dirs[@]}"; do
	[ -n "$_cc_dir" ] || continue
	case ":${_cc_kept_joined}:" in
	*":$_cc_dir:"*) continue ;;
	esac
	_cc_kept+=("$_cc_dir")
	_cc_kept_joined="${_cc_kept_joined:+$_cc_kept_joined:}$_cc_dir"
done
PATH="$_cc_kept_joined"
export PATH
unset _cc_path_dirs _cc_kept _cc_kept_joined _cc_dir

# CC_DETACH — run the launcher under dtach so it survives the terminal GUI's
# death and can be reattached from Ghostty or WezTerm. dtach only holds the
# PTY: it does no terminal emulation, so mouse selection, Cmd+C/Cmd+V,
# Shift+Enter, hyperlinks and scrollback behave exactly like plain Claude Code.
# Sourced by a launcher, so "$0" is the launcher path and "$@" its arguments.
# `CC_DETACHED` set means we are already inside a dtach session — never nest
# (dtach sets no env var of its own, so the gate passes the marker in). Default
# on; set CC_DETACH=0 to opt out. Skipped when dtach is not installed or stdin
# is not a TTY (a headless spawn stays outside dtach).
# dtach executes the command directly (no shell), so arguments pass through
# without shell quoting. The socket is one per launcher process: cc-<pid>.sock.
#
# Resume of a live session: `--resume <name|uuid>` (or `-r`, `--resume=`) for a
# session that is still running under dtach attaches to it instead of starting
# a second claude, which Claude refuses ("is running in the background").
# cc-sessions resolves the target; when the session already has a client
# attached the gate warns and attaches anyway — dtach mirrors clients, and
# refusing would block the recovery of a session a dead tab still holds.
# `--fork-session` asks for a copy, so it always takes the create path.
_cc_resume_target() {
	local _cc_prev="" _cc_arg _cc_target=""
	for _cc_arg in "$@"; do
		case "$_cc_arg" in
		--fork-session)
			return 0
			;;
		--resume=*)
			_cc_target="${_cc_arg#--resume=}"
			;;
		-*) ;;
		*)
			case "$_cc_prev" in
			--resume | -r) _cc_target="$_cc_arg" ;;
			esac
			;;
		esac
		_cc_prev="$_cc_arg"
	done
	printf '%s' "$_cc_target"
}

_cc_detach_gate() {
	[ -z "${CC_DETACHED:-}" ] || return 0
	[ "${CC_DETACH:-1}" = 1 ] || return 0
	command -v dtach >/dev/null 2>&1 || return 0
	[ -t 0 ] || return 0
	local _cc_target _cc_found _cc_sock _cc_attached _cc_ttys _cc_sid _cc_name
	_cc_target="$(_cc_resume_target "$@")"
	if [ -n "$_cc_target" ] &&
		_cc_found="$("${CC_SESSIONS_BIN:-$CC_SCRIPTS_DIR/cc-sessions}" --find "$_cc_target")"; then
		IFS=$'\t' read -r _cc_sock _cc_attached _cc_ttys _cc_sid _cc_name <<< "$_cc_found"
		if [ -n "$_cc_sock" ]; then
			if [ "${_cc_attached:-0}" -gt 0 ]; then
				echo "$(basename "$0"): session \"$_cc_name\" ($_cc_sid) is already attached on $_cc_ttys — attaching a second view" >&2
			fi
			exec dtach -a "$_cc_sock" -r ctrl_l
		fi
	fi
	local _cc_dir="${CC_DETACH_DIR:-/tmp/cc-detach-$(id -u)}"
	mkdir -p "$_cc_dir"
	exec dtach -A "$_cc_dir/cc-$$.sock" -r winch -z env CC_DETACHED=1 "$0" "$@"
}
_cc_detach_gate "$@"

# cc_hold_hand_resume ARGS... — when a launcher is invoked with `--resume <uuid>`
# (or `--resume=<uuid>`), mark that session HELD in claude-wrapper's session-holds
# store before exec. The hold is the durable ownership mark a hand-resume leaves
# behind: claude-wrapper refuses to resume a held id (no competing headless child
# and no headless-turn-end SIGKILL after the tab exits), and the keepalive skips
# it. The hold outlives this process — release it with
# `claude-wrapper session-holds release <uuid>` when the wrapper should own the
# session again. A name resume (`--resume "Fleet Manager"`) carries no uuid and
# is skipped; fail-open, so a missing binary or store never blocks the launch.
cc_hold_hand_resume() {
	local _cc_prev="" _cc_arg _cc_sid="" _cc_uuid
	_cc_uuid='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
	for _cc_arg in "$@"; do
		case "$_cc_prev:$_cc_arg" in
		--resume:*)
			if [[ "$_cc_arg" =~ $_cc_uuid ]]; then
				_cc_sid="$_cc_arg"
			fi
			;;
		esac
		case "$_cc_arg" in
		--resume=*)
			if [[ "${_cc_arg#--resume=}" =~ $_cc_uuid ]]; then
				_cc_sid="${_cc_arg#--resume=}"
			fi
			;;
		esac
		_cc_prev="$_cc_arg"
	done
	if [ -n "$_cc_sid" ] && command -v claude-wrapper >/dev/null 2>&1; then
		claude-wrapper session-holds hold "$_cc_sid" \
			--reason "operator hand-resume" --by operator >/dev/null 2>&1 || true
	fi
}
