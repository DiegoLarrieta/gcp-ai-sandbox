# Pruebas de la fábrica de sandboxes con mock_provider (ADR-0005).

mock_provider "google" {
  mock_resource "google_project" {
    defaults = {
      number = "333333333333"
    }
  }
}

mock_provider "google" {
  alias = "billing"
}

variables {
  prefix          = "acme"
  billing_account = "000000-AAAAAA-BBBBBB"
  folder_id       = "folders/444444444444"
  teams_dir       = "tests/fixtures/validos"
}

run "un_proyecto_por_yaml" {
  command = plan

  assert {
    condition     = toset(keys(google_project.sandbox)) == toset(["analitica", "vision"])
    error_message = "Debe crearse un proyecto por cada archivo YAML."
  }

  assert {
    condition     = google_project.sandbox["analitica"].project_id == "acme-aisbx-analitica"
    error_message = "El proyecto debe llamarse <prefix>-aisbx-<equipo>."
  }

  assert {
    condition     = google_project.sandbox["analitica"].folder_id == "444444444444"
    error_message = "Los sandboxes deben quedar en la carpeta ai-sandbox."
  }

  assert {
    condition     = google_project.sandbox["analitica"].auto_create_network == false
    error_message = "Los sandboxes no deben crear la red default."
  }
}

run "etiquetas_desde_el_yaml" {
  command = plan

  assert {
    condition = google_project.sandbox["analitica"].labels == tomap({
      team        = "analitica"
      owner       = "gcp-ai-analitica-empresa-com"
      cost_center = "cc-1042"
      expires     = "2027-03-31"
      managed_by  = "terraform"
    })
    error_message = "Las cinco etiquetas obligatorias deben salir del YAML."
  }
}

run "presupuesto_con_alertas" {
  command = plan

  assert {
    condition     = google_billing_budget.sandbox["analitica"].amount[0].specified_amount[0].units == "3000"
    error_message = "El presupuesto debe ser el monthly_budget_usd del YAML."
  }

  assert {
    condition     = [for t in google_billing_budget.sandbox["analitica"].threshold_rules : t.threshold_percent] == [0.5, 0.8, 1.0]
    error_message = "Las alertas deben estar al 50, 80 y 100 %."
  }
}

run "apis_segun_servicios_permitidos" {
  command = plan

  assert {
    condition     = contains(keys(google_project_service.sandbox), "vision/container.googleapis.com")
    error_message = "gke-gpu debe habilitar la API de GKE."
  }

  assert {
    condition     = !contains(keys(google_project_service.sandbox), "analitica/container.googleapis.com")
    error_message = "Un equipo sin gke-gpu no debe tener la API de GKE."
  }
}

run "rangos_de_ip_por_indice" {
  command = plan

  assert {
    condition     = output.sandbox_networks["analitica"].subnet == "10.10.0.0/22" && output.sandbox_networks["vision"].subnet == "10.10.4.0/22"
    error_message = "Cada sandbox debe recibir su /22 según network_index (docs/plan-ip.md)."
  }

  assert {
    condition     = output.sandbox_networks["vision"].pods == "100.80.64.0/18"
    error_message = "El rango de pods debe derivarse del mismo índice."
  }
}

run "apply_completo_con_mocks" {
  command = apply

  assert {
    condition     = output.sandbox_projects["vision"] == "acme-aisbx-vision"
    error_message = "El output debe listar el proyecto de cada equipo."
  }
}

# Casos que deben fallar ---------------------------------------------------

run "rechaza_sandbox_sin_expiracion" {
  command = plan

  variables {
    teams_dir = "tests/fixtures/sin-expiracion"
  }

  expect_failures = [google_project.sandbox]
}

run "rechaza_indice_de_red_repetido" {
  command = plan

  variables {
    teams_dir = "tests/fixtures/indice-repetido"
  }

  expect_failures = [google_project.sandbox]
}

# cost-guard: presupuesto -> Pub/Sub -> función de apagado -------------------

run "presupuesto_notifica_al_cost_guard" {
  command = plan

  assert {
    condition     = toset(keys(module.cost_guard)) == toset(["analitica", "vision"])
    error_message = "Cada sandbox debe tener su propio cost-guard."
  }

  assert {
    condition     = length(google_billing_budget.sandbox["analitica"].all_updates_rule) == 1
    error_message = "El presupuesto debe publicar sus notificaciones en Pub/Sub."
  }
}

run "cost_guard_con_cuenta_de_servicio_propia" {
  command = plan

  assert {
    condition     = module.cost_guard["analitica"].service_account_email != ""
    error_message = "El cost-guard debe tener su propia cuenta de servicio."
  }
}

# Laboratorio sin carpetas (ADR-0009) ----------------------------------------

run "sin_carpeta_cuelga_de_la_organizacion" {
  command = plan

  variables {
    folder_id = null
    org_id    = "195971108003"
  }

  assert {
    condition     = google_project.sandbox["analitica"].org_id == "195971108003" && google_project.sandbox["analitica"].folder_id == null
    error_message = "Sin carpeta, el sandbox debe crearse directo en la organización."
  }
}

run "rechaza_carpeta_y_organizacion_a_la_vez" {
  command = plan

  variables {
    org_id = "195971108003"
  }

  expect_failures = [google_project.sandbox]
}

run "red_privada_por_sandbox" {
  command = plan

  assert {
    condition     = google_compute_subnetwork.sandbox["analitica"].ip_cidr_range == "10.10.0.0/22" && google_compute_subnetwork.sandbox["vision"].ip_cidr_range == "10.10.4.0/22"
    error_message = "Cada sandbox debe recibir su /22 según network_index (docs/plan-ip.md)."
  }

  assert {
    condition     = google_compute_firewall.deny_ingress["analitica"].direction == "INGRESS" && google_compute_firewall.deny_ingress["analitica"].source_ranges == toset(["0.0.0.0/0"])
    error_message = "Cada sandbox debe bloquear toda la entrada desde fuera."
  }

  assert {
    condition     = google_compute_subnetwork.sandbox["analitica"].private_ip_google_access
    error_message = "La subred debe usar Private Google Access."
  }
}

run "presupuesto_sin_conexion_en_el_laboratorio" {
  command = plan

  variables {
    connect_budget_to_cost_guard = false
  }

  assert {
    condition     = length(google_billing_budget.sandbox["analitica"].all_updates_rule) == 0
    error_message = "Sin la conexión, el presupuesto no debe apuntar al tema de cost-guard."
  }
}

run "presupuesto_en_la_moneda_de_la_cuenta" {
  command = plan

  variables {
    budget_currency      = "MXN"
    budget_exchange_rate = 18.5
  }

  assert {
    condition     = google_billing_budget.sandbox["analitica"].amount[0].specified_amount[0].currency_code == "MXN"
    error_message = "El presupuesto debe ir en la moneda de la cuenta de facturación."
  }
}
