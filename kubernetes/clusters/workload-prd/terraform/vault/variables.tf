variable "forgejo_admin_username" {
  type      = string
  sensitive = true
}

variable "forgejo_admin_password" {
  type      = string
  sensitive = true
}

variable "forgejo_admin_email" {
  type      = string
  sensitive = true
}

variable "forgejo_db_password" {
  description = "Password for the forgejo CNPG database user"
  type        = string
  sensitive   = true
}

variable "forgejo_runner_uuid" {
  description = "UUID for the forgejo-runner Actions runner connection (from Forgejo admin UI: /admin/actions/runners)"
  type        = string
  sensitive   = true
}

variable "forgejo_runner_token" {
  description = "Token for the forgejo-runner Actions runner connection (from Forgejo admin UI: /admin/actions/runners)"
  type        = string
  sensitive   = true
}

variable "forgejo_runner_talos_uuid" {
  description = "UUID for the forgejo-runner-talos Actions runner connection (from Forgejo admin UI: /admin/actions/runners)"
  type        = string
  sensitive   = true
}

variable "forgejo_runner_talos_token" {
  description = "Token for the forgejo-runner-talos Actions runner connection (from Forgejo admin UI: /admin/actions/runners)"
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  type      = string
  sensitive = true
}

variable "cloudflared_tunnel_token" {
  type      = string
  sensitive = true
}

variable "opnsense_api_key" {
  type      = string
  sensitive = true
}

variable "opnsense_api_secret" {
  type      = string
  sensitive = true
}

variable "truenas_csi_api_key" {
  description = "TrueNAS API key for the official TrueNAS CSI driver (truenas-csi)"
  type        = string
  sensitive   = true
}

variable "rustfs_access_key" {
  description = "RustFS S3 access key (loki/mimir/tempo object storage, CNPG backups)"
  type        = string
  sensitive   = true
}

variable "rustfs_secret_key" {
  description = "RustFS S3 secret key (loki/mimir/tempo object storage, CNPG backups)"
  type        = string
  sensitive   = true
}

variable "grafana_admin_username" {
  type      = string
  sensitive = true
}

variable "grafana_admin_password" {
  type      = string
  sensitive = true
}

variable "immich_db_password" {
  description = "Password for the immich CNPG database user"
  type        = string
  sensitive   = true
}

variable "opencloud_admin_password" {
  description = "Initial admin password for OpenCloud"
  type        = string
  sensitive   = true
}

variable "alertmanager_slack_webhook_url" {
  description = "Slack Incoming Webhook URL for Alertmanager notifications"
  type        = string
  sensitive   = true
}


variable "netbox_secret_key" {
  description = "NetBox SECRET_KEY (50+ random characters)"
  type        = string
  sensitive   = true
}

variable "netbox_api_token_pepper" {
  description = "NetBox API token pepper (50+ random characters)"
  type        = string
  sensitive   = true
}

variable "netbox_superuser_username" {
  description = "NetBox superuser name"
  type        = string
  default     = "admin"
}

variable "netbox_superuser_password" {
  description = "NetBox superuser password"
  type        = string
  sensitive   = true
}

variable "netbox_superuser_email" {
  description = "NetBox superuser email"
  type        = string
}

variable "netbox_superuser_api_token" {
  description = "NetBox superuser API token (40 hex characters)"
  type        = string
  sensitive   = true
}

variable "netbox_db_password" {
  description = "Password for the netbox CNPG database user"
  type        = string
  sensitive   = true
}

variable "paperless_secret_key" {
  description = "Paperless-ngx PAPERLESS_SECRET_KEY (50+ random characters)"
  type        = string
  sensitive   = true
}

variable "paperless_admin_user" {
  description = "Paperless-ngx superuser name (created on first start only)"
  type        = string
  default     = "admin"
}

variable "paperless_admin_password" {
  description = "Paperless-ngx superuser password (created on first start only)"
  type        = string
  sensitive   = true
}

variable "paperless_admin_mail" {
  description = "Paperless-ngx superuser email"
  type        = string
}

variable "paperless_db_password" {
  description = "Password for the paperless CNPG database user"
  type        = string
  sensitive   = true
}

variable "litellm_master_key" {
  description = "LiteLLM proxy master key (sk- + random), sent by every client of ai.yuriykovalchuk.dev"
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.litellm_master_key, "sk-") && length(var.litellm_master_key) >= 35
    error_message = "LiteLLM wants the master key to start with \"sk-\"; use sk- + at least 32 random characters."
  }
}

variable "mcp_grafana_server_token" {
  description = "Bearer token LiteLLM sends to mcp-grafana (caller authentication)"
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.mcp_grafana_server_token) >= 32
    error_message = "Use at least 32 random characters, e.g. openssl rand -hex 32."
  }
}
