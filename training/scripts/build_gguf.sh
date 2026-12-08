#!/usr/bin/env bash
# Convert a merged HF checkpoint to GGUF and quantize it to IQ2_M.
#
#   training/scripts/build_gguf.sh /path/to/merged-hf training/out/security
#
# Optional:
#   CALIB=/path/to/calibration.txt   build an imatrix first (recommended)
#   IMATRIX=/path/to/imatrix.gguf    reuse an existing imatrix
#   LLAMA_CPP=~/src/llama.cpp        llama.cpp checkout
#   LLAMA_BIN=.../build/bin          directory with llama-quantize
set -euo pipefail

SRC="${1:?usage: $0 HF_DIR OUT_PREFIX}"
OUT="${2:?usage: $0 HF_DIR OUT_PREFIX}"

LLAMA_CPP="${LLAMA_CPP:-$HOME/llama.cpp}"
BIN="${LLAMA_BIN:-$LLAMA_CPP/build/bin}"
CONVERT="$LLAMA_CPP/convert_hf_to_gguf.py"

[[ -d "$SRC" ]] || { echo "no such directory: $SRC" >&2; exit 1; }
[[ -f "$CONVERT" ]] || { echo "missing $CONVERT (set LLAMA_CPP)" >&2; exit 1; }
[[ -x "$BIN/llama-quantize" ]] || { echo "missing $BIN/llama-quantize (set LLAMA_BIN)" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
BF16="${OUT}.bf16.gguf"

echo "Converting $SRC -> $BF16"
python3 "$CONVERT" "$SRC" --outfile "$BF16" --outtype bf16

IMATRIX="${IMATRIX:-}"
if [[ -z "$IMATRIX" && -n "${CALIB:-}" ]]; then
  [[ -x "$BIN/llama-imatrix" ]] || { echo "missing $BIN/llama-imatrix" >&2; exit 1; }
  IMATRIX="${OUT}.imatrix.gguf"
  echo "Building imatrix from $CALIB -> $IMATRIX"
  "$BIN/llama-imatrix" -m "$BF16" -f "$CALIB" -o "$IMATRIX"
fi

QARGS=()
if [[ -n "$IMATRIX" ]]; then
  QARGS=(--imatrix "$IMATRIX")
else
  echo "warning: no imatrix; IQ2_M quality will be worse." >&2
  echo "         set CALIB=calibration.txt for a better result." >&2
fi

echo "Quantizing -> ${OUT}.IQ2_M.gguf"
"$BIN/llama-quantize" "${QARGS[@]}" "$BF16" "${OUT}.IQ2_M.gguf" IQ2_M

ls -lh "$BF16" "${OUT}.IQ2_M.gguf"
cat <<EOF

Next steps
  1. cp ${OUT}.IQ2_M.gguf models/security.gguf
  2. duplicate modelfiles/security.Modelfile and set:
         FROM /models/security.gguf
  3. ./create-model.sh security modelfiles/security-local.Modelfile
  4. ./llmctl probe all
EOF
