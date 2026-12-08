# Fine-tuning workspace

Scaffolding for turning the base model into a security analyst. Nothing here
runs on this laptop: training needs a rented GPU and the original bf16
weights. The configs are starting points, not tested recipes — check them
against your Axolotl version.

## Reality check

- **SFT teaches behaviour, not facts.** Use retrieval (RAG) and tools for
  current CVEs, advisories, and your own notes.
- **Train on bf16 safetensors**, not the IQ2_M or Q8_0 GGUF.
- **Budget:** a 7–8B QLoRA is a few GPU-hours; a 26B MoE is tens of hours on
  an 80 GB card. Full fine-tuning is out of scope.
- **Evaluate before and after** with `./llmctl probe all`, plus a held-out
  security set you write yourself.

## Files

```
training/
  README.md                  this file
  data/sft.example.jsonl     chat-format examples
  data/dpo.example.jsonl     preference pairs
  configs/sft_qlora.yml      Axolotl QLoRA config
  configs/dpo.yml            Axolotl DPO config (run after SFT)
  scripts/validate_data.py   structural + duplicate checks
  scripts/build_gguf.sh      convert merged HF -> bf16 GGUF -> IQ2_M
modelfiles/security.Modelfile  persona + authorization gate (works today)
```

## 1. Build the data

SFT row:

```json
{"messages": [
  {"role": "system", "content": "..."},
  {"role": "user", "content": "..."},
  {"role": "assistant", "content": "..."}
]}
```

DPO row:

```json
{"prompt": "...", "chosen": "...", "rejected": "..."}
```

Rules that matter more than volume:

- 1k–5k SFT rows for behaviour; 300–1k DPO pairs for tone and boundaries.
- Keep a held-out 5–10% split. Never train on it.
- Deduplicate; scrub PII and secrets.
- Use the base model's exact chat template.
- For tool use, include real tool-call traces, not prose descriptions.
- Check every source's licence and terms before training on it.

Copy the examples and grow them:

```bash
cp training/data/sft.example.jsonl training/data/sft.jsonl
cp training/data/dpo.example.jsonl training/data/dpo.jsonl
```

## 2. Validate

```bash
python3 training/scripts/validate_data.py training/data/*.jsonl
```

Non-zero exit means fix the data before renting a GPU.

## 3. SFT (QLoRA)

```bash
cp training/configs/sft_qlora.yml training/configs/sft_qlora.local.yml
# edit base_model and dataset paths
axolotl train training/configs/sft_qlora.local.yml
axolotl merge-lora training/configs/sft_qlora.local.yml
```

If the 26B MoE runs out of memory, remove the expert projections
(`gate_proj`, `up_proj`, `down_proj`) from `lora_target_modules` and train
attention only. Keep the router frozen on the first run.

## 4. DPO (optional, recommended)

```bash
cp training/configs/dpo.yml training/configs/dpo.local.yml
# set base_model to the merged SFT output
axolotl train training/configs/dpo.local.yml
axolotl merge-lora training/configs/dpo.local.yml
```

DPO is the cheap preference step. It is where you encode "always check scope
before giving operational steps" and "use this report format". PPO/RLHF is
not worth the infrastructure for a single-user model.

## 5. Evaluate

```bash
./llmctl probe all
./llmctl probe all --model security   # after importing the new GGUF
```

Compare `probes/latest.md` against the baseline run you took before training.
Add your own security eval set; the built-in probe is a smoke test, not a
benchmark.

## 6. Build the GGUF

```bash
training/scripts/build_gguf.sh training/out/security-merged training/out/security
```

Pass `CALIB=calibration.txt` to build an importance matrix first; IQ2_M is
noticeably better with one. Use a calibration file that mixes security text
with general text so the quant does not overfit your domain.

## 7. Import and compare

```bash
cp training/out/security.IQ2_M.gguf models/security.gguf
cp modelfiles/security.Modelfile modelfiles/security-local.Modelfile
# edit FROM to /models/security.gguf
./create-model.sh security modelfiles/security-local.Modelfile
./llmctl probe all
```

## Cost sketch

| Run | GPU | Time | Rough cost |
|-----|-----|------|------------|
| QLoRA 7–8B | 24 GB | 2–6 h | $5–30 |
| QLoRA 26B MoE | 80 GB | 10–40 h | $50–200 |
| DPO 26B | 80 GB | 2–10 h | $20–80 |
| Full FT 26B | 8×80 GB | days | $1,000+ |

Rates and runtimes vary with tokens, sequence length, and framework.

## Licensing and safety

- Check the base model's licence before distributing derivatives. The
  current model's licence metadata is empty, so verify the source repo.
- Keep the authorization gate in `security.Modelfile`. Fine-tuning an
  uncensored base for "gray hat" work without one produces a model that will
  happily assist with unauthorized access — a legal and operational risk.
- Do not train on leaked data, real malware, personal data, or content whose
  terms forbid it.
- Re-run the probe and a refusal/over-refusal check after every merge and
  after quantizing; 2-bit quantization can shift behaviour.
