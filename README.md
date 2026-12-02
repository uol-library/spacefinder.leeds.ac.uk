Spacefinder
===========

This repository contains the University of Leeds wayfinding application **Spacefinder** which is a [jekyll site](https://jekyllrb.com/) using the [spacefinder jekyll theme](https://github.com/uol-library/spacefinder/) and with data about spaces on the University of Leeds campus.

How to use the Spacefinder jekyll theme
---------------------------------------

This repository uses the `remote_theme` plugin to load the Spacefinder theme from a Github repository: https://github.com/uol-library/spacefinder/

This plugin is enabled by default for Github pages, but you will need to specify it explicitly in your `Gemfile` in order to build the site locally:

```ruby
source "https://rubygems.org"
gem "github-pages", "~> 219", group: :jekyll_plugins
gem "jekyll-remote-theme"
```

You need to include the following line in you `_config.yml` file to use the theme:

```yaml
remote_theme: uol-library/spacefinder
```

The theme includes layouts and includes, but the following files **must** be in any site using the theme for it to work:

* `filters.json` - this is a markdown file which does not build when using a remote theme - it must be present in order to create `filters.json` in the `_site`.
* `spaces.json` - this is the main data file for the spaces. In this repository it is built from individual JSON files in the `spaces` directory using the node script `_scripts/concat.js`
* `_data/config.yml` - this data file defines all the filters / taxonomies used on the site
* `_includes/javascript/templates.js` - this contains two functions which are used to render space data in the UI.
* `_includes/top-bar.html` - the top navigation bar with your logo
* `_includes/pages/about.md` - About page
* `_includes/pages/privacy.md` - Privacy statement
* `_includes/pages/accessibility.md` - Accessibility statement
* `index.md` - the main page
* `_config.yml` - jekyll configuration file

Other files included in this repository cover things like:

* Icons - using icons in `assets/favicons` and the file `_includes/favicons.html`
* Photos for spaces in `assets/data/spaces/images`
* Utilities - scripts to perform tasks such as:
  * Updating opening times using a remote JSON feed
  * Performing bulk updates on space data
  * Performing scheduled bulk updates on space data
  * Finding the next available ID for new spaces

Weekly update
-------------

Run `npm run weekly` on Monday mornings, on `main` with no uncommitted changes. It gets the data from its external sources (library and café opening hours, timetable links, scheduled changes from `_data/crontab.json`, OpenStreetMap, the buildings and the Sustainable Travel Map), commits it, builds and packages the site in `_builds/`, and pushes `main` (add `-- --no-push` not to). Then copy `_builds/spacefinder-build-latest.tar.gz` to `/tmp` on the server and run `/var/www/deployment/spacefinderDeploy.sh` there as root. `_scripts/weekly.sh` has the details, and keeps a log of each run in `_builds/`.

It loads rvm and nvm itself, so it can also be run from cron, e.g. at 7am on Mondays (it needs access to the GitHub remote to push):

```text
0 7 * * 1  /path/to/spacefinder.leeds.ac.uk/_scripts/weekly.sh
```

Visitors' browsers keep the data until Monday at 06:00 (`cacheRefresh` in `_data/config.yml`) or until a new build is deployed, so the new data reaches them as soon as it is deployed.

