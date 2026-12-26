#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${REPO:?Set REPO}" "${SSH_KEY:?Set SSH_KEY}" "${KNOWN_HOSTS:?Set KNOWN_HOSTS}"
test -s "$SSH_KEY" && test -s "$KNOWN_HOSTS" || exit 1
umask 077
mkdir -p .state
if [[ ! -f .state/webhook_token ]]; then openssl rand -hex 32 >.state/webhook_token; fi
if [[ ! -f .state/worker_token ]]; then openssl rand -hex 32 >.state/worker_token; fi
DOCKER_GID=$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock --entrypoint stat ghcr.io/katayama8000/backlog-actions@sha256:657731e0e3621f9bd9726c95fd48fd5ac74437260f0554127cf7592e8115c947 -c %g /var/run/docker.sock)
export DOCKER_GID
docker compose up -d proxy
for i in {1..20}; do
  if docker compose exec -T proxy cat /data/caddy/pki/authorities/local/root.crt > .state/root.crt 2>/dev/null; then break; fi
  sleep 1
done
test -s .state/root.crt
copy_file() {
  docker compose run --no-deps --rm -T --user 0 --entrypoint sh "$1" -c '
    set -eu
    umask 077
    cat > "$1"
    chown 10001:10001 "$1"
    chmod 0400 "$1"
  ' sh "$2" < "$3"
}
copy_file seed /receiver/webhook_token .state/webhook_token
copy_file seed /receiver/worker_token .state/worker_token
copy_file seed /worker/worker_token .state/worker_token
copy_file seed /worker/root.crt .state/root.crt
copy_file seed /ssh/id_ed25519 "$SSH_KEY"
copy_file seed /ssh/known_hosts "$KNOWN_HOSTS"
docker compose up -d server dashboard worker
for i in {1..15}; do
  if docker compose exec -T worker backlog-actions healthcheck worker https://proxy:8443 2>/dev/null; then break; fi
  sleep 1
done
docker compose exec -T worker backlog-actions healthcheck worker https://proxy:8443
docker compose exec -T worker git ls-remote --exit-code "$REPO" "refs/heads/${BRANCH:-main}"
