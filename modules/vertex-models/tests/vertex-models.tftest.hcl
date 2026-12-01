# Pruebas del módulo vertex-models con mock_provider (ADR-0005).

mock_provider "google" {}

variables {
  parent = "folders/100000000003"
}

run "politica_en_la_carpeta_ai_sandbox" {
  command = plan

  assert {
    condition     = google_org_policy_policy.allowed_models.name == "folders/100000000003/policies/vertexai.allowedModels" && google_org_policy_policy.allowed_models.parent == "folders/100000000003"
    error_message = "La política debe aplicarse a la carpeta indicada."
  }
}

run "familias_por_defecto_gemini_gemma_llama" {
  command = plan

  assert {
    condition     = contains(output.allowed_values, "publishers/google/models/gemini-2.5-flash") && contains(output.allowed_values, "publishers/google/models/gemma3") && contains(output.allowed_values, "publishers/meta/models/llama3-3")
    error_message = "Deben quedar permitidas las familias gemini, gemma y llama."
  }

  assert {
    condition     = length(output.allowed_values) == length(distinct(output.allowed_values))
    error_message = "La lista no debe tener duplicados."
  }
}

run "solo_las_familias_pedidas" {
  command = plan

  variables {
    allowed_models = ["gemma"]
  }

  assert {
    condition     = alltrue([for m in output.allowed_values : startswith(m, "publishers/google/models/gemma")])
    error_message = "Con allowed_models = [gemma] solo deben quedar modelos Gemma."
  }

  assert {
    condition     = !contains(output.allowed_values, "publishers/meta/models/llama3-3")
    error_message = "Llama no debe estar permitido si no se pidió."
  }
}

run "excepcion_aprobada_con_extra_models" {
  command = plan

  variables {
    extra_models = ["publishers/mistralai/models/mistral-small"]
  }

  assert {
    condition     = contains(output.allowed_values, "publishers/mistralai/models/mistral-small")
    error_message = "Un modelo aprobado por excepción debe sumarse a la lista."
  }
}

# Casos que deben fallar ---------------------------------------------------

run "rechaza_la_organizacion_completa" {
  command = plan

  variables {
    parent = "organizations/123456789012"
  }

  expect_failures = [var.parent]
}

run "rechaza_lista_vacia" {
  command = plan

  variables {
    allowed_models = []
  }

  expect_failures = [var.allowed_models]
}

run "rechaza_familia_desconocida" {
  command = plan

  variables {
    allowed_models = ["gemini", "mistral"]
  }

  expect_failures = [var.allowed_models]
}

run "rechaza_modelo_con_formato_invalido" {
  command = plan

  variables {
    extra_models = ["mistral-small"]
  }

  expect_failures = [google_org_policy_policy.allowed_models]
}
