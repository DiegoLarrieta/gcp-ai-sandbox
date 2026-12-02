variable "project_id" {
  description = "Proyecto ai-data donde vive el lago."
  type        = string
}

variable "location" {
  description = "Región de los buckets y datasets."
  type        = string
  default     = "us-central1"
}

variable "name_prefix" {
  description = "Prefijo de nombres (<prefix>-ai-data). Los buckets quedan <name_prefix>-raw y <name_prefix>-curated."
  type        = string
}

variable "kms_key_storage" {
  description = "Llave CMEK de Cloud Storage (proyecto security)."
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.kms_key_storage))
    error_message = "kms_key_storage debe tener el formato projects/P/locations/L/keyRings/R/cryptoKeys/K."
  }
}

variable "kms_key_bigquery" {
  description = "Llave CMEK de BigQuery (proyecto security)."
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.kms_key_bigquery))
    error_message = "kms_key_bigquery debe tener el formato projects/P/locations/L/keyRings/R/cryptoKeys/K."
  }
}

variable "pipeline_members" {
  description = "Identidades del canal de anonimización (por ejemplo el agente de servicio de DLP). Leen raw y escriben en curated. Son las únicas con acceso a raw, además de los administradores."
  type        = list(string)
  default     = []
}

variable "raw_admins" {
  description = "Administradores de datos con acceso a la zona raw (por ejemplo group:datos-admin@empresa.com)."
  type        = list(string)
  default     = []
}

variable "sandbox_access" {
  description = <<-EOT
    Acceso de lectura de cada sandbox a la zona curated, tomado de data_access
    en su YAML. Los prefijos se escriben sin "curated/" (por ejemplo "ventas").
    { analitica = { members = ["group:gcp-ai-analitica@empresa.com"], prefixes = ["ventas", "clientes_anon"] } }
  EOT
  type = map(object({
    members  = list(string)
    prefixes = list(string)
  }))
  default = {}

  validation {
    condition     = alltrue(flatten([for t in var.sandbox_access : [for p in t.prefixes : can(regex("^[a-z0-9_-]+$", p))]]))
    error_message = "Los prefijos deben ser nombres simples (a-z, 0-9, _ y -), sin barras ni 'curated/'."
  }
}

variable "labels" {
  description = "Etiquetas obligatorias (team, owner, cost_center, expires, managed_by)."
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.labels), k)])
    error_message = "Faltan etiquetas obligatorias: team, owner, cost_center, expires y managed_by."
  }
}
