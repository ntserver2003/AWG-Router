#!/usr/bin/env bash
# Fork only (FORK.md): releases the fork's current release vX again from main, so fork commits made
# after vX was published reach panels without waiting for upstream's next version.
#
# Deletes the published vX and its tag, runs release.yml on main (tests, images, a new draft vX),
# checks that the draft's archive carries IMAGES, publishes it as Latest and prints how to update.
# Panels already on vX see no new version (the number is the same): they are updated by hand.
#
# Run: bash tools/fork-rerelease.sh   (needs gh, logged in with write access to the fork)
set -euo pipefail

REPO=ntserver2003/AWG-Router
export GH_REPO=$REPO   # gh in a fork defaults to the parent: this must never touch upstream

die() { echo "error: $*" >&2; exit 1; }

tag=$(gh release view --json tagName --jq .tagName) || die "$REPO has no published release"
ver=$(gh api "repos/$REPO/contents/app/version.py?ref=main" -H "Accept: application/vnd.github.raw" \
  | sed -n 's/^VERSION = "\(.*\)"\r\?$/\1/p')
[ "v$ver" = "$tag" ] || die "main has VERSION $ver, the latest release is $tag: a new version is released by release.yml itself"
commits=$(gh api "repos/$REPO/compare/$tag...main" --jq '.commits[] | "  \(.sha[0:7]) \(.commit.message | split("\n")[0])"')
[ -n "$commits" ] || die "main has no commits after $tag: nothing to release again"

echo "$tag will be built again from main. Commits after $tag:"
echo "$commits"
read -r -p "Delete the published $tag and its tag, and release it again? [y/N] " answer
[[ "$answer" =~ ^[yY]$ ]] || { echo "Nothing changed."; exit 1; }

deleted=0
on_exit() {
  [ "$deleted" = 1 ] || return 0
  echo "!! $tag is deleted and not published again; Latest is the release before it. Once the cause is fixed:" >&2
  echo "   gh workflow run release.yml -R $REPO --ref main" >&2
  echo "   then, after it succeeds: gh release edit $tag -R $REPO --draft=false --latest" >&2
}
trap on_exit EXIT

# the newest Release run before ours: ours is the first one with a larger id (no clock comparison)
last=$(gh run list -w release.yml --limit 1 --json databaseId --jq '.[0].databaseId // 0')
gh release delete "$tag" --cleanup-tag --yes
deleted=1
gh workflow run release.yml --ref main

run=
for _ in $(seq 30); do
  run=$(gh run list -w release.yml -b main -e workflow_dispatch --limit 5 --json databaseId \
    --jq "[.[] | select(.databaseId > $last)][-1].databaseId // empty")
  [ -n "$run" ] && break
  sleep 2
done
[ -n "$run" ] || die "the Release run did not show up: see github.com/$REPO/actions"
echo "Release run: https://github.com/$REPO/actions/runs/$run (about 15 min)"
gh run watch "$run" --exit-status --interval 30 >/dev/null || die "the Release run failed: https://github.com/$REPO/actions/runs/$run"

images=$(gh release download "$tag" -p awg-router.tar.gz -O - | tar -xzOf - awg-router/IMAGES) \
  || die "the draft $tag has no IMAGES in its archive: panels would build the images themselves, so it is not published"
gh release edit "$tag" --draft=false --latest >/dev/null   # Sync upstream may have published it already: harmless
deleted=0
sha=$(gh release view "$tag" --json targetCommitish --jq '.targetCommitish[0:7]')

cat <<EOF

$tag is published again from main ($sha).

Panels already on $ver don't offer this update (the version is the same). On each panel that installs
from this fork, as root:

  awg-router update                                  # or: bash /opt/awg-router/install.sh --update

Then check that it downloaded this build: cat /opt/awg-router/IMAGES must print

$images
EOF
