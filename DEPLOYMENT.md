# Deploying Spacefinder

How the built site gets from the repository onto the Apache servers, in two
ways:

- **[Method A: the server pulls](#method-a-the-server-pulls-the-build-branch)**
  the `build` or `build-dev` branch on a timer and copies it into place. This
  works today with GitHub, and works the same way with Azure DevOps.
- **[Method B: an Azure DevOps pipeline pushes](#method-b-an-azure-devops-pipeline-deploys-through-an-agent)**
  the build to the servers through an agent installed on each one. This is
  the recommended setup if the repository moves to Azure DevOps.

Both deploy the same files, so you can start with Method A and move to
Method B later, or use A on one server and B on another.

Contents:

1. [Weekly update](#weekly-update)
2. [What gets built](#what-gets-built)
3. [Setting up the web servers](#setting-up-the-web-servers-both-methods)
4. [Method A: the server pulls the build branch](#method-a-the-server-pulls-the-build-branch)
5. [Method B: an Azure DevOps pipeline deploys through an agent](#method-b-an-azure-devops-pipeline-deploys-through-an-agent)
6. [Moving the daily data jobs to Azure DevOps](#moving-the-daily-data-jobs-to-azure-devops)
7. [Choosing between the methods](#choosing-between-the-methods)
8. [Checklists](#checklists)

---

## Weekly update

Run `npm run weekly` on Monday mornings, on `main` with no uncommitted changes. It gets the data from its external sources (library and café opening hours, timetable links, scheduled changes from `_data/crontab.json`, OpenStreetMap, the buildings and the Sustainable Travel Map), commits it, builds and packages the site in `_builds/`, and pushes `main` (add `-- --no-push` not to). Then copy `_builds/spacefinder-build-latest.tar.gz` to `/tmp` on the server and run `/var/www/deployment/spacefinderDeploy.sh` there as root. `_scripts/weekly.sh` has the details, and keeps a log of each run in `_builds/`.

It loads rvm and nvm itself, so it can also be run from cron, e.g. at 7am on Mondays (it needs access to the GitHub remote to push):

```text
0 7 * * 1  /path/to/spacefinder.leeds.ac.uk/_scripts/weekly.sh
```

Visitors' browsers keep the data until Monday at 06:00 (`cacheRefresh` in `_data/config.yml`) or until a new build is deployed, so the new data reaches them as soon as it is deployed.

## What gets built

| Source branch | Jekyll config | Theme | Build branch | Server |
| --- | --- | --- | --- | --- |
| `develop` | `_config.yml,_config_dev.yml` | `uol-library/spacefinder@develop` | `build-dev` | dev-spacefinder.library.leeds.ac.uk |
| `main` | `_config.yml` | `uol-library/spacefinder` | `build` | spacefinder.leeds.ac.uk |

- The build is `bundle exec jekyll build` (`npm run build`, or
  `npm run dev:build` for the dev config). The output is the static site in
  `_site/`. The servers need nothing but Apache: no Ruby or Node.
- `remote_theme` downloads the theme from GitHub during the build, so the
  machine doing the build needs outbound access to github.com and
  codeload.github.com. If the theme moves off GitHub, the theme needs
  installing another way (as a gem, or a git submodule with `theme:`).
- At the moment, `.github/workflows/build.yml` (on `develop` only) does the
  build on GitHub Actions. It force-pushes `_site` to the build branch as a
  single commit called `Build <source commit>`, with no history: every build
  replaces the branch completely.
- Until `build.yml` is on `main`, the live site is still published by GitHub
  Pages from the root of `main`, and there is no `build` branch.

## Setting up the web servers (both methods)

### Apache

The site relies on its `.htaccess`:

- `DirectoryIndex index.html` needs `AllowOverride Indexes`.
- The rewrite to `index.html` for paths that don't exist (the app's
  `/spaces/<slug>` routes) needs `mod_rewrite` and `AllowOverride FileInfo`.
- The `AddType` lines (`.mjs`, `.geojson`, `.webmanifest` and others) need
  `mod_mime` and `AllowOverride FileInfo`. Without the `.mjs` type the app's
  JavaScript modules won't load.

An example virtual host for the dev server. The production one is the same,
with its own name and DocumentRoot:

```apache
<VirtualHost *:443>
    ServerName dev-spacefinder.library.leeds.ac.uk
    DocumentRoot /var/www/spacefinder-dev

    <Directory /var/www/spacefinder-dev>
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

    ErrorLog  ${APACHE_LOG_DIR}/spacefinder-dev-error.log
    CustomLog ${APACHE_LOG_DIR}/spacefinder-dev-access.log combined
</VirtualHost>
```

Enable the modules with `sudo a2enmod rewrite mime ssl` (Debian and Ubuntu),
or check they're loaded in `httpd.conf` (Red Hat).

### A deployment user

Whichever method is used, deployments should run as one dedicated user that
can write to the DocumentRoot and nothing else, never as root:

```bash
sudo useradd --system --create-home --home-dir /srv/deploy --shell /bin/bash deploy
sudo mkdir -p /var/www/spacefinder-dev
sudo chown deploy:deploy /var/www/spacefinder-dev
sudo chmod 755 /var/www/spacefinder-dev
```

Apache only needs to read the files. The rsync commands below don't copy
ownership, so new files belong to `deploy` and are world-readable (the
default umask of 022). If the servers use a stricter umask, add
`--chmod=D755,F644` to the rsync commands.

### Files on the server that aren't in the build

`rsync --delete` makes the DocumentRoot match the build exactly, so a page
removed from the site also disappears from the server. Anything kept in the
DocumentRoot that isn't part of the build (a server-specific `.htaccess`
include, a health check file, a `robots.txt` that differs on the dev
server) must be excluded from both deploys with `--exclude`, or it will be
deleted. It's simpler to keep such things in the virtual host instead.

---

## Method A: the server pulls the build branch

A script on the server, run every few minutes by a timer, fetches the build
branch and copies it to the DocumentRoot when it has changed. Nothing needs
to reach in to the server: it only makes outbound connections to the git
host.

### Why `git pull` doesn't work

Each build is a new commit with no parent, so it shares no history with the
previous one. `git pull` would refuse ("refusing to merge unrelated
histories") or try to merge two unrelated sites. The server must throw its
copy away and take the new one:

```bash
git fetch --depth 1 origin build-dev   # just the newest commit
git reset --hard FETCH_HEAD            # make the files match it exactly
git clean -fdx                         # remove anything left over
```

Old builds become unreachable objects, which `git gc` removes, so the
checkout stays the size of one build.

### Layout

```text
/srv/deploy/                    home of the deploy user
├── .ssh/spacefinder_deploy     private key for reading the repository (if SSH)
├── spacefinder-build-dev/      git checkout of build-dev (outside the DocumentRoot)
├── spacefinder-deploy.log      log of what was deployed
└── bin/spacefinder-deploy      the script below
/var/www/spacefinder-dev/       DocumentRoot: a copy of the checkout, without .git
```

The checkout is kept outside the DocumentRoot so `.git` is never served, and
so the site only changes when a complete build has been fetched.

### Read-only access to the repository

The server needs to read the repository and nothing else.

**While the repository is on GitHub:** use a deploy key, which gives access
to this one repository only.

```bash
sudo -u deploy ssh-keygen -t ed25519 -N '' -C "spacefinder deploy $(hostname)" \
    -f /srv/deploy/.ssh/spacefinder_deploy
sudo -u deploy cat /srv/deploy/.ssh/spacefinder_deploy.pub
```

Add the public key in GitHub: the repository's **Settings → Deploy keys →
Add deploy key**, with **Allow write access** left off. Then tell SSH to use
it, in `/srv/deploy/.ssh/config`:

```text
Host github.com
    IdentityFile ~/.ssh/spacefinder_deploy
    IdentitiesOnly yes
```

The repository URL is `git@github.com:uol-library/spacefinder.leeds.ac.uk.git`.

**On Azure DevOps:** there are no per-repository deploy keys. SSH keys and
personal access tokens (PATs) belong to a user, and give that user's access to
every repository they can read. So create a service account for
deployments, give it **Reader** access to just this project (or this
repository), and use one of:

- **An SSH key** added to the service account (**User settings → SSH public
  keys**). The URL is
  `git@ssh.dev.azure.com:v3/<organisation>/<project>/spacefinder.leeds.ac.uk`.
  Use `Host ssh.dev.azure.com` in the SSH config above. SSH keys don't expire,
  but some organisations turn SSH access off.
- **A PAT** for the service account with only the **Code (Read)** scope. The
  URL is `https://dev.azure.com/<organisation>/<project>/_git/spacefinder.leeds.ac.uk`.
  PATs last at most a year (less if the organisation's policy says so), so
  put a reminder in the calendar to renew it. Store it in the checkout's own
  config, readable only by `deploy`:

  ```bash
  cd /srv/deploy/spacefinder-build-dev
  B64=$(printf ':%s' "$PAT" | base64 -w0)
  git config http.extraHeader "Authorization: Basic $B64"
  chmod 600 .git/config
  ```

Either way, record which account the key or token belongs to, where it's
used, and when it expires.

### First checkout

```bash
sudo -u deploy git clone --depth 1 --single-branch --branch build-dev \
    git@github.com:uol-library/spacefinder.leeds.ac.uk.git \
    /srv/deploy/spacefinder-build-dev
```

(For a PAT, clone with `git -c http.extraHeader="Authorization: Basic $B64" clone ...`,
then set it in the checkout's config as shown above.)

On the production server, use `build` and `/srv/deploy/spacefinder-build`
instead.

### The deploy script

Save as `/srv/deploy/bin/spacefinder-deploy`, owned by `deploy`, mode 755.
The same script serves both servers: the branch and paths come from its
arguments.

```bash
#!/bin/bash
# Deploys the newest build of Spacefinder if it has changed.
#   spacefinder-deploy <branch> <checkout> <document root>
#   spacefinder-deploy build-dev /srv/deploy/spacefinder-build-dev /var/www/spacefinder-dev
# Add --force as a fourth argument to copy the files even if the build hasn't changed.
set -euo pipefail

BRANCH=${1:?branch}
SRC=${2:?checkout directory}
DEST=${3:?document root}
FORCE=${4:-}
LOG=/srv/deploy/spacefinder-deploy.log

log() { echo "$(date -Is) [$BRANCH] $*" >> "$LOG"; }

# Only one deploy at a time (a slow fetch could overlap the next timer run)
exec 9>"$SRC.lock"
flock -n 9 || exit 0

cd "$SRC"
if ! git fetch --quiet --depth 1 origin "$BRANCH" 2>>"$LOG"; then
    log "fetch failed"
    exit 1
fi

NEW=$(git rev-parse FETCH_HEAD)
OLD=$(git rev-parse HEAD)
if [ "$NEW" = "$OLD" ] && [ "$FORCE" != --force ]; then
    exit 0
fi

git reset --quiet --hard FETCH_HEAD
git clean --quiet -fdx

# Stop if the build looks broken, rather than replacing a working site
if [ ! -s index.html ] || [ ! -f .htaccess ]; then
    log "build $NEW has no index.html or .htaccess: not deployed"
    exit 1
fi

rsync -a --delete --exclude .git --exclude '*.lock' "$SRC"/ "$DEST"/

# The build commit's message is "Build <source commit>"
log "deployed $(git log -1 --format='%h %s (%ci)')"

# Old builds are unreachable now: remove them so the checkout stays small
git reflog expire --expire=now --all
git gc --quiet --prune=now
```

Run it once by hand to check it works:

```bash
sudo -u deploy /srv/deploy/bin/spacefinder-deploy build-dev \
    /srv/deploy/spacefinder-build-dev /var/www/spacefinder-dev --force
tail /srv/deploy/spacefinder-deploy.log
```

### Running it on a timer

**With a systemd timer** (preferred: logs go to the journal as well, and runs
can't overlap):

`/etc/systemd/system/spacefinder-deploy.service`

```ini
[Unit]
Description=Deploy the latest Spacefinder build
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
User=deploy
ExecStart=/srv/deploy/bin/spacefinder-deploy build-dev /srv/deploy/spacefinder-build-dev /var/www/spacefinder-dev
```

`/etc/systemd/system/spacefinder-deploy.timer`

```ini
[Unit]
Description=Check for a new Spacefinder build every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
RandomizedDelaySec=30

[Install]
WantedBy=timers.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now spacefinder-deploy.timer
systemctl list-timers spacefinder-deploy.timer      # when it runs next
journalctl -u spacefinder-deploy.service -n 20      # what happened
```

**Or with cron**, in the `deploy` user's crontab (`sudo crontab -u deploy -e`):

```text
*/5 * * * * /srv/deploy/bin/spacefinder-deploy build-dev /srv/deploy/spacefinder-build-dev /var/www/spacefinder-dev
```

Five minutes is a reasonable interval. Each check is one small `git fetch`
that downloads nothing when there's no new build.

### Deploying straight away

Changes go live within the timer interval. To deploy at once, run the script
by hand with `sudo -u deploy`, or `sudo systemctl start spacefinder-deploy.service`.

Instant deploys could be triggered by a webhook from the git host, but that
needs something on the server listening to the internet, which a timer
avoids. It's usually not worth it.

### Going back to an earlier version

The build branch only ever holds the newest build, so there's nothing on the
server to go back to. To roll back, build an earlier version of the site:

- Revert the bad commit on `develop` or `main` and push. The build and the
  timer do the rest. This is the normal way.
- In an emergency, take a copy of the DocumentRoot before risky changes
  (`cp -a /var/www/spacefinder /var/www/spacefinder.previous`), and copy it
  back, stopping the timer first so it isn't overwritten.

If rollbacks on the server become important, the script can be changed to
keep each build in its own directory (`releases/<build commit>`) with the
DocumentRoot as a symlink to the current one. Switching the link is then
both instant and reversible.

### Monitoring

- `tail /srv/deploy/spacefinder-deploy.log` shows each deployment and the
  source commit it came from, and any failed fetches.
- A failed fetch leaves the site as it was, so the usual sign of trouble is
  the site not changing. Compare the latest `Build <commit>` in the log with
  the latest commit on the source branch.
- If the key or PAT stops working (removed, or the PAT expired), every run
  logs `fetch failed`.

---

## Method B: an Azure DevOps pipeline deploys through an agent

An Azure Pipelines pipeline, started by a push, builds the site and then
deploys it to the servers itself. Each server runs a small Azure Pipelines
agent, which connects out to Azure DevOps and waits for deployment jobs.

> This section describes Azure DevOps as documented by Microsoft for YAML
> pipelines and Environments. Check the details (especially the agent's
> network requirements and registration) against the current documentation
> when setting it up: <https://learn.microsoft.com/azure/devops/pipelines/process/environments-virtual-machines>.

### How the pieces fit

- **Pipeline:** `azure-pipelines.yml` in the repository. It has a build
  stage and a deploy stage.
- **Build stage:** runs on a Microsoft-hosted agent (a fresh virtual machine
  each time). It builds the site and saves `_site` as a pipeline artifact,
  which Azure DevOps keeps with the pipeline run.
- **Environment:** a named deployment target in the Azure DevOps project,
  e.g. `library-web-dev` and `library-web-prod`. It holds the servers (as
  "virtual machine resources"), the checks that must pass before a deploy
  (approvals, branch restrictions), and the history of what was deployed
  where.
- **Agent:** installed on each server when it's added to an Environment.
  It runs as a service, as the `deploy` user, and only makes outbound HTTPS
  connections to Azure DevOps. Nothing needs to reach in to the server, and
  the server needs no repository credentials.
- **Deploy stage:** a deployment job targeting an Environment. It runs on
  the server's agent, which downloads the artifact and rsyncs it into the
  DocumentRoot.

### What the servers need

- A Linux distribution supported by the agent (current Ubuntu, Debian and
  Red Hat releases are), with `rsync` installed.
- Outbound HTTPS (port 443) to Azure DevOps. The main addresses are
  `dev.azure.com`, `*.dev.azure.com`, `login.microsoftonline.com`,
  `*.vsassets.io`, `*.visualstudio.com` and the agent download host
  `download.agent.dev.azure.com`. Microsoft keeps the full list in
  "Allowed IP addresses and domain URLs" in the Azure DevOps documentation.
  If the servers use a web proxy, the agent can be configured with it
  (`./config.sh --proxyurl`).
- The `deploy` user from [above](#a-deployment-user), which the agent runs
  as.
- Someone with sudo on the server to register the agent once.

### Creating the Environments

In the Azure DevOps project, under **Pipelines → Environments → New
environment**:

1. Create `library-web-dev` and `library-web-prod`, choosing **Virtual
   machines** as the resource.
2. Name them after the servers rather than this site. Every site deployed to
   these servers can then use the same Environments, agents and approvals
   (see [Using the agent for other sites](#using-the-agent-for-other-sites)).

### Registering each server

1. Open the Environment, then **Add resource → Virtual machines → Linux**.
   Azure DevOps shows a registration script to copy. It downloads the agent,
   registers it in the Environment and installs it as a service. It
   authenticates with a personal access token: read the page and the
   script to see which token it uses, and don't keep the script after use.
2. On the server, run the script as the `deploy` user, from the directory
   the agent should live in:

   ```bash
   sudo mkdir -p /opt/azagent && sudo chown deploy:deploy /opt/azagent
   cd /opt/azagent
   sudo -u deploy bash ./register.sh     # the script copied from Azure DevOps
   ```

   The service install step needs sudo. If the script installs the service
   to run as root, reinstall it as `deploy`:

   ```bash
   cd /opt/azagent
   sudo ./svc.sh stop
   sudo ./svc.sh uninstall
   sudo ./svc.sh install deploy
   sudo ./svc.sh start
   ```

3. When it asks for **tags**, give the server tags that describe it, such as
   `apache` and `spacefinder`. Deployments can target servers by tag.
4. The server appears under the Environment's **Resources** tab. Check it
   shows as online.

The agent updates itself when Azure DevOps releases new versions. Check it's
still online after server upgrades or network changes. `sudo ./svc.sh status`
in `/opt/azagent` shows the service.

### Checks on the Environments

In each Environment, under **⋯ → Approvals and checks**:

- **library-web-prod:**
  - **Approvals:** one or more people must approve before anything deploys
    to production. Approvers get an email and approve in the pipeline run.
  - **Branch control:** only allow `refs/heads/main`. Then nothing built
    from another branch can be deployed to production, even if a pipeline
    is changed to try.
- **library-web-dev:** usually no approval, so `develop` deploys as soon as
  it's built. A branch control check for `refs/heads/develop` is still
  worth adding.

And under **⋯ → Security → Pipeline permissions**, allow only the pipelines
that should deploy here, rather than "all pipelines". The first run of a new
pipeline also asks someone to permit it to use the Environment.

### Repository permissions for the pipeline

Each project has a build service identity, called `<Project> Build Service
(<organisation>)`, which pipelines use to read and write the repository.

- Reading the repository needs nothing extra.
- Only if the pipeline also pushes the build branches (optional, see
  [below](#keeping-the-build-branches-optional)): in **Project settings →
  Repositories → spacefinder.leeds.ac.uk → Security**, give the build
  service **Contribute** and **Force push (rewrite and destroy history)**,
  ideally on just the `build` and `build-dev` branches (set them on each
  branch's own Security page).

### The pipeline

Save as `azure-pipelines.yml` at the root of the repository, on both `main`
and `develop` (Azure Pipelines reads the file from the branch being built),
then in Azure DevOps create a pipeline from it: **Pipelines → New pipeline →
Azure Repos Git → spacefinder.leeds.ac.uk → Existing Azure Pipelines YAML
file**.

```yaml
# Builds Spacefinder and deploys it to the web servers.
#   develop -> library-web-dev  (with _config_dev.yml)
#   main    -> library-web-prod (after approval)
# Pushes to other branches build nothing. Pushes by the daily data
# pipelines start this pipeline too, so the site is rebuilt with the new data.

trigger:
  batch: true                 # if several pushes arrive during a run, build once for all of them
  branches:
    include: [main, develop]
  paths:
    exclude:
      - README.md
      - TODO.md
      - DEPLOYMENT.md

pr: none                      # Azure Repos uses branch policies for PR builds instead

variables:
  ${{ if eq(variables['Build.SourceBranch'], 'refs/heads/main') }}:
    jekyllConfig: _config.yml
    buildBranch: build
  ${{ else }}:
    jekyllConfig: _config.yml,_config_dev.yml
    buildBranch: build-dev
  BUNDLE_PATH: $(Pipeline.Workspace)/bundle
  BUNDLE_DEPLOYMENT: 'true'

stages:
  - stage: Build
    jobs:
      - job: Jekyll
        pool:
          vmImage: ubuntu-latest
        # Ruby 3.1, as on GitHub Actions. github-pages 228 predates Ruby 3.3,
        # so a fixed version is safer than whatever the hosted image has.
        container: ruby:3.1-bookworm
        steps:
          - checkout: self
            fetchDepth: 1

          - task: Cache@2
            displayName: Cache gems
            inputs:
              key: 'gems | "$(Agent.OS)" | ruby3.1 | Gemfile.lock'
              path: $(BUNDLE_PATH)

          - script: bundle install --jobs 4
            displayName: Install gems

          - script: bundle exec jekyll build --config $(jekyllConfig)
            displayName: Build with $(jekyllConfig)
            env:
              JEKYLL_GITHUB_TOKEN: $(githubToken)   # optional, see below

          - script: test -s _site/index.html && test -f _site/.htaccess
            displayName: Check the build looks complete

          - publish: _site
            artifact: site
            displayName: Save the site as an artifact

  - stage: DeployDev
    displayName: Deploy to dev
    dependsOn: Build
    condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/develop'))
    jobs:
      - deployment: Deploy
        environment:
          name: library-web-dev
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
                    rsync -a --delete "$(Pipeline.Workspace)/site/" /var/www/spacefinder-dev/
                    echo "Deployed $(Build.SourceVersion) from $(Build.SourceBranchName)"
                  displayName: Copy the site to the DocumentRoot

  - stage: DeployProd
    displayName: Deploy to production
    dependsOn: Build
    condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/main'))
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
                - script: |
                    set -e
                    rsync -a --delete "$(Pipeline.Workspace)/site/" /var/www/spacefinder/
                    echo "Deployed $(Build.SourceVersion) from $(Build.SourceBranchName)"
                  displayName: Copy the site to the DocumentRoot
```

Notes on the pipeline:

- **Container job:** the build runs inside the official `ruby:3.1` Docker
  image on the hosted agent, so the Ruby version doesn't change when
  Microsoft updates its images. If containers aren't allowed in the
  organisation, drop the `container:` line and add a `UseRubyVersion@0` task
  with `versionSpec: '3.1'`, though the hosted images may no longer include
  Ruby 3.1.
- **Gem cache:** the `Cache@2` task saves the installed gems between runs,
  keyed on `Gemfile.lock`, which takes a minute or so off each build.
- **`JEKYLL_GITHUB_TOKEN`:** the `github-pages` gem asks the GitHub API for
  repository information during the build. Without a token this is
  rate-limited, and the build occasionally prints warnings (or, rarely,
  fails) because of it. If that happens, create a GitHub token with no
  scopes, store it as a secret pipeline variable called `githubToken`, and
  the line above passes it to Jekyll. Otherwise delete the `env:` lines.
- **Tags:** `tags: spacefinder` deploys only to servers in the Environment
  with that tag, so other servers can be added for other sites. If every
  server in the Environment should get the site, remove the `tags:` line.
- **Several servers:** if an Environment has more than one server with the
  tag, the deploy runs on each in turn. `strategy: rolling` can control how
  many at once.
- **What's deployed where:** each Environment's **Deployments** tab lists
  every deployment, with the run, the commit and who approved it.

### Keeping the build branches (optional)

The artifacts make the build branches unnecessary, but they're useful as a
record of what was deployed, a way to compare one build with the next
(`git diff build-dev@{1} build-dev` on a machine that has fetched both), and
a fallback for [Method A](#method-a-the-server-pulls-the-build-branch). To
keep them, give the build service the
[permissions above](#repository-permissions-for-the-pipeline), add
`persistCredentials: true` to the build job's `checkout` step, and add this
step to the end of the build job, after the `publish` step:

```yaml
          - script: |
              set -e
              cd _site
              git init -q -b "$(buildBranch)"
              git config user.name "Azure Pipelines"
              git config user.email "pipelines@noreply"
              git add -A
              git commit -q -m "Build $(Build.SourceVersion)"
              git -c http.extraHeader="Authorization: Bearer $(System.AccessToken)" \
                  push --force "$(Build.Repository.Uri)" "HEAD:refs/heads/$(buildBranch)"
            displayName: Replace the $(buildBranch) branch with this build
```

The push uses the pipeline's own token, `System.AccessToken`. The trigger
only includes `main` and `develop`, so pushing `build` or `build-dev`
doesn't start the pipeline again.

### Rolling back a deployment

Open an earlier successful run of the pipeline and choose **Rerun** on its
deploy stage. It deploys that run's artifact again, so there's no need to
rebuild. Production still asks for approval. Artifacts are kept as long as
the project's retention policy keeps runs (**Project settings → Pipelines →
Settings**), 30 days by default. Mark a run **Retain** to keep it longer.

### Using the agent for other sites

- An Environment belongs to the Azure DevOps project, not a repository, so
  **any pipeline in the project**, whichever repository it builds (an
  Azure Repos one, or a GitHub one through a service connection), can deploy
  through the same agents once it's allowed in the Environment's pipeline
  permissions. Each site's pipeline then rsyncs into its own DocumentRoot.
- **Other projects** can't use the Environment. Registering the server in an
  Environment in another project installs a second agent on it (another
  directory and service), which works but is one more thing to keep
  running. Deployment pools (with classic deployment groups) can be shared
  between projects at the organisation level, but they're the older approach
  and work less well with YAML pipelines.
- Jobs on one agent run one at a time, so two sites deploying at once just
  queue.
- **Security.** A deployment job runs whatever its pipeline's YAML says, as
  the agent's user, so anyone who can change an allowed pipeline can run
  commands on the server. Keep it contained:
  - the agent runs as `deploy`, not root;
  - `deploy` can write only to the DocumentRoots it deploys;
  - if it must reload Apache, allow just that command in
    `/etc/sudoers.d/deploy`
    (`deploy ALL=(root) NOPASSWD: /usr/bin/systemctl reload apache2`);
  - Environments allow named pipelines only, and production has approvals and
    branch control;
  - branch policies on `main` (required reviewers) stop a pipeline change
    reaching production without review.
- If other teams' sites share these servers, agree with whoever runs the
  servers whether they should all deploy through one agent account, or have
  separate users and agents.

### If the agent can't be installed

If central IT won't allow an agent on the servers, keep the pipeline's build
stage, push the build branches as [described above](#keeping-the-build-branches-optional),
drop the deploy stages, and use [Method A](#method-a-the-server-pulls-the-build-branch)
on the servers with an Azure DevOps SSH key or PAT.

A third option, deploying over SSH from the hosted agent with the
**Copy Files Over SSH** task, needs the servers to accept SSH from
Microsoft's (changing) range of addresses, which university firewalls
usually block. It's not recommended.

---

## Moving the daily data jobs to Azure DevOps

The GitHub Actions workflows that update the data (`cronUpdates.yml`,
`getOpeningHoursLibCal.yml`, `updateOpeningHoursLibCal.yml`,
`manually-update-hours-from-libcal-api.yml`, `concat.yml`) commit to the
repository, which then needs rebuilding. In Azure DevOps they become
separate pipelines.

An example, `pipelines/libcal-hours.yml`, covering
`getOpeningHoursLibCal.yml` and `updateOpeningHoursLibCal.yml`:

```yaml
# Gets opening hours from the LibCal API and updates the spaces, daily.
trigger: none
pr: none

schedules:
  - cron: '10 4 * * *'          # UTC, as on GitHub
    displayName: Daily
    branches:
      include: [main]           # and develop, if it should get daily data too
    always: true                # run even when nothing has been pushed

pool:
  vmImage: ubuntu-latest

variables:
  - group: spacefinder-secrets  # holds LIBCAL_CLIENT_SECRET, marked secret

steps:
  - checkout: self
    persistCredentials: true

  - task: NodeTool@0
    inputs:
      versionSpec: '20.x'

  - script: |
      set -e
      npm ci
      npm run getHours
      npm run updateHours
      npm run concat
    env:
      CLIENT_SECRET: $(LIBCAL_CLIENT_SECRET)   # secrets must be mapped explicitly
    displayName: Update opening hours

  - script: |
      set -e
      git config user.name "Azure Pipelines"
      git config user.email "pipelines@noreply"
      git add --all
      if git diff --cached --quiet; then echo "No changes"; exit 0; fi
      git commit -m "[bot] Library opening hours updated from LibCal"
      git push origin HEAD:$(Build.SourceBranchName)
    displayName: Commit and push any changes
```

Notes:

- **Rebuilding after the data changes:** a push made with the pipeline's own
  token does start other pipelines' CI triggers in Azure DevOps (unlike
  `GITHUB_TOKEN` on GitHub), so the build pipeline runs by itself after a
  data commit. There's no need for the `workflow_run` trigger. The data
  pipeline has `trigger: none`, so its own push doesn't start it again.
  Don't add `[skip ci]` to its commit messages, or the site won't rebuild.
- **Several data jobs at nearly the same time:** the build pipeline's
  `batch: true` builds once for pushes that arrive while it's running.
  Combining the daily jobs into one pipeline with several steps would
  give one commit and one build a day.
- **Secrets:** create a variable group (**Pipelines → Library → + Variable
  group**) called `spacefinder-secrets`, add `LIBCAL_CLIENT_SECRET`, and
  click the padlock to make it secret. Secret variables aren't passed to
  scripts unless mapped with `env:` as above.
- **Pushing to a protected branch:** if `main` has branch policies (such as
  required reviewers), the build service needs **Bypass policies when
  pushing** on `main`, or the data commits will be refused. Give it
  **Contribute** too.
- **Scheduled branches:** a schedule runs on the branches listed under its
  `branches:`, reading the YAML from each of those branches. A schedule only
  takes effect once the YAML is on that branch.
- **Node:** the workflows use Node 16 and 18, which are out of support. The
  scripts use the built-in `fetch`, so Node 18 or later is required. The
  example uses Node 20.
- **Manual runs:** any pipeline can be run by hand with **Run pipeline**,
  which replaces `workflow_dispatch` (`concat.yml` and
  `manually-update-hours-from-libcal-api.yml`). Give those pipelines
  `trigger: none` and no `schedules:`.

---

## Choosing between the methods

| | Method A: the server pulls | Method B: the agent deploys |
| --- | --- | --- |
| Works with | GitHub now, Azure DevOps later | Azure DevOps |
| On the server | a script, a timer, a read-only key or PAT | the Azure Pipelines agent service |
| Network | outbound to the git host | outbound HTTPS to Azure DevOps |
| Time to go live | up to the timer interval (5 minutes) | as soon as the build finishes |
| Production approvals | none (merging to `main` is the approval) | approval and branch checks on the Environment |
| Deployment history | the log file on the server | each Environment's Deployments tab, linked to runs and commits |
| Rollback | revert and rebuild | rerun an earlier run's deploy stage |
| Failure visibility | the log file; the site just stops changing | the pipeline run fails, and Azure DevOps emails the person who pushed |
| Credentials to renew | the PAT (yearly) if using one | the agent's registration doesn't expire |
| Reuse for other sites | a script and timer per site | the same agents and Environments |

Recommendation: use Method A now to get the dev server working again from
`build-dev` on GitHub. When the repository moves to Azure DevOps, set up
Method B, keeping the build branches pushed so Method A remains a fallback.

---

## Checklists

### Method A, per server

- [ ] Apache virtual host with `AllowOverride FileInfo Indexes`,
      `mod_rewrite`, `mod_mime`, TLS
- [ ] `deploy` user, owning the DocumentRoot
- [ ] Read-only key (GitHub deploy key, or Azure DevOps service account SSH
      key or PAT), recorded with its owner and expiry
- [ ] Shallow clone of `build-dev` (dev) or `build` (production) in
      `/srv/deploy`
- [ ] `/srv/deploy/bin/spacefinder-deploy` installed and run once with
      `--force`
- [ ] systemd timer (or cron) enabled
- [ ] A test change pushed, and seen on the server within five minutes

### Method B, once per project

- [ ] Repository imported into Azure Repos
- [ ] `library-web-dev` and `library-web-prod` Environments created
- [ ] Production: approvers and branch control (`refs/heads/main`)
- [ ] Each Environment's pipeline permissions limited to named pipelines
- [ ] `azure-pipelines.yml` on `main` and `develop`, and the pipeline created
- [ ] If keeping the build branches: Contribute and Force push for the build
      service on `build` and `build-dev`
- [ ] Data pipelines created, `spacefinder-secrets` variable group,
      Contribute and Bypass policies for the build service on `main`
- [ ] GitHub Actions workflows removed (or the GitHub repository archived)
      so the two systems don't both commit data

### Method B, per server

- [ ] Apache virtual host and `deploy` user as for Method A
- [ ] `rsync` installed
- [ ] Outbound HTTPS to Azure DevOps allowed (and proxy configured if needed)
- [ ] Agent registered in the right Environment with the right tags,
      running as `deploy`, showing online
- [ ] A test push to `develop` deployed to dev; a test merge to `main`
      approved and deployed to production
