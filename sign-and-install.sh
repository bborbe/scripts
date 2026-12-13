#!/usr/bin/env bash
# sign-and-install — build a bborbe Go main package into a staging dir, sign it
# with the stable local code-signing identity, verify the signature, and only
# then move it over the live copy in $HOME/.local/bin.
#
# Why: a plain `go build` / `go install` output is ad-hoc signed, so its TCC
# designated requirement is the per-build cdhash and every rebuild is a new app
# to macOS — each rebuild drops the binary's Documents / Full Disk Access grant.
# Signing with one fixed identity and identifier yields
# `identifier "<id>" and certificate leaf = H"…"`, which survives rebuilds.
#
# Usage: sign-and-install.sh <main-package> <binary-name> <fixed-identifier>
#   Run from the repo root, e.g.
#   sign-and-install.sh ./cmd/claude-wrapper claude-wrapper-dev de.bborbe.claude-wrapper.dev
#
# Env: DEV_SIGN_ID — 40-char fingerprint of the local code-signing identity.
#   security find-identity -v -p codesigning "$HOME/Library/Keychains/login.keychain-db"
#
# The previous binary stays in place unless the new one builds, signs and
# verifies; a failed run never leaves an unsigned binary for the next start.
# A later plain `go install` into $HOME/.local/bin replaces the signature.

set -euo pipefail

NAME=sign-and-install
err() { printf '%s: %s\n' "$NAME" "$*" >&2; }

if [ "$#" -ne 3 ]; then
  err "usage: $0 <main-package> <binary-name> <fixed-identifier>"
  exit 1
fi

main_pkg=$1
bin_name=$2
identifier=$3

# Guard: the identity must be named and present as a VALID identity in the login
# keychain. Without it the build would be signed ad-hoc (or not at all) and
# silently reproduce the very defect this helper exists to fix. `-v` lists only
# valid identities, so an untrusted certificate (CSSMERR_TP_NOT_TRUSTED) does not
# pass the check.
if [ -z "${DEV_SIGN_ID:-}" ]; then
  err "DEV_SIGN_ID is not set — set it to the local code-signing identity fingerprint"
  exit 1
fi
if ! security find-identity -v -p codesigning "$HOME/Library/Keychains/login.keychain-db" \
     | grep -qF "${DEV_SIGN_ID}"; then
  err "identity ${DEV_SIGN_ID} not found as a valid code-signing identity in the login keychain (create it or fix DEV_SIGN_ID); previous binary left in place"
  exit 1
fi

dest="$HOME/.local/bin"
mkdir -p "$dest"
stage=$(mktemp -d "$dest/.${NAME}.XXXXXX")
trap 'rm -rf "$stage"' EXIT

go build -o "$stage/$bin_name" "$main_pkg"
if [ ! -x "$stage/$bin_name" ]; then
  err "go build produced no $bin_name in $stage; previous binary left in place"
  exit 1
fi

codesign --force --sign "$DEV_SIGN_ID" --identifier "$identifier" "$stage/$bin_name"
codesign --verify --strict --verbose=2 "$stage/$bin_name"

# Assert the requirement is certificate-keyed, never a bare cdhash — a cdhash
# requirement is exactly the per-build identity this helper removes.
req=$(codesign -d -r- "$stage/$bin_name" 2>&1 || true)
case "$req" in
  *"identifier \"$identifier\""*"certificate leaf"*) ;;
  *)
    err "signed requirement is not certificate-keyed for $identifier: $req; previous binary left in place"
    exit 1
    ;;
esac

mv -f "$stage/$bin_name" "$dest/$bin_name"
printf '%s: installed %s -> %s\n' "$NAME" "$main_pkg" "$dest/$bin_name" >&2
codesign -d -r- "$dest/$bin_name" 2>&1 >&2 || true
