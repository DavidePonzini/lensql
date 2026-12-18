#!/usr/bin/env bash
# Upgrade LensQL PostgreSQL volumes during maintenance, admin last.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "$*" >&2; exit 1; }
usage="Usage: $0 OLD_MAJOR NEW_MAJOR [--container NAME] [--apply]"
[[ $# -ge 2 && $1 =~ ^[1-9][0-9]$ && $2 =~ ^[1-9][0-9]$ ]] || fail "$usage"
source_major=$1
target_major=$2
(( source_major >= 18 && target_major > source_major )) || fail "Expected an upgrade from PostgreSQL 18 or later"
shift 2
project=${COMPOSE_PROJECT_NAME:-lensql}
admin=${project}_db_admin
selected=
if [[ ${1:-} == --container ]]; then
    [[ -n ${2:-} ]] || fail "$usage"
    selected=$2
    shift 2
fi
[[ $# == 0 || ( $# == 1 && $1 == --apply ) ]] || fail "$usage"
apply=${1:-}
if [[ $apply == --apply ]]; then
    docker image inspect "postgres:$source_major" "postgres:$target_major" >/dev/null
    if [[ $selected != "$admin" ]]; then
        runtime=$(docker run --rm --network none postgres:latest postgres --version)
        [[ $runtime == "postgres (PostgreSQL) $target_major"* ]] || fail "LensQL uses postgres:latest ($runtime). Expected $target_major."
    fi
fi
if [[ -n $selected ]]; then
    names=$selected
else
    # Use the current script even when the running server predates --names-only.
    names=$(docker exec -i "${project}_server" python - postgres --names-only < server/scripts/list_users_db.py)
    names+=$'\n'"$admin"
fi
volumes=$(docker volume ls -q)
containers=$(docker container ls -a --format '{{.Names}}')
targets=()
while IFS= read -r name; do
    [[ -n $name ]] || continue
    [[ $name == "$admin" || ( $name == "${project}_db_user_"?*_postgresql && $name =~ ^[a-zA-Z0-9_.-]+$ ) ]] ||
        fail "Unexpected database container name: $name"
    if grep -Fxq "${name}_data" <<<"$volumes"; then
        targets+=("$name")
    elif [[ $name == "$admin" || -n $selected ]] || grep -Fxq "$name" <<<"$containers"; then
        fail "Missing volume for $name"
    fi
done <<<"$names"
# Set state and exists for both preview and migration.
inspect_database() {
    local name=$1 volume=${1}_data mounted
    exists=
    if grep -Fxq "$name" <<<"$containers"; then exists=yes; fi
    if [[ -n $exists ]]; then
        mounted=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql"}}{{.Name}}{{end}}{{end}}' "$name")
        [[ $mounted == "$volume" ]] || fail "Unexpected PostgreSQL mount on $name"
    fi

    state=$(docker run --rm --network none -v "$volume:/source:ro" -e src="$source_major" -e dst="$target_major" "postgres:$target_major" sh -ec '
        if [ -f /source/$dst/docker/PG_VERSION ]; then
            test "$(cat /source/$dst/docker/PG_VERSION)" = $dst
            echo $dst
        else
            test "$(cat /source/$src/docker/PG_VERSION)" = $src
            if [ -d /source/$dst ]; then
                test -z "$(find /source/$dst -mindepth 1 ! -path /source/$dst/docker -print -quit)"
                test ! -e /source/$dst/docker || test -d /source/$dst/docker
            fi
            echo $src
        fi') || fail "Missing PostgreSQL $source_major or unexpected files in $target_major. Inspect $volume."
}

preview() {
    local name state exists action checked=0 current=0 width=9
    local -a pending=() actions=()
    printf 'PostgreSQL %s -> %s  |  Preview  |  %s\n' "$source_major" "$target_major" "$project"
    for name in "${targets[@]}"; do
        ((++checked))
        if [[ -t 1 ]]; then printf '\rChecking volume %d of %d...' "$checked" "${#targets[@]}"; fi
        inspect_database "$name"
        if [[ $state == "$target_major" ]]; then
            ((++current))
            continue
        fi
        pending+=("$name")
        if (( ${#name} > width )); then width=${#name}; fi
        action="Volume only"
        if [[ -n $exists ]]; then action="Stop, then remove after upgrade"; fi
        if [[ $name == "$admin" ]]; then action="Recreate with Docker Compose"; fi
        actions+=("$action")
    done
    if [[ -t 1 ]]; then printf '\r\033[K'; fi
    printf '\n  Volumes checked    %4d\n  Already on PG %-2s   %4d\n  To upgrade         %4d\n' \
        "$checked" "$target_major" "$current" "${#pending[@]}"
    if (( ${#pending[@]} )); then
        printf '\n  %-*s  %s\n' "$width" "CONTAINER" "CONTAINER ACTION"
        for i in "${!pending[@]}"; do
            printf '  %-*s  %s\n' "$width" "${pending[i]}" "${actions[i]}"
        done
        printf '\nPostgreSQL %s data will be retained. Add --apply to upgrade.\n' "$source_major"
    else
        printf '\nNo upgrades needed.\n'
    fi
}

if [[ -z $apply ]]; then
    preview
    exit 0
fi

echo "Found ${#targets[@]} database volumes for PostgreSQL $source_major -> $target_major."
# A subshell gives each migration independent cleanup and error handling.
migrate_database() (
    name=$1
    volume=${name}_data
    inspect_database "$name"
    if [[ $state == "$target_major" ]]; then
        echo "$volume already contains PostgreSQL $target_major. Skipping without overwriting it."
        exit 0
    fi
    echo "$volume: migrate PostgreSQL $source_major to $target_major, retaining $source_major."
    if [[ $name == "$admin" ]]; then
        grep -Eq "^FROM postgres:$target_major$" db_admin/Dockerfile ||
            fail "Set db_admin/Dockerfile to postgres:$target_major before upgrading."
        docker compose -p "$project" build db_admin
    fi
    [[ -z $exists ]] || echo "Will stop $name before copying and remove it after successful migration (volume retained)."

    tmp=$(mktemp -d)
    work=$(docker volume create)
    old=pg_old_${work}
    new=pg_new_${work}
    cleanup() {
        for cluster in "$old" "$new"; do
            docker rm -f "$cluster" >/dev/null 2>&1 || true
        done
        docker volume rm "$work" >/dev/null || true
        rm -f "$tmp/old" "$tmp/new"
        rmdir "$tmp"
    }
    trap cleanup EXIT
    check_idle() {
        local writers
        writers=$(docker ps -q --filter "volume=$volume")
        [[ -z $writers ]] || fail "$volume is still in use"
    }
    [[ -z $exists ]] || docker stop -t 60 "$name"
    check_idle
    docker run --rm --network none -v "$volume:/source:ro" -v "$work:/work" \
        -e src="$source_major" "postgres:$source_major" sh -ec '
        cp -a "/source/$src" /work/
        cp -a "/usr/lib/postgresql/$src" /work/lib
        cp -a "/usr/share/postgresql/$src" /work/share'
    start_cluster() {
        docker run -d --network none --name "$1" -v "$work:/var/lib/postgresql" \
            -e PGDATA="/var/lib/postgresql/$3/docker" -e POSTGRES_HOST_AUTH_METHOD=trust "postgres:$2" >/dev/null
        for attempt in {1..90}; do
            if docker exec "$1" pg_isready -h 127.0.0.1 -U postgres >/dev/null; then return; fi
            sleep 1
        done
        docker logs "$1"
        fail "PostgreSQL $2 did not start"
    }
    sql() { docker exec -i "$1" psql -XqAt -v ON_ERROR_STOP=1 -U postgres -d postgres; }
    start_cluster "$old" "$source_major" "$source_major"
    [[ $(sql "$old" <<<"SELECT count(*) FROM pg_database WHERE NOT datistemplate AND datname <> 'postgres'") == 0 ]] ||
        fail "Unexpected additional databases in $volume"
    inventory() {
        sql "$1" <<'SQL'
SELECT format('SELECT %L, count(*) FROM %I.%I', schemaname || '.' || tablename, schemaname, tablename)
FROM pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema')
ORDER BY schemaname COLLATE "C", tablename COLLATE "C"
\gexec
SELECT schemaname, sequencename, last_value FROM pg_sequences
ORDER BY schemaname COLLATE "C", sequencename COLLATE "C";
SQL
    }
    inventory "$old" > "$tmp/old"
    docker stop -t 60 "$old" >/dev/null
    # Only the disposable copy participates in hard linking. The original
    # volume isn't mounted in the upgrade container.
    docker run --rm --network none -v "$work:/work" -e src="$source_major" \
        -e dst="$target_major" "postgres:$target_major" sh -ec '
        cp -a /work/lib "/usr/lib/postgresql/$src"
        cp -a /work/share "/usr/share/postgresql/$src"
        install -d -o postgres -g postgres /work/upgrade "/work/staged/$dst/docker"
        cd /work/upgrade
        gosu postgres initdb -D "/work/staged/$dst/docker" --auth=trust
        set -- gosu postgres pg_upgrade --link \
            -b "/usr/lib/postgresql/$src/bin" -B "/usr/lib/postgresql/$dst/bin" \
            -d "/work/$src/docker" -D "/work/staged/$dst/docker"
        "$@" --check
        "$@"
        cp -p "/work/$src/docker/pg_hba.conf" "/work/staged/$dst/docker/pg_hba.conf"'
    start_cluster "$new" "$target_major" "staged/$target_major"
    docker exec "$new" vacuumdb -U postgres --analyze-only postgres
    inventory "$new" > "$tmp/new"
    diff -u "$tmp/old" "$tmp/new"
    docker stop -t 60 "$new" >/dev/null
    [[ $(docker inspect -f '{{.State.ExitCode}}' "$new") == 0 ]] || fail "Unclean shutdown"
    check_idle
    docker run --rm --network none -v "$work:/work:ro" -v "$volume:/target" -e src="$source_major" -e dst="$target_major" "postgres:$target_major" sh -ec '
        test ! -e /target/.migration-$dst
        cp -a /work/staged/$dst /target/.migration-$dst
        if [ -d /target/$dst/docker ]; then rmdir /target/$dst/docker; fi
        if [ -d /target/$dst ]; then rmdir /target/$dst; fi
        mv -T /target/.migration-$dst /target/$dst'
    [[ -z $exists ]] || docker rm "$name"
    if [[ $name == "$admin" ]]; then
        docker compose -p "$project" up -d --no-deps db_admin
        for attempt in {1..90}; do
            if docker exec "$name" pg_isready -h 127.0.0.1 -U postgres >/dev/null; then break; fi
            sleep 1
        done
        [[ $(sql "$name" <<<"SELECT current_setting('server_version_num')::int / 10000") == "$target_major" ]] ||
            fail "Check the PostgreSQL version on $name"
        inventory "$name" > "$tmp/new"
        diff -u "$tmp/old" "$tmp/new"
    fi
    echo "Verified and installed PostgreSQL $target_major in $volume."
)
for name in "${targets[@]}"; do
    migrate_database "$name"
done
