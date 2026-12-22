#!/usr/bin/env bash
# Sourced by cc-env.sh and cc-private-tunnel; defines cc_in_dtach and nothing else.
#
# cc_in_dtach — succeeds when this process already runs inside a dtach session.
#
# CC_DETACHED=1 alone does not prove that: it is inherited. A WezTerm started
# from inside a session hands it to every tab it opens, and each launcher there
# then skipped dtach, so closing the tab ended the session (2026-12-22: 16 of 19
# sessions). The marker therefore counts only when a dtach process is among the
# ancestors. When the process table cannot be read, the marker is believed:
# nesting dtach is the worse mistake to make blindly.
cc_in_dtach() {
	[ -n "${CC_DETACHED:-}" ] || return 1
	local _cc_rc=0
	ps -axo pid=,ppid=,comm= 2>/dev/null | awk -v pid="$$" '
		{ parent[$1] = $2; name = $0; sub(/^ *[0-9]+ +[0-9]+ +/, "", name); sub(/.*\//, "", name); comm[$1] = name }
		END {
			if (!(pid in parent)) exit 2
			for (i = 0; i < 64 && pid > 1; i++) {
				if (comm[pid] == "dtach") exit 0
				pid = parent[pid]
			}
			exit 1
		}' || _cc_rc=$?
	[ "$_cc_rc" -ne 1 ]
}
