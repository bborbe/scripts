# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

- fix: `cc-private-sa`, `cc-seibert-sa` and `cc-private-apikey` resolve `teamvault-cli` from PATH instead of the hardcoded `/opt/homebrew/bin/teamvault-cli`, which does not exist on Linux hosts such as sun; `cc-env.sh` now adds `$HOME/go/bin` to its pinned PATH

## v0.33.4

- fix: `cc-env.sh` and the two `acp-*` launchers unset every `SUPERVISOR_A2A_TOKEN_*` key before a launcher execs claude — the claude-wrapper daemon keeps its own copies for its A2A controller calls, but no session or helper it starts carries them

## v0.33.3

- fix: `cc_hold_hand_resume` writes no `operator hand-resume` hold when the launch carries `--fork-session` — a fork opens a copy under a new session id, so the hold only locked claude-wrapper out of the original session
- fix: `cc-* --resume` of a session that already has a terminal attached is refused (`cc-sessions --attach` exit 5) instead of opening a second view — the message names the terminal and prints the `--fork-session` and `dtach -a` commands; a live session with no terminal still reattaches

## v0.33.2

- fix: the dtach gate in `cc-env.sh` and `cc-private-tunnel` trusts `CC_DETACHED` only when a dtach process is really above the launcher (`cc-dtach.sh`) — a WezTerm started from inside a session handed the marker to every tab, so 16 of 19 sessions ran without dtach and closing their tab ended them (measured 2026-12-22)

## v0.33.1

- fix: point launchers, cron scripts and install comments at the new folders (`~/Documents/workspaces` → `~/code`, `~/Documents/Obsidian` → `~/vaults`, `~/Documents/Assistant` → `~/assistants`), so nothing in this repo depends on the compatibility symlinks

## v0.33.0

- feat: `cc-*` launchers default to `claude-opus-5-6[1m]` instead of `claude-opus-5-5[1m]`

## v0.32.1

- fix: `cc_hold_hand_resume` skips the `operator hand-resume` hold when `CC_SUPERVISOR_RESUME=1` is set in the pane — the supervisor's own resume (`/supervisor:restart`, `/supervisor:open` resume) sets it in the tab command, and the wrapper owns that session; without the skip, `close-worker` refused `held-session` on the session the restart had just created until `claude-wrapper session-holds release <id>` (measured 2026-12-20). The marker is consumed (unset) in `cc_hold_hand_resume` so it never reaches the launched claude or a nested `cc-*` launch. `test-cc-hold.sh` covers both spellings and the consumption. Task: 1ed729c1-fefc-41ce-a555-54c1941c0cc7

## v0.32.0

- feat: `cc-* --resume <name|uuid>` (also `-r`, `--resume=`) attaches to the session when it is still running under dtach instead of starting a second `claude`, which Claude refuses with `is running in the background`; with no live session it resumes as before, and `--fork-session` always takes the create path. A session that already has a client attached prints one warning naming the client's tty and attaches a second view; an ambiguous target (two live sessions share the name) or a failed lookup stops the launch instead of starting a second `claude`. New `cc-sessions` lists the live dtach-held sessions (socket, session id, attached clients, name), `cc-sessions --find <name|uuid>` resolves one by session id, id prefix (8+ characters), registry name or `/rename` title, and `cc-sessions --attach <who> <launcher args>` is the single implementation both `cc-env.sh` and `cc-private-tunnel` call. Task: 121d9352-1a36-437d-a6c4-c99f595ae79b
- fix: reattaching (`cc-reattach`, the new resume attach) uses `dtach -a <socket> -r ctrl_l` instead of `-r winch` — Claude Code repaints on SIGWINCH only when the window size changed, so a reattach from a same-sized window showed a blank screen. Task: 121d9352-1a36-437d-a6c4-c99f595ae79b

## v0.31.0

- feat: `cc-env.sh` and `cc-private-tunnel` replace the tmux `CC_TMUX` gate with a `dtach` gate (`CC_DETACH`, default on): the launcher runs under `dtach -A /tmp/cc-detach-<uid>/cc-<pid>.sock -r winch -z env CC_DETACHED=1 "$0" "$@"`, so a terminal crash leaves the session alive and `cc-reattach` reattaches every surviving socket into a WezTerm tab (`dtach -a <socket> -r winch`). dtach only holds the PTY — no terminal emulation — so mouse selection + Cmd+C/Cmd+V, Shift+Enter, hyperlinks and scrollback behave like plain Claude Code; `FORCE_HYPERLINK` is now exported only when `TMUX` is set. Task: 5f2d5b8e-4a4f-4a7f-9e1f-2d3c4b5a6e7f

## v0.30.0

- feat: `cc-env.sh` exports `FORCE_HYPERLINK=1` so Claude Code emits OSC 8 hyperlinks inside tmux-wrapped sessions — its terminal check does not recognise tmux (`TERM_PROGRAM=tmux`, `TERM=tmux-256color`) and rendered links as plain text; tmux 3.8 passes OSC 8 through to the outer terminal. Task: c5a0795c-320b-4bb1-aba7-ad406f40e2dd

## v0.29.1

- fix: `cc-seibert`, `cc-seibert-claude`, `cc-seibert-deepseek` and `cc-seibert-sa` default `SUPERVISOR_WRAPPER_URL` to `http://127.0.0.1:18090` — the only claude-wrapper daemon on this machine (`com.github.bborbe.claude-wrapper`), which serves both vault families. The seibert-family daemon on `18091` is gone; the old default left the wrapper answer-reach unwritten and every headless spawn refused `answer-path`.

## v0.29.0

- fix: exclude the six decommissioned quant VMs (`nuke-k3s-kafka-0/1/2`, `nuke-k3s-master-0/1/2`) from `virsh-start-all.sh` so a host reboot no longer starts them, and drop them from `remote-k3s-shutdown-nuke.sh` and `update-all.sh` (pssh exits non-zero for an unreachable host, which would abort both scripts under `errexit`). Kept shut down, disks kept until deliberately deleted. Task: 45b3f124-2e9e-4c43-a934-f88119885098
- feat: `update-all.sh` also updates the sun k3s VMs (`sun-k3s-master-0.hm.benjamin-borbe.de`, `sun-k3s-worker-0.hm.benjamin-borbe.de`), alongside the sun host it already listed. Task: 45b3f124-2e9e-4c43-a934-f88119885098

## v0.28.0

- feat: `cc_hold_hand_resume` in `cc-env.sh` marks a hand-resumed session (`--resume <uuid>` / `--resume=<uuid>`) held in claude-wrapper's `session-holds` store before exec, so the wrapper refuses to spawn a competing headless child on it after the tab exits (release with `claude-wrapper session-holds release <uuid>`); every `cc-*` launcher calls it before `claude`, with `test-cc-hold.sh` wired into `make check`

## v0.27.0

- feat: `cc-env.sh` gains a `CC_TMUX` gate (default on) that re-execs a `cc-*` launcher inside `tmux new-session -A -s "cc-$$"`, so Claude sessions survive the terminal GUI's death and can be detached and reattached across Ghostty and WezTerm; add `cc-reattach` to reopen one WezTerm tab per surviving tmux session

## v0.26.1

- fix: `cc-private-external` sends the router selector as `x-api-key: external` via `ANTHROPIC_CUSTOM_HEADERS` instead of `ANTHROPIC_API_KEY`, dropping Claude Code's "Both claude.ai and ANTHROPIC_API_KEY set" warning; also scrubs inherited model/auth env, adds `CC_*` overrides and the session-exit-record trap, and fixes the stale header comment

## v0.26.0

- feat: add `cc-private-sa` and `cc-seibert-sa` launchers — deepseek sessions (private-personal / seibert-personal) that send the router caller key from TeamVault `lO4Vdq` as `x-api-key` via `ANTHROPIC_CUSTOM_HEADERS`, pinning them to the router's `seibert-vllm-sa` provider (pool of four llm-proxy service-account keys, 8 slots each)

## v0.25.0

- feat: add `cc-private-apikey` launcher — runs a private-personal session on the Anthropic API key via the router's key-pinned `anthropic-apikey` provider (caller key from TeamVault `nOep6w` sent as `x-api-key` via `ANTHROPIC_CUSTOM_HEADERS`; inherited `ANTHROPIC_DEFAULT_*_MODEL` overrides cleared)

## v0.24.0

- chore: rename `com.bborbe.orbstack-nice.plist` to `com.github.bborbe.orbstack-nice.plist` and its launchd label to `com.github.bborbe.orbstack-nice`

## v0.23.0

- feat: `cc-private`, `cc-private-deepseek`, `cc-private-claude`, `cc-seibert`, `cc-seibert-claude` and `cc-seibert-deepseek` take one consistent set of per-session overrides — `CC_MODEL` (main model), `CC_EFFORT`, `CC_PERMISSION_MODE` — each falling back to the launcher's own default, so a caller (claude-wrapper, `/supervisor:open`, a shell) can pick model and effort without editing a script. ⚠️ Breaking for these six: `EFFORT_LEVEL` / `PERMISSION_MODE` are no longer read, only unset (so a value inherited from an older launcher cannot reach a child) — the only external setter found, `~/.claude/scripts/cc-private-claude-high`, is retired below; claude-supervisor and the claude-wrapper binary set neither. `CLAUDE_*` was rejected because Claude Code itself reads `CLAUDE_EFFORT` and `CLAUDE_CODE_EFFORT_LEVEL`. The values are read once and unset, so they never leak into sessions the launched one starts (the leak `cc-private-deepseek` already guards against for `ANTHROPIC_MODEL`). The launchers now `exec claude`, so the launched process *is* claude — a caller tracking its pid (claude-wrapper's headless spawn) holds the session, not a bash parent. Defaults are unchanged; verified with a stub `claude` across all six: default / `CC_*` / legacy cases each print the expected model, effort and permission mode, and 0 override variables reach the child.
- chore: retire the two launchers that lived outside this repo in `~/.claude/scripts/` instead of moving them, so every `cc-*` launcher has one home. `cc-private-claude-high` (Opus with `EFFORT_LEVEL=high`) had no caller — no task `launcher:` field or vault config named it — and `CC_EFFORT=high cc-private-claude` now does the same. `cc-seibert-personal` only pinned `OBSIDIAN_VAULT` to seibert-personal, which `cc-seibert-deepseek` already defaults to, so seibert-personal's `worker_launcher` now names `cc-seibert-deepseek` directly.

## v0.22.2

- fix: every `cc-private*` launcher pins `SUPERVISOR_WRAPPER_URL=http://127.0.0.1:18090` explicitly, so a value inherited from an enclosing shell cannot leak into a private session. Measured 2026-12-07/14: the only setters of that variable on this machine are `cc-seibert`, `cc-seibert-claude` and `cc-seibert-deepseek`, each defaulting to `18091`; `cc-private*` set nothing, so a private-personal manager opened from a seibert-sourced shell carried `18091` — a port nothing listens on — and its wrapper answer-reach was never written. `claude-wrapper manager-liveness --arm` then recorded no reach and every headless spawn that manager attempted was refused, with no error in the manager's own round. The private family's daemon is `18090` (`de.bborbe.claude-wrapper`); the pin is unconditional, never `${…:-…}`, so ambient state cannot win. `cc-private-tunnel` needs no line of its own — it delegates to `cc-private`. The `cc-seibert*` default itself (18091 against a comment saying 18090) is a separate seibert-domain defect, left untouched here.

## v0.22.1

- fix: `cc-env.sh` puts `/opt/homebrew/bin` and `/opt/homebrew/sbin` first on the PATH, then dedupes keeping the first occurrence. The prepend loop runs in list order, so its last entry (`~/.local/bin`) ended up **first** — and on 2026-12-13 a stale hand-built `~/.local/bin/claude-wrapper` shadowed the Homebrew cask that way. It exec'd `scripts/answer-reach.py`, which commit `491d0b2ce` had deleted that morning, and failed silently: a manager's wrapper answer-reach went stale and every headless spawn was refused with `reason: answer-path`. The stale binary was the symptom; the PATH order was the cause. Verified with `env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source cc-env.sh; echo $PATH'` → Homebrew at #1 and #2, `~/.local/bin` at #3, no duplicates.

## v0.22.0

- feat: add `sign-and-install.sh` — build a bborbe Go main package into a staging dir, sign it with the stable local code-signing identity (`DEV_SIGN_ID`), verify the certificate-keyed designated requirement, and only then move it over the live copy in `$HOME/.local/bin`. A plain `go build` is ad-hoc signed, so its TCC identity is a per-build `cdhash` and every rebuild drops the binary's Documents / Full Disk Access grant; a fixed identity and identifier make one grant hold across rebuilds. The guard exits non-zero, leaving the previous binary in place, when the identity is unset or absent from the login keychain.

## v0.21.0

- feat: `cc-seibert`, `cc-seibert-claude` and `cc-seibert-deepseek` start in the private `seibert-personal` vault instead of the team-shared `seibert-brogrammers`, so the project `.claude` is no longer team-shared; `OBSIDIAN_BROGRAMMERS` is renamed `OBSIDIAN_VAULT`. Brogrammers stays readable via `--add-dir`.

## v0.20.1

- chore: drop `nuke-boss`, `nuke-workspace`, `nuke-k3s-agent-0`, `nuke-k3s-dev-0` and `nuke-k3s-prod-0` from `virsh-start-all.sh` (EXCLUDE now empty), `update-all.sh` and `remote-k3s-shutdown-nuke.sh` — all five VMs were undefined and their LVs removed on nuke 2026-11-15 (~1.5 TB returned to vg0). Also drops the dead `nuke-k3s-prod` / `nuke-k3s-dev` EXCLUDE entries (destroyed 2026-07-20).

## v0.20.0

- feat: add a `check-task-link` gate that fails a PR whose body carries no `Task: <task_identifier>` line

## v0.19.0

- feat: `nuke-power-off.sh` shuts the nuke host down on a power outage, run by hand on the host: guests get an ACPI shutdown so their own systemd stops K3s and Kafka, the host waits for them (bounded, `--timeout`), syncs, then powers off. Needs no network — `virsh shutdown` rides the QEMU unix socket and no guest has a network mount, so a dead LAN or DNS changes nothing. Logs to `/var/log/nuke-power-off.log` for the post-mortem.
- feat: `nuke-k3s-quiesce.sh` is the on-host twin of `remote-k3s-shutdown-nuke.sh` — same per-host stop sequence, but run from nuke with LAN+DNS up. Derives the node list from `virsh list --state-running` instead of a hardcoded list that went stale (2026-08-23: decommissioned nodes aborted the run under `errexit` before the kafka and master blocks), keeps the workers → kafka → masters order, attempts every host and reports `[SUCCESS]`/`[FAILED]` plus a summary instead of aborting on the first failure, and separates a DNS failure from an SSH-key failure in preflight.

## v0.18.1

- fix: `cc-private-tunnel` starts its push router and picks a free port instead of leaving the tunnel inert, resolves the router from the installed plugin rather than a fixed path, and hands it the base URL instead of the full pull path.

## v0.18.0


- feat: `cc-env.sh` now exports `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1`, so every `cc-*` launcher keeps Claude's TUI in the normal screen buffer and the session's output stays in the tab's scrollback after exit. Set unconditionally, like the other shared launcher flags.

## v0.17.0

- fix: `wezterm-claude-snapshot` refuses (exit 3) when `wezterm cli list` fails instead of silently snapshotting every session as detached — which made the restore pile all tabs into one new window — and lists with `--no-auto-start` so a vanished GUI socket cannot spawn a stray mux server; `--allow-detached` keeps the old behaviour. Restore now opens each window in its original workspace.
- fix: `wezterm-claude-snapshot` records the `cc-*` launcher each session was actually started with (read from its parent process) instead of deriving it from the vault, so a `cc-private-deepseek` session is no longer resumed under `cc-private`; the vault map stays as fallback.
- fix: the generated `wezterm-restore.sh` is idempotent — a session already live in `~/.claude/sessions` is skipped, so re-running it (or running it from a snapshotted session) never puts two writers on one conversation — and it finds the live GUI socket itself and never auto-starts a mux server, so it works from iTerm/ssh too.

## v0.16.3

- chore: restate the do-not-merge contract in the gate workflow

## v0.16.2

- fix: `cc-private-claude` records how its pane ends, with the same trap `cc-private` gained in v0.16.0. The Fleet Manager is hand-launched as `cc-private-claude --resume "Fleet Manager"`, and that path wrote no `session-exit/pane-<pane>.log` at all (measured 2026-11-03, pane 467), so its death left no record. The launcher now writes a `spawn` line, starts claude-supervisor's detached observer, and traps `EXIT`. ⚠️ Installed only when `SESSION_EXIT_RECORD` is unset, so a spawner-wrapped pane is never double-wrapped; the writer path is never exported, so a nested launcher still installs its own trap; fail-open when the writer is missing. A `--resume <uuid>` launch records that id; a `--resume <name>` launch records `session=-`. Verified with the real launcher and `claude` stubbed: an exit 3 recorded `kind=exited rc=3`, a SIGTERM to `claude` recorded `kind=signalled kill rc=143 signal=SIGTERM`, the spawn and observer heartbeat lines carried the same `pid=`, a spawner-wrapped launch wrote no record, and `SESSION_EXIT_RECORD` did not reach `claude`'s environment.

## v0.16.1

- fix: the `cc-*` launchers no longer exit when the shell's hard open-file limit is below 8000. `ulimit -n 8000` under `set -e` aborted the launcher in any WezTerm pane whose mux server was started with a 4096 hard limit (`ulimit: open files: cannot modify limit: Operation not permitted`, measured 2026-11-04). The line now falls back to the hard limit: `ulimit -n 8000 2>/dev/null || ulimit -n "$(ulimit -Hn)"`. Verified in a shell with soft and hard both 4096: the line leaves `soft=4096 hard=4096` and exits 0.

## v0.16.0

- feat: `cc-private` records how its pane ends. A hand-launched session — the Fleet Manager is started as `cc-private --resume "Fleet Manager"` — had no exit trap, so its death left `kind=unknown-end rc=unavailable` and nothing to explain it (measured 2026-10-30, pane 282). The launcher now writes a `spawn` line, starts claude-supervisor's detached observer, and traps `EXIT`, so a kill reads `kind=signalled kill rc=137 signal=SIGKILL`. ⚠️ **Installed only when `SESSION_EXIT_RECORD` is unset:** claude-supervisor's spawn and restart paths already wrap their launch and export it, and a second trap would write two spawn lines and two end lines for one session. The writer path is a plain shell variable, never exported, so a `cc-private` run from inside a session still installs its own trap. A `--resume <uuid>` launch records that id as the session; a `--resume <name>` launch records none rather than a name. Fail-open — a missing writer never stops the launcher. Verified with the real launcher and `claude` stubbed: a `kill -9` recorded `rc=137` with the resumed uuid, an exit 3 recorded `kind=exited rc=3`, a spawner-wrapped launch wrote no record, and `SESSION_EXIT_RECORD` no longer reaches `claude`'s environment.

## v0.15.2

- fix: every `cc-*` launcher now DEFAULTS `PERMISSION_MODE` (`"${PERMISSION_MODE:-auto}"`) instead of assigning it unconditionally. The assignment silently overwrote any value a caller exported, so a supervisor `shipping: true` spawn could not move a tab worker to `acceptEdits` — the worker still parked on the operator's mode-switch gate. Absent or empty still resolves to `auto`, so an ordinary launch is unchanged.

## v0.15.1

- fix: `git-status.sh` reports untracked files as `DIRTY` — it used `git diff HEAD`, which only sees tracked changes.

## v0.15.0

- feat: add the sun-k3s helper set — `kubectlsun`, `k8s-delete-error-sun`, `k8s-delete-error-force-sun`, `k8s-delete-not-running-sun`, `k8s-delete-not-running-force-sun` — mirroring the nuke-dev siblings so the new cluster carries the same five commands as every other one.

## v0.14.1

- fix: every `cc-*` launcher sources the new `cc-env.sh`, which pins PATH (`~/.local/bin`, Homebrew, `/usr/local`, Go bin, bun, the scripts dir). A launcher started from a WezTerm tab via `bash -lc` got launchd's minimal PATH and died with `claude: command not found`; hooks and MCP servers also lost `vault-cli`, `gh` and `jq`.

## v0.14.0

- feat: every `cc-*` launcher now reads `EFFORT_LEVEL` from the environment (`${EFFORT_LEVEL:-<default>}`), so a caller can start one session at a different effort without editing the script. Defaults unchanged: low for cc-private, cc-private-claude and cc-seibert-claude; medium for cc-assistant-data and cc-assistant-personal; high for the rest.

## v0.13.1

- chore: reduce `go-mod-excludes.sh` to a thin wrapper over `updater fix` — it no longer carries its own list of 39 `-dropexclude` and 2 `-dropreplace` directives, and no longer injects 5 `replace` directives. Four of those five (anthropic-sdk-go, go-header, go-diskfs, ginkgolinter/types) are in updater's own removal lists, so updater stripped them on its next run and the two writers fought on every pass; the fifth (opencontainers/runtime-spec) is in neither list. updater's `gomod_excludes.py` is now the single source of truth. `--no-git` preserves the original no-commit contract, so the caller still commits. Also dropped: the four-module `go get -u` (go-git/v5, buildkit, modelcontextprotocol/go-sdk, grpc) the script used to force — `/go-update-deps` step 4 (`go-mod-update.sh`) still covers dependency updates, but a caller invoking this script standalone no longer gets them.

## v0.13.0

- feat: add `git-protect-branches` — refuse direct commits on named branches in a repo by setting `hook.protectBranches` in local config, which the global `pre-commit` hook in bborbe/dotfiles reads. Merges still land, so a deploy worktree's `git merge origin/master` keeps working.
- feat: add `git-pin-worktree` — keep a linked worktree on its branch by setting `hook.pinBranch` in that worktree's own config, which the global `reference-transaction` hook in bborbe/dotfiles reads. Refuses in a main checkout, where a pin would block `git worktree add`.
- chore: remove `git-hook-setup.pl` — it wrote `.git/hooks/pre-commit`, which git never runs while the global `core.hooksPath` is set, and it exited immediately when given no branch. Superseded by `git-protect-branches`.

## v0.12.0

- cc-private-external: route through the nuke-dev cluster router (`https://claude-code-router.dev.nuke.benjamin-borbe.de`, LAN only) instead of the local router; map Fable/Opus to `deepseek-v41-flash-max[1m]`, Sonnet to `deepseek-v41-flash-high[1m]`, Haiku to `deepseek-v41-flash[1m]` (the old Fable target `deepseek-v41-flash-ultra` does not exist on api.gpt.seibert.ai).

## v0.11.0

- feat: add `orbstack-nice` — a LaunchAgent keeping the OrbStack VM helper at nice 10. OrbStack exposes no scheduling-priority setting (`orb config show` lists only sizing/network/k8s/app keys), so the helper runs at nice 0 and competes with foreground work; a manual `renice 10` fixes it but is lost on every OrbStack restart and every reboot. The agent re-applies it at load and every 60s, which covers both cases since the helper gets a fresh pid each restart. The script waits at most 60s for the helper before exiting 0, so a 60s interval cannot stack hung instances while OrbStack is down, and it reads the nice value back and logs `reniced <pid> -> <nice>` — so the log proves the renice happened rather than merely that the agent fired.

## v0.10.1

- fix: pin `CLAUDE_CONFIG_DIR="$HOME/.claude"` in all 16 `cc-*` launchers. An inherited `CLAUDE_CONFIG_DIR` (e.g. `~/.claude-verify`, the openbrain scenario test dir) was passed straight through to `claude`, which then read user config from it — silently dropping the user-level `~/.claude/commands`, so `/ask`, `/speak`, `/ship` and 27 others vanished from the session while `~/.claude/settings.json`'s hooks and plugins still loaded. Measured 2026-10-09: `cc-private` handed `CLAUDE_CONFIG_DIR=/Users/bborbe/.claude-verify` to `claude`, and that store had already accumulated 246 session-env entries across vault, coding-bench and supervisor sessions since 2026-09-19. Pinned rather than unset so the launcher stays authoritative over ambient state; same leak shape as the `CLAUDE_CODE_SESSION_ID` fix in v0.8.1.

## v0.10.0

- feat: add `openclaw` — launches a native OpenClaw (`npx openclaw@2026.9.7` on nvm Node 24.21.0) with the Seibert vLLM and Discord bot tokens resolved from TeamVault at runtime, never stored in its config.
- feat: add `openclaw-s2s` — runs OpenClaw's dedicated speech-to-speech server on 127.0.0.1:8768 (parakeet STT, DeepSeek via vLLM, qwen3 TTS) as the local OpenAI-Realtime endpoint for Discord `bidi` voice; the vLLM key reaches it through `OPENAI_API_KEY`, never argv.

## v0.9.0

- fix: `wezterm-claude-snapshot` recognises the renamed MCP configs (`mcp-private-*` / `mcp-seibert-*`) as well as the pre-rename `mcp-obsidian-*` names, and maps the data vault to `cc-seibert-deepseek` instead of the deleted `cc-data` — new sessions no longer fall back to a bare `claude` on restore.
- fix: point the launchers' `--mcp-config` at the renamed MCP config files in `~/.claude` (`mcp-obsidian-*` → `mcp-private-*` / `mcp-seibert-*`, `mcp-discord-assistant-*` / `mcp-data-assistant` → `mcp-assistant-*`) — a missing config file aborted every session start.
- feat: rename the 11 vault launchers to the access-group prefix scheme — `cc-personal*` → `cc-private*`, `cc-boss` → `cc-private-boss`, `cc-brogrammers*` → `cc-seibert*` — so a launcher's name says which audience's vaults it reaches. The five `cc-assistant-*` launchers keep their names. `wezterm-claude-snapshot`'s vault→launcher map and the cross-reference comments in `cc-assistant-{boss,personal,sc}` name the new launchers. `cc-private-external` also carries the previously uncommitted `cc-personal-external` launcher.
- feat: point every launcher's default vault path at the renamed vault directories (`~/Documents/Obsidian/Personal` → `private-personal`, `Boss` → `private-boss`, `Brogrammers` → `seibert-brogrammers`, `OctopusAgent` → `seibert-agent`, `Data` → `seibert-data`, `StarCitizen` → `private-starcitizen`) — 28 defaults across 15 launchers. The old directory names remain as symlinks, so an `OBSIDIAN_*` override set to an old path keeps working.

## v0.8.3

- fix: correct the deepseek launchers' compaction-trigger comment from 887k to 867k in `cc-personal-deepseek` and `cc-brogrammers-deepseek`. The trigger is `window - min(maxOutputTokens, 20000) - 13000`, so the 900000 window fires at 867k, not 887k. Threshold compaction was verified to apply to unrecognised `deepseek-*` models on 2026-09-20 (a controlled run fired `trigger: auto` at `preTokens` 99669 on a 1M-window session), so the `cc-brogrammers-deepseek` comment's "unverified as of 2026-09-17" caveat is dropped and its summary headroom corrected from ~113k to ~133k.

## v0.8.2

- fix: cap the deepseek compaction output at 64000 in `cc-brogrammers-deepseek`, aligning it with `cc-personal-deepseek`. Claude Code gives unrecognised model ids (all `deepseek-*`) a 32000 fallback output cap, so the compaction summary came back truncated (`stop_reason: max_tokens`); after 3 consecutive failures the auto-compact circuit breaker tripped and the session grew to 100% context until it was stuck on "Prompt is too long". 64000 is accepted unclamped (the unknown-model upper limit is 128000) and leaves ~113k of the 1M window for the summary at the 900000-token auto-compact window's 887k trigger.

## v0.8.1

- fix: unset the inherited `CLAUDE_CODE_SESSION_ID` in all 16 `cc-*` launchers. A pane spawned from a session inherited the CALLING session's `CLAUDE_CODE_SESSION_ID`, so the child resolved its own identity from the PARENT and wrote the parent's name as its trailing `agent-name` — it held its own name for the whole run, then ended it under the spawning session's name, while its own uuid stayed correct. Measured 3x on 2026-09-14 (`ae186815`, `f4c8fd2d`, `a4de4005`) and reproducible on demand via `/open` → `vault-cli task work-on --mode headless` → `wezterm cli spawn`. The launchers already defended against the sibling variable `CLAUDE_CODE_CHILD_SESSION`; this closes the same gap for the identity variable. No-op on a plain launch, where the variable is unset anyway.

## v0.8.0

- feat: `cc-discord-assistant-bro` now runs on deepseek (deepseek-v4-flash-max[1m] opus/fable tier, deepseek-v4-flash[1m] sonnet/haiku) via claude-code-router, effort high — matching `cc-personal-deepseek`.

## v0.7.0

- feat: point `cc-discord-assistant-bro` at a dedicated `BrogrammersAssistant` runtime vault (cwd) instead of the `Brogrammers` knowledge vault; the three team vaults (Brogrammers, OctopusAgent, OpenBrain) are now reached via `--add-dir`. Mirrors the personal assistant's move off the user vault — no narration rule, no tts MCP server — so a Discord-answered session cannot double-speak on the laptop.

## v0.6.5

- fix: pin `TEAMVAULT_CONFIG` to the personal instance in `cc-personal`. The launcher inherited whatever
  the calling shell exported, so a terminal left pointing at `seibert.json` (work) made every personal /
  nuke / quant secret lookup 404. `teamvault-cli config parse` then renders an EMPTY manifest and
  `kubectl apply` reports "no objects passed to apply" while the Makefile still exits 0 — images push,
  nothing deploys, the run looks clean. Hit 2026-09-06 during the weekly nuke rebuild: 8 quant components
  silently failed to apply on dev AND prod. Same class as the ~296 silent apply failures of 2026-08-23.

## v0.6.4

### Changed
- `git-status.sh` — fix false `DIRTY` reports: the stat-cache check `git diff-index --quiet HEAD` flagged mtime-only changes (content unchanged) as dirty, e.g. after a checkout or `go mod tidy` sweep; switched to `git diff --quiet HEAD`, which re-verifies file content.

## v0.6.3

### Changed
- `remote-k3s-shutdown-nuke.sh` — drop the decommissioned `nuke-k3s-agent-0`, `nuke-k3s-dev-0` and `nuke-k3s-prod-0` from the first pssh block (13 → 10 hosts), completing the sweep started in v0.6.2 for `update-all.sh`. All three are powered off; with `set -o errexit` their pssh failure aborted the script after the workers were stopped but **before** the kafka and master blocks — leaving Kafka and etcd live and mid-write during the Sunday backup window, the exact torn state the script exists to prevent. Commented out rather than deleted, matching the `nuke-boss` / `nuke-workspace` convention.

## v0.6.2

### Changed
- `update-all.sh` — drop the decommissioned `nuke-k3s-agent-0`, `nuke-k3s-dev-0` and `nuke-k3s-prod-0` from the pssh host list (22 → 19 hosts). All three are cordoned (`NotReady,SchedulingDisabled`) and powered off; their workloads moved to the nuke-dev / nuke-prod clusters. Commented out rather than deleted, matching the existing `nuke-boss` / `nuke-workspace` convention.

## v0.6.1

### Changed
- `virsh-start-all` — exclude `nuke-k3s-prod-0`; the VM was drained and shut down 2026-08-21 to reclaim ~32 GiB, but stays defined because its disk holds 391 retained local-path PVs.

## v0.6.0

### Added
- `deepseek-harness` — launch the DeepSeek Harness browser UI (`npx @deepseek-ai/dsh web`) in the foreground; configurable host/port/browser-open plus a single-instance guard.

## v0.5.0

### Added
- `k8s-delete-{error,not-running}[-force]-nuke-{dev,prod}` — delete scripts for the nuke K3s clusters.
- `k8s-delete-{error,not-running}[-force]-smallprod` — delete scripts for the GKE small-prod cluster.

### Changed
- `k8s-delete-{error,not-running}[-force]-{dev,staging,prod}` — rename to `octopus-{dev,staging,prod}` so the GKE cluster family is explicit in the name.
- `kubectlnukedev`/`kubectlnukeprod` — fix kubeconfig paths (nukedev pointed at `nuke-prod`, nukeprod at `octopus-prod`).

## v0.4.0

### Changed
- `pi.sh` — migrate to the teamvault-cli v5 invocation (`teamvault-cli password <key>`). The old `teamvault-password` binary was consolidated into the single cobra command in v5.0.0 and renamed to `teamvault-cli` in v5.2.x, and the hardcoded `--teamvault-config ~/.teamvault.json` pointed at a file that no longer exists since the config moved to XDG `~/.config/teamvault-cli/config.json`.

## v0.3.1

### Changed
- `wezterm-claude-snapshot` — refuse to overwrite a snapshot holding more sessions than the current run sees (archive it, exit 2, leave the restore script intact). Re-running post-reboot out of habit otherwise replaces the restore script with a one-session no-op and loses the UUIDs. `--force` overrides.

## v0.3.0

### Added
- `wezterm-claude-snapshot` — capture every running Claude Code session with its WezTerm window/tab before a reboot, and generate `~/.claude/wezterm-restore.sh` to re-open the tabs and `--resume` each session by UUID afterwards. Joins `wezterm cli list`, `ps`, and `~/.claude/sessions/<pid>.json`.

## v0.2.1

### Changed
- `update-all.sh` — drop `sudo` from `gcloud components update`. The SDK moved to a user-owned install in `$HOME`; running it under `sudo` wrote root-owned files into `~/.config/gcloud` and broke later user-level runs. Also moved the call above its own `echo` (it was printing "run brew update").

## v0.2.0

### Added
- `quant-route` — location-aware routing to home subnets over the Hetzner VPN (up/down/auto/status); direct on VLAN 20, VPN-routed off-VLAN. Covers quant/nuke, CO2 controllers (.177), rasp (.50), fire/sun/hell.
- `de.benjamin-borbe.quant-route.plist` — LaunchDaemon running `quant-route auto` at load, on network change, and every 3 min.

## v0.1.0

### Added
- CI workflow with shellcheck validation
- Claude Code workflow for @claude mentions in PRs/issues
- Makefile with test/check/precommit targets for shellcheck
- CHANGELOG.md for tracking changes

### Fixed
- pi.sh shebang to absolute path with strict mode (shellcheck SC2239)
