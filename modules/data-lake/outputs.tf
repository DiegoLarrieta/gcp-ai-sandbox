output "raw_bucket" {
  description = "Bucket de la zona raw."
  value       = google_storage_bucket.raw.name
}

output "curated_bucket" {
  description = "Bucket de la zona curated."
  value       = google_storage_bucket.curated.name
}

output "raw_dataset" {
  description = "Dataset de BigQuery de la zona raw."
  value       = google_bigquery_dataset.raw.dataset_id
}

output "curated_dataset" {
  description = "Dataset de BigQuery de la zona curated."
  value       = google_bigquery_dataset.curated.dataset_id
}
