#!/usr/bin/env bash
# The jobs of the Crow workflows (.crow/*.yaml). Each workflow step runs one job: every Docker step
# is a new container. Each job first installs its tools from pixi (lib.sh).
#
#   .crow/scripts/ci.sh JOB
#
# Checks: lint, test, news-check. Data the site builds from: mod-docs-sync, news-collect.
# Archive: wayback.
#
# What starts a run (pull requests run nothing; .crow/README.md):
#   push to queue/main   a merge queue batch: the checks its change needs
#   cron "daily"         mod-docs-sync, wayback
#   cron "weekly"        news-collect
#   manual               ONLY, MOD_DOCS, NEWS, WAYBACK
set -euo pipefail

job=${1:?usage: ci.sh JOB}

# shellcheck source=.crow/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

event=${CI_PIPELINE_EVENT:-manual}
branch=${CI_COMMIT_BRANCH:-}

# --- what the run is for ---

batch() { [ "$event" = push ] && [[ $branch == queue/* ]]; }

# The main commit a batch starts from: the merge queue puts one merge per pull request on it.
batch_base() {
    local sha=HEAD
    while git log -1 --format=%s "$sha" | grep -Eq "^Merge pull request '.*' \(#[0-9]+\) from .+ into main$" \
        && git rev-parse -q --verify "$sha^2" > /dev/null; do
        sha=$(git rev-parse "$sha^1")
    done
    git rev-parse "$sha"
}

# Whether a batch changes a file outside the paths (shell patterns); always true outside a batch.
# Needs git: call it after setup_pixi.
touches_other_than() {
    batch || return 0
    local file pattern
    while IFS= read -r file; do
        for pattern in "$@"; do
            # shellcheck disable=SC2053
            [[ $file == $pattern ]] && continue 2
        done
        return 0
    done < <(git diff --name-only "$(batch_base)" HEAD)
    return 1
}

# Whether a batch changes a file under one of the paths; always true outside a batch.
touches() {
    batch || return 0
    local file pattern
    while IFS= read -r file; do
        for pattern in "$@"; do
            # shellcheck disable=SC2053
            [[ $file == $pattern ]] && return 0
        done
    done < <(git diff --name-only "$(batch_base)" HEAD)
    return 1
}

# Commits what changed under PATH as the openrac-ci bot and pushes it to main. Only the token
# signs in, in an HTTP header from the environment: never in a URL, the git config or argv.
publish() {
    local path=$1 message=$2 header try
    git add -- "$path"
    if git diff --cached --quiet; then
        say "nothing new"
        return 0
    fi
    : "${FORGEJO_REPO_TOKEN:?the secret forgejo_repo_token is missing}"
    git -c user.name=openrac-ci -c user.email=openrac-ci@openrac.dev commit -q -m "$message"
    header="Authorization: Basic $(printf 'ci:%s' "$FORGEJO_REPO_TOKEN" | base64 -w0)"
    for try in 1 2 3; do
        # A commit on main since the clone: put this one on top and try again.
        if GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=http.extraHeader GIT_CONFIG_VALUE_1="$header" \
            git pull -q --rebase origin main \
            && GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=http.extraHeader GIT_CONFIG_VALUE_1="$header" \
                git push -q origin HEAD:main; then
            say "pushed: $message"
            return 0
        fi
        sleep $((try * 15))
    done
    echo "could not push to main" >&2
    exit 1
}

# --- checks ---

job_lint() {
    setup_pixi
    say "the CI's scripts (shellcheck)"
    shellcheck -x .crow/scripts/*.sh scripts/*.sh
    touches_other_than 'news/*' '*.md' || { say "only news or docs changed: ESLint not needed"; return 0; }
    retry npm ci --no-audit --no-fund
    say "ESLint"
    npm run lint
}

job_test() {
    setup_pixi
    touches_other_than 'news/*' '*.md' || { say "only news or docs changed: not needed"; return 0; }
    retry npm ci --no-audit --no-fund
    say "unit tests"
    npm test
    python3 -m unittest discover -s mod-docs/tools
    say "known holes in what the site runs (npm audit)"
    retry npm audit --omit=dev --audit-level=high
    say "a headless Chromium"
    export PLAYWRIGHT_BROWSERS_PATH=$cache/ms-playwright
    lock_cache
    retry timeout 300 npx playwright install chromium
    unlock_cache
    # A plain container lacks the browser's system libraries; only root can add them.
    # Not a pipe into grep -q: with pipefail, find's own exit status would hide a match.
    local libs
    libs=$(find "$PLAYWRIGHT_BROWSERS_PATH" -type f \( -name chrome -o -name chrome-headless-shell -o -name headless_shell \) \
        -exec ldd {} + 2> /dev/null) || true
    if [[ $libs == *'not found'* ]]; then
        retry timeout 600 npx playwright install-deps chromium
    fi
    say "browser tests (they build the site first)"
    npm run test:e2e
}

# The news reports, judged by the checker of the main commit the batch starts from: a pull
# request cannot change the rules it is judged by.
job_news_check() {
    setup_pixi
    touches 'news/*' || { say "news not changed: not needed"; return 0; }
    say "the news tools"
    python3 -m unittest discover -s news/tools/tests
    say "the reports"
    local base
    base=$(if batch; then batch_base; else git rev-parse HEAD; fi)
    rm -rf "$out/base"
    mkdir -p "$out/base"
    if git cat-file -e "$base:news/tools/check.py" 2> /dev/null; then
        git archive "$base" news/tools | tar -x -C "$out/base"
        python3 "$out/base/news/tools/check.py" --root news
    else
        # The change that first adds the news: there are no rules on main yet.
        python3 news/tools/check.py --root news
    fi
}

# --- data the site builds from ---

# /mods/docs in step with the mod SDK: every sdk-v* release of OpenRAC is a version in the docs.
job_mod_docs_sync() {
    setup_pixi
    say "the docs' data from the SDK's releases"
    python3 -m unittest discover -s mod-docs/tools
    retry python3 mod-docs/tools/build.py
    say "the manifest builder against the new release's test cases"
    retry npm ci --no-audit --no-fund
    node --test "src/lib/modDocs/*.test.ts"
    publish mod-docs/data "chore(mod-docs): SDK releases up to $(python3 -c "import json; print(json.load(open('mod-docs/data/index.json'))['latest'])")"
}

# The last finished week's facts (public GitHub data only, no AI), for the news pages.
job_news_collect() {
    setup_pixi
    say "the week's facts"
    GITHUB_TOKEN=${GITHUB_READ_TOKEN:-} retry python3 news/tools/snapshot.py
    publish news/data "chore(news): facts up to $(date -u -d yesterday +%F)"
}

# --- archive ---

job_wayback() {
    bootstrap_download_tools
    say "openrac.dev in the Wayback Machine"
    # The archive often turns a request away; the next day's run tries again, so that is no failure.
    bash scripts/wayback_snapshot.sh https://openrac.dev/ https://openrac.dev/mods \
        || say "the Wayback Machine did not take every page (above); tomorrow's run tries again"
}

case $job in
    lint) job_lint ;;
    test) job_test ;;
    news-check) job_news_check ;;
    mod-docs-sync) job_mod_docs_sync ;;
    news-collect) job_news_collect ;;
    wayback) job_wayback ;;
    *) echo "no such job: $job" >&2; exit 2 ;;
esac
