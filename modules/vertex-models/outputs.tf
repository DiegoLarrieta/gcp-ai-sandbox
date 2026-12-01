output "allowed_values" {
  description = "Modelos que quedan permitidos."
  value       = local.allowed_values
}

output "policy_name" {
  description = "Nombre de la org policy."
  value       = google_org_policy_policy.allowed_models.name
}
