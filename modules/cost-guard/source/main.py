"""Apaga el cómputo de IA de un sandbox cuando se agota su presupuesto.

Lo invoca Pub/Sub con las notificaciones de Cloud Billing Budgets. Cada mensaje
trae costAmount y budgetAmount; solo se actúa cuando el gasto alcanza
STOP_THRESHOLD del presupuesto. Apagar es idempotente: repetir el mensaje no
rompe nada. No se borra ningún dato ni modelo.
"""

import base64
import json
import logging
import os

import functions_framework
import google.auth
from google.auth.transport.requests import AuthorizedSession

log = logging.getLogger("cost-guard")
logging.basicConfig(level=logging.INFO)

NOTEBOOKS = "https://notebooks.googleapis.com/v2"
CONTAINER = "https://container.googleapis.com/v1"
AIPLATFORM = "https://{region}-aiplatform.googleapis.com/v1"


def debe_apagar(notificacion, umbral):
    """True si el gasto ya alcanzó el umbral del presupuesto."""
    presupuesto = float(notificacion.get("budgetAmount", 0))
    gasto = float(notificacion.get("costAmount", 0))
    return presupuesto > 0 and gasto >= presupuesto * umbral


def _get(sesion, url, clave):
    resp = sesion.get(url, timeout=30)
    # 403/404: la API no está habilitada en el sandbox, así que no hay nada que apagar.
    if resp.status_code in (403, 404):
        log.info("Sin acceso o API deshabilitada (%s): %s", resp.status_code, url)
        return []
    resp.raise_for_status()
    return resp.json().get(clave, [])


def _post(sesion, url, cuerpo=None):
    resp = sesion.post(url, json=cuerpo or {}, timeout=60)
    resp.raise_for_status()
    return resp.json()


def apagar_workbench(sesion, proyecto):
    """Detiene las instancias de Workbench que estén encendidas."""
    detenidas = []
    for inst in _get(sesion, f"{NOTEBOOKS}/projects/{proyecto}/locations/-/instances", "instances"):
        if inst.get("state") in ("ACTIVE", "STARTING", "PROVISIONING"):
            _post(sesion, f"{NOTEBOOKS}/{inst['name']}:stop")
            detenidas.append(inst["name"])
    return detenidas


def apagar_endpoints(sesion, proyecto, region):
    """Quita los modelos desplegados de cada endpoint (deja de cobrar el nodo)."""
    base = AIPLATFORM.format(region=region)
    quitados = []
    for ep in _get(sesion, f"{base}/projects/{proyecto}/locations/{region}/endpoints", "endpoints"):
        for modelo in ep.get("deployedModels", []):
            _post(
                sesion,
                f"{base}/{ep['name']}:undeployModel",
                {"deployedModelId": modelo["id"]},
            )
            quitados.append(f"{ep['name']}/{modelo['id']}")
    return quitados


def _tiene_gpu(pool):
    return bool(pool.get("config", {}).get("accelerators"))


def apagar_gpu(sesion, proyecto):
    """Escala a cero los node pools con GPU, desactivando antes el autoscaler."""
    escalados = []
    for cluster in _get(sesion, f"{CONTAINER}/projects/{proyecto}/locations/-/clusters", "clusters"):
        base = (
            f"{CONTAINER}/projects/{proyecto}/locations/{cluster['location']}"
            f"/clusters/{cluster['name']}/nodePools"
        )
        for pool in cluster.get("nodePools", []):
            if not _tiene_gpu(pool):
                continue
            if pool.get("autoscaling", {}).get("enabled"):
                _post(sesion, f"{base}/{pool['name']}:setAutoscaling", {"autoscaling": {"enabled": False}})
            _post(sesion, f"{base}/{pool['name']}:setSize", {"nodeCount": 0})
            escalados.append(f"{cluster['name']}/{pool['name']}")
    return escalados


def ejecutar(notificacion, proyecto, region, umbral, sesion):
    """Lógica principal; separada del trigger para poder probarla."""
    if not debe_apagar(notificacion, umbral):
        log.info(
            "Gasto %s de %s: sin acción.",
            notificacion.get("costAmount"),
            notificacion.get("budgetAmount"),
        )
        return None

    log.warning("Presupuesto agotado en %s: apagando GPU, Workbench y endpoints.", proyecto)
    resultado = {}
    # Cada paso se intenta aunque otro falle; el error se reporta al final
    # para que Pub/Sub reintente lo que haya quedado pendiente.
    errores = []
    for nombre, paso in (
        ("workbench", lambda: apagar_workbench(sesion, proyecto)),
        ("endpoints", lambda: apagar_endpoints(sesion, proyecto, region)),
        ("gpu", lambda: apagar_gpu(sesion, proyecto)),
    ):
        try:
            resultado[nombre] = paso()
        except Exception as exc:  # noqa: BLE001
            log.exception("Falló el apagado de %s", nombre)
            errores.append(f"{nombre}: {exc}")
    if errores:
        raise RuntimeError("Apagado incompleto: " + "; ".join(errores))
    log.warning("Apagado completo: %s", json.dumps(resultado))
    return resultado


@functions_framework.cloud_event
def apagar(evento):
    notificacion = json.loads(base64.b64decode(evento.data["message"]["data"]))
    credenciales, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
    ejecutar(
        notificacion,
        proyecto=os.environ["PROJECT_ID"],
        region=os.environ.get("REGION", "us-central1"),
        umbral=float(os.environ.get("STOP_THRESHOLD", "1.0")),
        sesion=AuthorizedSession(credenciales),
    )
