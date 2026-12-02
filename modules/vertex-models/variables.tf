variable "parent" {
  description = "Carpeta (folders/NNN) o proyecto (projects/ID) donde se aplica la política. Normalmente la carpeta ai-sandbox."
  type        = string

  validation {
    condition     = can(regex("^(folders/[0-9]+|projects/[a-z][a-z0-9-]{4,28}[a-z0-9])$", var.parent))
    error_message = "parent debe tener el formato folders/NNN o projects/ID. Los sandboxes no se aplican a la organización completa."
  }
}

variable "allowed_models" {
  description = "Familias de modelos permitidas (allowed_models de la plataforma). Cada una debe existir en model_catalog."
  type        = list(string)
  default     = ["gemini", "gemma", "llama", "deepseek", "gpt-oss"]

  validation {
    condition     = length(var.allowed_models) > 0
    error_message = "Debe permitirse al menos una familia; una lista vacía bloquearía todo Model Garden."
  }

  validation {
    condition     = alltrue([for f in var.allowed_models : contains(keys(var.model_catalog), f)])
    error_message = "Hay familias en allowed_models que no existen en model_catalog."
  }
}

variable "model_catalog" {
  description = <<-EOT
    Modelos de Model Garden que pertenecen a cada familia, con el formato que
    usa la restricción vertexai.allowedModels. Para sumar un modelo nuevo se
    agrega aquí tras la revisión de licencia y seguridad del comité de IA.
  EOT
  type        = map(list(string))
  default = {
    gemini = [
      "publishers/google/models/gemini-2.5-pro",
      "publishers/google/models/gemini-2.5-flash",
      "publishers/google/models/gemini-2.5-flash-lite",
      "publishers/google/models/gemini-3-flash-preview",
      # Los embeddings alimentan Vector Search en el caso de RAG.
      "publishers/google/models/text-embedding-005",
    ]
    gemma = [
      "publishers/google/models/gemma2",
      "publishers/google/models/gemma3",
    ]
    llama = [
      "publishers/meta/models/llama3-1",
      "publishers/meta/models/llama3-3",
    ]
    # Modelo abierto (licencia MIT) servido por Vertex AI como servicio, sin GPU propia.
    deepseek = [
      "publishers/deepseek-ai/models/deepseek-v4.1-flash-maas",
    ]
    # Modelo abierto de OpenAI (licencia Apache 2.0), también como servicio.
    gpt-oss = [
      "publishers/openai/models/gpt-oss-120b-maas",
    ]
  }
}

variable "extra_models" {
  description = "Modelos individuales aprobados fuera de las familias (por excepción, con ficha de revisión)."
  type        = list(string)
  default     = []
}
