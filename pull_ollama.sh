#!/usr/bin/env bash
set -uo pipefail
for i in $(seq 1 20); do
  echo "=== attempt $i ==="
  if echo 'passcord' | sudo -S docker pull ollama/ollama:latest 2>&1 | tail -20; then
    if echo 'passcord' | sudo -S docker image inspect ollama/ollama:latest >/dev/null 2>&1; then
      echo "OLLAMA IMAGE READY"
      exit 0
    fi
  fi
  sleep 10
done
echo "FAILED after 20 attempts"
exit 1
