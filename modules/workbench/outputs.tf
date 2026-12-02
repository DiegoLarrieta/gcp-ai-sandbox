output "name" {
  description = "Nombre de la instancia."
  value       = google_workbench_instance.this.name
}

output "id" {
  description = "ID completo de la instancia."
  value       = google_workbench_instance.this.id
}

output "proxy_uri" {
  description = "Dirección de JupyterLab (se abre con IAP, sin IP pública)."
  value       = google_workbench_instance.this.proxy_uri
}
