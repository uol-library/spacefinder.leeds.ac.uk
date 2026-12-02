# Work log: Claude sessions, October to December 2026

What was done with Claude Code on Spacefinder, across the theme
([uol-library/spacefinder](https://github.com/uol-library/spacefinder))
and this site, and the decisions made along the way. How the theme works
now is documented on the theme's docs site (`docs/` in the theme, with the
guides, the API pages and `CHANGELOG.md`); this log only records the
work. Open work is in `TODO.md`.

## October: the theme becomes multi-dataset

Sessions on 27 and 28 October, on the theme's `develop` branch.

- **Data from new sources:**
  - Art: descriptions merged from the campus map and the Public Art Trail
    leaflet (Hermes uses the leaflet's wording); Tree Carving added.
  - Campus map snapshot (`data-10-2026.json`) matched to OpenStreetMap ids,
    with a review list. Syncing with the campus map is on hold, because it
    isn't reliable.
  - New scripts: `sustainability.js` (the Sustainability Service's Google
    My Map as GeoJSON, preferred over OSM for cycle parking), `osm.js`
    (building outlines and entrances, with fallbacks, writing nothing if
    too much is missing) and `buildings.js` (the buildings dataset, with
    photos from Wikimedia Commons).
  - `convert.js` turns the flat spaces files into schema.org JSON-LD.
- **Datasets and modules:** buildings, art and spaces modules reading
  JSON-LD; shared helpers in `jsonld.mjs` and `utilities.mjs`; places sorted
  by title; the spaces type filter fixed.
- **Routing:** datasets registered in `_data/config.yml`; `hash` or
  `history` routing; information pages at `page/<name>`; old
  `#/space/<slug>` links converted; deep links and Back fixed.
- **Wording:** "spaces" replaced with the dataset's name, or "places".
- **Tests:** `npm run test:routing` drives headless Chrome through the
  routing scenarios.
- **Docs site:** Just the Docs in the theme's `docs/`, with guides and API
  pages generated from JSDoc (`npm run docs`).
- **The split:** the Leeds data and data scripts moved to this repository.
  The theme keeps made-up example datasets (cafés and trees) in
  `examples/`, used by its tests, and uses relative URLs.

## November: features, data and deployment

- **Theme:**
  - The list and filters moved into a panel on the map; datasets switch
    without reloading; `filters.json` became optional; `matchFilter` for
    filters that classes can't express.
  - Events, an embedding API (`window.spacefinderAPI`, and `postMessage`
    for iframes) and debug logging (`?sfdebug`).
  - Overlays: a dataset's `.geojson` files listed above its places and
    shown on the map, with icon markers by category and a key.
  - `site_logo_position`; a changelog; `TODO.md` moved to this repository.
  - Fixed links to a space being deselected as the map loads.
- **Site data:**
  - Art: images, the trail routes as overlays with GPX and KML downloads
    (`routeStats.js`, `routeExport.js`), links to the audio trail tracks,
    and the leaflet's numbering order.
  - Buildings: the cycling overlay from the Sustainable Travel Map.
  - Spaces: opening-time fixes (spaces shown as open after closing); café
    hours from the Great Food at Leeds website (`gfalHours.js`); timetable
    links for the IT clusters for 2026/27 (`timetable.js`); LibCal hours
    using API credentials in `.env`.
- **Deployment:** the site is built locally from a commit on `main` or
  `develop` into the `build` or `build-dev` branch and packaged as a
  tarball in `_builds/` (`_scripts/build-branch.sh`, `npm run package`,
  and an optional pre-push hook), then copied to the Apache servers by
  hand. `DEPLOYMENT.md` is kept for reference.
- **Release preparation:** `?embed` hides the top bar and footer; datasets
  whose folders are excluded from the build are left out of the app, so
  unfinished ones stay out of production; `404.html` keeps the query
  string; IT cluster survey prepared (see below).

## 30 November to 2 December: the release

- **Launch at `spacefinder.library.leeds.ac.uk`:**
  - The old site is frozen: GitHub Pages builds `spacefinder.leeds.ac.uk`
    from the `pages-legacy` branch with the theme's `legacy` branch, until
    the DNS moves. All GitHub workflows except the Pages build are off.
  - `url` in `_config.yml` is the library subdomain.
  - `spacefinder.leeds.ac.uk` needs a valid certificate on the new server,
    because GitHub Pages sent HSTS: a Let's Encrypt certificate for
    testing, while the Sectigo certificate is issued. The launch may wait
    for it, so the site can go live at `spacefinder.leeds.ac.uk`.
- **Cookie consent:** upgraded to CookieConsent 3.1.0 with its stylesheet.
  The banner had never shown, because the old version had no stylesheet.
  Categories: necessary, performance (local storage) and analytics. Google
  Analytics only loads with consent, and only when an ID is set
  (`google_analytics` is empty in `_config_dev.yml`).
- **Fonts:** the panel uses PT Sans instead of the map's font, and the
  buttons in the filters message match the text around them.
- **Deploying on the server:** `spacefinderDeploy.sh` (in the
  `lib-sc-prd-dev` repository) unpacks the tarball into the DocumentRoot
  with rsync, leaves `capacity.json` (written by a cron job) alone, drops
  `CNAME`, and keeps the previous version for `--rollback`.
- **Server configuration (`lib-sc-prd-dev`, local commits while its remote
  moves to Azure DevOps):** `check.sh` compares the server's files with the
  repository; certificate request configs in `ssl/` for both servers
  (sapphire added to prd; eprints-migration removed); `equipment` removed
  from `gitSync.sh`. The README and shared files are the same on both
  branches.
- **Ruby 3.3:** the site needs Ruby 3.3.9 (`.ruby-version`, through rvm) so
  nokogiri and activesupport stay at their patched versions, which cleared
  15 of 16 Dependabot alerts. The last (rubyzip) needs the `github-pages`
  gem dropped, which can happen after launch. `csv` is in the Gemfile for
  newer Rubies. rvm is loaded in `~/.bashrc`, so the VS Code terminal gets
  the right Ruby.
- **Icons:** the icon font is built from SVG files in the theme's `_icons/`
  with `npm run icons`, instead of with Fontello. Each icon keeps its code
  in `codepoints.json`; only a WOFF2 font is made (9.6 KB). New icons: the
  Spacefinder logo mark for study spaces, and Sign for Art (two slabs with
  six gentle bends, from a photo of the sculpture) for the art trail.
  Maki is credited on the about page.
- **Photos:** the space photos moved from `assets/photos/` to
  `assets/data/spaces/images/`, and the data's paths were updated.
- **Saved data:** data saved in visitors' browsers is only used by the
  build that saved it, so a deployment always brings new data, and is kept
  until `cacheRefresh` in `_data/config.yml` (`"monday 06:00"`). This
  fixed broken images after the photos moved.
- **Weekly update:** `npm run weekly` (`_scripts/weekly.sh`) runs all the
  updates from external sources, commits the data, builds and packages the
  site and pushes `main`, ready to deploy on Monday mornings. `getHours`
  no longer overwrites good hours with an error response, and `crontab`
  runs every job dated on or before the day it runs.
- **IT cluster survey and photos:** a shared survey page (a claude.ai
  artifact) compares Spacefinder, the IT clusters page and the timetable
  for each cluster, with space to record what's there. It also lists the
  50 spaces that need a photo (42 with none, 8 with only a building
  entrance), with photo upload from a phone. The findings and photos are
  to go into the data after the campus visit.

## Still to do

- Deploy the current build, and switch to `spacefinder.leeds.ac.uk` once
  the Sectigo certificate is in place; then turn off GitHub Pages and
  delete the legacy branches (see `TODO.md`).
- Add the survey findings and the new photos to the spaces data.
- Push `lib-sc-prd-dev` once its new remote is set up; per-branch
  certificate names in its `ssl.conf`; copy the vhosts that are only on
  the servers into it.
- After launch: drop the `github-pages` gem (clears the rubyzip alert);
  generalise the deploy script when `gitSync.sh` is rewritten for Azure
  DevOps.
