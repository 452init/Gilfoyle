#!/usr/bin/env bash
# Phase 1: quantize outside the sandbox, in a throwaway container.
# Follows gguf-docs: llama-quantize INPUT OUTPUT TYPE (IQ-quants need imatrix).
set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODELS="$BASE/models"
if [[ -z "${DOCKER:-}" ]]; then
  if docker info >/dev/null 2>&1; then
    DOCKER=docker
  elif sudo -n docker info >/dev/null 2>&1; then
    DOCKER="sudo -n docker"
  else
    echo "docker needs a password. Run 'sudo -v' first, or join the docker group." >&2
    exit 1
  fi
fi

SRC_NAME="Inkling-2-Mini-Uncensored-Q8_0.gguf"
SRC_URL="https://huggingface.co/AtomicChat/Inkling-2-Mini-Uncensored-GGUF/resolve/main/${SRC_NAME}"
SRC_SHA256="6fd27246406fa346f4cf27f5253b2beec5da0586ee257801394fa39f6cc0ce1d"

IMATRIX_NAME="imatrix.gguf"
IMATRIX_URL="https://huggingface.co/mudler/Inkling-2-Mini-Uncensored-APEX-GGUF/resolve/main/imatrix.gguf"

OUT_NAME="Inkling-2-Mini-Uncensored-AD-IQ2_M-local.gguf"
QUANT_TYPE="IQ2_M"

mkdir -p "$MODELS"

# --- source GGUF (resumable) -------------------------------------------------
if [ ! -f "$MODELS/$SRC_NAME" ]; then
  echo "Downloading $SRC_NAME (~27.8 GB) ..."
  curl -4 --http1.1 -fL --retry 20 --retry-all-errors --retry-delay 5 \
    --speed-limit 50000 --speed-time 120 --continue-at - \
    -o "$MODELS/$SRC_NAME" "$SRC_URL"
fi

echo "Verifying source SHA-256 ..."
echo "$SRC_SHA256  $MODELS/$SRC_NAME" | sha256sum -c -

# --- importance matrix (required by IQ2_M) ----------------------------------
if [ ! -f "$MODELS/$IMATRIX_NAME" ]; then
  echo "Downloading imatrix ..."
  curl -4 --http1.1 -fL --retry 10 --retry-all-errors --continue-at - \
    -o "$MODELS/$IMATRIX_NAME" "$IMATRIX_URL"
fi

if [ -f "$MODELS/$OUT_NAME" ]; then
  echo "Already quantized: $MODELS/$OUT_NAME"
  exit 0
fi

# --- quantize ----------------------------------------------------------------
echo "Quantizing $SRC_NAME -> $OUT_NAME ($QUANT_TYPE) ..."
# --rm: no persistence. --network none: no outbound access during the build.
# -w /app: the llama.cpp image entrypoint expects its binaries in /app.
"$DOCKER" run --rm --network none \
  -v "$MODELS:/models" -w /app \
  ghcr.io/ggml-org/llama.cpp:full \
  --quantize --allow-requantize --imatrix "/models/$IMATRIX_NAME" \
  "/models/$SRC_NAME" "/models/$OUT_NAME" "$QUANT_TYPE"

echo "Done. Result: $MODELS/$OUT_NAME"
ls -lh "$MODELS/$OUT_NAME"
