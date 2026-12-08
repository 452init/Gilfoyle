#!/usr/bin/env bash
# Resume the Q8_0 download using 8 parallel HTTP range requests.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/models"
FILE=Inkling-2-Mini-Uncensored-Q8_0.gguf
URL='https://huggingface.co/AtomicChat/Inkling-2-Mini-Uncensored-GGUF/resolve/main/Inkling-2-Mini-Uncensored-Q8_0.gguf'
TOTAL=27820099328
PARTS=8

SIZE=$(stat -c %s "$FILE")
echo "Existing bytes: $SIZE / $TOTAL"
if [ "$SIZE" -ge "$TOTAL" ]; then
  echo "Already complete."
  exit 0
fi

REMAIN=$((TOTAL - SIZE))
CHUNK=$(( (REMAIN + PARTS - 1) / PARTS ))
rm -f part.*

pids=()
for i in $(seq 0 $((PARTS - 1))); do
  START=$((SIZE + i * CHUNK))
  END=$((START + CHUNK - 1))
  if [ "$END" -ge "$TOTAL" ]; then END=$((TOTAL - 1)); fi
  {
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
      if curl --http1.1 -fsSL --retry 3 --retry-all-errors \
           -r "${START}-${END}" -o "part.$i" "$URL"; then
        echo "part.$i done ($(stat -c %s "part.$i") bytes)"
        exit 0
      fi
      sleep 5
    done
    echo "part.$i FAILED"
    exit 1
  } &
  pids+=($!)
done

fail=0
for pid in "${pids[@]}"; do wait "$pid" || fail=1; done
if [ "$fail" -ne 0 ]; then
  echo "Some parts failed; do not concatenate."
  exit 1
fi

for i in $(seq 0 $((PARTS - 1))); do cat "part.$i" >> "$FILE"; done
FINAL=$(stat -c %s "$FILE")
echo "Final size: $FINAL / $TOTAL"
if [ "$FINAL" -ne "$TOTAL" ]; then echo "SIZE MISMATCH"; exit 1; fi
rm -f part.*
echo "Download complete."
