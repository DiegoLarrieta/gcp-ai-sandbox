# Pruebas 3 y 4 del reto en el laboratorio: lago de datos con anonimización
# y un "científico de datos" que solo ve la zona curated.
#
#   raw  --(Sensitive Data Protection)-->  curated  --> sa-analitica
#
# sa-analitica representa a un integrante del equipo analitica. El dueño del
# proyecto la puede suplantar para demostrar en vivo que curated se lee y raw
# devuelve 403. El trabajo de anonimización corre cada 24 h; en la demo se
# lanza a mano con scripts/pruebas/3-datos-anonimizados.sh.

locals {
  data_prefix = var.project_id
  # Carpetas de curated que lee el equipo analitica (data_access de su YAML,
  # sin el prefijo "curated/").
  analitica_prefixes = ["ventas"]

  dlp_agent = "serviceAccount:service-${data.google_project.this.number}@dlp-api.iam.gserviceaccount.com"
}

# Llave de BigQuery ---------------------------------------------------------

data "google_bigquery_default_service_account" "bq" {
  depends_on = [google_project_service.this]
}

resource "google_kms_crypto_key_iam_member" "bq" {
  crypto_key_id = google_kms_crypto_key.key["bigquery"].id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:${data.google_bigquery_default_service_account.bq.email}"
}

# Científico de datos de prueba ---------------------------------------------

resource "google_service_account" "analitica" {
  account_id   = "sa-analitica"
  display_name = "Científico de datos del sandbox analitica (prueba)"
  depends_on   = [google_project_service.this]
}

# El dueño del proyecto puede actuar como sa-analitica para las pruebas.
resource "google_service_account_iam_member" "analitica_impersonation" {
  for_each = toset(var.lab_operators)

  service_account_id = google_service_account.analitica.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}

# Lago y anonimización --------------------------------------------------------

module "data_lake" {
  source = "../../modules/data-lake"

  project_id       = var.project_id
  location         = var.region
  name_prefix      = local.data_prefix
  kms_key_storage  = google_kms_crypto_key.key["storage"].id
  kms_key_bigquery = google_kms_crypto_key.key["bigquery"].id
  labels           = local.labels

  pipeline_members = [local.dlp_agent]
  raw_admins       = var.lab_operators

  sandbox_access = {
    analitica = {
      members  = ["serviceAccount:${google_service_account.analitica.email}"]
      prefixes = local.analitica_prefixes
    }
  }

  depends_on = [
    google_kms_crypto_key_iam_member.gcs,
    google_kms_crypto_key_iam_member.bq,
  ]
}

module "dlp_pipeline" {
  source = "../../modules/dlp-pipeline"

  project_id     = var.project_id
  location       = var.region
  raw_bucket     = module.data_lake.raw_bucket
  curated_bucket = module.data_lake.curated_bucket

  depends_on = [google_project_service.this]
}

# BigQuery: el equipo lee curated y trabaja en su propio dataset -------------

resource "google_bigquery_dataset_iam_member" "analitica_curated" {
  dataset_id = module.data_lake.curated_dataset
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.analitica.email}"
}

resource "google_bigquery_dataset" "analitica" {
  dataset_id                 = "sbx_analitica"
  location                   = var.region
  description                = "Espacio de trabajo del equipo analitica: modelos y resultados."
  delete_contents_on_destroy = true
  labels                     = merge(local.labels, { team = "analitica" })

  default_encryption_configuration {
    kms_key_name = google_kms_crypto_key.key["bigquery"].id
  }

  depends_on = [google_kms_crypto_key_iam_member.bq]
}

resource "google_bigquery_dataset_iam_member" "analitica_workspace" {
  dataset_id = google_bigquery_dataset.analitica.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.analitica.email}"
}

# Correr consultas y entrenar con BigQuery ML; llamar a Gemini en Vertex AI.
resource "google_project_iam_member" "analitica" {
  for_each = toset(["roles/bigquery.jobUser", "roles/aiplatform.user"])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.analitica.email}"
}
