#!/usr/bin/env sh
# Deploys the static app to Cloudflare Pages.
#
# The live site is https://towers-rekty.pages.dev/, served by the Pages project
# `towers-rekty` -- towers.pages.dev is already taken by an unrelated project, so
# the plain name is not available. A wrong name silently creates a second, empty
# project, so the script reads the name of the project that serves the live host
# instead of guessing it.
#
# `wrangler pages deploy .` uploads the folder as-is and ignores .gitignore, so a
# stray .env is served at /.env on the live site. Copy the files to a staging
# directory without the secrets and deploy that instead.
set -eu

# Live host whose Pages project receives the upload.
LIVE_HOST=${PAGES_HOST:-towers-rekty.pages.dev}
# Set PAGES_PROJECT to skip the lookup, e.g. when you already know the name.
PAGES_PROJECT=${PAGES_PROJECT:-}
# WRANGLER lets you point at a specific install, e.g. a local wrangler binary
WRANGLER=${WRANGLER:-npx wrangler@3.90.0}

# A unique id per run, written into the upload as /build.txt. The live host
# answered 200 long before this deploy, so a status code proves nothing; the
# marker is what proves the bytes being served are the ones just uploaded.
build_id() {
  token=$(od -An -N4 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n\r')
  [ -n "$token" ] || token=$(printf '%08x' "$$")
  stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || echo 00000000T000000Z)
  printf '%s-%s\n' "$stamp" "$token"
}

# `wrangler pages project list` draws a box table; turn the vertical bars into a
# delimiter so the project name is field 2 and its domain field 3.
projects() {
  $WRANGLER pages project list 2>/dev/null \
    | sed 's/│/|/g' \
    | awk -F'|' 'NF > 2 { gsub(/^[ \t]+|[ \t]+$/, "", $2); gsub(/^[ \t]+|[ \t]+$/, "", $3); print $2 "\t" $3 }'
}

if [ "${1:-}" = "--list" ]; then
  echo "Pages projects visible to these Cloudflare credentials:"
  projects || true
  exit 0
fi

if [ -z "$PAGES_PROJECT" ]; then
  PAGES_PROJECT=$(projects | awk -F'\t' -v host="$LIVE_HOST" 'index($2, host) { print $1; exit }' || true)
fi

if [ -z "$PAGES_PROJECT" ]; then
  cat >&2 <<EOF
error: no Cloudflare Pages project visible to these credentials serves https://$LIVE_HOST/

The project lives in a different Cloudflare account than the one wrangler is
logged into. Deploy from the account that owns the live site:

  1. log in to that account
       npx wrangler logout && npx wrangler login
     or, without the browser flow, use an API token from that account:
       CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... sh deploy.sh

  2. confirm the project is visible
       sh deploy.sh --list

Other knobs:
  PAGES_PROJECT=<name> sh deploy.sh   skip the lookup when you know the name
  PAGES_HOST=<host>    sh deploy.sh   deploy a different site
  PAGES_ORIGIN=<url>   sh deploy.sh   check another origin (e.g. a preview host)
  WRANGLER=<binary>    sh deploy.sh   use a specific wrangler install
EOF
  exit 1
fi

STAGE=$(mktemp -d)/towers
trap 'rm -rf "$(dirname "$STAGE")"' 0
mkdir -p "$STAGE"
cp -a . "$STAGE"/
rm -rf "$STAGE/.env" "$STAGE/.env.local" "$STAGE/.git" "$STAGE/.wrangler" "$STAGE/node_modules"

BUILD_ID=$(build_id)
printf '%s\n' "$BUILD_ID" > "$STAGE/build.txt"

echo "Deploying $STAGE to Pages project '$PAGES_PROJECT' (no .env, no .git)"
echo "Build marker /build.txt = $BUILD_ID"
$WRANGLER pages deploy "$STAGE" --project-name "$PAGES_PROJECT" --branch main --commit-dirty=true

# PAGES_ORIGIN overrides the origin the marker is read back from (e.g. a preview
# host, or a local server when testing the script itself).
LIVE_ORIGIN=${PAGES_ORIGIN:-https://$LIVE_HOST}
MARKER_URL="$LIVE_ORIGIN/build.txt?build=$BUILD_ID"

if command -v curl >/dev/null 2>&1; then
  attempt=1
  attempts=6
  served=
  while [ "$attempt" -le "$attempts" ]; do
    response=$(curl -sS --max-time 20 -w '\n%{http_code}' "$MARKER_URL" 2>/dev/null || true)
    code=$(printf '%s\n' "$response" | tail -n 1)
    body=$(printf '%s\n' "$response" | sed '$d' | head -n 1 | tr -d '\r')
    if [ "$body" = "$BUILD_ID" ]; then
      served=yes
      echo "Live check: $MARKER_URL -> HTTP $code, /build.txt serves $BUILD_ID (this upload)"
      break
    fi
    echo "Live check: attempt $attempt/$attempts -> HTTP ${code:-000}, /build.txt is not this upload yet"
    attempt=$((attempt + 1))
    if [ "$attempt" -le "$attempts" ]; then sleep 3; fi
  done
  if [ -z "$served" ]; then
    cat >&2 <<EOF
error: after the upload the live host still does not serve build $BUILD_ID
  expected /build.txt: $BUILD_ID
  checked:            $MARKER_URL

The deployment may still be propagating, may have landed as a preview rather
than production, or '$PAGES_PROJECT' may not be the project behind $LIVE_ORIGIN.
Check the Pages dashboard, then re-run:
  sh deploy.sh --list
  sh deploy.sh
EOF
    exit 1
  fi
else
  echo "warning: curl not found, so build $BUILD_ID was not verified live" >&2
fi
