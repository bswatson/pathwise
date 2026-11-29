#!/bin/sh
# Keeps Core/DevBuild.lua on the current commit after every commit, checkout, merge and rebase.
cd "$(git rev-parse --show-toplevel)" || exit 1
for h in post-commit post-checkout post-merge post-rewrite; do
    printf '#!/bin/sh\nsh tools/write-build.sh\n' > ".git/hooks/$h"
    chmod +x ".git/hooks/$h"
done
git update-index --skip-worktree Core/DevBuild.lua
sh tools/write-build.sh
echo "hooks installed; Core/DevBuild.lua: $(grep DEV_BUILD Core/DevBuild.lua | tail -1)"
