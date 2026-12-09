#!/bin/bash
# Smoke test for the local converters image: start it and check that it really serves.
#
# usage: test/smoke.sh image:tag
#
# - the container has to start and keep running
# - GET / answers 200 (gunicorn and the web app are up)
# - GET /list returns a non-empty list of converters
# - the installed reportek.converters is the version pinned in src/requirements.txt
set -euo pipefail

image="${1:?usage: $0 image:tag}"
cd "$(dirname "$0")/.."

TRIES="${SMOKE_TRIES:-30}"
SLEEP="${SMOKE_SLEEP:-2}"
name="smoke-$$-$RANDOM"
platform=()
[ -n "${SMOKE_PLATFORM:-}" ] && platform=(--platform "$SMOKE_PLATFORM")

cleanup() {
  docker rm -vf "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
  echo "FAILED: $*" >&2
  echo "--- container logs ---" >&2
  docker logs --tail 60 "$name" >&2 || true
  exit 1
}

# prints the body of a GET to the container, fails when it does not answer 200
get() {
  docker exec "$name" python -c "
import sys, urllib.request
r = urllib.request.urlopen('http://127.0.0.1:5000$1', timeout=10)
sys.stdout.write(r.read().decode())
" 2>/dev/null
}

docker run -d ${platform[@]+"${platform[@]}"} --name "$name" "$image" >/dev/null

echo "waiting for $image to answer on 5000"
ok=
for _ in $(seq "$TRIES"); do
  [ "$(docker inspect -f '{{.State.Running}}' "$name")" = "true" ] || fail "the container stopped"
  if get / >/dev/null; then ok=1; break; fi
  sleep "$SLEEP"
done
[ -n "$ok" ] || fail "GET / did not answer 200 after $((TRIES * SLEEP))s"
echo "ok: GET / answered 200"

n=$(get /list | docker exec -i "$name" python -c "import json, sys; print(len(json.load(sys.stdin)['list']))") \
  || fail "GET /list did not return a list of converters"
[ "$n" -gt 0 ] || fail "GET /list returned no converters"
echo "ok: GET /list returned $n converters"

want=$(sed -n 's/^reportek\.converters==\([^ ;#]*\).*/\1/p' src/requirements.txt)
[ -n "$want" ] || fail "no reportek.converters==<version> pin in src/requirements.txt"
have=$(docker exec "$name" python -c "from importlib.metadata import version; print(version('reportek.converters'))") \
  || fail "reportek.converters is not installed"
[ "$have" = "$want" ] || fail "reportek.converters is $have, src/requirements.txt pins $want"
echo "ok: reportek.converters $have is installed"

[ "$(docker inspect -f '{{.State.Running}}' "$name")" = "true" ] || fail "the container stopped while testing"
echo "smoke test passed for $image"
