# Pruebas del módulo cost-guard con mock_provider (ADR-0005).

mock_provider "google" {}

variables {
  project_id = "acme-aisbx-analitica"
  team       = "analitica"
  region     = "us-central1"
  labels = {
    team        = "analitica"
    owner       = "gcp-ai-analitica-empresa-com"
    cost_center = "cc-1042"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "apaga_solo_con_permisos_minimos" {
  command = plan

  assert {
    condition = toset([for m in google_project_iam_member.guard : m.role]) == toset([
      "roles/notebooks.admin",
      "roles/aiplatform.user",
      "roles/container.clusterAdmin",
      "roles/eventarc.eventReceiver",
      "roles/cloudbuild.builds.builder",
      "roles/logging.logWriter",
      "roles/artifactregistry.writer",
      "roles/storage.objectViewer",
    ])
    error_message = "La cuenta de servicio solo debe tener los roles para apagar cómputo, recibir eventos y compilar la función."
  }

  assert {
    condition     = !contains([for m in google_project_iam_member.guard : m.role], "roles/owner") && !contains([for m in google_project_iam_member.guard : m.role], "roles/editor")
    error_message = "El cost-guard no puede tener Owner ni Editor."
  }
}

run "funcion_interna_y_disparada_por_pubsub" {
  command = plan

  assert {
    condition     = google_cloudfunctions2_function.guard.service_config[0].ingress_settings == "ALLOW_INTERNAL_ONLY"
    error_message = "La función no debe aceptar tráfico de Internet."
  }

  assert {
    condition     = google_cloudfunctions2_function.guard.event_trigger[0].event_type == "google.cloud.pubsub.topic.v1.messagePublished"
    error_message = "La función debe dispararse con mensajes de Pub/Sub."
  }

  assert {
    condition     = google_cloudfunctions2_function.guard.service_config[0].environment_variables["STOP_THRESHOLD"] == "1"
    error_message = "Por defecto se apaga al llegar al 100 % del presupuesto."
  }
}

run "bucket_cerrado_y_etiquetado" {
  command = plan

  assert {
    condition     = google_storage_bucket.source.public_access_prevention == "enforced" && google_storage_bucket.source.uniform_bucket_level_access
    error_message = "El bucket del código debe bloquear el acceso público."
  }

  assert {
    condition     = google_storage_bucket.source.labels["managed_by"] == "terraform"
    error_message = "El bucket debe llevar las etiquetas obligatorias."
  }
}

run "bucket_con_cmek_si_hay_llave" {
  command = plan

  variables {
    kms_key_name = "projects/acme-security/locations/us-central1/keyRings/k/cryptoKeys/storage"
  }

  assert {
    condition     = google_storage_bucket.source.encryption[0].default_kms_key_name == "projects/acme-security/locations/us-central1/keyRings/k/cryptoKeys/storage"
    error_message = "Con kms_key_name el bucket debe usar CMEK."
  }
}

run "rechaza_umbral_fuera_de_rango" {
  command = plan

  variables {
    stop_threshold = 1.5
  }

  expect_failures = [var.stop_threshold]
}

run "compila_con_su_propia_cuenta" {
  command = apply

  assert {
    condition     = google_cloudfunctions2_function.guard.build_config[0].service_account == google_service_account.guard.id
    error_message = "La función debe compilarse con la cuenta de cost-guard, no con la cuenta por defecto de Compute."
  }
}
