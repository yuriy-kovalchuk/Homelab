# Strata

Strata serves one model at a time on the R9700 (bahamut), from upstream's ready-made
RDNA4 image (`ghcr.io/niko1221/strata:<version>-rocm-gfx120x`). The image's entrypoint
runs `strata launch` with the settings in the Deployment's env and saves them in the
preset `docker` on the volume.

## The volume (`strata-data`)

| Path | What |
|---|---|
| `Strata-data/models/` | model files (written by `strata-model-download`, see `base/model-download/models.txt`) |
| `Strata-data/packs/`, `Strata-data/mtp/` | prepared packs and the MTP draft layer (made offline by the launcher) |
| `install/strata-<tag>.json` | run settings the launcher writes (made again when the files or the image change) |
| `state/` | presets, the API key (`state/api-key`), the engine log (`state/strata/launch/docker.engine.log`) |

Strata 0.1.x kept models in `/data/models`, `/data/packs` and `/data/mtp`; the first
start of the upstream image moved them into `Strata-data/` (a rename). `config/` is
left over from 0.1.x and no longer read.

## Models on the volume

| `FAMILY` | `MODEL` | Model | Files |
|---|---|---|---|
| `qwen` | `IQ3_S` | Qwen3.8-Flash-Next GSQ-RCO IQ3_S (176B MoE, 256K context) | `models/IQ3_S/`, `packs/iq3_s/`, `mtp/` |
| `qwen36` | `Q8_0` | Qwen3.6-35B-A3B Q8_0 with MTP (35B MoE, 3B active) | `models/qwen36-Q8_0/` |
| `qwen36` | `UD-Q6_K_XL` | Qwen3.6-35B-A3B UD-Q6_K_XL with MTP (every expert in VRAM) | `models/qwen36-UD-Q6_K_XL/` |
| `nemochonk` | `Ultra` | Mistral 5 NemoChonk-Nano-95B-A7B, Strata's `.strata` build (95B MoE, 7B active) | `models/nemochonk/` (see below) |

A model must be fully downloaded (the `strata-model-download` Job `Complete`) before
switching to it: the pod has no internet egress, so the launcher only prepares files
that are already there.

## Switch

`FAMILY` and `MODEL` are set once by Flux and then ignored
(`clusters/workload-prd/flux-system/llm.yaml`), so they are switched live:

```sh
kubectl -n llm-strata set env deploy/strata FAMILY=qwen36 MODEL=Q8_0   # Qwen3.6-35B-A3B
kubectl -n llm-strata set env deploy/strata FAMILY=qwen MODEL=IQ3_S    # back to Flash-Next
kubectl -n llm-strata set env deploy/strata FAMILY=nemochonk MODEL=Ultra  # NemoChonk-Nano-95B-A7B
```

Changing the env restarts the pod (strategy `Recreate`). Each model runs under its own
preset: Flash-Next (`qwen`/`IQ3_S`) under `docker`, any other under `<family>-<model>`
(e.g. `nemochonk-ultra`), set by the Deployment's `command`. The launcher names a run
config after its preset and refuses to start a second model under one that belongs to
another ("The saved launch at …/launch/docker.json belongs to …"). If Strata is parked:

```sh
kubectl -n llm-strata scale deploy/strata --replicas=1
```

The R9700 is exclusive: scale `radiance` (namespace `llm-radiance`) to 0 first, or the
strata pod stays Pending.

## No API key

Strata serves without a key, as 0.1.x did. Upstream's entrypoint always launches with
`--access lan`, and the launcher will not serve beyond loopback without a key unless
it gets `--no-api-key`, which the entrypoint never passes. So the Deployment's
`command` runs upstream's entrypoint with that flag added to its launch line (a `sed`
at start, under the image's own `tini`). The preset then records `no_key: true`.

- After a bump, check the log: `could not add --no-api-key` means upstream changed the
  launch line, and Strata made a key instead (it fails safe). The entrypoint's
  "No API_KEY was set, so Strata made one" line is printed either way and is wrong
  when the flag applied.
- Who can reach it: the network policy (LiteLLM only: there is no route, every client
  goes through `ai.yuriykovalchuk.dev`) and the server's DNS-rebinding guard
  (`STRATA_ALLOWED_HOSTS`).
- To go back to a key, drop the `command` and set `API_KEY` (or let the first start
  make one: `/data/state/api-key`).

`/health` answers without a key either way (the probes use it).

## Check

```sh
kubectl -n llm-strata logs -f deploy/strata          # the launcher
kubectl -n llm-strata exec deploy/strata -- tail -f /data/state/strata/launch/docker.engine.log
```

The first start of a model checks its files and prepares the pack and draft layer
(minutes, offline); loading takes from under a minute (Qwen3.6) to a few minutes
(Flash-Next, ~47 GB of experts into RAM).

## Add a model

1. Add its files to `base/model-download/models.txt` under `Strata-data/models/...`, at
   the revision and with the SHA-256 Strata pins (`terminal/setup.py` `HF_REVISIONS`,
   the family modules in `terminal/strata_control/`).
2. Push; the `strata-model-download` Job runs again and fetches only new files.
3. When it is `Complete`, switch with `kubectl set env` as above.

## NemoChonk

Upstream's R9700 image carries the `strata-nemochonk` engine since 0.2.36, and the files are downloaded
(`models/nemochonk/`: Ultra, the DMTP5 drafter, the Vision shard and `tokenizer/`, at the
revision 0.2.40 still pins). Switch with `FAMILY=nemochonk MODEL=Ultra` as above. What
the other env values do for it:

- `KV=int8` is a Flash-Next word: the NemoChonk engine takes `bf16 | q8_0 | q4_0` and
  setup falls back to its default, bf16 (about 9 KiB a token, ~2.2 GiB at 256,000).
- `CONTEXT=256000` is fine (the model goes to 1M; upstream's default is 131,072).
- `VISION=cpu` is also what it picks on its own for a card under 40 GiB.
- `STRATA_SET` holds Flash-Next engine settings; NemoChonk's engine does not read them
  (the launcher warns about names it does not know, it does not refuse).
- Ultra is 47.2 GiB: the engine puts the hot experts on the R9700 (32 GB) and the rest in
  RAM. On 0.2.38 the pod peaked at ~55 GiB of the 58 Gi limit, with no OOM kills.
- DMTP5 drafting is on by default on RDNA4, but 0.2.38 dropped it here: the launcher saw
  the card as `AMD GPU 0` and logged "this graphics card does not draft with DMTP-5"
  (median 53 tok/s without it). 0.2.39 and later handle an unreadable card name. Check
  after every bump that this prints `"drafting": {"on": true`:
  ```sh
  kubectl -n llm-strata exec deploy/strata -- /opt/strata/terminal/python/bin/python3 -c \
    'import urllib.request as u; print(u.urlopen("http://127.0.0.1:8080/metrics").read().decode())' \
    | grep -o '"drafting": {"on": [a-z]*'
  ```

## Pitfalls

- **Keep the env order in `base/deployment.yaml`.** The Flux ignore rule points at
  `env[1]` (`MODEL`) and `env[3]` (`FAMILY`). `kubectl set env` edits existing names in
  place, so live and Git stay aligned; reordering the list in Git would make Flux
  ignore the wrong values.
- **Exact answers are pinned in `STRATA_SET`.** Upstream turns on defaults that trade
  accuracy for speed on gfx12 (the matrix-core QSA scorer past 28K tokens, the CPU
  prompt share, Q8_0 hyper-connection weights, MMQ prompt kernels for K-quant files);
  `STRATA_SET` turns each off and the engine never overrides a value that is set. After
  every bump, grep the engine log for "change the answers" / "answers differ" and check
  the engine's environment:
  ```sh
  kubectl -n llm-strata exec deploy/strata -- sh -c 'grep -i -E "change the answers|answers differ" /data/state/strata/launch/docker.engine.log'
  ```
  Also check upstream's `engine/include/strata/core/gfx12_extra.hpp` ("Changes the
  answers") for new ones.
- **Memory limit.** The entrypoint warns about the 58 Gi limit (Strata plans from the
  host's RAM). bahamut has ~60 GiB allocatable, so the limit stays; it loads and serves.
- **If the Deployment is ever recreated,** it starts from the Git defaults (Flash-Next
  IQ3_S); set the env again.
