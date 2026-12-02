# Pruebas del módulo dlp-pipeline con mock_provider (ADR-0005).

mock_provider "google" {}

variables {
  project_id     = "acme-ai-data-abcd"
  raw_bucket     = "acme-ai-data-raw"
  curated_bucket = "acme-ai-data-curated"
}

run "lee_de_raw_y_escribe_en_curated" {
  command = plan

  assert {
    condition     = google_data_loss_prevention_job_trigger.raw_to_curated.inspect_job[0].storage_config[0].cloud_storage_options[0].file_set[0].url == "gs://acme-ai-data-raw/**"
    error_message = "El trabajo debe leer la zona raw."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.raw_to_curated.inspect_job[0].actions[0].deidentify[0].cloud_storage_output == "gs://acme-ai-data-curated/"
    error_message = "El resultado anonimizado debe escribirse solo en curated."
  }
}

run "detecta_los_datos_personales_principales" {
  command = plan

  assert {
    condition = alltrue([
      for t in ["PERSON_NAME", "EMAIL_ADDRESS", "PHONE_NUMBER", "CREDIT_CARD_NUMBER"] :
      contains([for i in google_data_loss_prevention_inspect_template.pii.inspect_config[0].info_types : i.name], t)
    ])
    error_message = "La plantilla debe detectar nombre, correo, teléfono y tarjeta."
  }

  assert {
    condition     = google_data_loss_prevention_inspect_template.pii.inspect_config[0].min_likelihood == "POSSIBLE"
    error_message = "Por defecto se anonimiza desde POSSIBLE, para no dejar pasar casos dudosos."
  }
}

run "enmascara_con_el_nombre_del_tipo" {
  command = plan

  assert {
    condition     = google_data_loss_prevention_deidentify_template.mask.deidentify_config[0].info_type_transformations[0].transformations[0].primitive_transformation[0].replace_with_info_type_config == true
    error_message = "Cada dato personal debe reemplazarse por el nombre de su tipo."
  }
}

run "corre_cada_24_horas_por_defecto" {
  command = plan

  assert {
    condition     = google_data_loss_prevention_job_trigger.raw_to_curated.triggers[0].schedule[0].recurrence_period_duration == "86400s"
    error_message = "El trabajo debe correr cada 24 horas por defecto."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.raw_to_curated.status == "HEALTHY"
    error_message = "El trabajo debe estar activo."
  }
}

run "frecuencia_configurable" {
  command = plan

  variables {
    schedule_hours = 6
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.raw_to_curated.triggers[0].schedule[0].recurrence_period_duration == "21600s"
    error_message = "schedule_hours debe convertirse a segundos."
  }
}

# Casos que deben fallar ---------------------------------------------------

run "rechaza_lista_vacia_de_tipos" {
  command = plan

  variables {
    info_types = []
  }

  expect_failures = [var.info_types]
}

run "rechaza_probabilidad_invalida" {
  command = plan

  variables {
    min_likelihood = "MAYBE"
  }

  expect_failures = [var.min_likelihood]
}
