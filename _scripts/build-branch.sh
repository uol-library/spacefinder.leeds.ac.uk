#!/bin/bash
#
# Builds the site from a commit on main or develop and stores the result as
# the only commit on its build branch, which the web servers pull:
#
#   main    -> build      (_config.yml)
#   develop -> build-dev  (_config.yml,_config_dev.yml)
#
# The pre-push hook (_scripts/hooks/pre-push) runs this whenever main or
# develop is pushed. Run it by hand to rebuild without pushing the source,
# e.g. after pushing a change to the theme:
#
#   _scripts/build-branch.sh develop                 build develop's latest commit
#   _scripts/build-branch.sh --push develop          ...and push build-dev to origin
#   _scripts/build-branch.sh --push --force develop  rebuild even if build-dev is up to date
#   _scripts/build-branch.sh main 1a2b3c4            build a particular commit
#
# Options:
#   --push[=<remote>]  push the build branch afterwards (default remote: origin)
#   --force            build even if the build branch was already built from this
#                      commit (needed after a theme change, which this repository
#                      can't see)
#
# The site is built from the committed files only: the commit is exported to
# a temporary directory, so uncommitted changes in the working copy are never
# included. The working copy and the current branch aren't touched.
#
# Each build branch commit has no parent, so the branch only ever holds the
# newest build (the servers reset to it; see DEPLOYMENT.md). If a build is
# identical to the one already on the branch, no new commit is made, so the
# servers have nothing to deploy.
#
# Needs Ruby and Bundler with this repository's gems installed (bundle
# install), and access to github.com, from which jekyll-remote-theme
# downloads the theme.

set -euo pipefail

push=""
force=""
args=()
for arg in "$@"; do
    case "$arg" in
        --push)    push=origin ;;
        --push=*)  push=${arg#--push=} ;;
        --force)   force=1 ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        -*)        echo "Unknown option $arg" >&2; exit 2 ;;
        *)         args+=("$arg") ;;
    esac
done
branch=${args[0]:-}
rev=${args[1]:-$branch}

case "$branch" in
    main)    target=build;     configs=(_config.yml) ;;
    develop) target=build-dev; configs=(_config.yml _config_dev.yml) ;;
    *)       echo "Usage: $0 [--push[=<remote>]] [--force] main|develop [<commit>]" >&2; exit 2 ;;
esac

top=$(git rev-parse --show-toplevel)
cd "$top"

if ! sha=$(git rev-parse --verify --quiet "$rev^{commit}"); then
    echo "build-branch: $rev isn't a commit" >&2
    exit 1
fi
short=$(git rev-parse --short "$sha")
old=$(git rev-parse --verify --quiet "refs/heads/$target" || true)

if [ "$(git symbolic-ref --quiet --short HEAD || true)" = "$target" ]; then
    echo "build-branch: $target is checked out here; switch to another branch first" >&2
    exit 1
fi

push_target() {
    [ -n "$push" ] || return 0
    local remote_sha
    remote_sha=$(git ls-remote "$push" "refs/heads/$target" | cut -f1)
    if [ "$remote_sha" = "$(git rev-parse "refs/heads/$target")" ]; then
        echo "build-branch: $push already has this $target"
        return 0
    fi
    echo "build-branch: pushing $target to $push"
    # --no-verify: don't run the pre-push hook again for the build branch
    git push --quiet --no-verify --force "$push" "refs/heads/$target:refs/heads/$target"
}

# Already built from this commit?
if [ -n "$old" ] && [ -z "$force" ] && [ "$(git log -1 --format=%s "$old")" = "Build $sha" ]; then
    echo "build-branch: $target is already built from $branch $short"
    push_target
    exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/spacefinder-build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

echo "build-branch: building $branch $short with ${configs[*]}"
mkdir "$tmp/src"
git archive "$sha" | tar -x -C "$tmp/src"

config_paths=$(printf "$tmp/src/%s," "${configs[@]}")
# PAGES_REPO_NWO: the github-pages gem otherwise works out the repository from
# the origin remote, which fails once origin isn't on GitHub
if ! BUNDLE_GEMFILE="$top/Gemfile" PAGES_REPO_NWO=uol-library/spacefinder.leeds.ac.uk \
    bundle exec jekyll build --quiet \
        --source "$tmp/src" --destination "$tmp/site" --config "${config_paths%,}"; then
    echo "build-branch: the Jekyll build failed, so $target was not updated" >&2
    exit 1
fi

if [ ! -s "$tmp/site/index.html" ]; then
    echo "build-branch: the build has no index.html, so $target was not updated" >&2
    exit 1
fi
# The app's routes need the rewrite rules in .htaccess (main doesn't have one yet)
if [ -f "$tmp/src/.htaccess" ] && [ ! -f "$tmp/site/.htaccess" ]; then
    echo "build-branch: the build has no .htaccess, so $target was not updated" >&2
    exit 1
fi

# Commit the built site with a temporary index, leaving the working copy alone
export GIT_INDEX_FILE="$tmp/index"
git --work-tree="$tmp/site" add --all --force .
tree=$(git write-tree)
unset GIT_INDEX_FILE

if [ -n "$old" ] && [ -z "$force" ] && [ "$tree" = "$(git rev-parse "$old^{tree}")" ]; then
    echo "build-branch: the site hasn't changed since the last build, so $target was left as it is"
    push_target
    exit 0
fi

commit=$(git commit-tree "$tree" -m "Build $sha" \
    -m "Built from $branch ($short) with ${configs[*]} on $(date -Is).")
git update-ref -m "build-branch: $branch $short" "refs/heads/$target" "$commit" ${old:+"$old"}
echo "build-branch: $target is now $(git rev-parse --short "$commit") (Build $short)"

push_target
