#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
sha=$(git rev-parse --verify refs/heads/main)
url=http://127.0.0.1:14566/demo-site
tmp=$(mktemp -d)
pid=
cleanup() {
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf -- "$tmp"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

case $(uname -s) in
  Darwin) os=darwin ;;
  Linux) os=linux ;;
  *) echo "Use Linux or macOS" >&2; exit 1 ;;
esac
case $(uname -m) in
  arm64|aarch64) arch=arm64 ;;
  x86_64) arch=amd64 ;;
  *) echo "Unsupported CPU" >&2; exit 1 ;;
esac
bin=backlog-actions-$os-$arch
for tool in act sqlite3 docker curl shasum; do command -v "$tool" >/dev/null; done
(
  cd "$tmp"
  curl -qfsSL "https://github.com/katayama8000/backlog-actions/releases/download/v0.2.0/$bin" -o "$bin"
  grep "  $bin$" "$root/binaries.sha256" | shasum -a 256 -c -
  chmod +x "$bin"
)
docker compose up -d
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
db=$tmp/runs.db
LOCAL_GIT_DIR="$root" BACKLOG_PROJECT=DEMO BACKLOG_REPO=site RUNS_DB="$db" \
  RUN_ACT=1 JOB_NETWORK=none JOB_ACTIONS=none LISTEN_HOST=127.0.0.1 "$tmp/$bin" &
pid=$!
hook=http://127.0.0.1:8080/webhook
for i in {1..30}; do
  kill -0 "$pid"
  if curl -qs -o /dev/null "$hook"; then break; fi
  sleep 0.3
done
kill -0 "$pid"
curl -qfsS "$hook" -H 'Content-Type: application/json' -d \
  '{"type":12,"project":{"projectKey":"DEMO"},"content":{"repository":{"name":"site"},"ref":"refs/heads/main","revisions":[{"rev":"'"$sha"'"}]}}'
if [[ $(sqlite3 "$db" "SELECT count(*) FROM runs WHERE sha='$sha' AND status='passed'") != 1 ]]; then
  echo "No passing CI result for $sha. Deployment stopped." >&2
  exit 1
fi

s3() { curl -qfsS --aws-sigv4 aws:amz:us-east-1:s3 -u test:test "$@"; }
s3 -I "$url" >/dev/null 2>&1 || s3 -X PUT "$url"
git show "$sha:index.html" | sed "s/REVISION/$sha/g" > "$tmp/index.html"
s3 -T "$tmp/index.html" -H 'Content-Type: text/html; charset=utf-8' "$url/index.html"
curl -qfsS "$url/index.html" | cmp - "$tmp/index.html"
echo "Verified $sha at $url/index.html"
