# Instancia de Vertex AI Workbench para un sandbox.
#
#   - Sin IP pública: el tráfico sale por Cloud NAT y la API por PSC.
#   - Discos con CMEK.
#   - Apagado automático por inactividad (por defecto 60 min).
#   - Arranque seguro (Secure Boot, vTPM e integridad) y sin reenvío de IP.
#
# El módulo no crea la cuenta de servicio ni la llave: las recibe, para que
# la fábrica de sandboxes controle los permisos.

locals {
  instance_name = "aisbx-${var.team}-${var.name}"
}

resource "google_workbench_instance" "this" {
  project  = var.project_id
  name     = local.instance_name
  location = var.zone

  instance_owners = var.instance_owners
  labels          = var.labels

  # El proxy de Workbench se usa con IAP; no hay acceso directo desde Internet.
  disable_proxy_access = false

  gce_setup {
    machine_type      = var.machine_type
    disable_public_ip = true

    enable_ip_forwarding = false

    dynamic "accelerator_configs" {
      for_each = var.accelerator == null ? [] : [var.accelerator]
      content {
        type       = accelerator_configs.value.type
        core_count = accelerator_configs.value.count
      }
    }

    vm_image {
      project = "cloud-notebooks-managed"
      family  = "workbench-instances"
    }

    boot_disk {
      disk_size_gb    = var.boot_disk_gb
      disk_type       = "PD_BALANCED"
      disk_encryption = "CMEK"
      kms_key         = var.kms_key_name
    }

    data_disks {
      disk_size_gb    = var.data_disk_gb
      disk_type       = "PD_BALANCED"
      disk_encryption = "CMEK"
      kms_key         = var.kms_key_name
    }

    network_interfaces {
      network = var.network
      subnet  = var.subnet
    }

    service_accounts {
      email = var.service_account_email
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_vtpm                 = true
      enable_integrity_monitoring = true
    }

    metadata = {
      # Apagado por inactividad, en segundos.
      idle-timeout-seconds = tostring(var.idle_minutes * 60)
      # Bloquea la descarga de archivos desde la interfaz de JupyterLab.
      notebook-disable-downloads = "true"
      # Sin sudo dentro de la instancia: nadie cambia la imagen ni sus controles.
      notebook-disable-root = "true"
      # Actualizaciones automáticas de la imagen, sábados a las 19:00 UTC.
      notebook-upgrade-schedule = "00 19 * * SAT"
    }
  }
}
