variable "project_id" {
  description = "Proyecto del sandbox que se protege."
  type        = string
}

variable "team" {
  description = "Nombre del equipo dueño del sandbox."
  type        = string
}

variable "region" {
  description = "Región donde corren la función y los recursos de IA."
  type        = string
  default     = "us-central1"
}

variable "labels" {
  description = "Etiquetas obligatorias (team, owner, cost_center, expires, managed_by)."
  type        = map(string)
}

variable "kms_key_name" {
  description = "Llave CMEK para el bucket con el código de la función. Con null se usa el cifrado de Google."
  type        = string
  default     = null
}

variable "stop_threshold" {
  description = "Fracción del presupuesto a partir de la cual se apaga todo (1.0 = 100 %)."
  type        = number
  default     = 1.0

  validation {
    condition     = var.stop_threshold > 0 && var.stop_threshold <= 1
    error_message = "stop_threshold debe estar entre 0 y 1."
  }
}
