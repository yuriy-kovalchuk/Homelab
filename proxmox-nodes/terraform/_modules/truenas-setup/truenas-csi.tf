# Datasets for the official TrueNAS CSI driver (truenas-csi, StorageClasses
# truenas-csi-nfs / truenas-csi-iscsi, `datasetPath` kubernetes/truenas-csi/{nfs,iscsi}).
# They exist before the first PVC: the driver would otherwise create missing
# ancestors itself, without quota, and Terraform would have to import them.
#
# Quotas cap usage only (no reservation). tank/kubernetes caps every
# Kubernetes volume together, so the pool (one ~1 TB NVMe, shared with Harbor,
# RustFS and Vault) stays under ~80% full; the per-protocol quotas sum to it.
resource "truenas_dataset" "kubernetes" {
  pool  = var.truenas_pool_name
  path  = "kubernetes"
  quota = "650000000000" # 650 GB
}

resource "truenas_dataset" "kubernetes_truenas_csi" {
  pool = var.truenas_pool_name
  path = "kubernetes/truenas-csi"

  depends_on = [truenas_dataset.kubernetes]
}

# Block volumes: app data, CNPG, model files (~235 GB of the 246 GB used on
# 2026-12-18).
resource "truenas_dataset" "kubernetes_truenas_csi_iscsi" {
  pool  = var.truenas_pool_name
  path  = "kubernetes/truenas-csi/iscsi"
  quota = "450000000000" # 450 GB

  depends_on = [truenas_dataset.kubernetes_truenas_csi]
}

# Shared volumes: Immich, NetBox media.
resource "truenas_dataset" "kubernetes_truenas_csi_nfs" {
  pool  = var.truenas_pool_name
  path  = "kubernetes/truenas-csi/nfs"
  quota = "200000000000" # 200 GB

  depends_on = [truenas_dataset.kubernetes_truenas_csi]
}
