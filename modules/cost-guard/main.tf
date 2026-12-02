# Apagado automático por presupuesto de un sandbox.
#
#   Billing Budget -> Pub/Sub -> Cloud Run function -> apaga Workbench,
#   endpoints de Vertex AI y node pools de GPU del proyecto.
#
# La función solo actúa cuando el gasto llega a stop_threshold del presupuesto;
# con las alertas del 50 % y 80 % no hace nada. Apaga, no borra: datos y
# modelos se conservan para que el equipo reactive al ampliarse el presupuesto.

locals {
  name = "aisbx-${var.team}-costguard"

  # Permisos mínimos y solo sobre el proyecto del sandbox.
  guard_roles = [
    "roles/notebooks.admin",
    "roles/aiplatform.user",
    "roles/container.clusterAdmin",
    "roles/eventarc.eventReceiver",
  ]

  # La misma cuenta compila la función. En organizaciones nuevas la cuenta
  # por defecto de Compute ya no recibe permisos automáticos
  # (iam.automaticIamGrantsForDefaultServiceAccounts), así que sin esto el
  # build falla.
  build_roles = [
    "roles/cloudbuild.builds.builder",
    "roles/logging.logWriter",
    "roles/artifactregistry.writer",
    "roles/storage.objectViewer",
  ]
}

resource "google_pubsub_topic" "budget" {
  # checkov:skip=CKV_GCP_83:El tema solo lleva montos de presupuesto, sin datos de los equipos; cifrarlo con CMEK exigiría dar la llave al agente de Pub/Sub de cada sandbox.
  project = var.project_id
  name    = "budget-alerts"
  labels  = var.labels
}

resource "google_service_account" "guard" {
  project      = var.project_id
  account_id   = "sa-costguard"
  display_name = "Apagado por presupuesto (${var.team})"
}

resource "google_project_iam_member" "guard" {
  # checkov:skip=CKV_GCP_49:cloudbuild.builds.builder es solo para compilar la función de cost-guard dentro de su propio sandbox; es la alternativa a darle permisos a la cuenta por defecto de Compute.
  for_each = toset(concat(local.guard_roles, local.build_roles))

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.guard.email}"
}

# Código de la función ------------------------------------------------------

data "archive_file" "source" {
  type        = "zip"
  source_dir  = "${path.module}/source"
  output_path = "${path.module}/.build/${var.team}-costguard.zip"
  excludes    = ["test_main.py", "__pycache__"]
}

resource "google_storage_bucket" "source" {
  # checkov:skip=CKV_GCP_62:El bucket solo guarda el zip de la función; el acceso se audita con Data Access audit logs heredados de la organización.
  project                     = var.project_id
  name                        = "${var.project_id}-costguard-src"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  labels                      = var.labels

  versioning {
    enabled = true
  }

  dynamic "encryption" {
    for_each = var.kms_key_name == null ? [] : [var.kms_key_name]
    content {
      default_kms_key_name = encryption.value
    }
  }
}

resource "google_storage_bucket_object" "source" {
  name   = "costguard-${data.archive_file.source.output_md5}.zip"
  bucket = google_storage_bucket.source.name
  source = data.archive_file.source.output_path
}

# Función -------------------------------------------------------------------

resource "google_cloudfunctions2_function" "guard" {
  project     = var.project_id
  name        = local.name
  location    = var.region
  description = "Apaga GPU, Workbench y endpoints de ${var.team} al agotar el presupuesto."
  labels      = var.labels

  build_config {
    runtime         = "python312"
    entry_point     = "apagar"
    service_account = google_service_account.guard.id

    source {
      storage_source {
        bucket = google_storage_bucket.source.name
        object = google_storage_bucket_object.source.name
      }
    }
  }

  service_config {
    available_memory      = "256M"
    timeout_seconds       = 300
    max_instance_count    = 1
    service_account_email = google_service_account.guard.email
    ingress_settings      = "ALLOW_INTERNAL_ONLY"

    environment_variables = {
      PROJECT_ID     = var.project_id
      REGION         = var.region
      STOP_THRESHOLD = tostring(var.stop_threshold)
    }
  }

  event_trigger {
    trigger_region        = var.region
    event_type            = "google.cloud.pubsub.topic.v1.messagePublished"
    pubsub_topic          = google_pubsub_topic.budget.id
    retry_policy          = "RETRY_POLICY_RETRY"
    service_account_email = google_service_account.guard.email
  }

  depends_on = [google_project_iam_member.guard]
}

# Pub/Sub invoca la función con la misma cuenta de servicio del trigger.
resource "google_cloud_run_service_iam_member" "invoker" {
  project  = var.project_id
  location = var.region
  service  = google_cloudfunctions2_function.guard.service_config[0].service
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.guard.email}"
}
