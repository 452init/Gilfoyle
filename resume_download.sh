#!/usr/bin/env bash
# Resumable 8-way range download of the Q8_0 source GGUF.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/models"
FILE=Inkling-2-Mini-Uncensored-Q8_0.gguf
URL='https://huggingface.co/AtomicChat/Inkling-2-Mini-Uncensored-GGUF/resolve/main/Inkling-2-Mini-Uncensored-Q8_0.gguf'
TOTAL=27820099328
BASE=3569864856          # bytes already in the main file before parts
PARTS=8
CHUNK=3031279309         # ceil((TOTAL-BASE)/8)

pids=()
for i in $(seq 0 $((PARTS - 1))); do
  part="part.$i"
  cur=$(stat -c %s "$part" 2>/dev/null || echo 0)
  if [ "$cur" -ge "$CHUNK" ]; then
    echo "$part complete"
    continue
  fi
  START=$((BASE + i * CHUNK + cur))
  END=$((BASE + (i + 1) * CHUNK - 1))
  if [ "$END" -ge "$TOTAL" ]; then END=$((TOTAL - 1)); fi
  {
    for attempt in $(seq 1 20); do
      if curl --http1.1 -fsSL -r "${START}-${END}" "$URL" >> "$part"; then
        break
      fi
      sleep 3
    done
    sz=$(stat -c %s "$part" 2>/dev/null || echo 0)
    echo "$part -> $sz / $CHUNK"
  } &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid" || true; done

fail=0
for i in $(seq 0 $((PARTS - 1))); do
  sz=$(stat -c %s "part.$i" 2>/dev/null || echo 0)
  if [ "$sz" -ne "$CHUNK" ]; then echo "part.$i incomplete: $sz"; fail=1; fi
done
if [ "$fail" -ne 0 ]; then echo "INCOMPLETE - rerun this script"; exit 1; fi

cat part.* >> "$FILE"
FINAL=$(stat -c %s "$FILE")
echo "Final size: $FINAL / $TOTAL"
if [ "$FINAL" -ne "$TOTAL" ]; then echo "SIZE MISMATCH"; exit 1; fi
rm -f part.*
echo "DOWNLOAD COMPLETE"
