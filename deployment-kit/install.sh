#!/bin/bash
# shellcheck disable=SC2015  # ok/warn/fail always return 0, so "A && ok || fail" is a safe if/else
# Install / upgrade IPS from an extracted deployment kit. Run on the docker host.
#   ./install.sh            preflight, prepare .env, load image, start, verify
#   ./install.sh --check    preflight checks only (changes nothing)
# Idempotent: safe to re-run (recreates inspire-ips only on config/image change; IPS keeps no data of its own). Never prints .env values.
set -euo pipefail
cd "$(dirname "$0")"
# run from the repo (deployment-kit/install.sh) or from an extracted kit (./install.sh)
[ -f docker-compose.yaml ] || cd ..

CHECK_ONLY=0
for a in "$@"; do
    case "$a" in
        --check) CHECK_ONLY=1 ;;
        *) sed -n '3,6p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
    esac
done

ok()   { echo "  [ok]   $*"; }
warn() { echo "  [warn] $*"; }
fail() { echo "  [FAIL] $*"; FAILED=1; }
envval() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\).*/\1/p" .env 2>/dev/null | tail -1 || true; }
FAILED=0
ENV_OK=0

echo "== Preflight"
[ -f SHA256SUMS ] && { sha256sum --quiet -c SHA256SUMS 2>/dev/null && ok "kit checksums" || fail "kit checksums mismatch (corrupt transfer?)"; }
command -v docker >/dev/null && ok "docker $(docker version -f '{{.Server.Version}}' 2>/dev/null)" || fail "docker not installed / no access (add user to docker group)"
docker compose version >/dev/null 2>&1 && ok "docker compose v2" || fail "docker compose v2 plugin missing"
docker network inspect quadientnet >/dev/null 2>&1 && ok "network quadientnet (License Manager)" \
    || fail "network quadientnet missing - install/start the License Manager (quadient-17-lm-0f73b823) first"
docker network inspect databasenet >/dev/null 2>&1 && ok "network databasenet (ICM)" \
    || fail "network databasenet missing - install/start ICM (quadient-17-icm) first"
docker volume inspect quadient-data >/dev/null 2>&1 && ok "volume quadient-data (ICM)" \
    || fail "volume quadient-data missing - install/start ICM (quadient-17-icm) first"
[ -n "$(docker ps -q -f 'name=^inspire-icm$' 2>/dev/null)" ] && ok "inspire-icm running" \
    || warn "inspire-icm not running - IPS waits for it (-waitingtime 120) and stays unhealthy until ICM is up"

if [ ! -f .env ]; then
    if [ "$CHECK_ONLY" = 0 ]; then
        cp .env.example .env
        chmod 600 .env
        fail ".env created from .env.example - fill CX_LIC_SERVER, ICM_HOST, ICM_PORT, ICM_USER, ICM_PASS then re-run"
    else
        fail ".env missing - run ./install.sh once to create it from .env.example, then fill it"
    fi
else
    chmod 600 .env
    ENV_OK=1
    for k in CX_LIC_SERVER ICM_HOST ICM_USER ICM_PASS; do
        [ -n "$(envval $k)" ] && ok "$k set" || { fail "$k empty in .env"; ENV_OK=0; }
    done
fi

SHARE=$(envval IPS_FILE_SHARE); SHARE=${SHARE:-/mnt/quadient-file-share}
if [ -d "$SHARE" ]; then
    ok "file share $SHARE"
    [ "$(stat -c %a "$SHARE")" = 777 ] || warn "$SHARE is not mode 777 - IPS (uid 1001, gid 0) must be able to write there"
else
    fail "file share $SHARE missing - create/mount it (or set IPS_FILE_SHARE in .env)"
fi

RUNNING=$(docker ps -q -f "name=^inspire-ips$" 2>/dev/null || true)
HTTP_PORT=$(envval IPS_HTTP_PORT); HTTP_PORT=${HTTP_PORT:-8092}
if [ -z "$RUNNING" ] && command -v ss >/dev/null; then
    for p in 30354 "$HTTP_PORT"; do
        ss -ltnH "sport = :$p" | grep -q . && fail "port $p already in use (another IPS running?)" || true
    done
    [ "$FAILED" = 0 ] && ok "ports 30354 $HTTP_PORT free"
fi

NEW_IMG=""
if [ "$ENV_OK" = 1 ]; then
    if docker compose config -q 2>/dev/null; then
        ok "docker-compose.yaml valid"
        NEW_IMG=$(docker compose config --images | grep '/inspire/ips:' | head -1)
        if docker image inspect "$NEW_IMG" >/dev/null 2>&1; then
            ok "image $NEW_IMG"
        elif [ -f images.tar.gz ]; then
            ok "image $NEW_IMG (will be loaded from images.tar.gz)"
        else
            fail "image $NEW_IMG missing - build it: ./build-image.sh <InstallerPackage-*-Linux64.zip> --accept-eula"
        fi
    else
        fail "docker compose config failed: $(docker compose config -q 2>&1 | head -1)"
    fi
fi

ver() { docker image inspect -f '{{index .Config.Labels "com.quadient.version"}}-{{index .Config.Labels "com.quadient.revision"}}' "$1" 2>/dev/null || echo "?"; }
ICM_IMG=$(docker inspect -f '{{.Config.Image}}' inspire-icm 2>/dev/null || true)
if [ -n "$ICM_IMG" ] && [ -n "$NEW_IMG" ] && docker image inspect "$NEW_IMG" >/dev/null 2>&1 \
    && [ "$(ver "$ICM_IMG")" != "$(ver "$NEW_IMG")" ]; then
    warn "IPS $(ver "$NEW_IMG") differs from ICM $(ver "$ICM_IMG") - keep IPS and ICM on the same Designer version"
fi
if [ -n "$RUNNING" ]; then
    ok "inspire-ips running - recreated only if config or image changed (jobs in progress are then aborted)"
    CUR_IMG=$(docker inspect -f '{{.Image}}' inspire-ips 2>/dev/null || true)
    if [ -n "$NEW_IMG" ] && docker image inspect "$NEW_IMG" >/dev/null 2>&1 && [ "$(ver "$CUR_IMG")" != "$(ver "$NEW_IMG")" ]; then
        warn "IPS version change $(ver "$CUR_IMG") -> $(ver "$NEW_IMG") (rollback: set IPS_IMAGE_TAG in .env to the old tag)"
    fi
fi

if [ "$FAILED" != 0 ]; then echo "Preflight failed - fix the items above and re-run."; exit 1; fi
[ "$CHECK_ONLY" = 1 ] && { echo "Preflight OK (check only)."; exit 0; }

echo "== Install"
if [ -f images.tar.gz ]; then
    echo "Loading images.tar.gz"
    gunzip -c images.tar.gz | docker load
fi

docker compose up -d
echo "Waiting for inspire-ips to become healthy (max 5 min)"
status=""
for _ in $(seq 1 60); do
    status=$(docker inspect -f '{{.State.Health.Status}}' inspire-ips 2>/dev/null || true)
    [ "$status" = healthy ] && break
    sleep 5
done

echo "== Verify"
docker compose logs inspire-ips 2>/dev/null | grep -E 'Net license|Logged in to ICM|Started listening' | tail -3 | sed 's/^/  /'
if [ "$status" = healthy ]; then
    ok "inspire-ips healthy"
else
    fail "inspire-ips not healthy (status: ${status:-none}) - see: docker compose logs inspire-ips"
fi
code=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$HTTP_PORT/isready" || true)
[ "$code" = 200 ] && ok "/isready 200 on 127.0.0.1:$HTTP_PORT" || warn "/isready on 127.0.0.1:$HTTP_PORT returned ${code:-no answer} (IPS_HTTP_BIND not 127.0.0.1/0.0.0.0?)"
v=$(docker exec inspire-ips /opt/Quadient/Designer/InspirePSCLI -s localhost -p 30354 -api version 2>/dev/null | grep '^ok;' || true)
[ -n "$v" ] && ok "InspirePSCLI version: $v" || fail "InspirePSCLI -api version got no answer"
[ "$FAILED" = 0 ] || exit 1
touch .installed
echo "Done."
