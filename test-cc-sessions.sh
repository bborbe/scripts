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
#   D  cc-400  client 405 started by absolute path (as cc-reattach does), server 410, claude 411
#   401 is a claude started BY session 101 (through its shell 400) — not held
#   500 is a claude outside dtach
#   611 sits four levels below its dtach server 607 — beyond max_depth, not held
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
  405    53 ttys010  /opt/homebrew/bin/dtach -a /tmp/d/cc-400.sock -r ctrl_l
  410     1 ??       /opt/homebrew/bin/dtach -A /tmp/d/cc-400.sock -r winch -z env CC_DETACHED=1 /x/cc-private
  411   410 ttys011  claude --settings {} --model m
  607     1 ??       dtach -A /tmp/d/cc-600.sock -r winch -z env CC_DETACHED=1 /x/cc-private
  608   607 ttys012  sh -c wrapper1
  609   608 ttys012  sh -c wrapper2
  610   609 ttys012  sh -c wrapper3
  611   610 ttys012  claude --settings {} --model m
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
sid_d="dddddddd-4444-4444-8444-444444444444"
sid_e="eeeeeeee-5555-4555-8555-555555555555"
reg 101 "$sid_a" "alpha"
reg 211 "$sid_b" "beta"
reg 312 "$sid_c" "beta"
reg 411 "$sid_d" "delta"
reg 611 "$sid_e" "deep"
reg 401 "ffffffff-4444-4444-8444-444444444444" "child"
reg 500 "99999999-5555-4555-8555-555555555555" "outside"
printf '%s\n' '{"type":"custom-title","customTitle":"say \"hi\" twice"}' > "$scratch/projects/proj/$sid_b.jsonl"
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
line="$(run --find delta | sed -n '1p')"
check "a path-qualified dtach client is counted" "$(field 2 "$line")" "1"
check "a path-qualified client's tty is reported" "$(field 3 "$line")" "ttys010"
check "a path-qualified dtach server is still a server" "$(field 1 "$line")" "/tmp/d/cc-400.sock"
check "a session four levels below dtach is not held" "$(run --find deep | tail -1)" "rc=1"
check "an unknown name exits 1" "$(run --find nosuch | tail -1)" "rc=1"
check "--find without a target is a usage error" "$(run --find | tail -1)" "rc=2"

line="$(run --find 'say "hi" twice' | sed -n '1p')"
check "a title with escaped quotes resolves" "$(field 1 "$line")" "/tmp/d/cc-200.sock"
check "a title with escaped quotes is reported unescaped" "$(field 5 "$line")" 'say "hi" twice'

echo "cc-sessions --attach:"

cat > "$stub/dtach" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$DTACH_OUT"
exit "${DTACH_RC:-0}"
EOF
chmod +x "$stub/dtach"
export DTACH_OUT="$scratch/dtach.out"

attach() { # attach <launcher args...> — fills dtach.out and attach.err, prints the exit status
	local rc
	rm -f "$scratch/dtach.out"
	CC_SESSIONS_DIR="$scratch/sessions" CC_PROJECTS_DIR="$scratch/projects" \
		PATH="$stub:$PATH" bash "$here/cc-sessions" --attach cc-private "$@" \
		> /dev/null 2> "$scratch/attach.err" && rc=0 || rc=$?
	printf '%s' "$rc"
}
dtach_args() { tr '\n' ' ' < "$scratch/dtach.out" 2>/dev/null | sed 's/ $//'; }
dtach_called() { [ -e "$scratch/dtach.out" ] && echo called || echo skipped; }

check "--resume <title> of an attached session is refused" "$(attach --resume "renamed one" -n x; printf ' %s' "$(dtach_called)")" "5 skipped"
check "the refusal names the session and launcher" "$(grep -c '^cc-private: session "renamed one" (aaaaaaaa-1111-4111-8111-111111111111) is already attached on ' "$scratch/attach.err")" "1"
check "the refusal offers the fork" "$(grep -cF "cc-private --resume $sid_a --fork-session" "$scratch/attach.err")" "1"
check "the refusal offers the second view" "$(grep -cF 'dtach -a /tmp/d/cc-90.sock -r ctrl_l' "$scratch/attach.err")" "1"
check "--resume=<id prefix> of an attached session is refused" "$(attach --resume=aaaaaaaa; printf ' %s' "$(dtach_called)")" "5 skipped"
check "-r <name> of an attached session is refused" "$(attach -r alpha; printf ' %s' "$(dtach_called)")" "5 skipped"

check "--resume <id> of an unattached session exits 0" "$(attach --resume "$sid_b")" "0"
check "it attaches to that socket with a forced repaint" "$(dtach_args)" "-a /tmp/d/cc-200.sock -r ctrl_l"
check "an unattached session attaches without a warning" "$(grep -c 'already attached' "$scratch/attach.err" || true)" "0"

check "--resume=<id prefix> attaches" "$(attach "--resume=${sid_b:0:8}"; printf ' %s' "$(dtach_args)")" "0 -a /tmp/d/cc-200.sock -r ctrl_l"
check "-r <name> attaches" "$(attach -r 'say "hi" twice'; printf ' %s' "$(dtach_args)")" "0 -a /tmp/d/cc-200.sock -r ctrl_l"

check "--fork-session asks for a copy: nothing to attach" "$(attach --resume alpha --fork-session; printf ' %s' "$(dtach_called)")" "1 skipped"
check "a launch without --resume has nothing to attach" "$(attach -n "some title" '/color cyan'; printf ' %s' "$(dtach_called)")" "1 skipped"
check "a bare --resume (picker) has nothing to attach" "$(attach --resume; printf ' %s' "$(dtach_called)")" "1 skipped"
check "--resume of a session that is not live exits 1" "$(attach --resume nosuch; printf ' %s' "$(dtach_called)")" "1 skipped"
check "an ambiguous --resume exits 3 without attaching" "$(attach --resume beta; printf ' %s' "$(dtach_called)")" "3 skipped"
check "the ambiguity is explained" "$(grep -c '"beta" matches 2 live sessions' "$scratch/attach.err")" "1"

export DTACH_RC=1
check "a failed attach exits 4, not 1" "$(attach --resume "$sid_b")" "4"
check "a failed attach names the socket" "$(grep -c '^cc-private: could not attach to /tmp/d/cc-200.sock$' "$scratch/attach.err")" "1"
unset DTACH_RC

check "--attach without a launcher name is a usage error" "$(run --attach | tail -1)" "rc=2"

echo "cc-sessions list:"

out="$(run)"
check "list exits 0" "$(printf '%s' "$out" | tail -1)" "rc=0"
check "list has a header and one row per held session" "$(printf '%s\n' "$out" | grep -c 'cc-[0-9]*\.sock')" "4"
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
