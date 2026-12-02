# gcp-ai-sandbox

Un **sandbox de IA en Google Cloud, desplegado solo con Terraform**: un entorno aislado donde un equipo experimenta con IA (entrenar modelos, usar modelos generativos administrados y abiertos, prototipar) **sin tocar producción, sin ver datos personales y sin pasarse de su presupuesto**.

Un equipo pide su sandbox con un archivo YAML y un pull request. Las reglas revisan la solicitud antes de desplegar nada y, al hacer merge, el pipeline le crea un proyecto propio con presupuesto, red privada, lista de modelos permitidos y acceso solo a datos anonimizados.

## Qué resuelve

Experimentar con IA en una empresa tiene tres riesgos, y cada uno tiene un control en este repo:

| Riesgo | Qué puede pasar | Control |
|---|---|---|
| **Datos** | Un prototipo usa datos personales reales | Lago con zona **raw** cerrada y zona **curated** anonimizada por Sensitive Data Protection; los equipos solo leen curated |
| **Gasto** | Una GPU o un notebook olvidado sigue cobrando | Presupuesto por sandbox con avisos al 50, 80 y 100 %; al 100 % `cost-guard` apaga notebooks, GPU y endpoints |
| **Gobierno** | Cada equipo pide lo que quiere y usa cualquier modelo | Reglas como código (Conftest) sobre cada solicitud y una lista de modelos permitidos |

### Objetivos del reto

| # | Objetivo | Cómo se mide |
|---|---|---|
| 1 | Sandbox nuevo en menos de 30 minutos | Desde un PR con un YAML hasta el proyecto creado |
| 2 | Plataforma completa desde cero con un pipeline | Etapas 0 a 5 sin pasos manuales fuera del bootstrap |
| 3 | Ningún sandbox supera su presupuesto | Avisos al 50, 80 y 100 %; apagado automático al 100 % |
| 4 | Cero datos personales sin anonimizar | Los equipos solo leen la zona curated |

## Las pruebas

Cada control se demuestra **en pareja: el caso permitido funciona y el prohibido se rechaza**. Cada prueba es un script en [`scripts/pruebas/`](scripts/pruebas/) que imprime `OK` o `FALLA` por paso y termina con un resumen.

| # | Prueba | ✅ Funciona | ❌ Se rechaza | Dónde corre | Resultado |
|---|---|---|---|---|---|
| 1 | [Solicitud mal hecha](#prueba-1-solicitud-mal-hecha) | `analitica.yaml` se aprueba | Una solicitud con 8,000 USD, H100, zona raw y Mistral | Local / CI | 6/6 OK |
| 2 | [Sandbox nuevo](#prueba-2-sandbox-nuevo) | El YAML aprobado crea el proyecto con red, presupuesto y cost-guard | — | Google Cloud | 6/6 OK |
| 3 | [Datos anonimizados](#prueba-3-datos-anonimizados) | El equipo lee curated, ya sin datos personales | El equipo lee raw: HTTP 403, queda en auditoría | Google Cloud | 6/6 OK |
| 4 | [Entrenar e inferencia](#prueba-4-entrenar-e-inferencia) | BigQuery ML entrena y predice; Gemini, DeepSeek y gpt-oss responden | Entrenar con raw: HTTP 403 | Google Cloud | 8/8 OK |
| 5 | [Presupuesto agotado](#prueba-5-presupuesto-agotado) | Con el 50 % el notebook sigue encendido | Al 100 % cost-guard lo apaga | Google Cloud | 6/6 OK |

### Antes de correrlas

```bash
# Herramientas: gcloud, terraform 1.11+, conftest, jq, python3
gcloud auth login
gcloud auth application-default login
gcloud config set project reto-terraform-4bee    # el proyecto del laboratorio
```

Las pruebas 3 y 4 necesitan el laboratorio desplegado ([cómo desplegarlo](#desplegar-el-laboratorio)). La prueba 1 no necesita Google Cloud.

### Prueba 1: solicitud mal hecha

**Qué demuestra:** las reglas revisan cada solicitud de sandbox **antes** de desplegar nada; nadie puede pedir de más.

```bash
bash scripts/pruebas/1-solicitud-mal-hecha.sh
```

- ✅ [`teams/analitica.yaml`](stages/5-sandboxes/teams/analitica.yaml) pasa las 14 reglas.
- ❌ [`marketing.yaml`](stages/5-sandboxes/tests/fixtures/mal-hecha/marketing.yaml) se rechaza con un motivo por cada falla:

```
FAIL - Falta el campo obligatorio 'expires'.
FAIL - La familia de modelos 'mistral' no está en la lista permitida.
FAIL - Solo se puede leer la zona curated; 'raw/clientes' no está permitido.
FAIL - Un presupuesto mayor a 5000 USD requiere approved_by.
FAIL - nvidia-h100 solo se asigna con solicitud aprobada (approved_by).
```

Las reglas están en [`policies/sandbox/sandbox.rego`](policies/sandbox/sandbox.rego) y el CI las corre en cada PR.

### Prueba 2: sandbox nuevo

**Qué demuestra:** una solicitud aprobada crea un proyecto propio para el equipo en menos de 30 minutos (objetivo 1), sin pasos manuales.

```bash
bash scripts/pruebas/2-sandbox-nuevo.sh
```

1. `teams/analitica.yaml` pasa las reglas.
2. Terraform ([`stages/5-sandboxes`](stages/5-sandboxes)) crea o actualiza el sandbox. Si ya existe, no cambia nada.
3. Verifica en Google Cloud lo que quedó:

| Recurso | Valor |
|---|---|
| Proyecto | `reto4bee-aisbx-analitica`, con las etiquetas `team`, `owner`, `cost_center`, `expires` y `managed_by` del YAML |
| Red | VPC `vpc-analitica` con subred `10.10.0.0/22`, sin IP públicas y con Private Google Access ([plan de IPs](docs/plan-ip.md)) |
| Presupuesto | `aisbx-analitica`: 3,000 USD del YAML, convertidos a la moneda de la cuenta (55,500 MXN), con avisos al 50, 80 y 100 % |
| cost-guard | Función `aisbx-analitica-costguard` con su propia cuenta de servicio de permisos mínimos |

**Tiempo:** la primera creación hizo proyecto, red y APIs en 5 minutos medidos; la función de cost-guard se compila unos minutos después. Muy por debajo de los 30 minutos del objetivo.

En el laboratorio la creación corre desde la terminal; en el diseño completo la lanza el workflow **Apply** al hacer merge del PR.

### Prueba 3: datos anonimizados

**Qué demuestra:** los equipos nunca ven un dato personal. Los datos originales quedan en raw; Sensitive Data Protection escribe en curated una copia con cada dato personal reemplazado por su tipo.

```bash
bash scripts/pruebas/3-datos-anonimizados.sh
```

1. Sube a raw un CSV con 400 clientes **ficticios** (nombre, correo, teléfono, CURP, dirección y datos de compra), generado por [`datos/generar_clientes.py`](scripts/pruebas/datos/generar_clientes.py).
2. Lanza la anonimización y espera a que termine.
3. Comprueba que curated no tiene correos y sí los marcadores de cada tipo:

```
raw:      Ana Pérez Rivera,ana.perez70@gmail.com,+52 81 2424 7912,PERA900101HNLHQT08,...,36,7,1120.97,47,14,1
curated:  [PERSON_NAME],[PERSON_NAME][EMAIL_ADDRESS],[PHONE_NUMBER],[MEXICO_CURP_NUMBER],...,36,7,1120.97,47,14,1
```

4. ✅ Como `sa-analitica` (el científico de datos del equipo), lee curated: **HTTP 200**.
5. ❌ Como `sa-analitica`, intenta leer raw: **HTTP 403**.
6. El intento rechazado aparece en los audit logs (`storage.objects.get`, código 7).

### Prueba 4: entrenar e inferencia

**Qué demuestra:** el equipo hace IA de verdad con los datos anonimizados, sin GPU propia y sin ver un dato personal.

```bash
bash scripts/pruebas/4-entrenar-e-inferencia.sh
```

| Paso | Qué hace | Resultado obtenido |
|---|---|---|
| Entrenar | BigQuery ML entrena una regresión logística que predice si un cliente vuelve a comprar, sobre `curated.clientes` | Modelo `sbx_analitica.modelo_recompra` |
| Evaluar | `ML.EVALUATE` sobre el 20 % reservado | Exactitud 0.77, ROC AUC 0.78 |
| Predecir | `ML.PREDICT` para tres perfiles nuevos | Frecuente 0.88, ocasional 0.30, nuevo 0.19 |
| Gemini 3 Flash | Modelo administrado de Google: patrones en los datos | Responde |
| DeepSeek V4.1 Flash | Modelo **abierto** (MIT), servido por Vertex AI | Responde |
| gpt-oss-120b | Modelo **abierto** de OpenAI (Apache 2.0), servido por Vertex AI | Responde |
| ❌ Raw | Consultar la zona raw para entrenar | HTTP 403, acceso denegado |

Todo corre como `sa-analitica`. Los modelos abiertos se usan como servicio (Model-as-a-Service), así que no hace falta GPU propia; la prueba gratuita de Google Cloud no incluye GPU.

### Prueba 5: presupuesto agotado

**Qué demuestra:** al llegar al 100 % del presupuesto, `cost-guard` apaga el cómputo del sandbox (objetivo 3). Detiene, no borra: los discos y los datos se quedan.

```bash
bash scripts/pruebas/5-presupuesto-agotado.sh
```

1. Confirma que el sandbox tiene presupuesto con avisos al 50, 80 y 100 %.
2. Enciende un notebook de Workbench pequeño (e2-standard-2, sin GPU ni IP pública) en la subred del sandbox.
3. ✅ Publica un aviso con el gasto al **50 %**: cost-guard no hace nada y el notebook sigue encendido.
4. ❌ Publica un aviso con el gasto al **100 %**: cost-guard detiene el notebook. En la corrida real tardó **33 segundos**.
5. Muestra el registro de cost-guard y confirma que el notebook quedó en `STOPPED`, no borrado.
6. Al terminar borra el notebook para que no siga costando.

Los avisos se publican a mano en el tema de cost-guard, con el mismo formato que usa Cloud Billing, porque gastar de verdad el presupuesto no es práctico en una demo. En el laboratorio, además, la organización rubro.ai solo permite dar permisos a cuentas de su dominio (`iam.allowedPolicyMemberDomains`), y la cuenta de Google Billing que publica los avisos no lo es. Por eso el presupuesto avisa por correo y la conexión automática con cost-guard queda desactivada (`connect_budget_to_cost_guard = false`). Con la organización propia del diseño completo se activa sin cambiar código.

## Modelos permitidos

| Familia | Tipo | Ejemplo en uso |
|---|---|---|
| `gemini` | Administrado por Google | `gemini-3-flash-preview` |
| `gemma`, `llama` | Abiertos | — |
| `deepseek` | Abierto (MIT) | `deepseek-v4.1-flash-maas` |
| `gpt-oss` | Abierto (Apache 2.0) | `gpt-oss-120b-maas` |

Cualquier otro modelo (por ejemplo Mistral) se rechaza: en la solicitud lo frena la regla de Conftest, y con organización lo frena además la política `vertexai.allowedModels` ([`modules/vertex-models`](modules/vertex-models)). Agregar uno es un PR a esas dos listas.

## Arquitectura

Todo el reto cuelga de una carpeta `gcp-ai-sandbox` dentro de la organización, con tres carpetas ([ADR-0001](docs/adr/0001-jerarquia-de-recursos.md), [ADR-0006](docs/adr/0006-carpeta-raiz-aislada.md)):

| Carpeta | Proyectos | Para qué |
|---|---|---|
| `bootstrap` | `seed` | Estado de Terraform cifrado, cuentas del pipeline, identidad federada con GitHub (sin llaves) |
| `common` | `net-hub`, `logging`, `security` | Red compartida, NAT, DNS, HA VPN; auditoría central; llaves KMS y secretos |
| `ai-sandbox` | `ai-platform`, `ai-data`, `aisbx-<equipo>` | Vertex AI y Workbench; lago de datos; un proyecto por equipo. Dentro del perímetro de VPC Service Controls |

La red no tiene IP públicas: sale a Internet solo hacia dominios aprobados, llega a las APIs de Google por Private Service Connect y se conecta al on-premises por HA VPN con BGP ([ADR-0008](docs/adr/0008-salida-a-internet-y-vpn.md), [plan de IPs](docs/plan-ip.md)).

### Qué está desplegado

La cuenta disponible no tiene rol de Organization Admin, así que no se pueden crear carpetas, políticas de organización ni el perímetro VPC-SC. Por eso el despliegue real es un **laboratorio en un solo proyecto** ([`labs/proyecto`](labs/proyecto), [ADR-0009](docs/adr/0009-laboratorio-sin-organizacion.md)), y las etapas con organización se validan con `terraform test`.

| Pieza | En la nube (`reto-terraform-4bee`) | Validado con mocks |
|---|---|---|
| Red, NAT, firewall por dominio, PSC, DNS, HA VPN | ✅ | ✅ |
| Llaves CMEK (Storage, Compute, BigQuery) y Secret Manager | ✅ | ✅ |
| Lago raw/curated y anonimización | ✅ | ✅ |
| Científico de datos de prueba (`sa-analitica`) | ✅ | ✅ |
| Fábrica de sandboxes, presupuesto y `cost-guard` (`reto4bee-aisbx-analitica`) | ✅ | ✅ |
| Carpetas, políticas de organización, VPC-SC | Requiere organización | ✅ |

## Estructura

```
gcp-ai-sandbox/
├── stages/
│   ├── 0-bootstrap/     # Proyecto semilla, estado remoto, cuentas del pipeline, WIF
│   ├── 1-org/           # Carpetas, políticas de organización, modelos permitidos, auditoría
│   ├── 2-security/      # KMS, Secret Manager, VPC Service Controls
│   ├── 3-networks/      # Hub, NAT, firewall, DNS, PSC, HA VPN
│   ├── 4-ai-platform/   # (pendiente) lago, Vertex AI compartido, Workbench
│   └── 5-sandboxes/     # Un proyecto por teams/<equipo>.yaml, con presupuesto y cost-guard
├── modules/             # cost-guard, data-lake, dlp-pipeline, vertex-models, workbench,
│                        # hybrid-connectivity, project
├── labs/proyecto/       # Laboratorio en un solo proyecto (lo desplegado)
├── policies/            # Reglas de las solicitudes (Conftest / OPA)
├── scripts/pruebas/     # Las 5 pruebas de la demo
├── docs/                # Casos de uso, plan de IPs, convenciones, ADR
└── .github/workflows/   # CI (pruebas) y Apply (despliegue por etapa)
```

## Cómo trabajamos

### Pipeline

1. Todo cambio entra por una rama y un PR contra `main`.
2. El CI corre sin credenciales de Google: formato, `terraform validate`, tflint, checkov, `terraform test` de cada etapa y módulo, pruebas de Python de `cost-guard`, reglas de Conftest e Infracost.
3. Para mergear deben pasar formato/lint, las pruebas de `0-bootstrap` y `5-sandboxes` y las reglas.
4. El despliegue por etapa se lanza desde GitHub Actions (workflow **Apply**), con identidad federada y sin llaves ([ADR-0004](docs/adr/0004-workload-identity-federation.md)).

### Pruebas automáticas en tu máquina

```bash
terraform fmt -check -recursive
cd stages/5-sandboxes && terraform init -backend=false && terraform test && cd -
conftest verify -p policies
conftest test stages/5-sandboxes/teams -p policies/sandbox
checkov -d . --framework terraform --compact --quiet
```

Las pruebas de Terraform usan `mock_provider`: validan la lógica sin cuenta ni costo ([ADR-0005](docs/adr/0005-pruebas-con-mocks.md)). Lo que no prueban es que Google acepte la configuración; para eso están las pruebas en la nube.

### Desplegar el laboratorio

```bash
cd labs/proyecto
terraform init -backend-config="bucket=reto-terraform-4bee-tfstate"
terraform apply -var project_id=reto-terraform-4bee -var 'lab_operators=["user:tu-correo@rubro.ai"]'
```

La primera vez en un proyecto nuevo, crea antes el agente de Sensitive Data Protection:
`gcloud beta services identity create --service=dlp.googleapis.com`. Para la validación completa de la red con VMs de prueba y VPN: `bash scripts/desplegar-lab.sh <billing_account> <project_id>`.

### Pedir un sandbox

1. Copia [`stages/5-sandboxes/teams/analitica.yaml`](stages/5-sandboxes/teams/analitica.yaml) con el nombre de tu equipo.
2. Llena presupuesto, fecha de expiración, cuotas de GPU, modelos y datos que necesitas.
3. Abre un PR. El CI valida las reglas y estima el costo.
4. Tu líder aprueba y, al hacer merge, se crea el proyecto.

## Límites conocidos

- **Sin rol de organización:** carpetas, políticas de organización y el perímetro VPC-SC se validan con mocks, no en vivo.
- **Sin GPU:** la prueba gratuita no incluye GPU; por eso se usa BigQuery ML para entrenar y modelos como servicio para inferencia.
- **Proyectos:** una cuenta de facturación nueva admite pocos proyectos ligados.
- **Dominio restringido:** la organización rubro.ai no deja dar permisos a cuentas fuera de su dominio, así que el presupuesto no puede publicar solo en el tema de cost-guard; la prueba 5 simula el aviso.
- **Pendiente:** etapa `4-ai-platform`, Model Armor, Vector Search (RAG) y GKE con GPU.

## Documentación

- [Casos de uso](docs/casos-de-uso.md)
- [Plan de direccionamiento IP](docs/plan-ip.md)
- [Convenciones de nombres y etiquetas](docs/convenciones.md)
- [Registro de decisiones (ADR)](docs/adr/)
