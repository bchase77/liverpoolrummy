#!/bin/bash
# Commit changes to files git already tracks, push the current branch, then upload to BGA Studio.
# Stops at the first problem. New files are not added for you: run git add on them first.
#
#   ./commit-and-deploy.sh "message"
set -euo pipefail
cd "$(dirname "$0")"
[ -n "${1:-}" ] || { echo "❌ Message required" >&2; exit 1; }

./deploy.sh --check >/dev/null
git add -u
if git diff --cached --quiet; then
    echo "Nothing new to commit"
else
    git commit -q -m "$1"
fi
git push -q origin HEAD
./deploy.sh
