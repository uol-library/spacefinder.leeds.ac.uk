#!/bin/bash
#
# Builds the site from a commit on main or develop and stores the result as
# the only commit on its build branch, and optionally packages it as a
# tarball to copy to the web server:
#
#   main    -> build      (_config.yml)
#   develop -> build-dev  (_config.yml,_config_dev.yml)
#
# The pre-push hook (_scripts/hooks/pre-push) runs this with --package
# whenever main or develop is pushed. Run it by hand to build or package
# without pushing the source, e.g. after pushing a change to the theme:
#
#   npm run package -- develop             build develop's latest commit and package it
#   npm run package -- --force develop     rebuild even if build-dev is up to date
#   _scripts/build-branch.sh develop       just build
#   _scripts/build-branch.sh main 1a2b3c4  build a particular commit
#
# Options:
#   --package          write the build to _builds/spacefinder-<build branch>-<date>-<commit>.tar.gz,
#                      with spacefinder-<build branch>-latest.tar.gz linking to the newest
#                      (the last five of each are kept). The files are at the top level
#                      of the tarball, ready to unpack into the DocumentRoot.
#   --push[=<remote>]  push the build branch afterwards (default remote: origin).
#                      This force-pushes, as each build replaces the branch.
#   --force            build even if the build branch was already built from this
#                      commit (needed after a theme change, which this repository
#                      can't see)
#
# The site is built from the committed files only: the commit is exported to
# a temporary directory, so uncommitted changes in the working copy are never
# included. The working copy and the current branch aren't touched.
#
# Each build branch commit has no parent, so the branch only ever holds the
# newest build. If a build is identical to the one already on the branch, no
# new commit is made (with --package, the existing build is packaged again).
#
# Needs Ruby and Bundler with this repository's gems installed (bundle
# install), and access to github.com, from which jekyll-remote-theme
# downloads the theme.

set -euo pipefail

push=""
force=""
package=""
args=()
for arg in "$@"; do
    case "$arg" in
        --push)    push=origin ;;
        --push=*)  push=${arg#--push=} ;;
        --force)   force=1 ;;
        --package) package=1 ;;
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
    *)       echo "Usage: $0 [--package] [--push[=<remote>]] [--force] main|develop [<commit>]" >&2; exit 2 ;;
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

package_target() {
    [ -n "$package" ] || return 0
    local dir="$top/_builds"
    local name
    name="spacefinder-$target-$(date +%Y%m%d-%H%M)-$short.tar.gz"
    mkdir -p "$dir"
    git archive --format=tar.gz -o "$dir/$name" "refs/heads/$target"
    ln -sfn "$name" "$dir/spacefinder-$target-latest.tar.gz"
    # keep the newest five
    ls -1t "$dir"/spacefinder-"$target"-2*.tar.gz | tail -n +6 | xargs -r rm --
    echo "build-branch: packaged as _builds/$name ($(du -h "$dir/$name" | cut -f1))"
}

# Pushes and packages the build branch as asked, and stops
finish() {
    push_target
    package_target
    exit 0
}

# Already built from this commit?
if [ -n "$old" ] && [ -z "$force" ] && [ "$(git log -1 --format=%s "$old")" = "Build $sha" ]; then
    echo "build-branch: $target is already built from $branch $short"
    finish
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
# Put the hashes of the inline scripts and styles into the Content Security
# Policy in .htaccess (with the commit's own copy of the script, if it has one)
if [ -f "$tmp/src/_scripts/csp-hashes.js" ] && [ -f "$tmp/site/.htaccess" ]; then
    if ! node "$tmp/src/_scripts/csp-hashes.js" "$tmp/site"; then
        echo "build-branch: the Content Security Policy hashes failed, so $target was not updated" >&2
        exit 1
    fi
fi
if [ -f "$tmp/site/.htaccess" ] && grep -q "'inline-\(script\|style\)-hashes'" "$tmp/site/.htaccess"; then
    echo "build-branch: .htaccess still has 'inline-script-hashes' or 'inline-style-hashes', so $target was not updated" >&2
    exit 1
fi

# Commit the built site with a temporary index, leaving the working copy alone
export GIT_INDEX_FILE="$tmp/index"
git --work-tree="$tmp/site" add --all --force .
tree=$(git write-tree)
unset GIT_INDEX_FILE

if [ -n "$old" ] && [ -z "$force" ] && [ "$tree" = "$(git rev-parse "$old^{tree}")" ]; then
    echo "build-branch: the site hasn't changed since the last build, so $target was left as it is"
    finish
fi

commit=$(git commit-tree "$tree" -m "Build $sha" \
    -m "Built from $branch ($short) with ${configs[*]} on $(date -Is).")
git update-ref -m "build-branch: $branch $short" "refs/heads/$target" "$commit" ${old:+"$old"}
echo "build-branch: $target is now $(git rev-parse --short "$commit") (Build $short)"

finish
