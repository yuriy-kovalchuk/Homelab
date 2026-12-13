#!/usr/bin/env bash
# Run a command in the homelab toolbox image (see Dockerfile); no command = a shell.
#
#   ./toolbox.sh                               interactive shell
#   ./toolbox.sh kubectl get nodes
#   cd kubernetes/clusters/workload-prd/terraform/vault && ../../../../../toolbox.sh terraform plan
#
# The image is (re)built automatically when the Dockerfile or the Ansible
# requirements change. Inside: .env is loaded (the S3 backend credentials are
# exported as AWS_* for Terraform); the repo is mounted at its host path,
# ~/.kube and ~/.talos read-write, ~/.ssh read-only, plus the SSH agent.
# Host networking, so the VLANs are reachable as from the laptop.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

tag="$(cat "$root/Dockerfile" "$root/proxmox-nodes/ansible/requirements.yml" | sha256sum | cut -c1-12)"
image="homelab-toolbox:$tag-$(id -u)"
if ! docker image inspect "$image" >/dev/null 2>&1; then
  echo "toolbox: building $image (first run after a Dockerfile change)…" >&2
  docker build -q -t "$image" --build-arg UID="$(id -u)" --build-arg GID="$(id -g)" "$root" >/dev/null
fi

wd="$root"
case "$PWD/" in "$root"/*) wd="$PWD" ;; esac
args=(--rm --network host -e TERM -v "$root:$root" -w "$wd")
[[ -t 0 && -t 1 ]] && args+=(-it)
for d in .kube .talos; do mkdir -p "$HOME/$d"; args+=(-v "$HOME/$d:/home/ops/$d"); done
[[ -d "$HOME/.ssh" ]] && args+=(-v "$HOME/.ssh:/home/ops/.ssh:ro")
[[ -S "${SSH_AUTH_SOCK:-}" ]] && args+=(-v "$SSH_AUTH_SOCK:/ssh-agent" -e SSH_AUTH_SOCK=/ssh-agent)

# shellcheck disable=SC2016  # expanded inside the container
init='[ -f "$ROOT/.env" ] && { set -a; . "$ROOT/.env"; set +a; }
export AWS_ACCESS_KEY_ID="${TF_VAR_s3_access_key:-}" AWS_SECRET_ACCESS_KEY="${TF_VAR_s3_secret_key:-}" AWS_ENDPOINT_URL_S3="${TF_VAR_s3_endpoint:-}"
[ $# -eq 0 ] && exec bash -l
exec "$@"'

exec docker run "${args[@]}" -e ROOT="$root" "$image" bash -c "$init" toolbox "$@"
