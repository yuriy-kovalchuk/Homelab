# Vault Terraform

Writes secrets into Vault KV (`kubernetes/` mount). Consumed by ExternalSecrets in the workload-prd cluster.

## Applying

```bash
export VAULT_TOKEN=<your-token>
export TF_VAR_truenas_token=$TRUENAS_TOKEN
terraform init
terraform apply
```

## Creating a TrueNAS API token for democratic-csi

democratic-csi needs a TrueNAS API token with full admin access to create datasets, NFS shares, and iSCSI targets.

**Via TrueNAS UI:**
1. Log in to TrueNAS at `https://truenas.yuriy-lab.cloud`
2. Go to **Top-right menu → API Keys**
3. Click **Add**, name it `democratic-csi`, no expiry
4. Copy the token — it is only shown once

**Via SSH:**
```bash
ssh root@10.0.3.3
midclt call api_key.create '{"name": "democratic-csi"}'
# Returns: {"id": 1, "name": "democratic-csi", "key": "1-xxxxxx..."}
```

Pass the token as `truenas_api_key` and the username (`root` or the API key owner) as `truenas_api_user` when running `terraform apply`.

> Note: the democratic-csi driver config uses `username` + `password` fields for the TrueNAS REST API.
> TrueNAS accepts an API token in the `password` field when `username` is set to the token owner.

## Creating a TrueNAS API key for truenas-csi

The official TrueNAS CSI driver (`kubernetes/platform/infra/truenas-csi`) has
its own key, so it can be revoked without touching democratic-csi. It talks to
the WebSocket API and needs full admin rights (datasets, NFS shares, iSCSI
targets/extents).

1. TrueNAS UI → top-right user menu → **API Keys** → **Add**, user `root` (or
   another user with the Full Admin role), name `truenas-csi`, no expiry.
2. Put it in `.env` as `TF_VAR_truenas_csi_api_key=...`.
3. `terraform apply` here: writes `kubernetes/truenas-csi/config` (property
   `api-key`), read by `kubernetes/secrets/base/platform-truenas-csi.yaml`.

Apply this **before** the ExternalSecret reaches the cluster: an ExternalSecret
whose Vault path is missing is unhealthy and blocks every layer after `secrets`.
