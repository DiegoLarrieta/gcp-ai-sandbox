variable "prefix" {
  description = "Prefijo de la empresa, el mismo de 0-bootstrap."
  type        = string
}

variable "billing_account" {
  description = "Cuenta de facturación a la que se asocian los sandboxes."
  type        = string
}

variable "folder_id" {
  description = "Carpeta ai-sandbox, en formato folders/NNN (output de la etapa 1). Sin organización, se deja en null y se usa org_id."
  type        = string
  default     = null

  validation {
    condition     = var.folder_id == null || can(regex("^folders/[0-9]+$", var.folder_id))
    error_message = "folder_id debe tener el formato folders/NNN."
  }
}

variable "org_id" {
  description = "Organización donde crear los sandboxes cuando no se tiene la carpeta ai-sandbox (laboratorio, ADR-0009). Solo números."
  type        = string
  default     = null

  validation {
    condition     = var.org_id == null || can(regex("^[0-9]+$", var.org_id))
    error_message = "org_id debe ser solo el número de la organización."
  }
}

variable "region" {
  description = "Región principal."
  type        = string
  default     = "us-central1"
}

variable "teams_dir" {
  description = "Carpeta con un YAML por sandbox."
  type        = string
  default     = "teams"
}

variable "kms_key_storage" {
  description = "Llave CMEK de Cloud Storage (output de 2-security) para el código de cost-guard. Con null se usa el cifrado de Google."
  type        = string
  default     = null
}

variable "quota_project" {
  description = "Proyecto al que se cobra la cuota de la API de presupuestos al correr con credenciales de usuario. En el pipeline se deja en null."
  type        = string
  default     = null
}

variable "connect_budget_to_cost_guard" {
  description = "Conecta el presupuesto con el tema de cost-guard. Requiere poder dar permiso a la cuenta de Google Billing, que una organización con dominio restringido (iam.allowedPolicyMemberDomains) bloquea."
  type        = bool
  default     = true
}

variable "budget_currency" {
  description = "Moneda de la cuenta de facturación. El presupuesto debe ir en la misma moneda."
  type        = string
  default     = "USD"
}

variable "budget_exchange_rate" {
  description = "Unidades de budget_currency por cada USD del YAML (1 si la cuenta factura en USD)."
  type        = number
  default     = 1

  validation {
    condition     = var.budget_exchange_rate > 0
    error_message = "El tipo de cambio debe ser mayor a cero."
  }
}
