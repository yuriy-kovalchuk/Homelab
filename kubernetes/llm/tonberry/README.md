# Tonberry

Our own inference engine for the R9700 (`git.yuriykovalchuk.dev/yuriy/tonberry`):
written from zero for this one card. One small image, built by Forgejo CI and pushed to Harbor:
a Go server with an OpenAI-compatible API, and the engine it starts.

**Status, 2026-12-28:** serves Qwen4-35B-A3B from Unsloth's GGUF (the main format) and from
Radiance's `.rad`. Qwen3.8-Flash-Next and NemoChonk are not on this engine yet. The measurements
are in the repository's `results.md`.

It lives in its own namespace, `llm-tonberry` (restricted: uid 1000, read-only root filesystem, every
capability dropped, the card through DRA), with its own volume `tonberry-models` on bahamut's NVMe,
mounted read-only at `/models`. The R9700 is exclusive: never run it beside Strata or Radiance.

| `MODEL_PATH` (under `/models/`) | Model | Name in LiteLLM |
|---|---|---|
| `qwen4-35b-a3b-v3.5/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf` | Qwen4-35B-A3B, Unsloth UD-Q4_K_XL (Dynamic v3.5) | `qwen4-35b-a3b-ud-q4_k_xl-tonberry` |

The model files are fetched by the Job `tonberry-model-download` (`base/model-download/models.txt`, the
downloader of the llm layer): 37 GB at the first apply, checked against their SHA-256.
A GGUF's drafter lies in the folder `dflash2/` beside it; a `.rad` holds its own.

## Start and switch

```sh
kubectl -n llm-strata scale deploy/strata --replicas=0
kubectl -n llm-radiance scale deploy/radiance --replicas=0
kubectl -n llm-tonberry get job tonberry-model-download      # must be complete first
kubectl -n llm-tonberry scale deploy/tonberry --replicas=1
# another model file on the volume (add it to models.txt first): restarts the pod
kubectl -n llm-tonberry set env deploy/tonberry MODEL_PATH=/models/<folder>/<first file>.gguf
```

Flux ignores `replicas` and `MODEL_PATH` (`env[0]`): keep it first.

## Settings

| Variable | Meaning |
|---|---|
| `MODEL_PATH` | the model file |
| `CONTEXT` | tokens of context (65536) |
| `DRAFTS` | the most drafts a step (7); 0 turns drafting off |
| `PORT`, `HOST` | where the server listens |
| `API_KEY` | optional: a key clients must send |
| `TONBERRY_ALLOWED_HOSTS` | host names the server answers to |

One chat at a time. A request waits for the one before it.

## Checks

The engine's self-tests compare every kernel with an exact calculation. They need the whole card
and no model, so run them with all engines parked:

```sh
kubectl apply -f kubernetes/llm/tonberry/selftest-job.yaml
kubectl -n llm-tonberry logs -f job/tonberry-selftest
kubectl delete -f kubernetes/llm/tonberry/selftest-job.yaml   # frees the card
```

The server's log (`kubectl -n llm-tonberry logs deploy/tonberry`) has four lines for each request:
`[request]`, `[prefill]`, `[decode]` and `[done]`, with speeds and times. `/metrics` has the
engine's and the card's figures (temperature, power, clocks, memory). The debug page is at `/debug`:
`kubectl -n llm-tonberry port-forward deploy/tonberry 8088:8080`, then `http://127.0.0.1:8088/debug`.

Only LiteLLM reaches the API (`network-policies/base/llm-tonberry.yaml`); the engine has no way out
of the cluster, and only the download Job reaches Hugging Face.

## New version

Set the image tag in `base/deployment.yaml` and `selftest-job.yaml` to the commit (seven
characters) once its CI run is green.
