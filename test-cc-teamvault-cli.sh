#!/usr/bin/env bash
#
# Tests that the cc-* launchers resolve teamvault-cli from PATH instead of a
# hardcoded Homebrew path — /opt/homebrew/bin/teamvault-cli does not exist on
# Linux hosts such as sun, where the binary lives in $HOME/go/bin.
#
# Usage: bash test-cc-teamvault-cli.sh   (exit 0 = all pass)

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

# --- no launcher hardcodes an absolute teamvault-cli path -------------------

hardcoded="$(grep -lE '/(opt/homebrew|usr/local|home|Users)[^ "]*/teamvault-cli' "$here"/cc-* 2>/dev/null || true)"
check "no cc-* launcher hardcodes an absolute teamvault-cli path" "$hardcoded" ""

# --- cc-env.sh pins $HOME/go/bin so teamvault-cli resolves on Linux ---------

mkdir -p "$scratch/home/go/bin"
cat > "$scratch/home/go/bin/teamvault-cli" <<'EOF'
#!/bin/sh
echo fake
EOF
chmod +x "$scratch/home/go/bin/teamvault-cli"

cat > "$scratch/probe.sh" <<EOF
#!/usr/bin/env bash
set -uo pipefail
CC_DETACH=0
# shellcheck source=cc-env.sh
source "$here/cc-env.sh"
command -v teamvault-cli || true
EOF
chmod +x "$scratch/probe.sh"

got="$(env -i HOME="$scratch/home" PATH=/usr/bin:/bin bash "$scratch/probe.sh")"
check "cc-env.sh resolves teamvault-cli from \$HOME/go/bin under a minimal PATH" \
	"$got" "$scratch/home/go/bin/teamvault-cli"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
