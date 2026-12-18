resource "helm_release" "cilium" {
  name             = "cilium"
  repository       = "https://helm.cilium.io/"
  chart            = "cilium"
  version          = var.cilium_version
  namespace        = var.namespace
  create_namespace = var.create_namespace

  values = var.values

  # Helm waits for the agent DaemonSet, which rolls two nodes at a time; five
  # nodes took ~8 min on 1.20.3 -> 1.20.6 and the 300s default failed the release.
  timeout = 1200
}
