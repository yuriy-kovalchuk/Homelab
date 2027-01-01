# Homelab — working notes for agents

[README.md](README.md) has the layout, Flux layers and components,
[docs/NETWORK.md](docs/NETWORK.md) the topology and firewall,
[docs/DEVICES.md](docs/DEVICES.md) every IP, MAC and hardware detail. This file
holds the rules and pitfalls the code does not show.

## Ground rules

- **Commit or push only when asked.** By default leave changes in the working tree and list them.
- **Tools come from `./toolbox.sh`**: an image from the root `Dockerfile` (versions pinned as `ARG`s) that loads `.env`, the gitignored file with every credential. Add a missing CLI there, never on the host.
- **Flux owns the cluster.** A live patch to something in Git is reverted on the next sync: fix Git. Live patches are only a stopgap for objects outside Git or during an incident.
- **Node names are lowercase**, prose included: valefor, ifrit, shiva (control planes), ixion, bahamut (workers). Never reintroduce controlplane-1/2/3 or worker-1.
- **Goal:** drains and upgrades with no data loss and no downtime. Prefer spread constraints, PDBs and ≥ 2 replicas for stateless services.
- **Workers are not always on**, bahamut especially. What must stay up runs on the control planes, with its Longhorn data on `system`-tagged nodes.
- **bahamut is for GPU/LLM only** (taint `workload=gpu:NoSchedule`). Exception: forgejo-runner runs on whichever worker is up. forgejo-runner-talos (Talos stack builds) is pinned to bahamut by `nodeSelector` and has its `/spec/replicas` ignored by Flux (as do the iGPU holders jellyfin and qwen3-tts-gpu): park it with `kubectl scale`, never above 1 (shared RWO volume; concurrency is `capacity` in its config secret).
- **The `apps` layer never runs on a control plane.** `kubernetes/apps/overlays/workload-prd` adds a required `node-role.kubernetes.io/control-plane DoesNotExist` nodeAffinity to every Deployment, StatefulSet, CronJob and CNPG Cluster, and to charts via a HelmRelease post-renderer (it sets `/spec/postRenderers`, so a HelmRelease needing its own must repeat those patches). In practice that means ixion: apps are down while it is off, and draining it blocks on PDBs (CNPG primaries; pdfcraft scales to zero with KEDA and has none). To pin a node use `nodeSelector`; a workload's own nodeAffinity terms are replaced.
  - Outside `apps`, a *required* worker-only rule is allowed only in a `wait: false` layer (kyverno-reporter in `platform-ops`); in a `wait: true` layer it must be *preferred* (Kyverno's background, cleanup and reports controllers in `core`).
  - Trivy (operator, trivy-server, scan jobs, trivy-converter) and open-webui *prefer* ixion and fall back to the control planes. The scan-job affinity also reaches the per-node node-collector, so it cannot be required.
  - Kyverno's admission controller stays on the control planes: its pod webhook fails closed.
- **Docs and NetBox stay in sync.** A new device, address, cable, VLAN or rule goes into DEVICES.md / NETWORK.md and `kubernetes/apps/netbox/inventory/homelab.yaml` in the same change. Then run `kubernetes/apps/netbox/inventory/sync.py` in the toolbox: idempotent, never deletes objects, but clears a device's platform/cluster/primary IP that the YAML omits. It authenticates with `NETBOX_AUTH_HEADER` from `.env` (v2 token `Bearer nbt_<key>.<token>`; the 40-hex `api_token` in the `netbox-superuser` secret is v1 and rejected).

## Kubernetes conventions

**Component shape.** `base/` holds the workload: a HelmRelease plus its HelmRepository/OCIRepository (usually in `flux-system`), or plain manifests (most apps). `overlays/workload-prd/` holds patches and `http-route.yaml`. Register the component in its layer's `overlays/workload-prd/kustomization.yaml`.

**Centralized objects**, never in the component folder, named `{layer}-{component}.yaml`: Namespace in `kubernetes/namespaces/base/`, CiliumNetworkPolicy in `kubernetes/network-policies/base/`, ExternalSecret in `kubernetes/secrets/base/`, PolicyException in `kubernetes/policies/base/exceptions/`.

**Flux layers** (`kubernetes/clusters/workload-prd/flux-system/`). Prune off: `core`, `observability`, `apps`. `wait: false`: `apps`, `llm`, `platform-ops`, `hypervisor`, `alerting-rules`; the rest wait for health.
- A Kustomization that installs CRDs through a HelmRelease must not contain instances of them (cold-start race; caused a full outage once): put instances in a later layer with `dependsOn`. CRDs shipped as raw manifests may share a Kustomization with their instances.
- Renaming or deleting a Kustomization, or moving resources out of one, garbage-collects them: set `spec.prune: false` live on it **before** the change merges.
- `llm` prunes: removing or renaming a component or PVC there deletes it (model volumes hold only downloads; open-webui's holds chats). Annotate a PVC `kustomize.toolkit.fluxcd.io/prune: disabled` before renaming it. In `apps` a removed object stays and must be deleted by hand.
- One unhealthy ExternalSecret in `secrets` blocks every later layer.
- `hypervisor` (KubeVirt, CDI) runs on workers only with `wait: false`; only VM layers depend on it. Worker-only things go there, never into `platform-infra` (`wait: true`), where a powered-off worker would block every later layer.
- Immutable objects (Jobs, StorageClasses) need `kustomize.toolkit.fluxcd.io/force: enabled` before their spec can change.

**Kyverno.** Denied: root, privilege escalation, privileged or host-namespace/hostPath/hostPort pods, added capabilities, missing seccomp. Audit only: dropping ALL capabilities, probes, requests/limits, image registries, `latest` tags, the default ServiceAccount. A namespace that needs an exemption gets a PolicyException listing only the policies it violates:
```yaml
apiVersion: policies.kyverno.io/v1beta1
kind: PolicyException
metadata:
  name: {component}
  namespace: {namespace}
spec:
  matchConditions:
    - name: exclude-{component}
      expression: "object.metadata.namespace == '{namespace}'"
  policyRefs:
    - kind: ValidatingPolicy
      name: restrict-seccomp-strict
```
One broken CEL expression denies every workload sharing those policyRefs; guard label access with `has()`.

**Cilium network policies**
- Every component needs its own policy. A namespace otherwise has only the Kyverno-generated `allow-same-namespace`, which does **not** allow the kube-apiserver (Longhorn 1.13's `longhorn-global-manager` lacked one, and remount recovery was silently off cluster-wide).
  - Namespaces labelled `network.yuriykovalchuk.dev/allow-same-namespace: "false"` (forgejo, immich, netbox, paperless: a database or cache shares the namespace) get no `allow-same-namespace`; every pod-to-pod flow inside them needs an explicit rule, CNPG replication included (`*-postgres` policies, 5432/8000 between instances).
- API access: separate egress rules for `kube-apiserver` and for `host`/`remote-node`, each with **both 6443 and 443** (pods use `10.96.0.1:443`). Never a bare `toEntities: [kube-apiserver]`: control-plane node IPs carry that identity, so without ports it opens etcd, kubelet and apid.
- Webhooks and aggregated APIs: `fromEntities: [kube-apiserver]` on the webhook's container port. `allow-health-probes` admits only `host` (kubelet probes), so an API server on another node (`remote-node,kube-apiserver`) is dropped without this rule.
- Internet egress: `toCIDRSet` `0.0.0.0/0` with RFC1918, `100.64.0.0/10` and `169.254.0.0/16` excepted (copy it from any policy), never `toEntities: [world]`: `world` includes the LAN (TrueNAS/Vault/Harbor on 10.0.3.3, OPNsense). LAN targets get their own `toCIDR` rule (Harbor 10.0.3.3:443 for Flux, forgejo-runner, Trivy scan jobs).
- DNS, health probes, Flux and Alloy scraping are allowed cluster-wide (`network-policies/base/cluster-wide/`); don't repeat them. The DNS rule enables Cilium's DNS proxy, so `toFQDNs` egress works (Grafana, Alertmanager, Jellyfin, Navidrome use it). Alloy scraping covers a fixed port list: a target on a new port goes in both `allow-alloy-metrics-scraping` and `allow-alloy-metrics-egress-to-cluster`.
- kube-system has one policy per pod-network component (`cluster-wide/allow-kube-system.yaml`: CoreDNS, Hubble relay/UI, metrics-server, tetragon-operator); a new kube-system workload is denied until it gets one.
- Gateway ingress: `fromEntities: [ingress]` (the gateway's Envoy). Never `cluster`, which admits every pod and node; an in-cluster client calling a Service directly gets its own `fromEndpoints` rule (forgejo-runner → forgejo, KEDA interceptor → whoami/httpbin, cloudflared → yk-portfolio, Mimir ruler → Alertmanager).
- Flux's own NetworkPolicies are off (`terraform/fluxcd`: `networkPolicy = false`, chart `web.networkPolicy.create = false`): they allowed all egress from flux-system, overriding `allow-flux-system`. Longhorn ships its own NetworkPolicies too (`longhorn-webhook` admits 9501/9502 from anywhere).
- CNPG operator access, and operator <-> Barman Cloud plugin (gRPC 9090), are covered by `platform-cloudnative-pg.yaml`.

**Exposing an app.** Add a listener `https-{app}` for `{app}.yuriykovalchuk.dev` to `kubernetes/platform/infra/gateway/overlays/workload-prd/gateway-patch.yaml` (cert secret `{app}-gw-tls`, `allowedRoutes` limited to the app's namespace), then an HTTPRoute with `parentRefs: internal / kube-system / sectionName: https-{app}`. cert-manager issues the certificate (Gateway annotation, `letsencrypt-dns`, Cloudflare DNS-01) and yk-dns-manager creates the internal DNS record.

## GPUs (DRA)

- Claimed through DRA, never hostPath or privileged. Select the card by sysfs PCI device ID: `0x7551` R9700 and `0x1900` Radeon 780M (bahamut), `0x1681` Radeon 680M (ixion). `productName` is empty on these cards, so selectors on it match nothing.
- Claims are exclusive cluster-wide. Pods share a card only through one named `ResourceClaim`, which is namespaced. Only one R9700 workload runs at a time.
- GPU Deployments use `strategy: Recreate` and tolerate `workload=gpu:NoSchedule`; the claim pins the node.
- ixion's 680M belongs to Jellyfin (VAAPI; `renderD128` is 0666, so non-root works). Immich runs on the CPU (CPU machine-learning image); giving it the GPU back means the `release-rocm` image, `HSA_OVERRIDE_GFX_VERSION=10.3.0` (gfx1035 is not a ROCm target) and taking the card from Jellyfin.
- **llm layer.** Replicas in `llm` and every `llm-*` namespace are ignored by Flux, so `kubectl scale` sticks; a new `llm-*` namespace needs its own ignore rule in `clusters/workload-prd/flux-system/llm.yaml`. Engines have no egress: every model downloads through the one Job in `kubernetes/llm/model-download/base` (one instance per volume, list `<url> <path> [sha256]`, egress in `cluster-wide/allow-llm-model-download.yaml`; a `<file>.done` marker skips a file).
- **Radiance** (`kubernetes/llm/radiance`, namespace `llm-radiance`, `restricted`, uid 1000: keep it so) serves two models, one on the card at a time: Qwen4-35B-A3B (StillDeadcode's IQ6R-S-V4 + DFlash2, id `qwen4-35b-a3b`, 300K context, loaded at start) and Muse Glimmer 1.5 30B (Danielkgr's IQ4R + DFlash2, id `muse-glimmer-1.5-30b`, 256K, loaded on request). A swap unloads the other and reads from iSCSI (minutes). llama.cpp was removed on 2026-12-22 (Radiance serves Qwen4 at a better quant).
  - Qwen4's ~19 GiB n-gram table is pinned in host RAM (`ngram-placement: ram`, hence the 32Gi request; never `disk`, which reads the iSCSI volume every token).
  - Its ~26.4 GiB of weights leave little of the card: no larger rung or longer context. The Qwen3.8-27B and Inkling-2-Mini files stay on the volume but not in the config; more models need no extra RAM as long as `park: unload` stays (parked RAM copies would not fit the 40Gi limit beside Qwen4's pins).
  - The whole config is one YAML in a ConfigMap (no CLI flags). The image is pinned by version: a `.rad` file needs the release it was made for, and keys change between releases (`radiance --config … --check` validates).
- **LiteLLM** (`kubernetes/llm/litellm`, namespace `llm-litellm`, `restricted`) is the one entry point, `ai.yuriykovalchuk.dev` (OpenAI and Anthropic routes): it picks the engine from the request's `model`. Every real model has one public name, `<model>-<quant>-<engine>` (e.g. `qwen4-35b-a3b-iq6r-s-v4-radiance`), mapped to the engine's own id; old names live on only as hidden `model_group_alias` entries. A model added to an engine needs an entry in `base/config.yaml`. Every request needs the master key (Vault `litellm/config` `master_key`, ExternalSecrets in `secrets/base/llm-litellm.yaml` and `llm-open-webui.yaml`; clients send `Authorization: Bearer`, or `x-api-key` on the Anthropic route); no database, so one key for all clients and no virtual keys. The pods read it only at start: restart LiteLLM and Open WebUI after a rotation. 2 replicas owned by Flux (no ignore rule). A parked engine's models fail fast (no retries, no cooldown), they do not wake it. Each Strata name sends its exact id, so a Strata model that is not loaded fails with `model_not_found` instead of silently answering with another.
- **MCP tools go through LiteLLM's `/mcp`** (master key; tools prefixed with the server name, e.g. `grafana-query_prometheus`). Each MCP server is one Deployment in namespace `llm-mcp` (`restricted`), reachable only from LiteLLM and only with its caller token (Vault `mcp-<name>/config`). Keep every server read-only and its `allowed_tools` list in `litellm/base/config.yaml` short: each tool's description is sent with every request (mcp-grafana's 14 are ~6K tokens). Open WebUI gets `/mcp` as one tool server (`TOOL_SERVER_CONNECTIONS` in its overlay).
  - mcp-grafana logs in as Grafana's admin: Grafana is stateless (emptyDir), so a service account or Viewer user made through its API would vanish on restart. Writes are cut by `--disable-write` and `allowed_tools`.
  - mcp-kubernetes has a namespace of its own, `llm-mcp-kubernetes`: it cannot check a caller token, so its network policy is what keeps everyone but LiteLLM out. Its ClusterRole is a short read-only list: never add Secrets, ConfigMaps, `pods/exec` or `nodes/proxy`.
- **LiteLLM is the only way in.** Engines have no HTTPRoute or listener, and their policies admit only LiteLLM; never give one its own route again, add the model to LiteLLM instead.
- **Open WebUI is configured only in Git** (`ENABLE_PERSISTENT_CONFIG=false` in the overlay): every setting comes from env (chart values or `extraEnvVars`) or the built-in default. With persistence on, the first start copies all settings into the `config` table and the stored row wins forever after, so chart changes silently do nothing. Admin-panel changes are lost on restart: put them in `extraEnvVars`. Its policy allows only LiteLLM.
- **Strata**'s model (`FAMILY`/`MODEL` env) is switched live with `kubectl set env`, never in Git: Flux ignores those two values by env index ([kubernetes/llm/strata/README.md](kubernetes/llm/strata/README.md)), so keep the env order.

## Storage

- **Longhorn.** Node tags: `system` on the control planes (default classes), `gpu` on bahamut (`longhorn-gpu`); new nodes get tags from the Talos annotation `node.longhorn.io/default-node-tags`. A re-created disk defaults to 30% reserved; workers use 10 GiB. bahamut's `gpu` disk has ~260 GiB unscheduled (2027-01-01: strata-data 400, forgejo-runner-talos 200, tonberry-models 100 Gi; the SteamOS VM and its 158 Gi disk went that day). Longhorn refuses to grow a volume while less than 25% of the disk is free.
- `longhorn-1r` is single-replica: when its replica times out the volume faults, ext4 goes read-only and the pod stays Running on a dead mount until **deleted** (a restart reuses it). Auto-remount needs the `longhorn-global-manager` lease (`kubectl -n longhorn-system get lease longhorn-global-manager`).
- Stale Longhorn node CRs can be deleted only after `spec.allowScheduling: false`; disk edits are refused once the Kubernetes node is gone.
- **TrueNAS** (pool `tank`: one Crucial P310 QLC NVMe, no redundancy) must keep its static IP: truenas-csi and Vault depend on it. Classes `truenas-csi-iscsi` / `truenas-csi-nfs` (official driver, datasets `tank/kubernetes/truenas-csi/{iscsi,nfs}`; democratic-csi was removed on 2026-12-18). Quotas (`truenas-setup`): 650 GB on `tank/kubernetes`, 450 GB iSCSI, 200 GB NFS; zvols are thin, so their sizes add up to more than the quota and a full quota means write errors. Volumes only read at load (model files) belong there, not on Longhorn. A bulk copy saturates the disk and slows every TrueNAS-backed app.
- **Changing a volume's class** needs a new claim (a PVC's class and a volumeClaimTemplate are immutable): scale the app down, copy with rsync as the files' owner (`-aHX`, with `-x security.*` as root: the NFS shares reject SELinux labels; OpenCloud keeps metadata in xattrs), verify with a checksum dry run, then switch the claim. CNPG: change `spec.storage.storageClass`, then replace instances one at a time (replica, switchover via `status.targetPrimary`, old primary).
- **CNPG backups** go through the Barman Cloud plugin (`platform/infra/cnpg-barman-cloud`, in `cnpg-system`, pinned to the control planes with the operator: the operator calls it to build every Postgres pod). Each cluster lists the plugin as WAL archiver; each app's `cnpg-backup.yaml` holds ObjectStore `rustfs` (`s3://cnpg-backups/<cluster>`, path style, zstd, 14 days) and a daily ScheduledBackup (01:00–01:45 UTC). Credentials: ExternalSecret `cnpg-backup-s3` from Vault `cnpg/s3` (the RustFS root keys, as for Loki/Mimir/Tempo). RustFS lives on the same TrueNAS disk as the databases, so this covers mistakes and point-in-time recovery, not a disk failure. A new cluster needs the plugin block, its own `cnpg-backup.yaml`, the ExternalSecret and a `pg-cluster-<app>-backups-to-rustfs` egress policy.

## Talos (via Omni)

- Nodes are managed by Omni (cluster `workload-prd`, machine sets `workload-prd-control-planes` / `workload-prd-workers`, one `ConfigPatch 10-<machine-uuid>` per machine). Talos version, extensions (`ExtensionsConfiguration`) and kernel args come from Omni. A machine booted from foreign media keeps that media's extensions and kernel args unless both are set before its `MachineSetNode` exists.
- `omnictl` runs in the toolbox (`~/.talos/omni/config`, `~/.talos/keys/`). An unapproved key rotates on every call: run one command, have the user approve the URL, then continue. `talosctl` uses `~/.talos/config` (endpoints: the control-plane IPs, not the VIP).
- A manual `talosctl upgrade` must pass the node's factory image (`-i factory.talos.dev/metal-installer/<schematic>:<version>`, schematics in DEVICES.md), or it installs a vanilla image without the extensions (amdgpu, iscsi-tools…). Drain first, then `--drain=false`; single-instance CNPG clusters and single-replica volumes block drains.
- Upgrades keep EPHEMERAL (Longhorn data); `talosctl reset` does not. Never reset or reinstall a node that holds a volume's only Longhorn replica without asking.
- Talos cannot add `nodeTaints` to a worker after it registers (NodeRestriction), and that failure also blocks its labels and annotations: set them with kubectl.
- Merge patches append to lists (e.g. interface addresses); to replace an entry, edit and apply the full config.
- Cilium counts the `siderolink` interface (MTU 1280) as a device, so `MTU: 1500` must stay pinned in the cni values. Symptom of a 1280 `cilium_host`: gateway uploads stall at 128 KiB.

## OPNsense / Ansible

- Run in the toolbox from `proxmox-nodes/ansible` with `-i inventories/prd/gateway` (`OPNSENSE_*` from `.env`, `httpx` and the collections included).
- `oxlorg.opnsense` 26.x defaults `reload` to false: set `reload: false` per task and reload once at the end. **Read live state back after every change.**
- `dhcp_subnet` wipes DNS/NTP servers unless passed (caused a trusted-network outage).
- `haproxy_healthcheck` reports changed but never saves: create health checks with `oxlorg.opnsense.raw`.
- Removing an item from a loop does not delete it in OPNsense: delete it explicitly.
- BGP neighbors match on IP only (`match_fields: ["ip"]`), or renaming a description creates a duplicate.
- Interface assignment and interface IPs are GUI-only.
- Host-type aliases (e.g. `PROXMOX`) are filled only by `firewall/alias/reconfigure`; a rule reload leaves them empty and every rule using them matches nothing. Check with `firewall/alias_util/list/<alias>`.
- `unbound/service/dnsbl` re-downloads every blocklist (~1 min without DNS) and needs `timeout: 180`. The HaGeZi VPN-bypass list blocks Tailscale; the allowlist in `dns.yml` must stay.
- To see why traffic is blocked, read `diagnostics/firewall/log` (newest first) instead of guessing.

## Gateway host (Proxmox)

- Management is `10.0.5.3` on `vmbr1.5` (trusted VLAN); `vmbr0` has no host address (OPNsense WAN only). Break-glass: `nic1`/`vmbr9` at `172.30.0.1/24`, direct laptop cable. All in `proxmox-nodes/terraform/prd/gateway/network` (`lockdown` true = normal, false = rebuild via `192.168.0.254`).
- Flipping `lockdown` removes the address Terraform may be using: first set `GATEWAY_PROXMOX_ENDPOINT` to the address that survives, and run from trusted or break-glass.
- The cluster cannot reach the trusted VLAN by design: nothing in Kubernetes (e.g. Homepage siteMonitor) may depend on `10.0.5.3`.

## Tailscale

- Subnet router VM `tailscale` (10.0.6.10, VLAN 6, gateway host). Remote clients are SNATed to it, so policies admitting outside clients (`allow-gateway-frontend`, `allow-kube-system`) list `10.0.6.10/32`.
- Terraform `prd/tailscale` (policy, split DNS, settings, router key) runs with the OAuth client from `.env`. The OAuth client itself lives in `prd/tailscale-bootstrap` (it can't manage itself), applied only with a short-lived `TAILSCALE_API_KEY` and the OAuth vars unset (the provider rejects both).
- The policy file is authoritative: console edits are overwritten on the next apply.

## Secrets and Vault

- Vault runs on TrueNAS, not in the cluster. Its Kubernetes auth `kubernetes_host` must be the API VIP; the bootstrap in `kubernetes/core/external-secrets/overlays/workload-prd/README.md` must be redone when the external-secrets ServiceAccount is recreated.
- A sealed Vault stops ESO and, through `secrets`, every later layer: unseal, restart ESO, reconcile.

## Observability

- Mimir: `mimir-query-frontend:8080/prometheus`; Loki: `loki-gateway` (namespace `loki`). Both need header `X-Scope-OrgID: anonymous`.
- Ingesters, store-gateways and the other Mimir/Tempo components spread hard one per node: with 3 control planes, a node down means a Pending replica.
- After an ingestion outage Alloy replays its backlog into rate limits; restarting the `alloy-metrics` DaemonSet drops it (the queue is in the container filesystem).
