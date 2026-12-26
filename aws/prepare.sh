#!/bin/bash
set -euo pipefail
# Run from a fresh copy of this repository on each Ubuntu EC2 instance.
cd "$(dirname "$0")"
test ! -e backlog-actions-compose
sudo apt-get update
sudo apt-get install -y docker.io docker-compose-v2 make curl openssl
sudo systemctl enable --now docker
file=backlog-actions-compose.tar.gz
curl -fsSL "https://github.com/katayama8000/backlog-actions/releases/download/v0.2.0/$file" -o "$file"
echo "d32389a919a8aa3aa19b438cb2830c1fc5ba5868e7bdad92645be40258db831c  $file" | sha256sum -c -
tar xzf "$file"
