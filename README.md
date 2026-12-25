# Homelab

Infrastructure as code for a small bare-metal homelab: an OPNsense router and
a TrueNAS storage VM on two Proxmox mini-PCs, and a five-node Talos
Kubernetes cluster (`workload-prd`, managed through Omni) synced by Flux.
Manual steps are written down next to the code they belong to.

| | |
|---|---|
| Kubernetes | Talos v1.14.6, Kubernetes v1.37.2, Cilium 1.20.6, Flux 2.10.2 |
| Nodes | Control planes valefor, ifrit, shiva; workers ixion, bahamut |
| Network | OPNsense: VLANs 3 storage, 4 Kubernetes, 5 trusted, 6 remote access; BGP to Cilium; HAProxy API VIP |
| Remote access | Tailscale subnet router VM on VLAN 6, no port forwards |
| Storage | Longhorn on the nodes, TrueNAS over NFS and iSCSI, RustFS S3 |
| Domain | `yuriykovalchuk.dev`: Cloudflare DNS, Let's Encrypt, Cloudflare Tunnel |

| Document | Contents |
|---|---|
| [docs/NETWORK.md](docs/NETWORK.md) | Topology, VLANs, switch ports, firewall, DNS, BGP |
| [docs/DEVICES.md](docs/DEVICES.md) | Hardware, IPs, MACs, GPUs, Talos schematics |
| [docs/POWER.md](docs/POWER.md) | Power draw and electricity cost |
| [AGENT.md](AGENT.md) | Conventions and pitfalls, for people and AI agents |

## Infrastructure

```mermaid
flowchart LR
    isp((ISP)) --- opn["OPNsense VM<br/>(Proxmox gateway)"]
    opn ===|VLAN trunk| sw["UniFi switch"]
    sw --- nas["TrueNAS VM<br/>(Proxmox storage)"]
    sw --- k8s["MERCUSYS switch<br/>valefor · ifrit · shiva · ixion"]
    sw --- bahamut["bahamut"]
    sw --- trusted["trusted PCs + WiFi"]
    opn --- ts["Tailscale VM<br/>VLAN 6"]
    ts -.->|outbound only| tailnet(("your devices"))
```

- **Control planes** (HP mini-PCs) run etcd, the platform and everything that
  must stay up. Longhorn data that must survive a worker being off stays on
  them (node tag `system`).
- **ixion** runs the whole `apps` layer, which never schedules on a control
  plane. Trivy, open-webui and Kyverno's background controllers prefer it. Its
  Radeon 680M serves Jellyfin.
- **bahamut** is off at times. It carries a Radeon AI PRO R9700 (OCuLink) and
  a Radeon 780M, runs the LLM stack, and is tainted `workload=gpu:NoSchedule`.
- **TrueNAS** serves NFS and iSCSI volumes and runs Vault, Harbor, RustFS,
  Traefik and Dockhand as apps.

## Repository layout

```
kubernetes/
├── clusters/workload-prd/
│   ├── flux-system/     One Flux Kustomization per layer
│   └── terraform/       Bootstrap: Cilium, Flux, Vault secrets, Cloudflare
├── namespaces/          Every Namespace
├── network-policies/    Every CiliumNetworkPolicy (+ cluster-wide/)
├── core/                Gateway API and prometheus-operator CRDs, cert-manager, external-secrets, Kyverno
├── policies/            Kyverno PolicyExceptions and mutating/generating policies
├── secrets/             ClusterSecretStore and every ExternalSecret
├── platform/infra/      Gateway, BGP, storage drivers, CNPG + backup plugin, GPU DRA driver, metrics-server
├── platform/ops/        Trivy, VPA/Goldilocks, Policy Reporter, cloudflared, Hubble UI, DNS manager, cleanup jobs, Tetragon
├── observability/       Mimir, Loki, Tempo, Alloy, Grafana, Alertmanager (+ alerting-rules/)
├── apps/                User-facing apps; NetBox inventory in apps/netbox/inventory/
├── llm/                 Strata, radiance, LiteLLM, mcp-grafana, Open WebUI
└── hypervisor/          KubeVirt, CDI, GPU passthrough (workers only) and vms/
proxmox-nodes/
├── terraform/           Terragrunt: VMs, TrueNAS datasets and apps, ACME, tailnet
└── ansible/             OPNsense, the Tailscale VM, the Docker VM
docs/
Dockerfile, toolbox.sh   The pinned toolbox
```

A component keeps its workload in `base/` and its cluster patches and
HTTPRoute in `overlays/workload-prd/`. Namespaces, network policies,
ExternalSecrets and PolicyExceptions live in the central folders instead.

## GitOps

Flux syncs `main`. Each top-level folder is a Flux Kustomization, ordered by
`dependsOn`:

```
namespaces
└── network-policies
    └── core
        ├── policies
        └── secrets
            └── platform-infra          (also after policies)
                ├── platform-ops
                ├── observability
                │   └── alerting-rules
                ├── apps                (also after policies)
                ├── llm                 (also after policies)
                └── vm-steamos          (also after hypervisor)
        hypervisor                      (after policies and secrets; workers only)
```

CRD-installing charts and their instances sit in separate layers, so a cold
start never applies an instance before its CRD. `platform-infra` holds only
what other layers need, so a broken tool in `platform-ops` blocks nothing.
`hypervisor` does not wait for health, so a powered-off worker never blocks a
layer that is not a VM. [AGENT.md](AGENT.md) has each layer's prune and wait
settings and the replica rules for `llm` and `apps`.

## Components

Versions are pinned in each HelmRelease and manifest.

| Layer | Components |
|---|---|
| core | Gateway API CRDs, prometheus-operator CRDs, cert-manager (Let's Encrypt via Cloudflare DNS-01), external-secrets (Vault), Kyverno + kyverno-policies |
| platform-infra | Cilium Gateway `internal` (one HTTPS listener per hostname), `letsencrypt-dns` issuer, BGP + LoadBalancer pool, Longhorn, truenas-csi (official TrueNAS driver), CloudNativePG with the Barman Cloud backup plugin (WAL + daily base backups to RustFS, 14 days), metrics-server, node-feature-discovery, AMD GPU DRA driver (`gpu.amd.com`) |
| platform-ops | Trivy operator + PolicyReport adapter, Policy Reporter, VPA + Goldilocks, cloudflared, yk-dns-manager (internal DNS in OPNsense), Hubble UI, Envoy stats, Flux UI, Longhorn maintenance, clean-pods, Tetragon (runtime events to Loki) |
| observability | Mimir, Loki, Tempo (single binary), Alloy (k8s-monitoring), Grafana, Alertmanager (Slack), talos-monitoring. Data in RustFS; Mimir ingesters one per node |
| hypervisor | KubeVirt + CDI (workers only) |
| apps | Immich (photos, CPU ML), Jellyfin (films and series, VAAPI on the 680M; test on `longhorn-1r`), Navidrome (music on a TrueNAS NFS share; a daily beets CronJob tags MeTube's audio downloads into it), MeTube (yt-dlp web UI; shares the navidrome namespace), RomM (ROM library, CNPG), Whisper ASR (speech-to-text, CPU, only through LiteLLM as `whisper-base-faster-whisper`), Qwen3-TTS (text-to-speech, CPU, only through LiteLLM), transcribe.cpp (eight speech-to-text models to compare, CPU, only through LiteLLM), OpenCloud, Paperless, Forgejo + forgejo-runner / forgejo-runner-talos (bahamut only), Homepage, NetBox, pdfcraft, yk-portfolio, yk-update-checker, httpbin, whoami |
| llm | Strata, radiance (HIP, `qwen4-35b-a3b` and `muse-glimmer-1.5-30b`, one loaded at a time), LiteLLM (the only endpoint, `ai.yuriykovalchuk.dev`, routes on the model; engines have no routes; MCP gateway at `/mcp`), mcp-grafana (read-only Grafana tools), Open WebUI. One R9700 workload at a time |

In the tree but not deployed: `core/local-path-provisioner`.

## Storage classes

| Class | Backend | Use |
|---|---|---|
| `longhorn` (default) | 3 replicas on `system` nodes | General data |
| `longhorn-1r` | 1 replica on `system` nodes | Data the app replicates itself (Mimir, Loki, Alertmanager); tests |
| `longhorn-gpu` | 1 replica, strict-local on bahamut | Strata, forgejo-runner-talos, SteamOS |
| `longhorn-static` | Longhorn | Pre-created volumes |
| `truenas-csi-iscsi` | TrueNAS iSCSI (official driver) | Block data on the NAS: app data, CNPG, model files |
| `truenas-csi-nfs` | TrueNAS NFS (official driver) | Shared (RWX) data: Immich, NetBox media |

## Secrets

Values are `TF_VAR_*` variables in the untracked `.env`. Terraform
(`kubernetes/clusters/workload-prd/terraform/vault/`) writes them to Vault
(KV v2 mount `kubernetes`, on TrueNAS); External Secrets turns them into
Kubernetes Secrets through the `default-store` ClusterSecretStore (Vault
Kubernetes auth). Nothing secret is committed.

## Tooling

`./toolbox.sh` opens a shell in a Docker image with the pinned CLIs (kubectl,
helm, flux, talosctl, omnictl, cilium, hubble, tetra, terraform, terragrunt, ansible,
age, jq, pynetbox); `./toolbox.sh <command>` runs one. The image rebuilds when
the `Dockerfile` changes (bump a tool by editing its `ARG`). It runs as your
user on the host network, mounts the repo, `~/.kube`, `~/.talos` and
`~/.ssh`, and loads `.env`, exporting the S3 backend credentials as `AWS_*`.

| Task | How |
|---|---|
| Change a cluster component | Edit under `kubernetes/` and push; Flux applies it |
| Talos nodes | Omni (`omnictl`); see AGENT.md |
| Configure OPNsense | `ansible-playbook -i inventories/prd/gateway playbooks/opnsense/<playbook>.yml` from `proxmox-nodes/ansible` |
| Proxmox VMs, TrueNAS datasets and apps | `terragrunt apply` under `proxmox-nodes/terraform/prd/...` (state in RustFS) |
| Cilium, Flux, Vault secrets, Cloudflare | Terraform under `kubernetes/clusters/workload-prd/terraform/` |
