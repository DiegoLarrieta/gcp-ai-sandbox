# Módulos

Módulos reutilizables que consumen las etapas. Se agregan a partir del Sprint 2, cada uno con su carpeta `tests/` y pruebas con `mock_provider`.

| Módulo | Sprint | Qué hace |
|---|---|---|
| `project-factory` | 2 | Proyecto con APIs, etiquetas y facturación |
| `network-hub`, `network-spoke` | 2 | Shared VPC, subredes, NAT, DNS |
| `firewall`, `kms`, `vpc-sc` | 2 | Firewall jerárquico, CMEK, perímetro |
| `hybrid-connectivity` | 2 | HA VPN con BGP |
| `observability` | 2 | Sinks de logs y tableros |
| `data-lake` | 3 | Zonas raw (cerrada) y curated con CMEK y acceso por prefijo (implementado) |
| `dlp-pipeline` | 3 | Anonimización raw -> curated con Sensitive Data Protection (implementado) |
| `gke-gpu`, `tpu` | 3 | Cómputo acelerado |
| `workbench` | 3 | Instancia sin IP pública, discos con CMEK y apagado a los 60 min (implementado) |
| `vertex-models` | 4 | Lista de modelos permitidos de Model Garden con org policy (implementado) |
| `vertex-training`, `vertex-endpoints` | 4 | Entrenamiento y servicio |
| `vector-search`, `agents`, `mlops` | 4 | RAG, agentes, pipelines y registro |
| `ai-guardrails` | 4 | Model Armor y registro de peticiones |
| `cost-guard` | 5 | Presupuesto -> Pub/Sub -> función que apaga GPU, Workbench y endpoints al 100 % (implementado) |

Convención: versionado semántico con tags `modules/<nombre>/vX.Y.Z`.
