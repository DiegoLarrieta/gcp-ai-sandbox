output "inspect_template" {
  description = "Plantilla de inspección de datos personales."
  value       = google_data_loss_prevention_inspect_template.pii.id
}

output "deidentify_template" {
  description = "Plantilla que enmascara los hallazgos."
  value       = google_data_loss_prevention_deidentify_template.mask.id
}

output "job_trigger" {
  description = "Trabajo programado raw -> curated."
  value       = google_data_loss_prevention_job_trigger.raw_to_curated.id
}
