#!/usr/bin/env bash
# Give the model container outbound internet on demand, then take it away.
# Usage: ./net-toggle.sh on | off | status
set -euo pipefail

if docker info >/dev/null 2>&1; then
  DOCKER=(docker)
elif sudo -n docker info >/dev/null 2>&1; then
  DOCKER=(sudo -n docker)
else
  echo "docker needs a password. Run 'sudo -v' first, or join the docker group." >&2
  exit 1
fi

CONTAINER=inkling-sandbox
EDGE=llm-setup_edge_net

probe() {
  echo -n "internet from model container: "
  "${DOCKER[@]}" run --rm --network "container:$CONTAINER" busybox \
    sh -c 'wget -T 5 -q -O- https://example.com >/dev/null 2>&1 && echo ON || echo OFF' \
    2>/dev/null || echo "unknown (probe failed)"
}

case "${1:-status}" in
  on)
    "${DOCKER[@]}" network connect "$EDGE" "$CONTAINER"
    echo "Connected $CONTAINER to $EDGE (outbound allowed until 'off')."
    probe
    ;;
  off)
    "${DOCKER[@]}" network disconnect "$EDGE" "$CONTAINER" 2>/dev/null || true
    echo "Disconnected $CONTAINER from $EDGE."
    probe
    ;;
  status)
    echo -n "networks: "
    "${DOCKER[@]}" inspect "$CONTAINER" \
      --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}'
    probe
    ;;
  *)
    echo "usage: $0 on | off | status" >&2
    exit 2
    ;;
esac
