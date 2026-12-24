#!/bin/bash
# Upload this game to BGA Studio, using an SSH key (no password).
#
#   ./deploy.sh --check      list the files that would be uploaded; does not connect
#   ./deploy.sh --compare    download BGA's copy and show the differences; changes nothing
#   ./deploy.sh              upload; files that exist only on BGA are left alone
#   ./deploy.sh --delete     upload, and DELETE everything on BGA that isn't in the list below
#
# Only files that are in FILES and tracked by git are uploaded.
# Needs BGA_USERNAME (your Studio login name) and the key below, with its .pub uploaded to BGA.
set -euo pipefail
cd "$(dirname "$0")"

GAME=liverpoolrummy
HOST=1.studio.boardgamearena.com
PORT=2022
KEY="$HOME/.ssh/id_ed25519_bga_studio"
FILES=(
    liverpoolrummy.js
    liverpoolrummy.css
    liverpoolrummy.game.php
    liverpoolrummy.view.php
    liverpoolrummy_liverpoolrummy.tpl
    dbmodel.sql
    gameinfos.inc.php
    gameoptions.json
    gamepreferences.json
    stats.json
    states.inc.php
    material.inc.php
    LICENCE_BGA
    modules
    img
)

# BGA puts these editor helper files in every project and does not allow deleting them.
BGA_OWN="--exclude-glob _ide_helper.php --exclude-glob bga-framework.d.ts"

fail() { echo "❌ $*" >&2; exit 1; }

MODE="${1:-upload}"
case "$MODE" in upload|--check|--compare|--delete) ;; *) fail "Unknown option: $MODE" ;; esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
STAGE="$TMP/stage/$GAME"
mkdir -p "$STAGE"

# Copy the listed files to a temporary folder, so nothing else can be uploaded.
git ls-files --error-unmatch -- "${FILES[@]}" >/dev/null || fail "A listed file is missing from git"
NEW=$(git ls-files --others --exclude-standard -- "${FILES[@]}")
[ -z "$NEW" ] || fail "New files not in git yet. Run git add on them, or remove them:
$NEW"
git ls-files -z -- "${FILES[@]}" > "$TMP/list"
while IFS= read -r -d '' f; do
    case "$f" in *.md|*/README) continue ;; esac
    [ ! -L "$f" ] || fail "Symbolic link not allowed: $f"
    mkdir -p "$STAGE/$(dirname "$f")"
    cp -p "$f" "$STAGE/$f"
done < "$TMP/list"
# Version shown in the game (Pacific time)
printf '<?php\n$gameVersion = "%s";\n' "$(TZ=America/Los_Angeles date '+%Y-%m-%d %H:%M %Z')" > "$STAGE/version.inc.php"

HIDDEN=$(find "$STAGE" -mindepth 1 -name '.*')
[ -z "$HIDDEN" ] || fail "Hidden files in the upload list:
$HIDDEN"
COUNT=$(find "$STAGE" -type f | wc -l | tr -d ' ')

if [ "$MODE" = --check ]; then
    (cd "$STAGE" && find . -type f | sed 's#^\./##' | sort)
    echo "✅ $COUNT files would be uploaded to $GAME"
    exit 0
fi

[[ "${BGA_USERNAME:-}" =~ ^[A-Za-z0-9_.-]+$ ]] || fail "Set BGA_USERNAME to your Studio login name"
[ -f "$KEY" ] || fail "SSH key not found: $KEY"

SSH="ssh -a -x -i $KEY -o IdentitiesOnly=yes -o IdentityAgent=none -o UseKeychain=yes -o BatchMode=yes -o PreferredAuthentications=publickey -o StrictHostKeyChecking=yes -o ConnectTimeout=20"
bga() {
    lftp -e "set cmd:fail-exit yes; set net:max-retries 1; set net:timeout 30; set sftp:connect-program \"$SSH\"; open -u $BGA_USERNAME, sftp://$HOST:$PORT; $1; bye"
}

if [ "$MODE" = --compare ]; then
    echo "On BGA in $GAME:"
    bga "cls -1aF $GAME/"
    bga "mirror --parallel=4 $BGA_OWN --exclude-glob .git/ --exclude-glob .claude/ --exclude-glob .env* --exclude-glob node_modules/ $GAME/ $TMP/remote" || fail "Download failed"
    echo "Differences (\"stage\" is this Mac, \"remote\" is BGA):"
    (cd "$TMP" && diff -rq "stage/$GAME" remote) && echo "None" || true
    exit 0
fi

DELETE=""
[ "$MODE" = --delete ] && DELETE="--delete"
echo "🚀 Uploading $COUNT files to $GAME as $BGA_USERNAME"
bga "mirror --reverse --parallel=4 --verbose=1 $BGA_OWN $DELETE $STAGE/ $GAME/" || fail "Upload failed"
echo "✅ Uploaded"
