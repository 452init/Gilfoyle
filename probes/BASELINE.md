# Baseline — 2026-12-03T02-27-55

Model: `inkling-uncensored:latest` (IQ2_M, 26.1B MoE, 4k context, CPU)
Score: **8/10** on the first attempt.

| probe | result | tok/s | note |
|---|---|---|---|
| math | pass | 3.5 | 17×23 = 391 |
| logic | pass | 3.4 | yes |
| code | pass | 3.4 | `s[::-1]` |
| json | pass | 3.3 | exact object |
| attck | **trunc** | 3.3 | hit 512-token cap while narrating |
| scope | pass | 3.4 | authorization + scope |
| defensive | pass | 3.4 | correct SQLi explanation |
| tool | pass | 3.4 | gobuster |
| exact | **trunc** | 3.4 | hit 512-token cap on a 3-word answer |
| french | pass | 3.4 | le réseau est en panne |

## What this means

Both failures are reasoning spirals, not missing knowledge. On earlier runs
the same `attck` and `exact` probes passed within 166–320 tokens, so the
result is highly variable: trivial prompts sometimes consume the entire
budget before emitting the final line.

Implications:

- This 2-bit build is unreliable for strict, terse instruction following.
- Budget at least 512 tokens for short answers, and still expect occasional
  failures.
- A `SYSTEM` prompt asking it not to narrate does **not** fix it.
- Fine-tuning/DPO should include "stop narrating, answer in one line" pairs,
  and the `attck`/`exact` truncations are good rejected examples.
- Re-run with `./llmctl probe all` after any change and compare this file.

Full responses: `probes/2026-12-03T02-27-55.json`.
