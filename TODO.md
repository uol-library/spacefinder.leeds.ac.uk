# TODO

Where things were left on 30 November 2026 (`develop` branch), for this site
and for the theme, [uol-library/spacefinder](https://github.com/uol-library/spacefinder)
(`../spacefinder`).

This site's `develop` builds with the theme's `develop` as its theme
(`_config_dev.yml`); `main` uses the theme's `main` (`_config.yml`). The
data, its scripts and the daily jobs live here.

**Deploying:** the site is built on this machine and copied to the Apache
servers by hand. The servers can only be reached through the MFA gateway,
and need `su` to write to the DocumentRoot, so nothing deploys
automatically. `npm run package -- develop` (or `main`) builds the
`build-dev` (or `build`) branch from the committed files and writes it to
`_builds/spacefinder-build-dev-latest.tar.gz` (or `spacefinder-build-latest.tar.gz`),
with the files at the top level. The pre-push hook does the same whenever
`develop` or `main` is pushed. Then `scp` the tarball to the server, log in,
and deploy it with the script there. [DEPLOYMENT.md](DEPLOYMENT.md) describes
other approaches (the servers pulling, or an Azure DevOps pipeline), for if
the permissions or the access change.

## Release: Tuesday 1 December 2026

The first release of the new version, with just the study spaces. The art
trail and the campus map stay on the development server: `_config.yml`
excludes their folders, and the theme leaves out a dataset whose folder
isn't in the build. Both versions are served from the same site: the iframe
version is the same URLs with `?embed` added (no top bar or footer).

It launches at **spacefinder.library.leeds.ac.uk** (`url` in `_config.yml`),
which already resolves to the Apache server, so the deployment can be
checked there first. The old version stays at `spacefinder.leeds.ac.uk` on
GitHub Pages until the DNS is switched (aim: end of Thursday 3 December).

**The old version is frozen** (done 30 November), so merging and pushing
`main` doesn't change it:

- the theme's `legacy` branch is its old `main` (`50e5a63`);
- this repo's `pages-legacy` branch is the old `main` with
  `remote_theme: uol-library/spacefinder@legacy`;
- Pages builds `spacefinder.leeds.ac.uk` from `pages-legacy`, `/`;
- every GitHub Actions workflow here is disabled except Pages' own, so the
  old version's opening hours no longer update.

Steps:

1. **Theme:** in `../spacefinder`, on `develop`, run `npm run test:routing`
   (116 tests), then merge `develop` into `main` and push. This includes
   Leaflet 2.0 alpha.
2. **Check the production build** of this site with the released theme:
   `npm run build`, then check `_site/assets/data` contains only `spaces`,
   and try the site, a direct link (`/spaces/1915`), an old link
   (`/#/space/1915`) and `?embed`.
3. **Merge** this repo's `develop` into `main` and push. The workflows are
   disabled, so nothing runs on GitHub: the build happens here (step 4).
4. **Deploy to the Apache servers:** `npm run package -- main`, `scp`
   `_builds/spacefinder-build-latest.tar.gz` to the production server and
   deploy it with the script there. Check it at
   <https://spacefinder.library.leeds.ac.uk/>. The same for `develop` and
   the development server, which is currently unreachable.
5. **Tell people embedding the site** to use
   `https://spacefinder.library.leeds.ac.uk/?embed` (or any page's URL with
   `?embed` added) in their iframes, with `allow="fullscreen geolocation"`.
   The embedding page needs its own accessibility and privacy statements, as
   the footer is hidden.

## After the release

- **Switch `spacefinder.leeds.ac.uk`** to the Apache server once the new
  version is checked:
  1. Ask for the DNS for `spacefinder.leeds.ac.uk` to point at the server.
  2. Give it a virtual host that redirects everything to the library
     subdomain, keeping the path, so old links (`/#/space/1915` and
     `/spaces/1915`) still work. It needs its own TLS certificate (or the
     name on the library subdomain's certificate), or HTTPS links fail
     before the redirect:

     ```apache
     <VirtualHost *:443>
         ServerName spacefinder.leeds.ac.uk
         # SSLEngine, SSLCertificateFile etc.
         Redirect permanent / https://spacefinder.library.leeds.ac.uk/
     </VirtualHost>
     ```

     and the same on port 80.
  3. Once the DNS has changed everywhere, remove the custom domain and turn
     off Pages for this repository, then delete the `pages-legacy` branch
     here and the `legacy` branch in the theme.
- **Data updates need a deploy now.** Changes to the data (opening hours,
  term dates, space details) only reach the live site when `main` is pushed,
  packaged and copied to the server, so plan regular deploys, e.g. weekly,
  and after each run of the data jobs.

## Moving to Azure DevOps

No pipelines there, so everything that GitHub Actions does now has to run
on this machine. The theme stays public on GitHub, so `remote_theme` keeps
working.

- **Before the move:**
  - Run `npm run hooks` in this clone, so pushing `main` or `develop`
    builds and packages it (`_scripts/build-branch.sh`), and a broken
    build stops the push. After pushing a theme change, rebuild by hand:
    `npm run package -- --force develop` (or `main`).
  - The build branches stay in this clone. Pushing them to Azure DevOps
    needs force push, which Contributors don't usually have: test it on a
    branch you've created, and if it works, turn it on with
    `git config spacefinder.pushBuildBranches true`.
  - Delete `.github/workflows/build.yml` (on both branches). All the
    workflows are already disabled on GitHub.
  - The daily data jobs (`cronUpdates.yml`, `getOpeningHoursLibCal.yml`,
    `updateOpeningHoursLibCal.yml`) have stopped. Run them locally instead
    (`npm run crontab`, `npm run getHours` with `CLIENT_SECRET` set to the
    LibCal secret, `npm run updateHours`, then `npm run concat`), by hand or
    from a cron job on this machine, and commit and push the results. Then
    delete those workflows too.
- **After the move:**
  - Point `origin` at the Azure DevOps repository
    (`git remote set-url origin ...`) and update `repository` in
    `package.json`.
  - Check whether `main` has branch policies: if so, pushing `main`
    directly will be refused, so merge with a pull request and then run
    `npm run package -- main` by hand.
  - Archive the GitHub repository, once its Pages site is turned off (see
    [After the release](#after-the-release)). To keep GitHub Pages as an
    option, push `main` to a GitHub repository that has Pages turned on.

## This site

- **IT clusters survey:** check each cluster in person with the
  [IT Cluster Survey](https://claude.ai/artifact/2Mz9F7Td7Uc6WaEFtmBEpg)
  page in January, when campus is quieter, then update the space files
  from the findings. Photos of Parkinson B.25 and Woolhouse B.32 were taken
  on 9 December and are on the site; the rest of the Photos tab is still to
  do.
- **IT clusters page:** IT fixed the Psychology 1.45 and Laidlaw links by
  11 December. Still waiting on them (they'll check "when they can find the
  spreadsheet") to fix the Cohen B link, which goes to an internal
  ServiceNow admin URL instead of
  `#/space/chemistry-and-chemistry-west-block-140-cohen`, and to say whether
  Chemistry 1.44/1.44a, Textiles G.33, Tim de Dombal and Worsley
  8.038/8.039 are bookable (they're in the timetable but marked as not
  bookable).
- **Opening hours to check on campus:** Social Sciences Building levels 12
  and 13 and the L.C. Miall Social Space were published on 11 December with
  the best hours known for now (Mon–Fri 9:00–18:00). The Baines Wing Social Space uses
  the Baines Wing seminar room hours (Mon–Thu 9:00–21:30, Fri 9:00–17:00),
  which may not be the lounge's own hours.
- **Seat counts:** Parkinson B.25 says 15 seats, but the IT page lists 33
  PCs; Woolhouse B.32 says 57 seats, and the IT page lists 90 PCs.
- **Content Security Policy** (after the release):
  1. Theme: add `"integrity"` hashes for the CDN modules in the import map
     (Leaflet, Leaflet.fullscreen, the locate control and a11y-dialog,
     which have none), and move the inline `?embed` check in `head.html`
     into a small external script.
  2. Make `.htaccess` a Liquid template (front matter) that sets the
     `Content-Security-Policy` header (`mod_headers`), with
     `frame-ancestors 'self'` plus `embed: origins`, and other sources from
     a `csp:` section in `_data/config.yml` (including report-only or
     enforce). Sources: scripts and styles from `'self'`, unpkg.com and
     cdn.jsdelivr.net (and googletagmanager.com if analytics is on); images
     from `'self'`, `data:`, `*.tile.openstreetmap.org`,
     server.arcgisonline.com and unpkg.com; fonts and data from `'self'`;
     `object-src 'none'`, `base-uri 'self'`, `form-action 'self'`.
  3. Liquid can't hash, and the github-pages gem turns off plugins, so have
     `build-branch.sh` hash the remaining inline scripts (the import map,
     the analytics snippet) and styles (`custom-head.html`) after the build
     and write them into the built `.htaccess`. `style-src-attr
     'unsafe-inline'` is probably needed for `style` attributes.
  4. Use `Content-Security-Policy-Report-Only` on the dev site first, check
     the console for violations, then enforce.

  Integrity hashes on the site's own files are possible (added after the
  build too) but add little, and only the import map's `"integrity"` covers
  modules that `main.js` imports, in recent browsers only.
- **Data fixes:** wrong campus map entries are matched to `relation/7686369`
  in `assets/data/campusmap/osm/campusmap-osm.json`. See
  `campusmap-osm-review.md`.
- **Releasing another dataset** (art trail, campus map): delete its line from
  `exclude:` in `_config.yml`. The dataset modules here use `getSiteURL()`
  and `getLogger()`, so push the theme before this repo when both change.
- The art trail leaflet PDF (`assets/data/art/data/`) isn't used by the
  site: move it to `_reference/art/` too, if it doesn't need publishing.
- Checking the campus map for updates is on hold, because its data isn't
  reliable.

## Art trail

- The route is done for now: `route.geojson` (full) and `shortroute.geojson`,
  fitted to OpenStreetMap and step-free, with statistics
  (`npm run routeStats`) and GPX/KML exports (`npm run routeExport`).
- Still to check on the ground: the estimated west pavement of Woodhouse
  Lane beside the steps at way/985764210, and the end of the flight near
  Hermes (way/22951906). The accessible path beside the Clarendon Building
  is missing from OSM (it's being added); check the route against it
  afterwards.
- Walk the route and record the viewing point coordinates.
- Then decide how to show each artwork's description: either when the user
  gets near it, or as clickable pins beside the route. The route stays
  separate from the artwork pins. Hermes can't go on the route because it's
  on a wall above a pond.
- The routes are drawn on the art map (colours in `_includes/custom-head.html`)
  and listed above the artworks, with GPX and KML downloads (`art.mjs`).
- **Audio trail.** Each artwork links to its two SoundCloud tracks (a talk and
  an audio description), from the `audio` property in its JSON. They are
  links, not an embedded player, because the player sets cookies. On
  SoundCloud the tracks are "all rights reserved" and not downloadable.
  Hosting them in Spacefinder, as downloads with an RSS feed, depends on:
  - the original files from the Galleries (produced by Pamela Glintenkamp),
    with intact ID3 metadata and clear rights information;
  - everyone in the recordings agreeing to them being downloadable;
  - their quality: 64 kbps mono for spoken word only, higher if any track
    has music (SoundCloud flags them all as containing music, which may
    only be its default).

## The theme

The aim: core scripts plus datasets that can be added by putting a folder in
`assets/data/<key>/` (`data.json`, `filters.json`, `<key>.mjs`, optional
`images/`; the theme's own examples are in `examples/`) and listing it under
`datasources` in `_data/config.yml`.

- **Full screen.** The list and filters are now a Leaflet control on the
  map (`layout.mjs`), so the map can go full screen with them. Check the
  fullscreen control keeps the panel usable (it uses the Fullscreen API on
  the map container), especially on phones, where the panel and the
  controls on the right don't both fit.
- **Documentation site.** It's in the theme's `docs/` (Just the Docs theme):
  the old wiki pages, guides, and API pages generated with `npm run docs`.
  Preview it with `npm run docs:serve`.
  - To publish it: merge to `main`, then turn on GitHub Pages for `main`,
    `/docs`. It will be at <https://uol-library.github.io/spacefinder/>.
  - Once it's live, replace the GitHub wiki with a link to it, or turn the
    wiki off, so there's only one copy to keep up to date.
  - Add the data model pages for any new datasets.
- **Testing.** `npm run test:routing` (in the theme) builds the site in the
  three routing modes and runs 109 browser scenarios, using headless Chrome
  and the example datasets, including the app in an iframe. It needs
  Bundler and Chrome. `-- --no-build` reuses the last builds. It doesn't
  test clicking map markers, or the Apache rewrite rules.
