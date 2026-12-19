#!/usr/bin/env bash
#
# Tests for cc-sessions: which processes count as live dtach-held Claude
# sessions, and how --find resolves a name, a custom title or a session id.
#
# Usage: bash test-cc-sessions.sh   (exit 0 = all pass)
#
# `ps` is a stub first on PATH printing a fixed process table; the registry and
# the transcripts live in a scratch dir (CC_SESSIONS_DIR / CC_PROJECTS_DIR).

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

stub="$scratch/stub"
mkdir -p "$stub" "$scratch/sessions" "$scratch/projects/proj"

# pid ppid tty command
#   A  cc-90   client 90 + second client 95, server 100, claude 101
#   B  cc-200  server 210 (no client), claude 211
#   C  cc-300  tunnel: server 310, wrapper shell 311, claude 312, router 313, client 305
#   401 is a claude started BY session 101 (through its shell 400) — not held
#   500 is a claude outside dtach
cat > "$stub/ps" <<'EOF'
#!/usr/bin/env bash
cat <<'TABLE'
   90    50 ttys001  dtach -A /tmp/d/cc-90.sock -r winch -z env CC_DETACHED=1 /x/cc-private
   95    51 ttys002  dtach -a /tmp/d/cc-90.sock -r winch
  100    90 ??       dtach -A /tmp/d/cc-90.sock -r winch -z env CC_DETACHED=1 /x/cc-private
  101   100 ttys003  claude --settings {} --model m
  400   101 ??       /bin/zsh -c something
  401   400 ??       claude --settings {} --print
  210     1 ??       dtach -A /tmp/d/cc-200.sock -r winch -z env CC_DETACHED=1 /x/cc-private
  211   210 ttys004  claude --settings {} --model m
  305    52 ttys009  dtach -a /tmp/d/cc-300.sock -r winch
  310     1 ??       dtach -A /tmp/d/cc-300.sock -r winch -z env CC_DETACHED=1 /x/cc-private-tunnel
  311   310 ttys005  bash /x/cc-private-tunnel
  312   311 ttys005  claude --settings {} --model m
  313   311 ttys005  node /x/a2a-push-router.mjs
  500     2 ttys006  claude --settings {} --model m
TABLE
EOF
chmod +x "$stub/ps"

reg() { # reg <pid> <session-id> <name>
	printf '{"pid":%s,"sessionId":"%s","name":"%s"}\n' "$1" "$2" "$3" > "$scratch/sessions/$1.json"
}
sid_a="aaaaaaaa-1111-4111-8111-111111111111"
sid_b="bbbbbbbb-2222-4222-8222-222222222222"
sid_c="cccccccc-3333-4333-8333-333333333333"
reg 101 "$sid_a" "alpha"
reg 211 "$sid_b" "beta"
reg 312 "$sid_c" "beta"
reg 401 "dddddddd-4444-4444-8444-444444444444" "child"
reg 500 "eeeeeeee-5555-4555-8555-555555555555" "outside"
printf '%s\n' '{"type":"custom-title","customTitle":"first title"}' \
	'{"type":"user"}' \
	'{"type":"custom-title","customTitle":"renamed one"}' > "$scratch/projects/proj/$sid_a.jsonl"

run() { # run <args...> — stdout, then "rc=<code>" on the last line
	local out rc
	out="$(CC_SESSIONS_DIR="$scratch/sessions" CC_PROJECTS_DIR="$scratch/projects" \
		PATH="$stub:$PATH" bash "$here/cc-sessions" "$@" 2>/dev/null)" && rc=0 || rc=$?
	printf '%s\nrc=%s' "$out" "$rc"
}

field() { # field <n> <tab-separated line>
	printf '%s' "$2" | cut -f "$1"
}

echo "cc-sessions --find:"

out="$(run --find "renamed one")"
line="$(printf '%s' "$out" | sed -n '1p')"
check "custom title resolves" "$(field 1 "$line")" "/tmp/d/cc-90.sock"
check "two clients on the socket are counted" "$(field 2 "$line")" "2"
check "session id is reported" "$(field 4 "$line")" "$sid_a"
check "the latest custom title is the name" "$(field 5 "$line")" "renamed one"
check "find exits 0 on one match" "$(printf '%s' "$out" | tail -1)" "rc=0"

check "registry name still resolves a renamed session" "$(field 1 "$(run --find alpha | sed -n '1p')")" "/tmp/d/cc-90.sock"
check "8-character id prefix resolves" "$(field 1 "$(run --find aaaaaaaa | sed -n '1p')")" "/tmp/d/cc-90.sock"
check "shorter id prefix does not resolve" "$(run --find aaaa | tail -1)" "rc=1"

line="$(run --find "$sid_b" | sed -n '1p')"
check "full session id resolves" "$(field 1 "$line")" "/tmp/d/cc-200.sock"
check "no client reads as 0" "$(field 2 "$line")" "0"
check "no client has no tty" "$(field 3 "$line")" "-"

line="$(run --find cccccccc | sed -n '1p')"
check "tunnel session resolves through its wrapper shell" "$(field 1 "$line")" "/tmp/d/cc-300.sock"
check "one client is counted" "$(field 2 "$line")" "1"
check "the client's tty is reported" "$(field 3 "$line")" "ttys009"

check "a name two live sessions share is ambiguous" "$(run --find beta | tail -1)" "rc=3"
check "a claude started by a held session is not held" "$(run --find child | tail -1)" "rc=1"
check "a claude outside dtach is not held" "$(run --find outside | tail -1)" "rc=1"
check "an unknown name exits 1" "$(run --find nosuch | tail -1)" "rc=1"
check "--find without a target is a usage error" "$(run --find | tail -1)" "rc=2"

echo "cc-sessions list:"

out="$(run)"
check "list exits 0" "$(printf '%s' "$out" | tail -1)" "rc=0"
check "list has a header and one row per held session" "$(printf '%s\n' "$out" | grep -c 'cc-[0-9]*\.sock')" "3"
check "list shows the custom title" "$(printf '%s\n' "$out" | grep -c 'cc-90\.sock.*renamed one$')" "1"

mkdir -p "$scratch/none"
cat > "$scratch/none/ps" <<'EOF'
#!/usr/bin/env bash
printf '  500     2 ttys006  claude --settings {} --model m\n'
EOF
chmod +x "$scratch/none/ps"
none="$(CC_SESSIONS_DIR="$scratch/sessions" CC_PROJECTS_DIR="$scratch/projects" \
	PATH="$scratch/none:$PATH" bash "$here/cc-sessions" 2>&1; echo "rc=$?")"
check "no held session says so and exits 0" "$none" "cc-sessions: no live dtach sessions
rc=0"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
