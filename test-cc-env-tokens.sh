#!/usr/bin/env bash
#
# Tests for the A2A token strip in cc-env.sh: a launcher started from an
# environment that carries SUPERVISOR_A2A_TOKEN_OCTOPUS_DEV / _DOCKER must not
# pass either name to claude, while the other SUPERVISOR_A2A_TOKEN_* names and
# unrelated variables pass through unchanged.
#
# Usage: bash test-cc-env-tokens.sh   (exit 0 = all pass)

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

# --- probe ------------------------------------------------------------------
# Source cc-env.sh with the two names (and one other token name) set, then
# report what survived. CC_DETACH=0 keeps the dtach gate out of the way; the
# values are dummies, never real tokens.

cat > "$scratch/probe.sh" <<EOF
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
# shellcheck source=cc-env.sh
source "$here/cc-env.sh"
printf '%s|%s|%s|%s' \\
	"\${SUPERVISOR_A2A_TOKEN_OCTOPUS_DEV:-unset}" \\
	"\${SUPERVISOR_A2A_TOKEN_DOCKER:-unset}" \\
	"\${SUPERVISOR_A2A_TOKEN_SUN:-unset}" \\
	"\${PATH:+set}"
EOF
chmod +x "$scratch/probe.sh"

out="$(SUPERVISOR_A2A_TOKEN_OCTOPUS_DEV=dummy-octopus-dev \
	SUPERVISOR_A2A_TOKEN_DOCKER=dummy-docker \
	SUPERVISOR_A2A_TOKEN_SUN=dummy-sun \
	bash "$scratch/probe.sh")"
IFS='|' read -r octo docker sun path_state <<< "$out"

check "OCTOPUS_DEV is unset in the launcher environment" "$octo" "unset"
check "DOCKER is unset in the launcher environment" "$docker" "unset"
check "another token name passes through untouched" "$sun" "dummy-sun"
check "the launcher still has a PATH" "$path_state" "set"

# Every launcher that can start a claude session must strip the two names: the
# cc-* launchers via cc-env.sh, the launchers that do not source it with their
# own unset line.
for launcher in "$here"/cc-* "$here"/acp-*; do
	[ -f "$launcher" ] || continue
	name="$(basename "$launcher")"
	[ "$name" = "cc-env.sh" ] && continue
	if grep -q 'cc-env.sh' "$launcher" ||
		grep -q 'unset SUPERVISOR_A2A_TOKEN_OCTOPUS_DEV SUPERVISOR_A2A_TOKEN_DOCKER' "$launcher"; then
		pass=$((pass + 1))
		printf '  ok   %s strips the token names\n' "$name"
	else
		fail=$((fail + 1))
		printf '  FAIL %s does not strip the token names\n' "$name"
	fi
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
