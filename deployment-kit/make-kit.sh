#!/bin/bash
# Build a deployment kit (tar.gz) for installing/moving IPS to another docker host.
#   ./deployment-kit/make-kit.sh                 config + scripts only (image built on target)
#   ./deployment-kit/make-kit.sh --with-image    + IPS image (offline host)
# Output: dist/inspire-ips-kit-<image tag>-YYYYMMDD-HHMMSS.tar.gz (+ .sha256). Never includes .env.
set -euo pipefail
cd "$(dirname "$0")/.."

WITH_IMAGE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --with-image) WITH_IMAGE=1 ;;
        *) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
    esac
    shift
done

# Image as compose resolves it (.env IPS_IMAGE_TAG wins); dummy values satisfy the :? checks
IPS_IMAGE=$(CX_LIC_SERVER=x ICM_HOST=x ICM_USER=x ICM_PASS=x docker compose config --images | grep '/inspire/ips:')
TAG=${IPS_IMAGE##*:}

NAME="inspire-ips-kit-$TAG-$(date +%Y%m%d-%H%M%S)"
STAGE="dist/$NAME"
mkdir -p "$STAGE"
trap 'rm -rf "$STAGE"' EXIT

for f in docker-compose.yaml build-image.sh .env.example README.md; do
    tr -d '\r' < "$f" > "$STAGE/$f"
done
tr -d '\r' < deployment-kit/install.sh > "$STAGE/install.sh"
tr -d '\r' < deployment-kit/DEPLOY.md  > "$STAGE/DEPLOY.md"
chmod 755 "$STAGE"/*.sh
{
    echo "kit=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    echo "ips_image=$IPS_IMAGE"
} > "$STAGE/VERSION"

if [ "$WITH_IMAGE" = 1 ]; then
    docker image inspect "$IPS_IMAGE" >/dev/null 2>&1 \
        || { echo "Image $IPS_IMAGE not found - build it first: ./build-image.sh <zip> --accept-eula" >&2; exit 1; }
    echo "Saving image: $IPS_IMAGE"
    docker save "$IPS_IMAGE" | gzip -1 > "$STAGE/images.tar.gz"
fi

(cd "$STAGE" && find . -maxdepth 1 -type f -printf '%P\0' | sort -z | xargs -0 sha256sum > ../SHA256SUMS.tmp \
    && mv ../SHA256SUMS.tmp SHA256SUMS)
tar -C dist -czf "dist/$NAME.tar.gz" "$NAME"
(cd dist && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
echo "Kit: dist/$NAME.tar.gz ($(du -h "dist/$NAME.tar.gz" | cut -f1))"
[ "$WITH_IMAGE" = 1 ] && echo "NOTE: kit contains the Quadient IPS image - distribute only under the Quadient license."
exit 0
