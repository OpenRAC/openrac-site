# Crow CI

The site's CI runs on [Crow CI](https://ci.openrac.dev). Every job is one step that runs
`.crow/scripts/ci.sh JOB` in a plain Ubuntu container. Tools (Node, Python, git, shellcheck) come
from `pixi.toml` at the versions `pixi.lock` pins. Images and the clone plugin are pinned by digest,
pixi by SHA-256.

## What runs when

| Event | What runs |
|---|---|
| Pull request | Nothing |
| Merge queue batch (push to `queue/main`) | `lint`, `test`, `news-check` |
| Cron `daily` | `mod-docs-sync`, `wayback` |
| Cron `weekly` | `news-collect` |
| Manual run | See below |

A batch runs only what its change needs. A batch that changes only `news/` or `*.md` skips
ESLint and `test`. `news-check` runs only when `news/` changed, and judges the reports with the
checker of the `main` commit the batch starts from.

Manual run variables:

| Variable | What it does |
|---|---|
| `ONLY` | Run only these checks, comma separated: `lint`, `test`, `news-check` |
| `MOD_DOCS=true` | Read the SDK's releases into `/mods/docs` now |
| `NEWS=true` | Collect the last finished week's facts now |
| `WAYBACK=true` | Save the site in the Wayback Machine now |

## Jobs

- `lint`: shellcheck of the CI scripts, then ESLint.
- `test`: unit tests, `npm audit`, then the browser tests. They build the site and read the
  fixture indexes, never the network. Playwright's Chromium is the one `package-lock.json` pins.
- `news-check`: the news tools' tests and every report.
- `mod-docs-sync`: rebuilds `mod-docs/data/` from OpenRAC's `sdk-v*` tags, runs the docs' tests,
  and pushes the data to `main`.
- `news-collect`: the last week's facts (public GitHub data, no AI), pushed to `main`.
- `wayback`: asks the Wayback Machine to save `/` and `/mods`. A refusal is not a failure.

The two data jobs commit as `openrac-ci` and push straight to `main`. The token goes to git in an
HTTP header from the environment, never in a URL, the git config or a command line.

## Set-up

### Crow

- Activate the repository. Not trusted. Timeout 60 minutes.
- Cron jobs on branch `main`: `daily` (for example `40 3 * * *`) and `weekly` (for example
  `15 0 * * 1`, Monday after midnight UTC).

### Secrets

| Secret | Events | Used by |
|---|---|---|
| `forgejo_repo_token` (organization) | cron, manual | `mod-docs-sync`, `news-collect`: the `openrac-ci` bot's token |
| `github_read_token` | cron, manual | `news-collect`: a GitHub token with no rights. It lifts the API limit |

No secret goes to pull requests or merge queue batches.

### Forgejo

- If `main` is protected, allow `openrac-ci` to push (the data jobs).
- The merge queue (`OpenRAC/merge-queue`) needs `OpenRAC/openrac-site` in the matrix of its
  `.crow/tick.yaml`, and `main` needs the required status `queue`.

### Caches

As in OpenRAC: a host folder mounted at `/ci-cache` (docker, podman) or `/var/cache/openrac-ci`
(local). pixi's tools, npm's downloads and Chromium go there.
