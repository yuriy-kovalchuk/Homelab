# Caller token between LiteLLM and mcp-grafana: LiteLLM sends it, mcp-grafana
# rejects any MCP request without it. Read by
# kubernetes/secrets/base/llm-litellm.yaml and llm-mcp.yaml.
resource "vault_kv_secret_v2" "mcp_grafana_config" {
  mount               = "kubernetes"
  name                = "mcp-grafana/config"
  delete_all_versions = true

  data_json = jsonencode({
    server_token = var.mcp_grafana_server_token
  })
}
