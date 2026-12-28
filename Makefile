test: check

check:
	shellcheck -S error *.sh cc-private-apikey cc-private-tunnel cc-reattach cc-sessions git-protect-branches git-pin-worktree
	bash test-branch-guards.sh
	bash test-cc-detach.sh
	bash test-cc-sessions.sh
	bash test-cc-hold.sh
	bash test-cc-env-tokens.sh
	bash test-cc-teamvault-cli.sh

precommit: check

.PHONY: test check precommit
