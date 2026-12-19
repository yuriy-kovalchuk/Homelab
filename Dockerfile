# Toolbox for managing this repo: every CLI the docs and playbooks use, pinned.
# Run it through ./toolbox.sh (builds on first use and whenever this file changes).
# Bump a version: edit the ARG below, nothing else.
FROM python:3.15.3-slim-trixie

ARG KUBECTL=1.37.4
ARG HELM=4.3.3
ARG FLUX=2.10.2
ARG TALOSCTL=1.14.8
ARG OMNICTL=1.14.2
ARG CILIUM_CLI=0.20.3
ARG HUBBLE=1.20.5
# Tetragon CLI: keep it on the version the cluster runs (kubernetes/platform/ops/tetragon)
ARG TETRA=1.8.0
ARG TERRAFORM=1.17.3
ARG TERRAGRUNT=1.2.4
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git openssh-client jq age unzip \
 && rm -rf /var/lib/apt/lists/*

RUN set -eux; a="${TARGETARCH:-$(dpkg --print-architecture)}"; b=/usr/local/bin; gh=https://github.com; \
    get() { curl -fsSL "$1" -o "$2"; }; \
    get "https://dl.k8s.io/release/v${KUBECTL}/bin/linux/$a/kubectl" $b/kubectl; \
    get "$gh/siderolabs/talos/releases/download/v${TALOSCTL}/talosctl-linux-$a" $b/talosctl; \
    get "$gh/siderolabs/omni/releases/download/v${OMNICTL}/omnictl-linux-$a" $b/omnictl; \
    get "$gh/gruntwork-io/terragrunt/releases/download/v${TERRAGRUNT}/terragrunt_linux_$a" $b/terragrunt; \
    curl -fsSL "https://get.helm.sh/helm-v${HELM}-linux-$a.tar.gz" | tar -xz -C $b --strip-components=1 "linux-$a/helm"; \
    curl -fsSL "$gh/fluxcd/flux2/releases/download/v${FLUX}/flux_${FLUX}_linux_$a.tar.gz" | tar -xz -C $b flux; \
    curl -fsSL "$gh/cilium/cilium-cli/releases/download/v${CILIUM_CLI}/cilium-linux-$a.tar.gz" | tar -xz -C $b cilium; \
    curl -fsSL "$gh/cilium/hubble/releases/download/v${HUBBLE}/hubble-linux-$a.tar.gz" | tar -xz -C $b hubble; \
    curl -fsSL "$gh/cilium/tetragon/releases/download/v${TETRA}/tetra-linux-$a.tar.gz" | tar -xz -C $b tetra; \
    get "https://releases.hashicorp.com/terraform/${TERRAFORM}/terraform_${TERRAFORM}_linux_$a.zip" /tmp/tf.zip; \
    unzip -q /tmp/tf.zip terraform -d $b; rm /tmp/tf.zip; \
    chmod +x $b/*

# Ansible (OPNsense playbooks need httpx) and the NetBox inventory sync
ENV ANSIBLE_COLLECTIONS_PATH=/usr/share/ansible/collections \
    ANSIBLE_PYTHON_INTERPRETER=/usr/local/bin/python3 \
    PIP_NO_CACHE_DIR=1 PIP_ROOT_USER_ACTION=ignore
COPY proxmox-nodes/ansible/requirements.yml /tmp/requirements.yml
RUN pip install ansible-core httpx pynetbox pyyaml \
 && ansible-galaxy collection install -r /tmp/requirements.yml -p "$ANSIBLE_COLLECTIONS_PATH"

# Same uid/gid as the host user, so files written into the repo stay yours
ARG UID=1000
ARG GID=1000
RUN groupadd -g "$GID" ops && useradd -m -u "$UID" -g "$GID" -s /bin/bash ops
USER ops
