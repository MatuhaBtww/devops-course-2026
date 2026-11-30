#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

case "$#:${1:-}" in
    0:) dry_run=() ;;
    1:--dry-run) dry_run=(--dry-run) ;;
    *) fail 'Usage: scripts/deploy.sh [--dry-run]' ;;
esac

root=$(git rev-parse --show-toplevel) || fail 'Run this script from inside the repository.'
[[ -f "$root/site/index.html" ]] || fail 'Missing site/index.html; deployment cancelled.'
changes=$(git -C "$root" status --porcelain --untracked-files=all) || fail 'Could not verify Git status.'
[[ -z "$changes" ]] || fail 'The working tree is not clean; commit your changes before deploying.'
commit=$(git -C "$root" rev-parse --short HEAD) || fail 'Could not resolve the current commit.'

if ! rsync -avz --delete --chmod=D755,F644 "${dry_run[@]}" \
        -e 'ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=5' \
        "$root/site/" 'devops:/var/www/devops-site/'; then
    fail 'rsync failed; check the SSH alias and key.'
fi
if ((${#dry_run[@]})); then exit 0; fi

if ! curl --fail --silent --show-error --max-time 10 --cacert "$HOME/devops.crt" \
        --output /dev/null 'https://devops.local/'; then
    fail 'Files synchronized, but the HTTPS availability check failed.'
fi
printf 'Deployed commit %s\n' "$commit"
