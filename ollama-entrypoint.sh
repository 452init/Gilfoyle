#!/bin/sh
# Runs inside the Ollama container.
# The GGUF itself is mounted read-only; Ollama copies it into the writable
# /store volume on first start, then serves it.
set -eu

# Keep any temporary files on the writable disk volume, not in RAM (/tmp).
mkdir -p /store/tmp
TMPDIR=/store/tmp
export TMPDIR

# Server binds inside the container; clients talk to loopback.
OLLAMA_HOST=0.0.0.0:11434 ollama serve &
SERVER_PID=$!

# Client-side address (the CLI otherwise tries to dial 0.0.0.0).
OLLAMA_HOST=127.0.0.1:11434
export OLLAMA_HOST

i=0
while [ "$i" -lt 120 ]; do
  if ollama list >/dev/null 2>&1; then
    break
  fi
  i=$((i + 1))
  sleep 1
done

if ! ollama list | grep -q '^inkling-uncensored'; then
  echo "Creating model inkling-uncensored from /models/model.gguf ..."
  ollama create inkling-uncensored -f /Modelfile
fi

echo "Sandbox ready: Ollama API on 127.0.0.1:1337 (host loopback only)"
wait "$SERVER_PID"
