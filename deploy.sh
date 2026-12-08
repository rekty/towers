#!/usr/bin/env sh
# Deploys the static app to Cloudflare Pages.
#
# The live site is https://towers-ei1.pages.dev/. Cloudflare handed the app that
# host because towers.pages.dev is already taken by an unrelated project, so the
# *.pages.dev host and the Pages project name are not the same string. Rather than
# guessing a name -- a wrong one silently creates a second, empty project -- this
# script reads the name of the project that actually serves the live host.
#
# `wrangler pages deploy .` uploads the folder as-is and ignores .gitignore, so a
# stray .env is served at /.env on the live site. Copy the files to a staging
# directory without the secrets and deploy that instead.
set -eu

# Live host whose Pages project receives the upload.
LIVE_HOST=${PAGES_HOST:-towers-ei1.pages.dev}
# Set PAGES_PROJECT to skip the lookup, e.g. when you already know the name.
PAGES_PROJECT=${PAGES_PROJECT:-}
# WRANGLER lets you point at a specific install, e.g. a local wrangler binary
WRANGLER=${WRANGLER:-npx wrangler@3.90.0}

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
  WRANGLER=<binary>    sh deploy.sh   use a specific wrangler install
EOF
  exit 1
fi

STAGE=$(mktemp -d)/towers
trap 'rm -rf "$(dirname "$STAGE")"' 0
mkdir -p "$STAGE"
cp -a . "$STAGE"/
rm -rf "$STAGE/.env" "$STAGE/.env.local" "$STAGE/.git" "$STAGE/.wrangler" "$STAGE/node_modules"

echo "Deploying $STAGE to Pages project '$PAGES_PROJECT' (no .env, no .git)"
$WRANGLER pages deploy "$STAGE" --project-name "$PAGES_PROJECT" --branch main --commit-dirty=true

if command -v curl >/dev/null 2>&1; then
  code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 20 "https://$LIVE_HOST/" || echo 000)
  echo "Live check: https://$LIVE_HOST/ -> HTTP $code"
  case "$code" in
    2*) ;;
    *) echo "warning: live host did not answer 200; check the deployment in the Pages dashboard" >&2 ;;
  esac
fi
