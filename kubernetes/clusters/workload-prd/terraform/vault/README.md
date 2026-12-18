# Vault Terraform

Writes secrets into Vault KV (`kubernetes/` mount). Consumed by ExternalSecrets in the workload-prd cluster.

## Applying

```bash
export VAULT_TOKEN=<your-token>
terraform init
terraform apply
```

## Creating a TrueNAS API key for truenas-csi

The official TrueNAS CSI driver (`kubernetes/platform/infra/truenas-csi`) has
its own key, so it can be revoked without touching anything else. It talks to
the WebSocket API and needs full admin rights (datasets, NFS shares, iSCSI
targets/extents).

1. TrueNAS UI → top-right user menu → **API Keys** → **Add**, user `root` (or
   another user with the Full Admin role), name `truenas-csi`, no expiry.
2. Put it in `.env` as `TF_VAR_truenas_csi_api_key=...`.
3. `terraform apply` here: writes `kubernetes/truenas-csi/config` (property
   `api-key`), read by `kubernetes/secrets/base/platform-truenas-csi.yaml`.

Apply this **before** the ExternalSecret reaches the cluster: an ExternalSecret
whose Vault path is missing is unhealthy and blocks every layer after `secrets`.
