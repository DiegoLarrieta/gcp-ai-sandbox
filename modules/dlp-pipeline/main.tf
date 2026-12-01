# Canal de anonimización: raw -> Sensitive Data Protection -> curated.
#
# Un trabajo programado lee la zona raw, detecta datos personales con la
# plantilla de inspección y escribe en curated una copia con esos datos
# reemplazados por el nombre de su tipo, por ejemplo [EMAIL_ADDRESS].
# Nada llega a curated sin pasar por aquí.

locals {
  parent = "projects/${var.project_id}/locations/${var.location}"
}

resource "google_data_loss_prevention_inspect_template" "pii" {
  parent       = local.parent
  template_id  = "pii-inspect"
  display_name = "Detección de datos personales"
  description  = "Tipos de dato personal que no pueden entrar a curated."

  inspect_config {
    min_likelihood = var.min_likelihood

    dynamic "info_types" {
      for_each = var.info_types
      content {
        name = info_types.value
      }
    }
  }
}

resource "google_data_loss_prevention_deidentify_template" "mask" {
  parent       = local.parent
  template_id  = "pii-mask"
  display_name = "Enmascarar datos personales"
  description  = "Reemplaza cada dato personal por el nombre de su tipo."

  deidentify_config {
    info_type_transformations {
      transformations {
        primitive_transformation {
          replace_with_info_type_config = true
        }
      }
    }
  }
}

resource "google_data_loss_prevention_job_trigger" "raw_to_curated" {
  parent       = local.parent
  display_name = "raw-a-curated"
  description  = "Anonimiza la zona raw y publica el resultado en curated."
  status       = "HEALTHY"

  triggers {
    schedule {
      recurrence_period_duration = "${var.schedule_hours * 3600}s"
    }
  }

  inspect_job {
    inspect_template_name = google_data_loss_prevention_inspect_template.pii.id

    storage_config {
      cloud_storage_options {
        file_types = var.file_types

        file_set {
          url = "gs://${var.raw_bucket}/**"
        }
      }
    }

    actions {
      deidentify {
        cloud_storage_output    = "gs://${var.curated_bucket}/"
        file_types_to_transform = var.file_types

        transformation_config {
          deidentify_template = google_data_loss_prevention_deidentify_template.mask.id
        }
      }
    }
  }
}
