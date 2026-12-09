#!/usr/bin/env bash
# Starts a throwaway PocketBase server for PocketBaseIntegrationTests.
#
# Downloads the pinned official release from github.com/pocketbase/pocketbase (verified against
# the release's checksums.txt), applies Tests/pocketbase/pb_migrations to a fresh data dir, and
# starts `pocketbase serve` in the background. Then run:
#
#   export POCKETBASE_INTEGRATION_URL=http://127.0.0.1:8090
#   swift test --filter PocketBaseIntegrationTests
#
# Stop the server with: kill "$(cat .build/pocketbase/server.pid)"
set -euo pipefail

VERSION="${POCKETBASE_VERSION:-0.40.6}"
ADDR="${POCKETBASE_ADDR:-127.0.0.1:8090}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${POCKETBASE_WORK_DIR:-$ROOT/.build/pocketbase}"
BIN="$WORK/$VERSION/pocketbase"

case "$(uname -s)" in
  Darwin) os=darwin ;;
  Linux) os=linux ;;
  *) echo "unsupported OS: $(uname -s)" >&2; exit 1 ;;
esac
case "$(uname -m)" in
  arm64|aarch64) arch=arm64 ;;
  x86_64) arch=amd64 ;;
  *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;;
esac

if [[ ! -x "$BIN" ]]; then
  asset="pocketbase_${VERSION}_${os}_${arch}.zip"
  base="https://github.com/pocketbase/pocketbase/releases/download/v${VERSION}"
  dl="$(mktemp -d)"
  trap 'rm -rf "$dl"' EXIT
  curl -fsSL -o "$dl/$asset" "$base/$asset"
  curl -fsSL -o "$dl/checksums.txt" "$base/checksums.txt"
  (cd "$dl" && grep " $asset\$" checksums.txt | shasum -a 256 -c -)
  mkdir -p "$(dirname "$BIN")"
  unzip -oq "$dl/$asset" pocketbase -d "$(dirname "$BIN")"
fi

if [[ -f "$WORK/server.pid" ]] && kill -0 "$(cat "$WORK/server.pid")" 2>/dev/null; then
  kill "$(cat "$WORK/server.pid")"
  sleep 1
fi

if curl -fsS "http://$ADDR/api/health" >/dev/null 2>&1; then
  echo "Something is already serving on $ADDR; stop it or set POCKETBASE_ADDR to another host:port." >&2
  exit 1
fi

rm -rf "$WORK/pb_data"
"$BIN" serve \
  --http "$ADDR" \
  --dir "$WORK/pb_data" \
  --migrationsDir "$ROOT/Tests/pocketbase/pb_migrations" \
  >"$WORK/server.log" 2>&1 &
echo $! >"$WORK/server.pid"

for _ in $(seq 1 60); do
  if ! kill -0 "$(cat "$WORK/server.pid")" 2>/dev/null; then
    break
  fi
  if curl -fsS "http://$ADDR/api/health" >/dev/null 2>&1; then
    echo "PocketBase $VERSION running at http://$ADDR (pid $(cat "$WORK/server.pid"), log $WORK/server.log)"
    echo "export POCKETBASE_INTEGRATION_URL=http://$ADDR"
    exit 0
  fi
  sleep 0.5
done

echo "PocketBase did not become healthy; log follows:" >&2
cat "$WORK/server.log" >&2
exit 1
