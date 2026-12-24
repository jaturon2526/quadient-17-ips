#!/bin/bash
# Build the IPS image from Quadient's installer package and tag it with the Quadient version.
#   ./build-image.sh SOURCE --accept-eula [--no-latest]
#     SOURCE         InstallerPackage-InspireDesigner-<ver>-Linux64.zip (contains docker/ kit + rpm)
#                    or an extracted kit dir with dockerfiles/Dockerfile and content/installer/*.rpm
#     --accept-eula  required: you accept the Quadient EULA (EULA.txt in the zip; passed as EULA_ACCEPTED=1)
#     --no-latest    do not also tag :latest
# Result: localhost/inspire/ips:<com.quadient.version>-<com.quadient.revision>  e.g. 17.0.723.0-SP9
set -euo pipefail

REPO="localhost/inspire/ips"
SRC=""
EULA=0
LATEST=1
usage() { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
for a in "$@"; do
    case "$a" in
        --accept-eula) EULA=1 ;;
        --no-latest)   LATEST=0 ;;
        -*)            usage ;;
        *)             SRC="$a" ;;
    esac
done
[ -n "$SRC" ] || usage
[ -e "$SRC" ] || { echo "Not found: $SRC" >&2; exit 1; }
[ "$EULA" = 1 ] || { echo "Refusing to build: pass --accept-eula to accept the Quadient EULA." >&2; exit 1; }

if [ -f "$SRC" ]; then
    # Installer zip: docker/ kit with an empty content/installer/, rpm at the top level
    WORK=$(mktemp -d)
    trap 'rm -rf "$WORK"' EXIT
    echo "Extracting $SRC"
    if command -v unzip >/dev/null; then
        unzip -q "$SRC" 'docker/*' 'Inspire-Designer-Linux64-*.rpm' -d "$WORK"
    elif command -v python3 >/dev/null; then
        python3 -I - "$SRC" "$WORK" <<'PY'
import sys, zipfile, fnmatch
src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(src) as z:
    for n in z.namelist():
        if n.startswith("docker/") or fnmatch.fnmatch(n, "Inspire-Designer-Linux64-*.rpm"):
            z.extract(n, dst)
PY
        find "$WORK/docker" -name '*.sh' -exec chmod +x {} +
    else
        echo "unzip or python3 is required to read $SRC" >&2; exit 1
    fi
    mkdir -p "$WORK/docker/content/installer"
    mv "$WORK"/Inspire-Designer-Linux64-*.rpm "$WORK/docker/content/installer/"
    KIT="$WORK/docker"
else
    KIT="$SRC"
fi

DOCKERFILE="$KIT/dockerfiles/Dockerfile"
[ -f "$DOCKERFILE" ] || { echo "Not found: $DOCKERFILE" >&2; exit 1; }
label() { tr -d '\r' < "$DOCKERFILE" | sed -n "s/^LABEL com\.quadient\.$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}\s*$/\1/p" | head -1; }
VERSION=$(label version)
REVISION=$(label revision)
DESIGNER_VERSION=$(tr -d '\r' < "$DOCKERFILE" | sed -n 's/^ARG DESIGNER_VERSION=//p' | head -1)
[ -n "$VERSION" ] || { echo "LABEL com.quadient.version not found in $DOCKERFILE" >&2; exit 1; }
RPM="$KIT/content/installer/Inspire-Designer-Linux64-$DESIGNER_VERSION.rpm"
[ -f "$RPM" ] || { echo "Installer missing: $RPM" >&2; exit 1; }
TAG="$VERSION${REVISION:+-$REVISION}"

echo "Building $REPO:$TAG (Designer $DESIGNER_VERSION)"
docker build --pull --target ips \
    --build-arg EULA_ACCEPTED=1 \
    -t "$REPO:$TAG" \
    -f "$DOCKERFILE" "$KIT/content"
[ "$LATEST" = 1 ] && docker tag "$REPO:$TAG" "$REPO:latest"

echo "Built $REPO:$TAG$([ "$LATEST" = 1 ] && echo " (+ :latest)")"
if ! grep -q "IPS_IMAGE_TAG:-$TAG}" "$(dirname "$0")/docker-compose.yaml" 2>/dev/null; then
    echo "NOTE: docker-compose.yaml defaults to another tag - set IPS_IMAGE_TAG=$TAG in .env to use this build."
fi
