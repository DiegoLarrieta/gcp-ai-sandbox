variable "project_id" {
  description = "Proyecto ai-data donde corre Sensitive Data Protection."
  type        = string
}

variable "location" {
  description = "Región de las plantillas y los trabajos de DLP."
  type        = string
  default     = "us-central1"
}

variable "raw_bucket" {
  description = "Bucket de origen (zona raw)."
  type        = string
}

variable "curated_bucket" {
  description = "Bucket de destino (zona curated)."
  type        = string
}

variable "info_types" {
  description = "Tipos de dato personal que se detectan y enmascaran."
  type        = list(string)
  default = [
    "PERSON_NAME",
    "EMAIL_ADDRESS",
    "PHONE_NUMBER",
    "CREDIT_CARD_NUMBER",
    "STREET_ADDRESS",
    "DATE_OF_BIRTH",
    "IP_ADDRESS",
    "MEXICO_CURP_NUMBER",
    "IBAN_CODE",
  ]

  validation {
    condition     = length(var.info_types) > 0
    error_message = "Debe detectarse al menos un tipo de dato personal."
  }
}

variable "min_likelihood" {
  description = "Probabilidad mínima para tratar un hallazgo como dato personal. Más bajo anonimiza más."
  type        = string
  default     = "POSSIBLE"

  validation {
    condition     = contains(["VERY_UNLIKELY", "UNLIKELY", "POSSIBLE", "LIKELY", "VERY_LIKELY"], var.min_likelihood)
    error_message = "min_likelihood debe ser VERY_UNLIKELY, UNLIKELY, POSSIBLE, LIKELY o VERY_LIKELY."
  }
}

variable "schedule_hours" {
  description = "Cada cuántas horas corre el trabajo de anonimización."
  type        = number
  default     = 24

  validation {
    condition     = var.schedule_hours >= 1 && floor(var.schedule_hours) == var.schedule_hours
    error_message = "schedule_hours debe ser un entero de al menos 1."
  }
}

variable "file_types" {
  description = "Tipos de archivo que se anonimizan."
  type        = list(string)
  default     = ["CSV", "TSV", "TEXT_FILE"]
}
