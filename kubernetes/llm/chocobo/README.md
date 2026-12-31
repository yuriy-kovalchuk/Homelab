# chocobo

Our own inference engine for the Radeon iGPUs (`git.yuriykovalchuk.dev/yuriy/chocobo`, C++20 and Vulkan). Its CI builds the image and the Helm chart and
pushes both to Harbor. Here it serves text and speech models beside whichever engine holds the R9700.

It lives in `llm-chocobo` (restricted: uid 1000, read-only root filesystem, every capability dropped, the GPU through DRA). LiteLLM is the only way in, at
the Service `chocobo`.

| Model | Name in LiteLLM | ixion | bahamut |
|---|---|---|---|
| Qwen4-35B-A3B, Unsloth UD-IQ2_XS | `qwen4-35b-a3b-ud-iq2_xs-chocobo` | no | yes |
| Gemma 4 E2B QAT | `gemma-4-e2b-qat-q4_k_xl-chocobo` | yes | yes |
| LFM3 1.7B QAD | `lfm3-1.7b-qad-q4_0-chocobo` | yes | yes |
| Qwen3-ASR 0.6B, 1.7B (speech to text) | `qwen3-asr-0.6b-q8_0-chocobo`, `qwen3-asr-1.7b-q8_0-chocobo` | yes | yes |
| Qwen3-TTS 1.7B voice design, 0.6B with voices (text to speech) | `qwen3-tts-1.7b-voicedesign-q8_0-chocobo`, `qwen3-tts-0.6b-base-q8_0-chocobo` | yes | yes |

One is loaded at a time: a request loads the one it names, after the answers of another one. After 15 minutes without a request it is unloaded.

## Files

- `base/helm-release.yaml`: everything that can be set. `node: ixion` or `node: bahamut` moves it to the other machine and its GPU.
- `base/oci-repository.yaml`: the version of the chart, and with it of the image.
- `base/pvc.yaml`: the models' volume, on TrueNAS over NFS. Each model is copied to the node's own disk before it is loaded.
- `base/model-download/`: what is on that volume. Files that are there are not fetched again.

The chart's README and `docs/agent.md` in chocobo's repository explain every setting.

## Park and start

Jellyfin claims ixion's GPU too: only one of the two runs, and jellyfin is parked while chocobo is there.

```sh
kubectl -n llm-chocobo scale deploy/chocobo --replicas=0     # frees the GPU
kubectl -n jellyfin scale deploy/jellyfin --replicas=1       # if wanted
kubectl -n llm-chocobo scale deploy/chocobo --replicas=1     # jellyfin has to be at 0
```

A new version of the chart or a changed value may start it again: `replicas: 0` in the values keeps it parked.

## Memory

A model lies in memory shared with the GPU, which Kubernetes does not count: `kubectl top` and the scheduler see far more room than there is. The true
number is `MemAvailable`, on the page `/debug` and in the model lines of the log.

**No Qwen4 on ixion:** on 2026-12-29 it left the node 1.0 GB, and ixion was NotReady for five minutes. So its files are not mounted there. `memory_floor_mib`
refuses a model that would leave less, and unloads it when other programs take the memory. Do not lower it.

## What has no download

- `text/Qwen4-35B-A3B-DFlash2.gguf` guesses tokens ahead for Qwen4. It was made from the drafter in Radiance's volume (`tools/dflash_from_rad.py` in
  chocobo's repository). Without it the server uses the model's own drafting layer, which took more memory in a test.
- `voices/`: private recordings, `NAME.wav` with what is said in `NAME.txt`.

## Looking inside

```sh
kubectl -n llm-chocobo logs deploy/chocobo -f
kubectl -n llm-chocobo port-forward svc/chocobo 8080:8080    # then http://localhost:8080/debug
```

The image has no shell: use `kubectl debug`, not `kubectl exec`. Chats are not saved on the disk. Steering files made in `/debug` are, on `chocobo-steering`.
