#!/bin/bash
#
# The weekly update, for Monday mornings: gets the data from its external
# sources, commits it to main, builds the site and packages it, ready to copy
# to the web server, and pushes main.
#
#   npm run weekly                  update, commit, build, package and push
#   npm run weekly -- --no-push     the same, but don't push main
#
# The updates, in order (each is an npm script, and can be run on its own):
#
#   getHours        library opening hours from LibCal (needs .env)
#   updateHours     this week's library hours into the spaces
#   gfalHours       café opening hours from Great Food at Leeds
#   timetable       IT cluster timetable links
#   crontab         scheduled changes from _data/crontab.json
#   osm             building outlines and entrances from OpenStreetMap
#   buildings       the buildings dataset, with photos from Wikimedia Commons
#   sustainability  the Sustainable Travel Map and the cycling overlay
#   concat          rebuilds each dataset's data.json
#
# If an update fails, its data is left as it was and the others still run;
# the summary at the end lists the failures. The build is made from the
# commit with the new data (see build-branch.sh), and is always rebuilt, so
# it picks up any change to the theme and visitors' browsers fetch the new
# data. The output is also saved in _builds/weekly-<date>.log.
#
# It needs a clean working copy on main, Ruby (from .ruby-version, through
# rvm) and Node (through nvm). Exit status: 0 if everything worked, 1 if the
# job stopped, 2 if it finished but some updates failed.

set -uo pipefail

push=yes
for arg in "$@"; do
    case "$arg" in
        --no-push) push=no ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "Unknown option $arg" >&2; exit 2 ;;
    esac
done

top=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$top" || exit 1
mkdir -p _builds
log="_builds/weekly-$(date +%Y%m%d-%H%M).log"
exec > >(tee -a "$log") 2>&1

stop() {
    echo
    echo "weekly: stopped: $*"
    echo "weekly: the output is in $log"
    exit 1
}

echo "weekly: $(date '+%A %-d %B %Y, %H:%M')"

# A scheduled job doesn't get the login shell that sets up rvm and nvm
# (whose scripts use unset variables, so -u is off while they load)
set +u
if [ -s "$HOME/.nvm/nvm.sh" ] && ! command -v npm > /dev/null; then
    # shellcheck disable=SC1091
    source "$HOME/.nvm/nvm.sh" > /dev/null
fi
if [ -s "$HOME/.rvm/scripts/rvm" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.rvm/scripts/rvm"
    rvm use --quiet "$(cat .ruby-version)" > /dev/null 2>&1
fi
set -u
command -v npm > /dev/null || stop "npm isn't available"
ruby_wanted=$(cat .ruby-version)
ruby_have=$(ruby -e 'print RUBY_VERSION' 2> /dev/null)
[ "$ruby_have" = "$ruby_wanted" ] || stop "the build needs Ruby $ruby_wanted (from .ruby-version), but this is ${ruby_have:-no Ruby}"

# Start from an up-to-date, clean main
[ "$(git symbolic-ref --quiet --short HEAD)" = main ] || stop "check out main first (this is $(git symbolic-ref --quiet --short HEAD || echo a detached HEAD))"
git diff --quiet && git diff --cached --quiet || stop "there are uncommitted changes: commit or stash them first"
# everything new in the data folders is committed, so start with nothing new there
[ -z "$(git ls-files --others --exclude-standard assets/data _data)" ] || stop "there are new files in assets/data or _data that aren't committed: commit or remove them first"
git pull --quiet --ff-only origin main || stop "couldn't bring main up to date with origin"
echo "weekly: main is at $(git rev-parse --short HEAD)"

failed=()
update() {
    echo
    echo "weekly: npm run $1"
    if ! npm run --silent "$1"; then
        failed+=("$1")
        echo "weekly: $1 failed"
    fi
}
for step in getHours updateHours gfalHours timetable crontab osm buildings sustainability; do
    update "$step"
done
echo
echo "weekly: npm run concat"
npm run --silent concat || stop "concat failed, so nothing was committed or built"

# Commit whatever changed
echo
git add --all assets/data _data
if git diff --cached --quiet; then
    echo "weekly: no data changed"
else
    git diff --cached --stat | tail -n 1 | sed 's/^/weekly: /'
    message="Weekly update, $(date +%-d\ %B\ %Y)"
    if [ ${#failed[@]} -gt 0 ]; then
        git commit --quiet -m "$message" -m "These updates failed, so their data wasn't changed: ${failed[*]}" || stop "the commit failed"
    else
        git commit --quiet -m "$message" || stop "the commit failed"
    fi
    echo "weekly: committed $(git rev-parse --short HEAD) on main"
fi

# Build and package the commit
echo
_scripts/build-branch.sh --package --force main || stop "the build failed, so there's no new package (the commit, if any, wasn't pushed)"

if [ "$push" = yes ]; then
    echo
    if [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]; then
        echo "weekly: origin already has main"
    # it's built already, so stop the pre-push hook building it again
    elif SKIP_BUILD=1 git push --quiet origin main 2> /dev/null; then
        echo "weekly: pushed main to origin"
    else
        failed+=("push")
        echo "weekly: couldn't push main: push it later with SKIP_BUILD=1 git push"
    fi
fi

echo
echo "weekly: the package is _builds/$(readlink _builds/spacefinder-build-latest.tar.gz)"
echo "weekly: to deploy it, copy it to /tmp/spacefinder-build-latest.tar.gz on the server,"
echo "weekly: and run /var/www/deployment/spacefinderDeploy.sh there as root"
if [ ${#failed[@]} -gt 0 ]; then
    echo
    echo "weekly: finished, but these failed: ${failed[*]} (see above)"
    echo "weekly: the output is in $log"
    exit 2
fi
echo "weekly: finished"
echo "weekly: the output is in $log"
