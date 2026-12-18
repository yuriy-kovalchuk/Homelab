# API key for the official TrueNAS CSI driver (csi.truenas.io), read by the
# ExternalSecret in kubernetes/secrets/base/platform-truenas-csi.yaml. Its own
# key, separate from TRUENAS_TOKEN (Terraform's truenas-apps), so either can be
# revoked alone. The connection settings are plain Helm values, not secrets.
resource "vault_kv_secret_v2" "truenas_csi" {
  mount               = "kubernetes"
  name                = "truenas-csi/config"
  delete_all_versions = true

  data_json = jsonencode({
    "api-key" = var.truenas_csi_api_key
  })
}
