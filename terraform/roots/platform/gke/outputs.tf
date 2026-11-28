output "cluster_interface" {
  value = module.cluster.cluster_interface
}
output "cluster_registration" { value = merge(module.cluster.cluster_registration, { environment = "platform", ring = "platform", cell = "platform" }) }
