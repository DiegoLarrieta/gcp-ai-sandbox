output "topic_id" {
  description = "Tópico de Pub/Sub al que el presupuesto envía sus notificaciones."
  value       = google_pubsub_topic.budget.id
}

output "service_account_email" {
  description = "Cuenta de servicio con permiso para apagar el cómputo del sandbox."
  value       = google_service_account.guard.email
}

output "function_name" {
  description = "Función que apaga los recursos al agotar el presupuesto."
  value       = google_cloudfunctions2_function.guard.name
}
