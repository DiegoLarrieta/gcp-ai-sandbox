# Fábrica de sandboxes: un proyecto por cada archivo teams/<equipo>.yaml.
# Las reglas de negocio (cuotas máximas, modelos, zona raw) las valida
# Conftest en el PR; aquí solo se protege lo que rompería el despliegue.
# El apagado automático por presupuesto vive en modules/cost-guard. Cada
# sandbox recibe su propia VPC privada con los rangos de docs/plan-ip.md.

locals {
  teams = {
    for f in fileset(var.teams_dir, "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(file("${var.teams_dir}/${f}"))
  }

  service_apis = {
    workbench        = ["notebooks.googleapis.com", "aiplatform.googleapis.com"]
    vertex-training  = ["aiplatform.googleapis.com", "artifactregistry.googleapis.com"]
    vertex-endpoints = ["aiplatform.googleapis.com"]
    vector-search    = ["aiplatform.googleapis.com"]
    gke-gpu          = ["container.googleapis.com"]
    bigquery         = ["bigquery.googleapis.com"]
    agents           = ["aiplatform.googleapis.com", "run.googleapis.com"]
  }

  base_apis = [
    "compute.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "serviceusage.googleapis.com",
    # cost-guard: presupuesto -> Pub/Sub -> función que apaga el cómputo
    "pubsub.googleapis.com",
    "cloudfunctions.googleapis.com",
    "run.googleapis.com",
    "cloudbuild.googleapis.com",
    "eventarc.googleapis.com",
    "artifactregistry.googleapis.com",
    "storage.googleapis.com",
  ]

  team_apis = {
    for pair in flatten([
      for team, cfg in local.teams : [
        for api in distinct(concat(
          local.base_apis,
          flatten([for s in try(cfg.allowed_services, []) : lookup(local.service_apis, s, [])])
        )) : { team = team, api = api }
      ]
    ]) : "${pair.team}/${pair.api}" => pair
  }

  # yamldecode convierte una fecha sin comillas en timestamp
  # (2027-03-31T00:00:00Z); nos quedamos solo con AAAA-MM-DD.
  expires = {
    for team, cfg in local.teams :
    team => try(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}", tostring(cfg.expires)), null)
  }

  labels = {
    for team, cfg in local.teams : team => {
      team        = team
      owner       = replace(replace(lower(cfg.owner_group), "@", "-"), ".", "-")
      cost_center = lower(cfg.cost_center)
      expires     = coalesce(local.expires[team], "missing")
      managed_by  = "terraform"
    }
  }

  network_indexes = [for cfg in local.teams : try(cfg.network_index, -1)]

  networks = {
    for team, cfg in local.teams : team => {
      subnet   = cidrsubnet("10.10.0.0/16", 6, cfg.network_index)
      pods     = cidrsubnet("100.80.0.0/12", 6, cfg.network_index)
      services = cidrsubnet("100.96.0.0/16", 8, cfg.network_index)
    } if try(cfg.network_index >= 0 && cfg.network_index <= 63, false)
  }
}

resource "google_project" "sandbox" {
  # checkov:skip=CKV2_GCP_5:La auditoría de Data Access se configura una vez a nivel organización en la etapa 1-org y la heredan todos los sandboxes.
  for_each = local.teams

  name       = "aisbx-${each.key}"
  project_id = "${var.prefix}-aisbx-${each.key}"
  # Con la etapa 1 el sandbox cuelga de la carpeta ai-sandbox; en el
  # laboratorio sin carpetas (ADR-0009), directo de la organización.
  folder_id           = var.folder_id == null ? null : trimprefix(var.folder_id, "folders/")
  org_id              = var.folder_id == null ? var.org_id : null
  billing_account     = var.billing_account
  auto_create_network = false
  deletion_policy     = "DELETE"

  labels = local.labels[each.key]

  lifecycle {
    precondition {
      condition     = (var.folder_id == null) != (var.org_id == null)
      error_message = "Indica folder_id o org_id, solo uno de los dos."
    }
    precondition {
      condition     = each.key == each.value.team
      error_message = "El nombre del archivo debe coincidir con el campo team."
    }
    precondition {
      condition     = local.expires[each.key] != null
      error_message = "Cada sandbox necesita expires con formato AAAA-MM-DD."
    }
    precondition {
      condition     = try(each.value.monthly_budget_usd > 0, false)
      error_message = "Cada sandbox necesita monthly_budget_usd mayor a cero."
    }
    precondition {
      condition     = contains(keys(local.networks), each.key)
      error_message = "network_index debe ser un entero entre 0 y 63."
    }
    precondition {
      condition     = length(distinct(local.network_indexes)) == length(local.network_indexes)
      error_message = "network_index está repetido entre sandboxes."
    }
  }
}

resource "google_project_service" "sandbox" {
  for_each = local.team_apis

  project            = google_project.sandbox[each.value.team].project_id
  service            = each.value.api
  disable_on_destroy = false
}

# Red privada del sandbox -----------------------------------------------------
# Sin IP públicas ni salida a Internet: las APIs de Google se alcanzan con
# Private Google Access. Los rangos salen de network_index (docs/plan-ip.md).

resource "google_compute_network" "sandbox" {
  for_each = local.networks

  project                 = google_project.sandbox[each.key].project_id
  name                    = "vpc-${each.key}"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.sandbox]
}

# Nada entra al sandbox desde fuera de su VPC. Es lo que Google aplica por
# defecto, escrito explícito para que quede revisado y auditado.
resource "google_compute_firewall" "deny_ingress" {
  for_each = local.networks

  project   = google_project.sandbox[each.key].project_id
  name      = "fw-${each.key}-deny-ingress"
  network   = google_compute_network.sandbox[each.key].id
  direction = "INGRESS"
  priority  = 65534

  deny {
    protocol = "all"
  }
  source_ranges = ["0.0.0.0/0"]

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_subnetwork" "sandbox" {
  # checkov:skip=CKV_GCP_26:Los flow logs se activan en la red compartida de la etapa 3; el sandbox no tiene salida a Internet.
  for_each = local.networks

  project                  = google_project.sandbox[each.key].project_id
  name                     = "snet-${each.key}"
  region                   = var.region
  network                  = google_compute_network.sandbox[each.key].id
  ip_cidr_range            = each.value.subnet
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = each.value.pods
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = each.value.services
  }
}

resource "google_billing_budget" "sandbox" {
  provider = google.billing
  for_each = local.teams

  billing_account = var.billing_account
  display_name    = "aisbx-${each.key}"

  budget_filter {
    projects = ["projects/${google_project.sandbox[each.key].number}"]
  }

  amount {
    specified_amount {
      # El YAML pide el tope en USD; si la cuenta factura en otra moneda se
      # convierte con budget_exchange_rate.
      currency_code = var.budget_currency
      units         = tostring(ceil(each.value.monthly_budget_usd * var.budget_exchange_rate))
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 0.8, 1.0]
    content {
      threshold_percent = threshold_rules.value
    }
  }

  # Cada notificación llega al cost-guard del sandbox, que apaga GPU,
  # Workbench y endpoints cuando el gasto alcanza el 100 %.
  # Sin la conexión (laboratorio con dominio restringido, ADR-0009) el
  # presupuesto avisa por correo a los administradores de facturación y el
  # aviso al cost-guard se publica a mano en la prueba 5.
  dynamic "all_updates_rule" {
    for_each = var.connect_budget_to_cost_guard ? [1] : []
    content {
      pubsub_topic = module.cost_guard[each.key].topic_id
    }
  }
}

module "cost_guard" {
  source   = "../../modules/cost-guard"
  for_each = local.teams

  project_id   = google_project.sandbox[each.key].project_id
  team         = each.key
  region       = var.region
  labels       = local.labels[each.key]
  kms_key_name = var.kms_key_storage

  depends_on = [google_project_service.sandbox]
}
