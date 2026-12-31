# Tonberry

Our own inference engine for the R9700 (`git.yuriykovalchuk.dev/yuriy/tonberry`): written from zero for this
one card, a Go server with an OpenAI-compatible API and the engine it starts. Its CI builds the image and the
Helm chart and pushes both to Harbor. The measurements are in the repository's `results.md`.

It lives in its own namespace, `llm-tonberry` (restricted: uid 1000, read-only root filesystem, every
capability dropped, the card through DRA), with its own volume `tonberry-models` on bahamut's NVMe,
mounted read-only at `/models`. The R9700 is exclusive: never run it beside Strata or Radiance.

| Model | Name on the server | Name in LiteLLM |
|---|---|---|
| Qwen4-35B-A3B, Unsloth UD-Q4_K_XL (Dynamic v3.5) | `qwen4-35b-a3b-ud-q4_k_xl` | `qwen4-35b-a3b-ud-q4_k_xl-tonberry` |
| NemoChonk-Nano-95B-A7B, Unsloth UD-Q4_K_XL | `nemochonk-nano-95b-a7b-preview-ud-q4_k_xl` | not listed yet |

One is on the card at a time: a request that names the other one loads it. NemoChonk keeps about 28 GiB of
the node's memory while it is loaded.

## Files

- `base/helm-release.yaml`: everything that can be set: the models, their contexts, which one is loaded first.
- `base/oci-repository.yaml`: the version of the chart, and with it of the image.
- `base/pvc.yaml`: the models' volume.
- `base/model-download/`: what is on that volume, fetched by the Job `tonberry-model-download` and checked
  against its SHA-256. A GGUF's drafter lies in the folder `dflash2/` beside it.

The chart's README and `values.yaml` in tonberry's repository (`charts/tonberry`) explain every setting.

## Start and park

Set `replicas: 1` in `base/helm-release.yaml`, with Strata and Radiance at 0:

```sh
kubectl -n llm-strata scale deploy/strata --replicas=0
kubectl -n llm-radiance scale deploy/radiance --replicas=0
kubectl -n llm-tonberry get job tonberry-model-download      # must be complete first
```

`kubectl -n llm-tonberry scale deploy/tonberry --replicas=1` (or `0`) does it for a while: the next upgrade, a new
version or a changed value, sets the number of the file again.

One chat at a time. A request waits for the one before it.

## Checks

The engine's self-tests compare every kernel with an exact calculation. They need the whole card
and no model, so run them with all engines parked:

```sh
kubectl apply -f kubernetes/llm/tonberry/selftest-job.yaml
kubectl -n llm-tonberry logs -f job/tonberry-selftest
kubectl delete -f kubernetes/llm/tonberry/selftest-job.yaml   # frees the card
```

The server's log (`kubectl -n llm-tonberry logs deploy/tonberry`) has a line when a request comes
and one when it is over, with speeds and times; `settings.server.log: full` adds the details.
`/metrics` has the
engine's and the card's figures (temperature, power, clocks, memory). The debug page is at `/debug`:
`kubectl -n llm-tonberry port-forward deploy/tonberry 8088:8080`, then `http://127.0.0.1:8088/debug`.

Only LiteLLM reaches the API (`network-policies/base/llm-tonberry.yaml`); the engine has no way out
of the cluster, and only the download Job reaches Hugging Face.

## New version

Set the tag in `base/oci-repository.yaml` to the chart's version, `0.1.<number of the CI run>`, once that run is
green; it brings its image. The self-tests' image in `selftest-job.yaml` is set by hand to the commit (seven characters).
