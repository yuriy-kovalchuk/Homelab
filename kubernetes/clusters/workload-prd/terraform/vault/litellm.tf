# LiteLLM's master key: kubernetes/secrets/base/llm-litellm.yaml (the proxy)
# and llm-open-webui.yaml (Open WebUI's connection) read it.
resource "vault_kv_secret_v2" "litellm_config" {
  mount               = "kubernetes"
  name                = "litellm/config"
  delete_all_versions = true

  data_json = jsonencode({
    master_key = var.litellm_master_key
  })
}
