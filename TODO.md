# TODO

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
  - Archive the GitHub repository, once its Pages site is turned off. To
    keep GitHub Pages as an option, push `main` to a GitHub repository that
    has Pages turned on.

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
- **Content Security Policy.** Set up on 22 December 2026, report-only:
  the theme's `csp/policy.txt` and `csp/htaccess.txt` write it from `csp:`
  in `_data/config.yml`, `.htaccess` includes it, and
  `_scripts/csp-hashes.js` (run by `build-branch.sh`) puts in the hashes of
  the inline scripts and styles. Any `*.leeds.ac.uk` page may embed the app.
  Tested in headless Chrome with no violations, on the live site's pages
  and on a local dev build (all three datasets). Still to do:
  1. Check `mod_headers` is enabled on both servers, or the header isn't
     sent.
  2. Merge the theme's `develop` into `main`, then deploy, and check the
     response has a `Content-Security-Policy-Report-Only` header.
  3. For a week or so, look for reported violations in browser consoles
     (Firefox and Safari as well as Chrome; with and without accepting
     analytics cookies; on a page that embeds the app).
  4. Set `mode: "enforce"` in `_data/config.yml`, and deploy.
  5. Optionally, a `report-to` endpoint to collect violations, instead of
     relying on consoles.
  6. Optionally, `"integrity"` hashes for the CDN modules in the import map
     (Leaflet, markercluster, the locate control, a11y-dialog,
     CookieConsent), so a changed file on a CDN isn't run. The CSP only
     limits which hosts scripts come from.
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
