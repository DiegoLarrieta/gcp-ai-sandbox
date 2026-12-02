output "project_number" {
  description = "Número del proyecto."
  value       = data.google_project.this.number
}

output "storage_key" {
  description = "Llave CMEK de Cloud Storage."
  value       = google_kms_crypto_key.key["storage"].id
}

output "psc_address" {
  description = "IP del endpoint PSC."
  value       = google_compute_global_address.psc_apis.address
}

output "vpn_tunnels" {
  description = "Túneles HA VPN."
  value       = var.enable_hybrid ? module.hybrid[0].tunnels : []
}

output "raw_bucket" {
  description = "Zona raw del lago (cerrada a los equipos)."
  value       = module.data_lake.raw_bucket
}

output "curated_bucket" {
  description = "Zona curated del lago (lo único que ven los equipos)."
  value       = module.data_lake.curated_bucket
}

output "dlp_job_trigger" {
  description = "Trabajo de anonimización raw -> curated."
  value       = module.dlp_pipeline.job_trigger
}

output "analitica_service_account" {
  description = "Cuenta del científico de datos de prueba."
  value       = google_service_account.analitica.email
}
