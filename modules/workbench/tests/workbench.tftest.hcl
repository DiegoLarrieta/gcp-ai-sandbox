# Pruebas del módulo workbench con mock_provider (ADR-0005).

mock_provider "google" {}

variables {
  project_id            = "acme-aisbx-analitica"
  team                  = "analitica"
  network               = "projects/acme-net-hub/global/networks/vpc-hub"
  subnet                = "projects/acme-net-hub/regions/us-central1/subnetworks/aisbx-analitica"
  kms_key_name          = "projects/acme-security/locations/us-central1/keyRings/ai-sandbox-us-central1/cryptoKeys/compute"
  service_account_email = "sa-workbench@acme-aisbx-analitica.iam.gserviceaccount.com"
  labels = {
    team        = "analitica"
    owner       = "gcp-ai-analitica-empresa-com"
    cost_center = "cc-1042"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "sin_ip_publica" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].disable_public_ip == true
    error_message = "La instancia no puede tener IP pública."
  }

  assert {
    condition     = length(google_workbench_instance.this.gce_setup[0].network_interfaces[0].access_configs) == 0
    error_message = "No se deben pedir access_configs (IP externa)."
  }
}

run "discos_con_cmek" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].boot_disk[0].disk_encryption == "CMEK" && google_workbench_instance.this.gce_setup[0].boot_disk[0].kms_key == var.kms_key_name
    error_message = "El disco de arranque debe usar la llave del cliente."
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].data_disks[0].disk_encryption == "CMEK" && google_workbench_instance.this.gce_setup[0].data_disks[0].kms_key == var.kms_key_name
    error_message = "El disco de datos debe usar la llave del cliente."
  }
}

run "apagado_a_los_60_minutos_por_defecto" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].metadata["idle-timeout-seconds"] == "3600"
    error_message = "Por defecto la instancia se apaga tras 60 minutos de inactividad."
  }
}

run "apagado_configurable_hasta_60_minutos" {
  command = plan

  variables {
    idle_minutes = 30
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].metadata["idle-timeout-seconds"] == "1800"
    error_message = "idle_minutes debe convertirse a segundos."
  }
}

run "nombre_y_etiquetas" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.name == "aisbx-analitica-workbench"
    error_message = "El nombre debe ser aisbx-<equipo>-<recurso>."
  }

  assert {
    condition     = google_workbench_instance.this.labels["managed_by"] == "terraform"
    error_message = "La instancia debe llevar las etiquetas obligatorias."
  }
}

run "arranque_seguro_y_cuenta_propia" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].shielded_instance_config[0].enable_secure_boot && google_workbench_instance.this.gce_setup[0].shielded_instance_config[0].enable_vtpm && google_workbench_instance.this.gce_setup[0].shielded_instance_config[0].enable_integrity_monitoring
    error_message = "Debe usar Secure Boot, vTPM y monitoreo de integridad."
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].service_accounts[0].email == var.service_account_email
    error_message = "La instancia debe usar la cuenta de servicio indicada, no la default de Compute."
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].enable_ip_forwarding == false
    error_message = "No se permite el reenvío de IP."
  }
}

run "gpu_opcional" {
  command = plan

  variables {
    accelerator = {
      type  = "NVIDIA_TESLA_T4"
      count = 1
    }
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].accelerator_configs[0].type == "NVIDIA_TESLA_T4"
    error_message = "Con accelerator debe configurarse la GPU."
  }
}

# Casos que deben fallar ---------------------------------------------------

run "rechaza_inactividad_mayor_a_60" {
  command = plan

  variables {
    idle_minutes = 120
  }

  expect_failures = [var.idle_minutes]
}

run "rechaza_llave_con_formato_invalido" {
  command = plan

  variables {
    kms_key_name = "mi-llave"
  }

  expect_failures = [var.kms_key_name]
}

run "rechaza_etiquetas_incompletas" {
  command = plan

  variables {
    labels = { team = "analitica" }
  }

  expect_failures = [var.labels]
}

run "rechaza_gpu_con_cantidad_cero" {
  command = plan

  variables {
    accelerator = {
      type  = "NVIDIA_TESLA_T4"
      count = 0
    }
  }

  expect_failures = [var.accelerator]
}

run "sin_root_y_con_actualizaciones" {
  command = plan

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].metadata["notebook-disable-root"] == "true" && google_workbench_instance.this.gce_setup[0].metadata["notebook-disable-downloads"] == "true"
    error_message = "La instancia no debe dar root ni permitir descargas."
  }

  assert {
    condition     = google_workbench_instance.this.gce_setup[0].metadata["notebook-upgrade-schedule"] != ""
    error_message = "La instancia debe actualizarse sola."
  }
}
