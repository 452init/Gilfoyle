# Gilfoyle (llm-setup) — local quantization + hardened serving

Local setup for running `AtomicChat/Inkling-2-Mini-Uncensored` (26.1B MoE, Apache-2.0, abliterated) on this machine.
The model is quantized from the official **Q8_0** GGUF to **IQ2_M** following
`gguf-docs/commands.md`, then served by Ollama inside a locked-down container.

- Repo: `git@github.com:452init/Gilfoyle.git`
- Local path (this checkout): `~/MyWorkEnv/Gilfoyle`

## Layout
```
gguf-docs/       quantization specs (commands.md, k-quants.md, i-quants.md, ...) when present
models/
  Inkling-2-Mini-Uncensored-Q8_0.gguf             27.8 GB source (sha256 verified)
  imatrix.gguf                                    87 MB importance matrix
  Inkling-2-Mini-Uncensored-AD-IQ2_M-local.gguf   10.2 GB quantized result
quantize.sh      Phase 1: throwaway, no-network quantization container
docker-compose.yml  Phase 2: hardened Ollama + loopback-only relay
Modelfile        Ollama model definition (FROM the read-only GGUF)
ollama-entrypoint.sh  starts Ollama and imports the model on first boot
verify.sh        re-runs the isolation and inference checks
```

## Phase 1 — quantize outside the sandbox
```bash
./quantize.sh
```
What it actually runs (equivalent to the user's one-shot pattern, plus the
imatrix that IQ-quants require):

```bash
docker run --rm --network none \
  -v ~/MyWorkEnv/Gilfoyle/models:/models -w /app \
  ghcr.io/ggml-org/llama.cpp:full \
  --quantize --allow-requantize --imatrix /models/imatrix.gguf \
  /models/Inkling-2-Mini-Uncensored-Q8_0.gguf \
  /models/Inkling-2-Mini-Uncensored-AD-IQ2_M-local.gguf IQ2_M
```

Notes:
- `--allow-requantize` is required because the source is already Q8_0.
- `IQ2_M` requires an importance matrix; the published one from
  `mudler/Inkling-2-Mini-Uncensored-APEX-GGUF` is used.
- Result: 10.2 GiB, 3.29 bpw. 24 tensors fell back to K-quants because the
  imatrix has no rows for them; this is expected and only slightly larger.
- Source integrity matters: an earlier corrupted download produced
  `found nan value` during quantization. The current source matches the
  Hugging Face LFS SHA-256:
  `6fd27246406fa346f4cf27f5253b2beec5da0586ee257801394fa39f6cc0ce1d`.

## Phase 2 — serve sandboxed
```bash
# one-time: give the non-root container a writable model store
sudo docker volume create gilfoyle_ollama_store
sudo docker run --rm -v gilfoyle_ollama_store:/store busybox chown -R 1000:1000 /store

cd ~/MyWorkEnv/Gilfoyle
sudo docker compose up -d
```

> Note: Docker Compose project/volume names are derived from the directory name. The commands above match this checkout (`Gilfoyle`). If you still run from an older `llm-setup` checkout, the existing `llm-setup_*` volume/network names will still work for that copy.

### Why there is a `proxy` service
Docker refuses to publish ports for a network marked `internal: true`.
So the Ollama container stays on the internal network only, and a tiny
`alpine/socat` sidecar bridges `127.0.0.1:1337` → `ollama:11434`.
The relay has a read-only rootfs, no capabilities, no-new-privileges,
and speaks one fixed destination.

### Isolation properties (verified by `./verify.sh`)
- Ollama: `read_only` rootfs, `user 1000:1000`, `cap_drop: ALL`,
  `no-new-privileges`, not privileged, pids 256, 11 GB / 4 CPU limits.
- Only `/store` (named volume) and `/tmp` (tmpfs) are writable.
- GGUF, Modelfile and entrypoint are mounted `:ro`.
- Ollama has **no outbound network** and is on no non-internal network.
- API is published only on `127.0.0.1:1337` (not the LAN).
- `OLLAMA_NO_CLOUD=1`, single model, single parallel request, 4096 ctx,
  q4_0 KV cache.

## Use

**There is no web chat UI here.** `./llmctl up` starts the API only; opening
`http://127.0.0.1:1337` in a browser just says "Ollama is running". To talk
to a model, start an interactive terminal chat:

```bash
./llmctl chat gilfoyle      # or: security, inkling-uncensored
```

Type `:help` inside chat for `:clear`, `:model NAME` and `:q`. The model
streams its reasoning first, then the answer — a reply takes ~1 minute on
this CPU. Press `Ctrl+Alt+C` to open the same chat in a new terminal.

Raw API examples (for other tools):
```bash
curl http://127.0.0.1:1337/api/tags

curl http://127.0.0.1:1337/api/generate -d '{
  "model": "inkling-uncensored",
  "prompt": "Explain MoE inference in two sentences.",
  "stream": false
}'
```
OpenAI-compatible endpoint for local tools:
```bash
curl http://127.0.0.1:1337/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "inkling-uncensored",
  "messages": [{"role":"user","content":"Hello"}]
}'
```
It is a reasoning model: short `max_tokens` can be consumed by
`reasoning` before any `content` is emitted.

Performance on this CPU-only box (i7-8665U, 14 GB RAM): ~2.3 tok/s
generation, ~44 s first load. The 10 GB model fits via mmap; expect
paging under memory pressure.

## Control panel (`llmctl`)

`./llmctl` is a single-file, standard-library Python tool. It is the
friendly wrapper around Docker, so you never have to type `docker`
commands by hand.

```bash
./llmctl panel            # full-screen control panel
./llmctl panel-window     # same, in its own terminal window
./llmctl list             # print the keymap
```

### Desktop shortcuts
```bash
./llmctl hotkeys install  # Ctrl+Alt+L/U/D/N/C
./llmctl hotkeys remove
```

| Shortcut | Action |
|----------|--------|
| `Ctrl+Alt+L` | open the control panel window |
| `Ctrl+Alt+U` | start the model |
| `Ctrl+Alt+D` | stop the model |
| `Ctrl+Alt+N` | toggle the model's internet |
| `Ctrl+Alt+C` | open a chat with Gilfoyle |

The panel opens automatically after `./llmctl up` (disable with
`LLMCTL_AUTOPANEL=0`).

### Panel keys
| Key | Purpose |
|-----|---------|
| `j` / `k`, arrows | move |
| `g` / `G` | first / last |
| `/` | filter the list vim-style (`Esc` clears) |
| `:` | command mode (`:up`, `:net on`, `:prompt ...`) |
| `Enter` | run the selected action |
| letter keys | run that action directly, e.g. `u` start, `d` stop, `t` toggle net |
| `C` | chat in a new terminal (`Ctrl+Alt+C` on the desktop) |
| `P` | run the capability probe (`:probe all` for the full battery) |
| `?` | full keymap |
| `q` | quit |

### Shell usage
```bash
./llmctl up | down | restart | status
./llmctl net on|off|status|toggle
./llmctl chat gilfoyle       # interactive; :help and :q inside chat
./llmctl prompt "explain MoE routing"
./llmctl models | info | keepalive 30m | logs | verify
./llmctl probe quick | all | math code
./llmctl create gilfoyle modelfiles/assistant.Modelfile
```

### Capability probe (`P`)
A fixed battery for before/after comparisons:

```bash
./llmctl probe quick     # 3 fast checks, ~3 min on this CPU
./llmctl probe all       # 10 checks, ~12 min
./llmctl probe math code # pick specific IDs
./llmctl probe all --model security   # compare a named variant
```

Results are printed and saved to `probes/<timestamp>.json` plus
`probes/latest.md`. Each probe ends with an `ANSWER:` line; scoring looks
only at that line, so the model's reasoning cannot fake a pass. Probes that
hit the token limit are marked `TRUNC`, and probes that never produce a
clean answer fail.

This model is chatty in its reasoning stream. Some terse prompts (e.g. "one
word") can burn the whole budget before answering — that is a real
behaviour, not a harness bug. Use `./llmctl probe` as a regression check
after changing the Modelfile, quant, or fine-tune.

**Current baseline: 8/10** (IQ2_M, 4k context, CPU). `attck` and `exact`
hit the token cap on a 512-token budget; both had passed in earlier runs,
so this is reasoning variance, not missing knowledge. See
`probes/BASELINE.md` and the per-run JSON/Markdown files.

### Fine-tuning
See `training/README.md` for the data format, QLoRA/DPO configs, validation
script, and the merged-HF → GGUF → IQ2_M build. `modelfiles/security.Modelfile`
is a ready-to-use analyst persona with an authorization gate.

### Adding your own action
1. Add a function in `llmctl` and decorate it:
   ```python
   @act("backup", "Back up store", "tar the model volume", "Diagnostics")
   def a_backup(_arg: str) -> str:
       ...
       return "done"
   ```
2. Map a key to the action name in `SHORTCUTS`:
   ```python
   SHORTCUTS["b"] = "backup"
   ```
The panel, `list`, `help` and `:` command mode all pick it up
automatically. `help`, `category`, `input_label` and `confirm` are all
declared in the `@act(...)` decorator.

## Maintain
```bash
docker compose logs -f ollama
./verify.sh
docker compose down          # stop
docker compose up -d         # start again (model stays in the volume)
```

## Teardown / reclaim space
```bash
docker compose down -v       # also deletes the Ollama model store
rm models/Inkling-2-Mini-Uncensored-Q8_0.gguf   # 27.8 GB source
```
