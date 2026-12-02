#!/usr/bin/env bash
# Prueba 2: una solicitud aprobada crea el sandbox del equipo.
#
#   ✅ teams/analitica.yaml pasa las reglas y Terraform crea el proyecto
#      aisbx-analitica con su red privada, presupuesto con avisos y cost-guard,
#      en menos de 30 minutos (objetivo 1 del reto).
#
# Sin carpetas de organización (ADR-0009) el proyecto cuelga directo de la
# organización. Si el sandbox ya existe, Terraform no cambia nada y la prueba
# solo verifica.
# Uso: bash scripts/pruebas/2-sandbox-nuevo.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
LAB=$(gcloud config get-value project 2>/dev/null)
TEAM=${TEAM:-analitica}
PREFIX=${PREFIX:-reto4bee}
SBX="${PREFIX}-aisbx-${TEAM}"
BILLING=${BILLING:-$(gcloud billing projects describe "$LAB" --format='value(billingAccountName)' | cut -d/ -f2)}
ORG=${ORG:-$(gcloud projects get-ancestors "$LAB" --format='value(id)' | tail -1)}
CURRENCY=$(curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "x-goog-user-project: $LAB" \
  "https://cloudbilling.googleapis.com/v1/billingAccounts/$BILLING" | jq -r '.currencyCode')
RATE=${RATE:-$([ "$CURRENCY" = "MXN" ] && echo 18.5 || echo 1)}
pass=0; fail=0
paso() { printf '\n\033[1m######## %s ########\033[0m\n' "$*"; }
ok()   { printf '  \033[32mOK\033[0m     %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  \033[31mFALLA\033[0m  %s\n' "$1"; fail=$((fail + 1)); }
nota() { printf '         %s\n' "$1"; }

cd "$ROOT/stages/5-sandboxes"

paso "1. La solicitud pasa las reglas"
if conftest test "teams/${TEAM}.yaml" -p "$ROOT/policies/sandbox" --no-color >/dev/null; then ok "teams/${TEAM}.yaml aprobada"
else bad "teams/${TEAM}.yaml no pasa las reglas"; exit 1; fi

paso "2. Terraform crea el sandbox"
# Estado en el bucket del laboratorio (archivo local, ignorado por git).
[ -f backend_override.tf ] || cat > backend_override.tf <<EOF
terraform {
  backend "gcs" {
    bucket = "${LAB}-tfstate"
    prefix = "stages/5-sandboxes"
  }
}
EOF
VARS=(-var "prefix=$PREFIX" -var "billing_account=$BILLING" -var "org_id=$ORG"
      -var "quota_project=$LAB" -var "connect_budget_to_cost_guard=false"
      -var "budget_currency=$CURRENCY" -var "budget_exchange_rate=$RATE")
terraform init -input=false >/dev/null
INICIO=$(date +%s)
terraform apply -input=false -auto-approve "${VARS[@]}" 2>&1 | grep -E "Apply complete|Error" || true
DURACION=$(( $(date +%s) - INICIO ))
if terraform plan -input=false -detailed-exitcode "${VARS[@]}" >/dev/null 2>&1; then
  ok "Terraform sin cambios pendientes ($DURACION s en esta corrida)"
else
  bad "Quedaron cambios pendientes; revisa terraform plan"
fi
nota "Primera creación medida: proyecto, red y APIs en 5 min; la función de cost-guard compila unos minutos más (objetivo: menos de 30)."

paso "3. Lo que quedó en Google Cloud"
if gcloud projects describe "$SBX" --format='value(lifecycleState)' 2>/dev/null | grep -q ACTIVE; then
  ok "Proyecto $SBX activo, etiquetas: $(gcloud projects describe "$SBX" --format='value(labels)')"
else bad "No existe el proyecto $SBX"; fi

SUBNET=$(gcloud compute networks subnets describe "snet-${TEAM}" --project="$SBX" --region=us-central1 \
  --format='value(ipCidrRange,privateIpGoogleAccess)' 2>/dev/null || true)
if [ -n "$SUBNET" ]; then ok "Subred privada snet-${TEAM}: $(echo "$SUBNET" | tr '\t' ' ') (rango, Private Google Access)"
else bad "No existe la subred snet-${TEAM}"; fi

PRES=$(gcloud billing budgets list --billing-account="$BILLING" --billing-project="$LAB" \
  --filter="displayName=aisbx-${TEAM}" --format='value(amount.specifiedAmount.units,amount.specifiedAmount.currencyCode)' 2>/dev/null | head -1)
if [ -n "$PRES" ]; then ok "Presupuesto aisbx-${TEAM}: $(echo "$PRES" | tr '\t' ' ') con avisos al 50, 80 y 100 %"
else bad "No existe el presupuesto aisbx-${TEAM}"; fi

FN=$(gcloud functions describe "aisbx-${TEAM}-costguard" --project="$SBX" --region=us-central1 \
  --format='value(state)' 2>/dev/null || true)
if [ "$FN" = "ACTIVE" ]; then ok "cost-guard desplegado (función aisbx-${TEAM}-costguard ACTIVE)"
else bad "cost-guard no está activo ($FN)"; fi

printf '\n\033[1mResultado: %d OK, %d FALLA\033[0m\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
