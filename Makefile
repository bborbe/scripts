test: check

check:
	shellcheck -S error *.sh cc-private-apikey cc-private-tunnel cc-reattach git-protect-branches git-pin-worktree
	bash test-branch-guards.sh
	bash test-cc-detach.sh
	bash test-cc-hold.sh

precommit: check

.PHONY: test check precommit
