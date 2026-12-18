# Parent datasets for the official TrueNAS CSI driver (truenas-csi, StorageClasses
# truenas-csi-nfs / truenas-csi-iscsi, `datasetPath` kubernetes/truenas-csi/{nfs,iscsi}).
# Kept apart from democratic-csi's kubernetes/{nfs,iscsi} so the two drivers
# never see each other's volumes. Same quotas as democratic-csi's; volumes move
# over one by one, so the old datasets shrink as these grow.
# Apply before the first PVC: the driver creates missing ancestors itself
# (without quota), and Terraform would then have to import them.
resource "truenas_dataset" "kubernetes_truenas_csi" {
  pool = var.truenas_pool_name
  path = "kubernetes/truenas-csi"

  depends_on = [truenas_dataset.kubernetes]
}

resource "truenas_dataset" "kubernetes_truenas_csi_nfs" {
  pool  = var.truenas_pool_name
  path  = "kubernetes/truenas-csi/nfs"
  quota = "107374182400" # 100GB

  depends_on = [truenas_dataset.kubernetes_truenas_csi]
}

resource "truenas_dataset" "kubernetes_truenas_csi_iscsi" {
  pool  = var.truenas_pool_name
  path  = "kubernetes/truenas-csi/iscsi"
  quota = "407374182400"

  depends_on = [truenas_dataset.kubernetes_truenas_csi]
}
