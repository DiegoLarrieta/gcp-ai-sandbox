# Lista de modelos permitidos de Model Garden.
#
# Una org policy de tipo lista (vertexai.allowedModels) deja usar solo los
# modelos indicados; cualquier otro, aunque esté en el catálogo de Google, se
# rechaza al intentar desplegarlo o consumirlo. Incorporar un modelo nuevo
# exige agregarlo a model_catalog (o a extra_models) en un PR, con revisión
# de licencia y seguridad.

locals {
  allowed_values = distinct(concat(
    flatten([for f in var.allowed_models : lookup(var.model_catalog, f, [])]),
    var.extra_models,
  ))
}

resource "google_org_policy_policy" "allowed_models" {
  name   = "${var.parent}/policies/vertexai.allowedModels"
  parent = var.parent

  spec {
    rules {
      values {
        allowed_values = local.allowed_values
      }
    }
  }

  lifecycle {
    precondition {
      condition     = alltrue([for m in local.allowed_values : can(regex("^publishers/[a-z0-9-]+/models/[a-zA-Z0-9._-]+$", m))])
      error_message = "Cada modelo debe tener el formato publishers/<editor>/models/<modelo>."
    }
  }
}
