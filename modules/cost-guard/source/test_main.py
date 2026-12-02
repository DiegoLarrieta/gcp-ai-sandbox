"""Pruebas de la lógica de apagado con una sesión HTTP falsa.

    python3 -m unittest modules/cost-guard/source/test_main.py
"""

import sys
import types
import unittest
from unittest import mock

# Las librerías de Google solo existen en Cloud Run; aquí se sustituyen.
ff = types.ModuleType("functions_framework")
ff.cloud_event = lambda f: f
sys.modules.setdefault("functions_framework", ff)
for nombre in ("google", "google.auth", "google.auth.transport", "google.auth.transport.requests"):
    sys.modules.setdefault(nombre, types.ModuleType(nombre))
sys.modules["google.auth"].default = lambda **_: (None, None)
sys.modules["google.auth.transport.requests"].AuthorizedSession = object

import main  # noqa: E402


class Respuesta:
    def __init__(self, datos, status_code=200):
        self._datos = datos
        self.status_code = status_code

    def raise_for_status(self):
        pass

    def json(self):
        return self._datos


class SesionFalsa:
    def __init__(self, gets):
        self.gets = gets
        self.posts = []

    def get(self, url, timeout=None):
        for sufijo, datos in self.gets.items():
            if url.endswith(sufijo):
                if isinstance(datos, int):
                    return Respuesta({}, status_code=datos)
                return Respuesta(datos)
        raise AssertionError(f"GET inesperado: {url}")

    def post(self, url, json=None, timeout=None):
        self.posts.append((url, json))
        return Respuesta({})


def sesion_con_recursos():
    return SesionFalsa(
        {
            "/locations/-/instances": {
                "instances": [
                    {"name": "projects/p/locations/z/instances/nb1", "state": "ACTIVE"},
                    {"name": "projects/p/locations/z/instances/nb2", "state": "STOPPED"},
                ]
            },
            "/locations/us-central1/endpoints": {
                "endpoints": [
                    {
                        "name": "projects/p/locations/us-central1/endpoints/e1",
                        "deployedModels": [{"id": "m1"}, {"id": "m2"}],
                    }
                ]
            },
            "/locations/-/clusters": {
                "clusters": [
                    {
                        "name": "c1",
                        "location": "us-central1",
                        "nodePools": [
                            {"name": "cpu", "config": {}},
                            {
                                "name": "gpu-l4",
                                "config": {"accelerators": [{"acceleratorType": "nvidia-l4"}]},
                                "autoscaling": {"enabled": True},
                            },
                        ],
                    }
                ]
            },
        }
    )


class PruebasApagado(unittest.TestCase):
    def test_debe_apagar_solo_al_llegar_al_umbral(self):
        self.assertFalse(main.debe_apagar({"costAmount": 2999, "budgetAmount": 3000}, 1.0))
        self.assertTrue(main.debe_apagar({"costAmount": 3000, "budgetAmount": 3000}, 1.0))
        self.assertTrue(main.debe_apagar({"costAmount": 3100, "budgetAmount": 3000}, 1.0))
        self.assertTrue(main.debe_apagar({"costAmount": 2400, "budgetAmount": 3000}, 0.8))

    def test_presupuesto_cero_o_ausente_no_apaga(self):
        self.assertFalse(main.debe_apagar({"costAmount": 10}, 1.0))
        self.assertFalse(main.debe_apagar({"costAmount": 10, "budgetAmount": 0}, 1.0))

    def test_con_80_por_ciento_no_hace_nada(self):
        sesion = sesion_con_recursos()
        out = main.ejecutar({"costAmount": 2400, "budgetAmount": 3000}, "p", "us-central1", 1.0, sesion)
        self.assertIsNone(out)
        self.assertEqual(sesion.posts, [])

    def test_al_100_apaga_workbench_endpoints_y_gpu(self):
        sesion = sesion_con_recursos()
        out = main.ejecutar({"costAmount": 3000, "budgetAmount": 3000}, "p", "us-central1", 1.0, sesion)
        urls = [u for u, _ in sesion.posts]

        # Solo la instancia encendida se detiene.
        self.assertEqual(out["workbench"], ["projects/p/locations/z/instances/nb1"])
        self.assertTrue(any(u.endswith("instances/nb1:stop") for u in urls))
        self.assertFalse(any("nb2" in u for u in urls))

        # Se quitan todos los modelos del endpoint.
        self.assertEqual(len(out["endpoints"]), 2)
        self.assertIn(("https://us-central1-aiplatform.googleapis.com/v1/projects/p/locations/us-central1/endpoints/e1:undeployModel", {"deployedModelId": "m1"}), sesion.posts)

        # Solo el pool con GPU: primero sin autoscaler, luego a cero nodos.
        self.assertEqual(out["gpu"], ["c1/gpu-l4"])
        self.assertTrue(any(u.endswith("nodePools/gpu-l4:setAutoscaling") for u in urls))
        self.assertIn(("https://container.googleapis.com/v1/projects/p/locations/us-central1/clusters/c1/nodePools/gpu-l4:setSize", {"nodeCount": 0}), sesion.posts)
        self.assertFalse(any("nodePools/cpu" in u for u in urls))

    def test_api_deshabilitada_no_es_error(self):
        sesion = SesionFalsa(
            {
                "/locations/-/instances": 403,
                "/locations/us-central1/endpoints": 403,
                "/locations/-/clusters": 404,
            }
        )
        out = main.ejecutar({"costAmount": 3000, "budgetAmount": 3000}, "p", "us-central1", 1.0, sesion)
        self.assertEqual(out, {"workbench": [], "endpoints": [], "gpu": []})
        self.assertEqual(sesion.posts, [])

    def test_un_fallo_no_impide_apagar_lo_demas(self):
        sesion = sesion_con_recursos()
        with mock.patch.object(main, "apagar_workbench", side_effect=RuntimeError("boom")):
            with self.assertRaises(RuntimeError) as ctx:
                main.ejecutar({"costAmount": 3000, "budgetAmount": 3000}, "p", "us-central1", 1.0, sesion)
        self.assertIn("workbench", str(ctx.exception))
        urls = [u for u, _ in sesion.posts]
        self.assertTrue(any("undeployModel" in u for u in urls))
        self.assertTrue(any("setSize" in u for u in urls))


if __name__ == "__main__":
    unittest.main()
