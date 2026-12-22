# Deploying Spacefinder

How the built site gets from this repository onto the production Apache
server, <https://spacefinder.leeds.ac.uk/>.

- **Now:** the site is built and packaged on this machine, and the tarball
  is copied to the server with `scp` and deployed with the script there.
  This happens every Monday as part of the [weekly update](#weekly-update),
  and [by hand](#deploying-by-hand) whenever something else changes.
- **Later, if wanted:** an [Azure DevOps pipeline](#the-azure-devops-pipeline-option)
  builds the site and deploys it through the Azure Pipelines agent already
  installed on the server, running as `libadmin`. This needs the repository
  to be in Azure DevOps.

Both deploy the same files, so the manual method stays available as a
fallback once the pipeline is running.

Contents:

1. [Weekly update](#weekly-update)
2. [Deploying by hand](#deploying-by-hand)
3. [What gets built](#what-gets-built)
4. [The web server](#the-web-server)
5. [The Azure DevOps pipeline option](#the-azure-devops-pipeline-option)
6. [The weekly update as a pipeline](#the-weekly-update-as-a-pipeline)
7. [Checklist for the pipeline](#checklist-for-the-pipeline)

---

## Weekly update

Run `npm run weekly` on Monday mornings, on `main` with no uncommitted changes. It gets the data from its external sources (library and café opening hours, timetable links, scheduled changes from `_data/crontab.json`, OpenStreetMap, the buildings and the Sustainable Travel Map), commits it, builds and packages the site in `_builds/`, and pushes `main` (add `-- --no-push` not to). Then copy `_builds/spacefinder-build-latest.tar.gz` to `/tmp` on the server and run `/var/www/deployment/spacefinderDeploy.sh` there as root. `_scripts/weekly.sh` has the details, and keeps a log of each run in `_builds/`.

It loads rvm and nvm itself, so it can also be run from cron, e.g. at 7am on Mondays (it needs access to the GitHub remote to push):

```text
0 7 * * 1  /path/to/spacefinder.leeds.ac.uk/_scripts/weekly.sh
```

Visitors' browsers keep the data until Monday at 06:00 (`cacheRefresh` in `_data/config.yml`) or until a new build is deployed, so the new data reaches them as soon as it is deployed.

## Deploying by hand

Between weekly updates, for a change to the site or the theme:

1. Commit the change to `main`.
2. Build and package it:

   ```bash
   npm run package -- main            # build main's latest commit and package it
   npm run package -- --force main    # rebuild anyway, e.g. after pushing a theme change
   ```

   If the pre-push hook is installed (`npm run hooks`), pushing `main` does
   this step by itself, and a broken build stops the push. A theme change
   can't be seen from this repository, so it always needs `--force`.
3. Copy `_builds/spacefinder-build-latest.tar.gz` to `/tmp` on the server.
   The server can only be reached through the MFA gateway.
4. Log in, and run `/var/www/deployment/spacefinderDeploy.sh` as root
   (`su`), which unpacks the tarball into the DocumentRoot.
5. Check the site at <https://spacefinder.leeds.ac.uk/>.

To go back to an earlier version, deploy an older tarball: `_builds/` keeps
the last five builds, named `spacefinder-build-<date>-<commit>.tar.gz`.

## What gets built

| Source branch | Jekyll config | Theme | Build branch | Tarball |
| --- | --- | --- | --- | --- |
| `main` | `_config.yml` | `uol-library/spacefinder` (its `main`) | `build` | `_builds/spacefinder-build-latest.tar.gz` |

- `_scripts/build-branch.sh` builds the site from the committed files only
  (`bundle exec jekyll build`, in a temporary copy of the commit), so
  uncommitted changes are never deployed. The output is a static site: the
  server needs nothing but Apache, no Ruby or Node.
- `.htaccess` sends a Content Security Policy (`csp:` in
  `_data/config.yml`, report-only for now). After the build,
  `_scripts/csp-hashes.js` puts the hashes of the inline scripts and styles
  into it; `build-branch.sh` stops if that fails. The server needs
  `mod_headers` for the header to be sent.
- The result is stored as the only commit on the `build` branch, called
  `Build <source commit>`, which stays in this clone. With `--package`, it
  is also written to the tarball, with the files at the top level, ready to
  unpack into the DocumentRoot.
- `remote_theme` downloads the theme from GitHub during the build, so the
  machine doing the build needs outbound access to github.com and
  codeload.github.com. If the theme moves off GitHub, it needs installing
  another way (as a gem, or a git submodule with `theme:`).
- `develop` builds with `_config.yml,_config_dev.yml` and the theme's
  `develop`, on the `build-dev` branch, for the dev server
  (<https://dev-spacefinder.library.leeds.ac.uk/>). Deploy it the same way:
  `npm run package -- develop`, then copy
  `_builds/spacefinder-build-dev-latest.tar.gz` to the dev server.
- GitHub Actions and GitHub Pages aren't used: the workflows in
  `.github/workflows/` are all disabled, and Pages is off.

## The web server

The site relies on its `.htaccess`:

- `DirectoryIndex index.html` needs `AllowOverride Indexes`.
- The rewrite to `index.html` for paths that don't exist (the app's
  `/spaces/<slug>` routes) needs `mod_rewrite` and `AllowOverride FileInfo`.
- The `AddType` lines (`.mjs`, `.geojson`, `.webmanifest` and others) need
  `mod_mime` and `AllowOverride FileInfo`. Without the `.mjs` type the app's
  JavaScript modules won't load.

The virtual host needs at least:

```apache
<VirtualHost *:443>
    ServerName spacefinder.leeds.ac.uk
    DocumentRoot /var/www/spacefinder

    <Directory /var/www/spacefinder>
        Options -Indexes +FollowSymLinks
        AllowOverride FileInfo Indexes
        Require all granted
    </Directory>

    # Never serve a git checkout, in case one ends up under the DocumentRoot
    <DirectoryMatch "/\.git">
        Require all denied
    </DirectoryMatch>

    SSLEngine on
    # SSLCertificateFile / SSLCertificateKeyFile as for the other library sites
</VirtualHost>
```

Anything kept in the DocumentRoot that isn't part of the build (a
server-specific `.htaccess` include, a health check file) is deleted by a
deploy that makes the DocumentRoot match the build exactly, as the
pipeline's `rsync --delete` does. Keep such things in the virtual host
instead, or exclude them from the deploy.

---

## The Azure DevOps pipeline option

An Azure Pipelines pipeline, started by a push to `main`, builds the site
and then deploys it to the server itself, so there's no tarball to copy and
no need to log in to the server. It needs the repository in Azure DevOps
(see "Moving to Azure DevOps" in [TODO.md](TODO.md)).

> This section describes Azure DevOps as documented by Microsoft for YAML
> pipelines and Environments. Check the details against the current
> documentation when setting it up:
> <https://learn.microsoft.com/azure/devops/pipelines/process/environments-virtual-machines>.

### How the pieces fit

- **Pipeline:** `azure-pipelines.yml` in the repository, with a build stage
  and a deploy stage.
- **Build stage:** runs on a Microsoft-hosted agent (a fresh virtual machine
  each time). It builds the site and saves `_site` as a pipeline artifact,
  which Azure DevOps keeps with the pipeline run.
- **Environment:** `library-web-prod`, a named deployment target in the
  Azure DevOps project. It holds the server (as a "virtual machine
  resource"), the checks that must pass before a deploy (approvals, branch
  restrictions), and the history of what was deployed.
- **Agents:** one on each server, both tagged `spacefinder` and
  `resources`:

  | Server | Environment | Agent |
  | --- | --- | --- |
  | production | `library-web-prod` | `lib-sc-prd` |
  | dev | `library-web-dev` | `lib-sc-dev` |

  Each runs as a service, as `libadmin`, and only makes
  outbound HTTPS connections to Azure DevOps, so nothing needs to reach in
  to the server and the server needs no repository credentials.
- **Deploy stage:** a deployment job targeting the Environment. It runs on
  the server's agent, which downloads the artifact and rsyncs it into the
  DocumentRoot.

### The agent

The agent is in `/opt/azagent`. `sudo ./svc.sh status` there shows the
service. It updates itself when Azure DevOps releases new versions: check it
still shows as online under the Environment's **Resources** tab after server
upgrades or network changes. The server needs `rsync` and outbound HTTPS to
Azure DevOps (`dev.azure.com`, `*.dev.azure.com`,
`login.microsoftonline.com`, `*.vsassets.io`, `*.visualstudio.com` and
`download.agent.dev.azure.com`).

`libadmin` is a least-privileged account on both servers, with write
access to `/var/www`, so it can deploy any site's DocumentRoot there and
nothing else. The pipeline
deploys with `rsync -a`, which doesn't copy ownership, so new files belong
to `libadmin` and are world-readable with the default umask of 022. If the
server uses a stricter umask, add `--chmod=D755,F644` to the rsync command.

If the agent ever needs registering again, open the Environment, choose
**Add resource → Virtual machines → Linux**, and run the registration script
it shows on the server, in `/opt/azagent`, with the service installed to run
as `libadmin` (`sudo ./svc.sh install libadmin`). Give it the tags of the
sites on that server (`spacefinder,resources`).

### Checks on the Environment

In `library-web-prod`, under **⋯ → Approvals and checks**:

- **Approvals:** one or more people must approve before anything deploys.
  Approvers get an email and approve in the pipeline run.
- **Branch control:** only allow `refs/heads/main`, so nothing built from
  another branch can be deployed, even if a pipeline is changed to try.

Under **⋯ → Security → Pipeline permissions**, allow only the pipelines that
should deploy here, rather than "all pipelines". The first run of a new
pipeline also asks someone to permit it to use the Environment.

### The pipeline

Save as `azure-pipelines.yml` at the root of the repository on `main`, then
in Azure DevOps create a pipeline from it: **Pipelines → New pipeline →
Azure Repos Git → spacefinder.leeds.ac.uk → Existing Azure Pipelines YAML
file**.

```yaml
# Builds Spacefinder from main and deploys it to the production server
# (library-web-prod), after approval. Pushes to other branches build nothing.

trigger:
  batch: true                 # if several pushes arrive during a run, build once for all of them
  branches:
    include: [main]
  paths:
    exclude:
      - README.md
      - TODO.md
      - DEPLOYMENT.md

pr: none                      # Azure Repos uses branch policies for PR builds instead

variables:
  BUNDLE_PATH: $(Pipeline.Workspace)/bundle
  BUNDLE_DEPLOYMENT: 'true'

stages:
  - stage: Build
    jobs:
      - job: Jekyll
        pool:
          vmImage: ubuntu-latest
        # the Ruby version in .ruby-version, so it doesn't change when Microsoft updates its images
        container: ruby:3.3-bookworm
        steps:
          - checkout: self
            fetchDepth: 1

          - task: Cache@2
            displayName: Cache gems
            inputs:
              key: 'gems | "$(Agent.OS)" | ruby3.3 | Gemfile.lock'
              path: $(BUNDLE_PATH)

          - script: bundle install --jobs 4
            displayName: Install gems

          - script: bundle exec jekyll build --config _config.yml
            displayName: Build the site
            env:
              JEKYLL_GITHUB_TOKEN: $(githubToken)   # optional, see below

          - task: NodeTool@0
            inputs:
              versionSpec: '24.x'

          - script: node _scripts/csp-hashes.js _site
            displayName: Add the inline hashes to the Content Security Policy

          - script: |
              test -s _site/index.html && test -f _site/.htaccess &&
              ! grep -q "'inline-\(script\|style\)-hashes'" _site/.htaccess
            displayName: Check the build looks complete

          - publish: _site
            artifact: site
            displayName: Save the site as an artifact

  - stage: Deploy
    displayName: Deploy to production
    dependsOn: Build
    condition: succeeded()
    jobs:
      - deployment: Deploy
        environment:
          name: library-web-prod      # approvals and branch control are set on the Environment
          resourceType: VirtualMachine
          tags: spacefinder
        strategy:
          runOnce:
            deploy:
              steps:
                # deployment jobs download the run's artifacts automatically,
                # to $(Pipeline.Workspace)/<artifact name>
                - script: |
                    set -e
                    rsync -a --delete "$(Pipeline.Workspace)/site/" /var/www/spacefinder/
                    echo "Deployed $(Build.SourceVersion)"
                  displayName: Copy the site to the DocumentRoot
```

Notes on the pipeline:

- **Content Security Policy:** `.htaccess` sets the policy from `csp:` in
  `_data/config.yml`, but Jekyll can't hash, so `_scripts/csp-hashes.js`
  puts the hashes of the inline scripts and styles into it after the build
  (as `build-branch.sh` does). The check step fails the build if it didn't.
  The `ruby` image has no Node, hence `NodeTool@0`.
- **Container job:** the build runs inside the official `ruby:3.3` Docker
  image on the hosted agent. If containers aren't allowed in the
  organisation, drop the `container:` line and add a `UseRubyVersion@0` task
  with `versionSpec: '3.3'`.
- **Gem cache:** the `Cache@2` task saves the installed gems between runs,
  keyed on `Gemfile.lock`, which takes a minute or so off each build.
- **`JEKYLL_GITHUB_TOKEN`:** the `github-pages` gem asks the GitHub API for
  repository information during the build. Without a token this is
  rate-limited, and the build occasionally prints warnings (or, rarely,
  fails) because of it. If that happens, create a GitHub token with no
  scopes, store it as a secret pipeline variable called `githubToken`, and
  the line above passes it to Jekyll. Otherwise delete the `env:` lines.
- **Tags:** `tags: spacefinder` deploys only to servers in the Environment
  with that tag, so other servers can be added for other sites.
- **What's deployed:** the Environment's **Deployments** tab lists every
  deployment, with the run, the commit and who approved it.
- **Theme changes:** the pipeline only runs when this repository changes.
  After pushing a change to the theme, run the pipeline by hand with **Run
  pipeline**.

### The dev server

The pipeline above only deploys `main` to production. The dev server has
its own agent, `lib-sc-dev`, registered in `library-web-dev` on 21 December
2026, running as `libadmin` and tagged `spacefinder` and `resources`, so
`develop` can be deployed there too. Change the pipeline:

- add `develop` to the trigger's `branches: include:`;
- set the Jekyll config by branch, under `variables:`:

  ```yaml
  ${{ if eq(variables['Build.SourceBranch'], 'refs/heads/main') }}:
    jekyllConfig: _config.yml
  ${{ else }}:
    jekyllConfig: _config.yml,_config_dev.yml
  ```

  and build with `--config $(jekyllConfig)`;
- give the production deploy stage the condition
  `and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/main'))`,
  and add a copy of it for `refs/heads/develop` that targets
  `library-web-dev` and rsyncs into the dev server's DocumentRoot;
- in `library-web-dev`, add branch control for `refs/heads/develop`, usually
  with no approval, so `develop` deploys as soon as it's built.

Until the pipeline has this stage, deploy `develop` to the dev server by hand.

### Rolling back a deployment

Open an earlier successful run of the pipeline and choose **Rerun** on its
deploy stage. It deploys that run's artifact again, so there's no need to
rebuild, though it still asks for approval. Artifacts are kept as long as
the project's retention policy keeps runs (**Project settings → Pipelines →
Settings**), 30 days by default. Mark a run **Retain** to keep it longer.

### Environments and tags for all the library sites

The library's sites (Spacefinder, the resources site and others) are all in
the same Azure DevOps project as the Environments, so every site's pipeline
can use the same Environments and agents:

- **One Environment per server:** `library-web-prod` for the production
  server and `library-web-dev` for the dev server. Approvals and branch
  control are set on the Environment, so they apply to every site deployed
  there. Dev and test don't need different approvals, so they share
  `library-web-dev`.
- **Tags say which sites a server hosts:** `spacefinder`, `resources` and
  so on. Each pipeline targets its Environment and its own tag, so it skips
  servers that don't host its site. A site that must stay inside the
  firewall just has no tag on the production server.
- **The branch chooses where a site goes.** `main` deploys to
  `library-web-prod`. Other branches (such as `develop`, or a test branch)
  deploy to `library-web-dev`, each into its own DocumentRoot and virtual
  host (e.g. `/var/www/<site>-dev` and `/var/www/<site>-test`), so the dev
  server can hold several versions of a site.
- **Jobs on one agent run one at a time**, so two sites deploying at once
  just queue. An **Exclusive lock** check on an Environment makes that
  explicit.
- **Pipelines refer to an Environment by name**, so renaming one breaks the
  deploy stage of every pipeline that uses it until their YAML is changed.
  A misspelt name can create a new, empty Environment with no checks: to
  stop that, remove the **Creator** role for Environments from
  Contributors (**Pipelines → Environments → ⋯ → Security**).

### Security

A deployment job runs whatever its pipeline's YAML says, as `libadmin`, so
anyone who can change an allowed pipeline can run commands on the server as
that user. Keep it contained:

- the agent runs as `libadmin`, not root;
- `libadmin` is least-privileged, with write access to `/var/www` only;
- if it must reload Apache, allow just that command in
  `/etc/sudoers.d/libadmin`
  (`libadmin ALL=(root) NOPASSWD: /usr/bin/systemctl reload apache2`);
- the Environment allows named pipelines only, with approvals and branch
  control;
- tags only choose servers: any pipeline allowed in an Environment can run
  commands on all its servers, whatever their tags. A site that needs to be
  kept apart from the others needs its own Environment and agent, running
  as its own user;
- branch policies on `main` (required reviewers) stop a pipeline change
  reaching production without review.

---

## The weekly update as a pipeline

With the repository in Azure DevOps, the data part of the
[weekly update](#weekly-update) could also become a scheduled pipeline. It
commits the new data to `main`, and that push starts the build and deploy
pipeline above. An example, `pipelines/weekly-data.yml`:

```yaml
# Gets the data from its external sources and commits it to main, on Monday mornings.
trigger: none
pr: none

schedules:
  - cron: '0 7 * * 1'           # UTC
    displayName: Weekly
    branches:
      include: [main]
    always: true                # run even when nothing has been pushed

pool:
  vmImage: ubuntu-latest

variables:
  - group: spacefinder-secrets  # holds LIBCAL_CLIENT_ID and LIBCAL_CLIENT_SECRET, marked secret

steps:
  - checkout: self
    persistCredentials: true

  - task: NodeTool@0
    inputs:
      versionSpec: '24.x'

  - script: |
      npm ci
      for update in getHours updateHours gfalHours timetable crontab osm buildings sustainability concat; do
        npm run "$update" || echo "##vso[task.logissue type=warning]$update failed"
      done
    env:
      LIBCAL_CLIENT_ID: $(LIBCAL_CLIENT_ID)           # secrets must be mapped explicitly
      LIBCAL_CLIENT_SECRET: $(LIBCAL_CLIENT_SECRET)
    displayName: Update the data

  - script: |
      set -e
      git config user.name "Azure Pipelines"
      git config user.email "pipelines@noreply"
      git add --all
      if git diff --cached --quiet; then echo "No changes"; exit 0; fi
      git commit -m "Weekly data update"
      git push origin HEAD:main
    displayName: Commit and push any changes
```

Notes:

- **Rebuilding after the data changes:** a push made with the pipeline's own
  token starts other pipelines' CI triggers in Azure DevOps, so the build
  pipeline runs by itself after the data commit. This pipeline has
  `trigger: none`, so its own push doesn't start it again. Don't add
  `[skip ci]` to its commit messages, or the site won't rebuild.
- **Updates that fail:** as in `weekly.sh`, a failed update leaves its data
  as it was and the others still run. The run shows a warning for each
  failure.
- **Secrets:** create a variable group (**Pipelines → Library → + Variable
  group**) called `spacefinder-secrets`, add `LIBCAL_CLIENT_ID` and
  `LIBCAL_CLIENT_SECRET`, and click the padlock to make them secret. Secret
  variables aren't passed to scripts unless mapped with `env:` as above.
- **Pushing to a protected branch:** if `main` has branch policies (such as
  required reviewers), the project's build service (`<Project> Build Service
  (<organisation>)`) needs **Contribute** and **Bypass policies when
  pushing** on `main`, or the data commits will be refused.
- **Manual runs:** any pipeline can be run by hand with **Run pipeline**.

---

## Checklist for the pipeline

- [x] Agent on the production server (`lib-sc-prd`), in `/opt/azagent`,
      registered in `library-web-prod`, running as `libadmin`, tagged
      `spacefinder` and `resources`
- [x] `libadmin` can write to `/var/www` on both servers
- [ ] Repository imported into Azure Repos
- [ ] `rsync` installed on both servers
- [ ] `library-web-prod`: approvers, branch control (`refs/heads/main`), and
      pipeline permissions limited to named pipelines
- [ ] `azure-pipelines.yml` on `main`, and the pipeline created
- [ ] If the data runs as a pipeline too: `spacefinder-secrets` variable
      group, and Contribute and Bypass policies for the build service on
      `main`
- [ ] A test merge to `main` approved and deployed, and checked at
      <https://spacefinder.leeds.ac.uk/>
- [x] Agent on the dev server (`lib-sc-dev`), registered in
      `library-web-dev`, running as `libadmin`, tagged `spacefinder` and
      `resources`
- [ ] `library-web-dev` branch control (`refs/heads/develop`), and a deploy
      stage for `develop` (see [The dev server](#the-dev-server))
