# S3 credentials for the CNPG Barman Cloud plugin (WAL archive and base
# backups of every Postgres cluster to s3://cnpg-backups on RustFS). One copy
# per app namespace is synced by ExternalSecret cnpg-backup-s3.
resource "vault_kv_secret_v2" "cnpg_s3" {
  mount               = "kubernetes"
  name                = "cnpg/s3"
  delete_all_versions = true

  data_json = jsonencode({
    access_key = var.rustfs_access_key
    secret_key = var.rustfs_secret_key
  })
}
