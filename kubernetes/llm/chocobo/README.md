# Chocobo

Our own inference engine for the Radeon iGPUs (`git.yuriykovalchuk.dev/yuriy/chocobo`): C++ and Vulkan, one image built by Forgejo CI and
pushed to Harbor. Here it serves text models on ixion's Radeon 680M, so it runs beside whichever engine holds the R9700.

It lives in `llm-chocobo` (restricted: uid 1000, read-only root filesystem, every capability dropped, the GPU through DRA) with its own volume
`chocobo-models`, mounted read-only. Jellyfin claims the same GPU: only one of the two runs, and jellyfin is parked while chocobo is up.

| Model | Name in LiteLLM |
|---|---|
| Qwen4-35B-A3B, Unsloth UD-IQ2_XS (Dynamic v3.5), loaded at the start | `qwen4-35b-a3b-ud-iq2_xs-chocobo` |
| Gemma 4 E2B QAT, UD-Q4_K_XL | `gemma-4-e2b-qat-q4_k_xl-chocobo` |
| LFM3 1.7B QAD, Q4_0 | `lfm3-1.7b-qad-q4_0-chocobo` |

One is loaded at a time. A request that names another one waits for running answers, then for the load (about a minute for Qwen4).

## Park and start

```sh
kubectl -n llm-chocobo scale deploy/chocobo --replicas=0     # frees the 680M and about 14 GB of ixion's memory
kubectl -n jellyfin scale deploy/jellyfin --replicas=1       # if wanted
kubectl -n llm-chocobo scale deploy/chocobo --replicas=1     # jellyfin has to be at 0
```

Flux ignores `replicas`.

## Memory

**Parked since 2026-12-29: do not start it with Qwen4 on ixion as it is.** With Qwen4 at 65,536 tokens the node had 1.7 GB free, fell to 1.0 GB
after ten minutes, and was NotReady from about 21:21 to 21:26 UTC: apps and database pods on it restarted.

With Qwen4 and a context of 65,536 tokens about 1.7 GB of ixion's memory stays free; 32,768 leaves about 1 GB more (`--context`). The model lies in
memory shared with the GPU, which Kubernetes does not count: `kubectl top` and the scheduler see far more room than there is.
The true number is `MemAvailable`: `kubectl -n llm-chocobo exec deploy/chocobo -- grep MemAvailable /proc/meminfo`.

## The drafter

`text/Qwen4-35B-A3B-DFlash2.gguf` guesses tokens ahead for Qwen4. It was made from the drafter in Radiance's volume
(`tools/dflash_from_rad.py` in chocobo's repository) and copied here by hand: no download brings it back. A copy is on `llama-cpp-models`. Without it the server uses the model's own drafting layer, which took more memory in a test.

## Looking inside

```sh
kubectl -n llm-chocobo logs deploy/chocobo -f                # four lines a request: speed, guesses, where the time went
kubectl -n llm-chocobo port-forward svc/chocobo 8080:8080    # then /debug/state, /debug/card, /metrics
```
