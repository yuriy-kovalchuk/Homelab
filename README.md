# Homelab

Infrastructure as code for a small bare-metal homelab: an OPNsense router and
a TrueNAS storage VM on two Proxmox mini-PCs, and a five-node Talos
Kubernetes cluster (`workload-prd`) managed by Flux. Everything that can be
declared lives here; the few manual steps are written down next to the code
they belong to.

| | |
|---|---|
| Kubernetes | Talos v1.14.6, Kubernetes v1.37.2, Cilium 1.20.6, Flux 2.10.2 |
| Nodes | 3 control planes (valefor, ifrit, shiva) + 2 workers (ixion, bahamut) |
| Network | OPNsense: VLANs 3 storage / 4 k8s-workload / 5 trusted / 6 remote-access, BGP to Cilium, HAProxy API VIP |
| Remote access | Tailscale subnet router VM on VLAN 6 (no port forwards), tailnet managed by Terraform |
| Storage | Longhorn on the nodes, TrueNAS over NFS and iSCSI, RustFS S3 for object storage |
| Domain | `yuriykovalchuk.dev` (Cloudflare DNS, Let's Encrypt, Cloudflare Tunnel) |

## Documentation

| File | Contents |
|------|----------|
| [docs/NETWORK.md](docs/NETWORK.md) | Topology diagram, VLANs, switch ports, firewall, DNS, API VIP, BGP |
| [docs/DEVICES.md](docs/DEVICES.md) | Every device: hardware, IPs, MACs, GPUs, Talos schematics |
| [docs/POWER.md](docs/POWER.md) | Power draw per device and monthly electricity cost |
| [CLAUDE.md](CLAUDE.md) | Working notes for AI assistants: conventions and pitfalls |

## Infrastructure at a glance

```mermaid
flowchart LR
    isp((ISP)) --- opn["OPNsense VM<br/>(Proxmox gateway)"]
    opn ===|VLAN trunk| sw["UniFi switch"]
    sw --- nas["TrueNAS VM<br/>(Proxmox storage)"]
    sw --- cp["valefor · ifrit · shiva<br/>control planes"]
    sw --- wk["ixion · bahamut<br/>workers"]
    sw --- trusted["trusted PCs + WiFi"]
    opn --- ts["Tailscale VM<br/>VLAN 6, subnet router"]
    ts -.->|outbound only| tailnet(("your devices<br/>anywhere"))
```

- **Control planes** are small HP mini-PCs. They run etcd, the platform and
  everything that must stay up. Longhorn data that has to survive a worker
  being off is kept on them only (node tag `system`).
- **Workers.** **ixion** runs the whole `apps` layer (never scheduled on a
  control plane), plus Policy Reporter; Kyverno's background controllers,
  Trivy and open-webui prefer it. Its Radeon 680M serves Jellyfin. **bahamut** is switched
  off at times; it carries an AMD Radeon AI PRO R9700 over OCuLink plus a
  Radeon 780M, runs the local LLM stack and is tainted
  `workload=gpu:NoSchedule`.
- **Remote access:** a Tailscale subnet router VM on its own VLAN, inside
  the gateway host. OPNsense filters everything it forwards; the tailnet
  policy limits who may use it.
- **TrueNAS** serves NFS/iSCSI volumes to the cluster and runs Vault, Harbor,
  RustFS (S3), Traefik and Dockhand as TrueNAS apps.

Full detail: [docs/NETWORK.md](docs/NETWORK.md), [docs/DEVICES.md](docs/DEVICES.md).

## Repository layout

```
Homelab/
├── kubernetes/
│   ├── clusters/workload-prd/
│   │   ├── flux-system/      Flux Kustomizations: one file per layer, plus their order
│   │   └── terraform/        Bootstrap: cni (Cilium), fluxcd, vault (app secrets), cloudflare
│   ├── namespaces/           Every Namespace, one file per component
│   ├── network-policies/     Every CiliumNetworkPolicy, one file per component + cluster-wide/
│   ├── core/                 CRDs and engines: Gateway API, prometheus-operator CRDs, cert-manager, external-secrets, Kyverno
│   ├── policies/             Kyverno PolicyExceptions and mutating/generating policies
│   ├── secrets/              ClusterSecretStore + every ExternalSecret
│   ├── platform/
│   │   ├── infra/            What other layers need: gateway, BGP, storage, CNPG, GPU DRA driver
│   │   └── ops/              Day-2 tooling: Trivy, VPA/Goldilocks, cloudflared, Hubble UI, cleanup jobs
│   ├── observability/        Loki, Mimir, Tempo, Alloy, Grafana, Alertmanager, talos-monitoring
│   │   └── alerting-rules/   PrometheusRules
│   ├── apps/                 User-facing apps
│   ├── llm/                  llama.cpp, Strata, radiance, Open WebUI (its own llm layer)
│   └── hypervisor/           What VMs need, workers only: KubeVirt, CDI, GPU passthrough scripts
│       └── vms/              KubeVirt VMs, one Flux Kustomization each (prune off)
├── proxmox-nodes/
│   ├── terraform/            Terragrunt: OPNsense, TrueNAS and Tailscale VMs, TrueNAS datasets and apps, Proxmox ACME, tailnet (policy, DNS, keys)
│   └── ansible/              OPNsense configuration (VLANs, DHCP, firewall, DNS, BGP, HAProxy), the Tailscale VM, the Docker VM
├── netbox/                homelab.yaml (devices, cabling, VLANs, IPs, VMs) + sync.py that loads it into NetBox
├── docs/
├── Dockerfile                Toolbox image: every CLI, pinned
└── toolbox.sh                Runs a command (or a shell) in that image
```

Components follow one shape: `component/base/` holds the workload (usually a
HelmRepository + HelmRelease), `component/overlays/workload-prd/` holds the
cluster-specific patches and HTTPRoute. Namespaces, network policies,
ExternalSecrets and PolicyExceptions are **not** kept with the component;
they live in the four central folders above.

## GitOps

Flux syncs branch `main`. Each top-level folder is its own Flux
Kustomization, ordered by `dependsOn`:

```
namespaces
└── network-policies
    └── core
        ├── policies
        └── secrets
            └── platform-infra          (also depends on policies)
                ├── platform-ops
                ├── observability
                │   └── alerting-rules
                ├── apps                (also depends on policies)
                ├── llm                 (also depends on policies)
                └── vm-steamos          (also depends on hypervisor)
        hypervisor                      (after policies + secrets; wait: false, workers only)
```

Why it is split this way:

- A Kustomization that installs CRDs through a HelmRelease must never also
  apply instances of those CRDs: Flux applies the instances before the chart
  has installed the CRDs, and the cold start fails. That is why network
  policies, secrets and policies are separate layers after `core`.
- `platform-infra` holds only what other layers need to work; a broken tool
  in `platform-ops` cannot block anything else.
- `hypervisor` runs only on the workers, which are not always on. It does not
  wait for health, and only VM layers depend on it, so a powered-off worker
  never blocks `platform-infra` or anything that is not a VM.
- The `llm` Kustomization ignores `/spec/replicas` for Deployments in the
  `llm`, `llm-strata` and `llm-radiance` namespaces, so GPU workloads can be
  parked at 0 with `kubectl scale`.
  It prunes (removing a model server from Git deletes it and its volumes);
  `apps` does not.
- The `apps` Kustomization ignores `/spec/replicas` for one object only — the
  `forgejo-runner-talos` Deployment, matched by name and namespace. Git's
  `replicas: 1` seeds it and `kubectl scale` sticks afterwards; every other app
  in the layer keeps its replica count Git-owned.

## Components

Chart versions as deployed.

**core**

| Component | Version | Purpose |
|-----------|---------|---------|
| Gateway API CRDs | — | Gateway/HTTPRoute/TCPRoute types |
| prometheus-operator-crds | 33.0.2 | ServiceMonitor/PodMonitor/PrometheusRule types |
| cert-manager | v1.21.3 | Let's Encrypt certificates via Cloudflare DNS-01 |
| external-secrets | 2.15.0 | Vault → Kubernetes Secrets |
| Kyverno (+ kyverno-policies) | 3.10.0 | Admission policies, baseline Pod Security |

**platform-infra**

| Component | Version | Purpose |
|-----------|---------|---------|
| gateway | — | Cilium Gateway `internal` with one HTTPS listener per hostname |
| cluster-issuer | — | `letsencrypt-dns` ClusterIssuer |
| bgp | — | Cilium BGP peering with OPNsense + LoadBalancer IP pool |
| Longhorn | 1.13.0 | Replicated block storage on the nodes |
| democratic-csi (nfs, iscsi) | 0.15.1 | TrueNAS volumes |
| truenas-csi | 1.4.0 | Official TrueNAS CSI driver (`csi.truenas.io`), beside democratic-csi; volumes move to it one by one |
| CloudNativePG | 0.29.2 | Postgres operator; one cluster per app |
| metrics-server | 3.14.0 | Resource metrics for VPA/HPA |
| k8s-gpu-dra-driver | v1.0.1 | AMD GPUs as DRA devices (`gpu.amd.com`) |

**hypervisor** (workers only)

| Component | Version | Purpose |
|-----------|---------|---------|
| KubeVirt + CDI | — | Virtual machines and disk import |

**platform-ops**

| Component | Version | Purpose |
|-----------|---------|---------|
| VPA + Goldilocks | 5.2.1 / 11.3.2 | Resource recommendations |
| Trivy operator + PolicyReport adapter | 0.39.0 / 0.11.5 | Vulnerability scanning |
| policy-reporter | 3.11.2 | Kyverno report UI |
| cloudflared | — | Cloudflare Tunnel for public access |
| yk-dns-manager | 0.2.0 | Writes internal DNS records into OPNsense |
| hubble, cilium-observability, flux-system | — | Hubble UI, Envoy stats, Flux UI routes |
| clean-pods | — | CronJob removing failed and stale pods |

**observability**

| Component | Version | Purpose |
|-----------|---------|---------|
| Mimir (mimir-distributed) | 6.2.3 | Metrics, ruler |
| Loki | 7.7.0 | Logs |
| Tempo (tempo, single binary) | 3.2.1 | Traces |
| k8s-monitoring (Alloy) | 4.6.2 | Collectors for metrics, logs, traces |
| Grafana | 10.5.15 | Dashboards |
| Alertmanager | 2.5.3 | Alerts to Slack |
| talos-monitoring | 0.2.0 | Talos node monitoring (direct os:admin talosconfig from Vault, for hwmon/GPU temperatures) |

Mimir, Loki and Tempo store data in RustFS (S3 on TrueNAS). Mimir's
ingesters are spread one per node; Loki's are not yet. Tempo runs as one pod
(Tempo 3 microservices need Kafka); a drain pauses trace ingest briefly.

**apps**

| App | Purpose |
|-----|---------|
| immich | Photos; machine learning and video transcoding on CPU; CNPG Postgres |
| jellyfin | Films and series; VAAPI transcoding on ixion's Radeon 680M (DRA claim). Test setup on `longhorn-1r` |
| navidrome | Music streaming (Subsonic API). Test setup on `longhorn-1r` |
| opencloud | File cloud |
| forgejo + forgejo-runner | Git server (CNPG Postgres) and Actions runners: `forgejo-runner` (builds on any worker) and `forgejo-runner-talos` (label `talos-build`, Talos stack source builds, bahamut only, 200 Gi `longhorn-gpu` volume) |
| homepage | Dashboard |
| netbox | Inventory and IPAM for the lab (experiment; CNPG Postgres, Valkey) |
| yk-portfolio, yk-update-checker | Personal site, dependency update dashboard |
| httpbin, whoami | Test services |

**llm**

| App | Purpose |
|-----|---------|
| llama-cpp | llama.cpp server on the R9700 (Vulkan) |
| strata | Expert-caching inference engine on the R9700 |
| radiance | radiance (HIP) on the R9700: Qwen3.8-27B IQR-V4 and Inkling-2-Mini IQ4R-V4, each with its DFlash2 drafter, swapped on demand (parked at 0 by default) |
| open-webui | Chat UI for the llama.cpp, Strata and radiance servers |

Only one R9700 workload can run at a time: GPU claims are exclusive.

**In the tree but not deployed:** `core/local-path-provisioner`,
`platform/yk-talos-manager`.

## Storage classes

| Class | Backend | Use |
|-------|---------|-----|
| `longhorn` (default) | Longhorn, 3 replicas on `system` nodes | General persistent data |
| `longhorn-1r` | Longhorn, 1 replica, best-effort locality, `system` nodes | Data the app already replicates: Mimir, Loki, Alertmanager |
| `longhorn-gpu` | Longhorn, 1 replica, strict-local, `gpu` nodes | Model weights on bahamut |
| `longhorn-static` | Longhorn | Pre-created volumes |
| `truenas-nfs` | TrueNAS NFS | Shared (RWX) data |
| `truenas-iscsi` | TrueNAS iSCSI | Block (RWO) data on the NAS: Forgejo, OpenCloud, Immich, the runner's Docker cache |
| `truenas-csi-nfs` | TrueNAS NFS (official driver, `tank/kubernetes/truenas-csi/nfs`) | Migration target for `truenas-nfs` |
| `truenas-csi-iscsi` | TrueNAS iSCSI (official driver, `tank/kubernetes/truenas-csi/iscsi`) | Migration target for `truenas-iscsi` |

## Secrets

Values are `TF_VAR_*` variables in an untracked `.env`. Terraform
(`kubernetes/clusters/workload-prd/terraform/vault/`) writes them to Vault
(KV v2 mount `kubernetes`, running on TrueNAS); External Secrets turns them
into Kubernetes Secrets through the `default-store` ClusterSecretStore,
which authenticates with Vault's Kubernetes auth method. Nothing secret is
committed.

## Tooling

`./toolbox.sh` opens a shell in a Docker image with the pinned CLIs (kubectl,
helm, flux, talosctl, omnictl, cilium, hubble, terraform, terragrunt, ansible,
age, jq, pynetbox); `./toolbox.sh <command>` runs one command. The image is
built on first use and rebuilt whenever the `Dockerfile` changes; bump a tool by
editing its `ARG`. It runs as your user on the host network, starts in the
current directory, mounts this repo, `~/.kube`, `~/.talos` and `~/.ssh`, and
loads `.env` (gitignored, every credential), exporting the S3 backend
credentials as `AWS_*` for Terraform and Terragrunt.

| Task | Where |
|------|-------|
| Change a cluster component | Edit under `kubernetes/`, push; Flux applies it |
| Configure OPNsense | `ansible-playbook -i inventories/prd/gateway playbooks/opnsense/<playbook>.yml` from `proxmox-nodes/ansible` |
| Proxmox VMs, TrueNAS datasets/apps | `terragrunt apply` under `proxmox-nodes/terraform/prd/...` (state in RustFS) |
| Cilium, Flux bootstrap, Vault secrets, Cloudflare | Terraform under `kubernetes/clusters/workload-prd/terraform/` |
| Talos nodes | `talosctl` with configs kept outside the repo; always pass the node's factory installer image (`-i`) on upgrade |
