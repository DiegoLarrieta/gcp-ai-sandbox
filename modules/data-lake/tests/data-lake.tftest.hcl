# Pruebas del módulo data-lake con mock_provider (ADR-0005).

mock_provider "google" {}

variables {
  project_id       = "acme-ai-data-abcd"
  name_prefix      = "acme-ai-data"
  kms_key_storage  = "projects/acme-security/locations/us-central1/keyRings/ai-sandbox-us-central1/cryptoKeys/storage"
  kms_key_bigquery = "projects/acme-security/locations/us-central1/keyRings/ai-sandbox-us-central1/cryptoKeys/bigquery"
  pipeline_members = ["serviceAccount:service-123@dlp-api.iam.gserviceaccount.com"]
  raw_admins       = ["group:datos-admin@empresa.com"]
  sandbox_access = {
    analitica = {
      members  = ["group:gcp-ai-analitica@empresa.com"]
      prefixes = ["ventas", "clientes_anon"]
    }
    vision = {
      members  = ["group:gcp-ai-vision@empresa.com"]
      prefixes = ["imagenes"]
    }
  }
  labels = {
    team        = "plataforma"
    owner       = "gcp-ai-plataforma-empresa-com"
    cost_center = "cc-0001"
    expires     = "2027-12-31"
    managed_by  = "terraform"
  }
}

run "dos_zonas_con_nombres_esperados" {
  command = plan

  assert {
    condition     = output.raw_bucket == "acme-ai-data-raw" && output.curated_bucket == "acme-ai-data-curated"
    error_message = "Deben existir los buckets raw y curated."
  }

  assert {
    condition     = google_bigquery_dataset.raw.dataset_id == "raw" && google_bigquery_dataset.curated.dataset_id == "curated"
    error_message = "Deben existir los datasets raw y curated en BigQuery."
  }
}

run "todo_cifrado_con_cmek_y_cerrado" {
  command = plan

  assert {
    condition = alltrue([
      google_storage_bucket.raw.encryption[0].default_kms_key_name == var.kms_key_storage,
      google_storage_bucket.curated.encryption[0].default_kms_key_name == var.kms_key_storage,
      google_bigquery_dataset.raw.default_encryption_configuration[0].kms_key_name == var.kms_key_bigquery,
      google_bigquery_dataset.curated.default_encryption_configuration[0].kms_key_name == var.kms_key_bigquery,
    ])
    error_message = "Buckets y datasets deben usar las llaves del cliente."
  }

  assert {
    condition = alltrue([
      for b in [google_storage_bucket.raw, google_storage_bucket.curated] :
      b.public_access_prevention == "enforced" && b.uniform_bucket_level_access == true && b.versioning[0].enabled == true
    ])
    error_message = "Los buckets deben bloquear el acceso público, usar acceso uniforme y tener versionado."
  }
}

run "etiquetas_de_zona" {
  command = plan

  assert {
    condition     = google_storage_bucket.raw.labels["zone"] == "raw" && google_storage_bucket.curated.labels["zone"] == "curated" && google_storage_bucket.raw.labels["managed_by"] == "terraform"
    error_message = "Cada zona debe llevar su etiqueta zone y las obligatorias."
  }
}

run "los_sandboxes_no_tocan_raw" {
  command = plan

  assert {
    condition = !anytrue([
      for m in concat(
        [for g in google_storage_bucket_iam_member.raw_pipeline : g.member],
        [for g in google_storage_bucket_iam_member.raw_admins : g.member],
      ) : endswith(m, "gcp-ai-analitica@empresa.com") || endswith(m, "gcp-ai-vision@empresa.com")
    ])
    error_message = "Ningún sandbox puede tener permisos sobre la zona raw."
  }

  assert {
    condition     = toset([for g in google_storage_bucket_iam_member.raw_pipeline : g.role]) == toset(["roles/storage.objectViewer"])
    error_message = "El canal solo lee raw; no la modifica."
  }
}

run "sandboxes_leen_solo_sus_prefijos_de_curated" {
  command = plan

  assert {
    condition     = length(google_storage_bucket_iam_member.curated_sandbox) == 3
    error_message = "Debe haber un permiso por cada prefijo de data_access (ventas, clientes_anon e imagenes)."
  }

  assert {
    condition     = alltrue([for g in google_storage_bucket_iam_member.curated_sandbox : g.role == "roles/storage.objectViewer"])
    error_message = "Los sandboxes solo pueden leer curated."
  }

  assert {
    condition     = strcontains(google_storage_bucket_iam_member.curated_sandbox["analitica/group:gcp-ai-analitica@empresa.com/ventas"].condition[0].expression, "/objects/ventas/")
    error_message = "El permiso debe limitarse al prefijo del equipo."
  }

  assert {
    condition     = !strcontains(google_storage_bucket_iam_member.curated_sandbox["vision/group:gcp-ai-vision@empresa.com/imagenes"].condition[0].expression, "/objects/ventas/")
    error_message = "vision no debe poder leer el prefijo de analitica."
  }
}

run "canal_escribe_en_curated" {
  command = plan

  assert {
    condition     = toset([for g in google_storage_bucket_iam_member.curated_pipeline : g.role]) == toset(["roles/storage.objectCreator"])
    error_message = "El canal solo debe poder crear objetos en curated."
  }
}

# Casos que deben fallar ---------------------------------------------------

run "rechaza_llave_con_formato_invalido" {
  command = plan

  variables {
    kms_key_storage = "mi-llave"
  }

  expect_failures = [var.kms_key_storage]
}

run "rechaza_prefijo_con_curated_o_barras" {
  command = plan

  variables {
    sandbox_access = {
      analitica = {
        members  = ["group:gcp-ai-analitica@empresa.com"]
        prefixes = ["curated/ventas"]
      }
    }
  }

  expect_failures = [var.sandbox_access]
}

run "rechaza_etiquetas_incompletas" {
  command = plan

  variables {
    labels = { team = "plataforma" }
  }

  expect_failures = [var.labels]
}
