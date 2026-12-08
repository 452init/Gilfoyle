#!/usr/bin/env bash
# Create a named Ollama variant from a read-only Modelfile in ./modelfiles.
# Usage: ./create-model.sh NAME modelfiles/FILE
set -euo pipefail

NAME="${1:?usage: $0 NAME modelfiles/FILE}"
FILE="${2:?usage: $0 NAME modelfiles/FILE}"

[[ "$NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || { echo "bad model name" >&2; exit 1; }
[[ "$FILE" =~ ^[a-zA-Z0-9_./-]+$ && "$FILE" != /* ]] \
  || { echo "bad file path" >&2; exit 1; }

# Use docker directly when the user is in the docker group, otherwise
# a non-interactive sudo. Never prompt for a password mid-script.
if docker info >/dev/null 2>&1; then
  DOCKER=(docker)
elif sudo -n docker info >/dev/null 2>&1; then
  DOCKER=(sudo -n docker)
else
  echo "docker needs a password. Run 'sudo -v' first, or join the docker group." >&2
  exit 1
fi

"${DOCKER[@]}" exec inkling-sandbox sh -c \
  'OLLAMA_HOST=127.0.0.1:11434 ollama create "$1" -f "/$2"' _ "$NAME" "$FILE"

echo
echo "Created $NAME:latest. Use it in the API:"
echo "  {\"model\":\"$NAME:latest\", ...}"
