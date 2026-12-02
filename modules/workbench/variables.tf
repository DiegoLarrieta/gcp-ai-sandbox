variable "project_id" {
  description = "Proyecto del sandbox donde vive la instancia."
  type        = string
}

variable "team" {
  description = "Equipo dueño de la instancia."
  type        = string
}

variable "name" {
  description = "Nombre corto de la instancia (se antepone aisbx-<equipo>-)."
  type        = string
  default     = "workbench"
}

variable "zone" {
  description = "Zona de la instancia."
  type        = string
  default     = "us-central1-a"
}

variable "network" {
  description = "Red VPC (self link) a la que se conecta. Debe ser privada."
  type        = string
}

variable "subnet" {
  description = "Subred (self link) del sandbox."
  type        = string
}

variable "kms_key_name" {
  description = "Llave CMEK para los discos. Obligatoria: todo el sandbox va cifrado con llaves del cliente."
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.kms_key_name))
    error_message = "kms_key_name debe tener el formato projects/P/locations/L/keyRings/R/cryptoKeys/K."
  }
}

variable "service_account_email" {
  description = "Cuenta de servicio con la que corre la instancia (sin Owner ni Editor)."
  type        = string
}

variable "instance_owners" {
  description = "Personas que pueden abrir JupyterLab, por ejemplo [\"alumno@empresa.com\"]."
  type        = list(string)
  default     = []
}

variable "machine_type" {
  description = "Tipo de máquina."
  type        = string
  default     = "n1-standard-4"
}

variable "accelerator" {
  description = "GPU opcional, por ejemplo { type = \"NVIDIA_TESLA_T4\", count = 1 }. Debe respetar la cuota del YAML del equipo."
  type = object({
    type  = string
    count = number
  })
  default = null

  validation {
    condition     = var.accelerator == null ? true : var.accelerator.count > 0
    error_message = "Si pides un acelerador, count debe ser mayor a cero."
  }
}

variable "idle_minutes" {
  description = "Minutos de inactividad antes del apagado automático (workbench_idle_minutes). Máximo 60."
  type        = number
  default     = 60

  validation {
    condition     = var.idle_minutes >= 10 && var.idle_minutes <= 60 && floor(var.idle_minutes) == var.idle_minutes
    error_message = "idle_minutes debe ser un entero entre 10 y 60: una GPU olvidada no puede quedar encendida más de una hora."
  }
}

variable "boot_disk_gb" {
  description = "Tamaño del disco de arranque en GB."
  type        = number
  default     = 150
}

variable "data_disk_gb" {
  description = "Tamaño del disco de datos en GB."
  type        = number
  default     = 100
}

variable "labels" {
  description = "Etiquetas obligatorias (team, owner, cost_center, expires, managed_by)."
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.labels), k)])
    error_message = "Faltan etiquetas obligatorias: team, owner, cost_center, expires y managed_by."
  }
}
