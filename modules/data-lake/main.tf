# Lago de datos con zona raw cerrada y zona curated anonimizada.
#
#   raw      -> solo el canal de anonimización y los administradores de datos
#   curated  -> única zona visible para los sandboxes, por prefijo y solo lectura
#
# Todo va cifrado con llaves del cliente, sin acceso público y con versionado.
# Los datos pasan de raw a curated por Sensitive Data Protection (módulo
# dlp-pipeline); ningún sandbox recibe permisos sobre raw.

locals {
  raw_bucket     = "${var.name_prefix}-raw"
  curated_bucket = "${var.name_prefix}-curated"

  # Un permiso por (sandbox, miembro, prefijo). La llave usa la posición del
  # miembro y no su correo, para que funcione con cuentas que se crean en el
  # mismo apply (su correo aún no se conoce al planear).
  curated_grants = {
    for g in flatten([
      for team, cfg in var.sandbox_access : [
        for i, member in cfg.members : [
          for prefix in cfg.prefixes : {
            key    = "${team}/${i}/${prefix}"
            team   = team
            member = member
            prefix = prefix
          }
        ]
      ]
    ]) : g.key => g
  }
}

# Buckets -------------------------------------------------------------------

resource "google_storage_bucket" "raw" {
  # checkov:skip=CKV_GCP_62:El acceso se audita con Data Access audit logs heredados de la organización.
  project                     = var.project_id
  name                        = local.raw_bucket
  location                    = var.location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  labels                      = merge(var.labels, { zone = "raw" })

  versioning {
    enabled = true
  }

  encryption {
    default_kms_key_name = var.kms_key_storage
  }
}

resource "google_storage_bucket" "curated" {
  # checkov:skip=CKV_GCP_62:El acceso se audita con Data Access audit logs heredados de la organización.
  project                     = var.project_id
  name                        = local.curated_bucket
  location                    = var.location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  labels                      = merge(var.labels, { zone = "curated" })

  versioning {
    enabled = true
  }

  encryption {
    default_kms_key_name = var.kms_key_storage
  }
}

# BigQuery ------------------------------------------------------------------

resource "google_bigquery_dataset" "raw" {
  project                    = var.project_id
  dataset_id                 = "raw"
  location                   = var.location
  description                = "Zona raw: datos originales, cerrada a los sandboxes."
  delete_contents_on_destroy = false
  labels                     = merge(var.labels, { zone = "raw" })

  default_encryption_configuration {
    kms_key_name = var.kms_key_bigquery
  }
}

resource "google_bigquery_dataset" "curated" {
  project                    = var.project_id
  dataset_id                 = "curated"
  location                   = var.location
  description                = "Zona curated: datos anonimizados, la única visible para los sandboxes."
  delete_contents_on_destroy = false
  labels                     = merge(var.labels, { zone = "curated" })

  default_encryption_configuration {
    kms_key_name = var.kms_key_bigquery
  }
}

# Permisos: raw cerrada -----------------------------------------------------

resource "google_storage_bucket_iam_member" "raw_pipeline" {
  for_each = toset(var.pipeline_members)

  bucket = google_storage_bucket.raw.name
  role   = "roles/storage.objectViewer"
  member = each.value
}

resource "google_storage_bucket_iam_member" "raw_admins" {
  for_each = toset(var.raw_admins)

  bucket = google_storage_bucket.raw.name
  role   = "roles/storage.objectAdmin"
  member = each.value
}

# Permisos: curated -----------------------------------------------------------

resource "google_storage_bucket_iam_member" "curated_pipeline" {
  for_each = toset(var.pipeline_members)

  bucket = google_storage_bucket.curated.name
  role   = "roles/storage.objectCreator"
  member = each.value
}

# Cada sandbox lee solo los prefijos de su YAML (data_access).
resource "google_storage_bucket_iam_member" "curated_sandbox" {
  for_each = local.curated_grants

  bucket = google_storage_bucket.curated.name
  role   = "roles/storage.objectViewer"
  member = each.value.member

  condition {
    title       = "curated-${each.value.team}-${each.value.prefix}"
    description = "Solo lectura del prefijo ${each.value.prefix}/ de la zona curated."
    expression = join(" || ", [
      "(resource.type == \"storage.googleapis.com/Object\" && resource.name.startsWith(\"projects/_/buckets/${local.curated_bucket}/objects/${each.value.prefix}/\"))",
      "(resource.type == \"storage.googleapis.com/Bucket\" && api.getAttribute(\"storage.googleapis.com/objectListPrefix\", \"\").startsWith(\"${each.value.prefix}/\"))",
    ])
  }
}
