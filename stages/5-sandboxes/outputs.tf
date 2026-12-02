output "sandbox_projects" {
  description = "Proyecto creado para cada equipo."
  value       = { for k, p in google_project.sandbox : k => p.project_id }
}

output "sandbox_networks" {
  description = "Rangos de IP asignados a cada sandbox (ver docs/plan-ip.md)."
  value       = local.networks
}

output "sandbox_subnets" {
  description = "Subred privada de cada sandbox."
  value       = { for k, s in google_compute_subnetwork.sandbox : k => s.id }
}

output "cost_guard_topics" {
  description = "Tema de Pub/Sub del presupuesto de cada sandbox (prueba 5)."
  value       = { for k, m in module.cost_guard : k => m.topic_id }
}
