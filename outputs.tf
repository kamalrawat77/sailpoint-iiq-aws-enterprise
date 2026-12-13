output "deployment_mode" {
  value = var.enable_enterprise_ha ? "Enterprise Multi-AZ Production" : "Single-Node Dev/Demo"
}

output "enterprise_alb_url" {
  value = var.enable_enterprise_ha ? "http://${module.enterprise_compute[0].alb_dns_name}/identityiq" : "N/A (Run 'make url' for Demo EC2 Public IP)"
}
