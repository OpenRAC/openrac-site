#!/usr/bin/env bash
# What the Crow scripts share (ci.sh): the checkout, the cache folder and the tools from pixi.
# Sourced, never run. A trimmed copy of openrac-mods' .crow/scripts/lib.sh (Linux only): keep the
# shared parts alike. Each Crow step is a new shell, so what one step learns goes to
# .crow-out/env.sh (remember) and the next step reads it back.
# shellcheck disable=SC2034

# The clone step may run as another user than the job, and git refuses such a checkout. For this
# process only: nothing goes into the agent user's git config.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
out=$root/.crow-out
mkdir -p "$out"
touch "$out/env.sh"
# shellcheck source=/dev/null
. "$out/env.sh"
cd "$root" || exit 1

# Downloads kept between runs on the agent's own disk: a folder the owner mounts into the
# containers at /ci-cache, or /var/cache/openrac-ci on a local agent. Without one they stay in the
# workspace and go with it.
cache=$root/.crow-cache
for dir in /ci-cache /var/cache/openrac-ci; do
    if [ -d "$dir" ] && [ -w "$dir" ]; then
        cache=$dir/openrac-site
        break
    fi
done
mkdir -p "$cache"
unset dir

pixi_version=0.86.0
pixi_sha256=2cc953162d7e5d2023d2063743c7c7a1a1f3230d603e25203943246309803479

# A line that stands out in the log: the time, then what starts.
say() { printf '\n== %s  %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# The step's last line says how it ended; a failure names the command and line.
step_started=$(date +%s) failed_command='' failed_at=''
step_ended() {
    local status=$1 took
    took=$(( $(date +%s) - step_started ))
    if [ "$status" = 0 ]; then
        printf '\n== %s  done in %dm %ds\n' "$(date -u +%H:%M:%S)" $((took / 60)) $((took % 60))
        return
    fi
    printf '\n== %s  FAILED (exit %s) after %dm %ds' "$(date -u +%H:%M:%S)" "$status" $((took / 60)) $((took % 60))
    if [ -z "$failed_command" ]; then printf '\n'; return; fi
    printf ': %s (%s)\n' "$failed_command" "$failed_at"
    df -h "$root" "$cache" 2> /dev/null | awk 'NR == 1 || !seen[$0]++' || true
    free -m 2> /dev/null | head -2 || true
}
set -o errtrace
trap 'failed_command=$BASH_COMMAND failed_at="${BASH_SOURCE[0]##*/}:$LINENO"' ERR
trap 'step_ended $?' EXIT

# A network command, tried three times, 10 and 30 seconds apart.
retry() {
    local wait
    for wait in 10 30; do
        "$@" && return 0
        echo "failed, again in ${wait}s: $*" >&2
        sleep "$wait"
    done
    "$@" && return 0
    echo "failed three times: $*" >&2
    return 1
}

# Runs of one agent may share the cache at the same time: one at a time fills it.
lock_cache() {
    exec {cache_lock}> "$cache/.cache.lock"
    flock "$cache_lock"
}
unlock_cache() { exec {cache_lock}>&-; }

remember() {
    printf 'export %s=%q\n' "$1" "$2" >> "$out/env.sh"
    export "$1=$2"
}

# curl and certificates to fetch pixi with. A plain Ubuntu image has neither; it is a throwaway
# container, so apt adds them there.
bootstrap_download_tools() {
    if command -v curl > /dev/null && command -v flock > /dev/null \
        && { [ -s /etc/ssl/certs/ca-certificates.crt ] || [ -s /etc/pki/tls/certs/ca-bundle.crt ]; }; then
        return 0
    fi
    if [ "$(id -u)" = 0 ] && command -v apt-get > /dev/null; then
        DEBIAN_FRONTEND=noninteractive apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends curl ca-certificates util-linux > /dev/null
    else
        echo "missing on this machine: curl, flock or the system's CA certificates" >&2
        exit 1
    fi
}

# The tools from pixi.lock (node, Python, git, shellcheck), kept in the cache folder, one folder per
# pixi.lock; the three newest stay. Nothing is installed on the machine itself.
setup_pixi() {
    local dir=$cache/pixi-$pixi_version envs key asset=pixi-x86_64-unknown-linux-musl.tar.gz
    say "tools from pixi.lock"
    [ "$(uname -sm)" = "Linux x86_64" ] || { echo "pixi.toml has no environment for $(uname -sm)" >&2; exit 1; }
    bootstrap_download_tools
    export PIXI_NO_TELEMETRY=1 PIXI_HOME=$cache/pixi-home PIXI_CACHE_DIR=$cache/rattler
    key=$(sha256sum pixi.lock | cut -c1-16)
    envs=$cache/pixi-envs/$key
    lock_cache
    if [ ! -x "$dir/pixi" ]; then
        mkdir -p "$dir"
        curl -sSfL --retry 5 --retry-delay 5 --connect-timeout 20 -o "$dir/$asset" \
            "https://github.com/prefix-dev/pixi/releases/download/v$pixi_version/$asset"
        echo "$pixi_sha256  $dir/$asset" | sha256sum -c --quiet
        tar -xzf "$dir/$asset" -C "$dir"
        rm "$dir/$asset"
    fi
    mkdir -p "$PIXI_HOME" "$envs"
    printf 'detached-environments = "%s"\n' "$envs" > "$PIXI_HOME/config.toml"
    if ! retry "$dir/pixi" install --locked --quiet; then
        echo "pixi could not install pixi.lock's packages. If it says pixi.lock is not up to date, run \`pixi lock\` and commit pixi.lock." >&2
        exit 1
    fi
    touch "$envs"
    # Environments of other pixi.locks beyond the three newest, unused for a week.
    # shellcheck disable=SC2012
    ls -dt "$cache"/pixi-envs/*/ 2> /dev/null | tail -n +4 | while IFS= read -r old; do
        [ -z "$(find "$old" -maxdepth 0 -mtime +7)" ] || rm -rf "$old"
    done
    unlock_cache
    "$dir/pixi" shell-hook --locked --no-completions --shell bash > "$out/pixi-env.sh"
    {
        printf 'export PIXI_NO_TELEMETRY=1 PIXI_HOME=%q PIXI_CACHE_DIR=%q\n' "$PIXI_HOME" "$PIXI_CACHE_DIR"
        printf '. %q\n' "$out/pixi-env.sh"
    } >> "$out/env.sh"
    # shellcheck source=/dev/null
    . "$out/pixi-env.sh"
    # npm's and pip's downloads go to the cache folder, never the agent user's home.
    remember npm_config_cache "$cache/npm"
    remember PIP_CACHE_DIR "$cache/pip"
}
