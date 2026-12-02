#!/usr/bin/env bash
# Prueba 5: cuando el sandbox agota su presupuesto, cost-guard apaga el cómputo.
#
#   ✅ Con el gasto al 50 % no pasa nada: el notebook sigue encendido.
#   ❌ Con el gasto al 100 % cost-guard detiene el notebook (detiene, no borra).
#
# Requiere el sandbox de la prueba 2 (stages/5-sandboxes). El script crea un
# notebook pequeño (e2-standard-2, sin GPU ni IP pública), simula los avisos
# del presupuesto en el tema de cost-guard y al final borra el notebook.
# Uso: bash scripts/pruebas/5-presupuesto-agotado.sh
set -euo pipefail
LAB=$(gcloud config get-value project 2>/dev/null)
SBX=${SBX:-reto4bee-aisbx-analitica}
TEAM=${TEAM:-analitica}
ZONE=${ZONE:-us-central1-a}
NB=nb-prueba-costguard
TOPIC="projects/${SBX}/topics/budget-alerts"
pass=0; fail=0
paso() { printf '\n\033[1m######## %s ########\033[0m\n' "$*"; }
ok()   { printf '  \033[32mOK\033[0m     %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  \033[31mFALLA\033[0m  %s\n' "$1"; fail=$((fail + 1)); }
nota() { printf '         %s\n' "$1"; }

estado() { gcloud workbench instances describe "$NB" --project="$SBX" --location="$ZONE" --format='value(state)' 2>/dev/null || echo "NO_EXISTE"; }

# Espera hasta que el notebook llegue a uno de los estados, máximo $2 segundos.
esperar() {
  local deseado=$1 limite=$2 t=0 e
  while [ "$t" -lt "$limite" ]; do
    e=$(estado)
    case " $deseado " in *" $e "*) echo "$e"; return 0 ;; esac
    printf '         %s (%ss)...\r' "$e" "$t" >&2
    sleep 15; t=$((t + 15))
  done
  estado
}

# Publica en el tema de cost-guard un aviso con el formato de Cloud Billing.
aviso() {
  local gasto=$1 presupuesto=$2
  gcloud pubsub topics publish "$TOPIC" --quiet --format='value(messageIds)' --message \
    "{\"budgetDisplayName\":\"aisbx-${TEAM}\",\"costAmount\":${gasto},\"budgetAmount\":${presupuesto},\"currencyCode\":\"MXN\",\"alertThresholdExceeded\":$(awk "BEGIN{print ${gasto}/${presupuesto}}")}"
}

limpiar() {
  if [ "$(estado)" != "NO_EXISTE" ]; then
    nota "Borrando $NB para que no siga costando..."
    gcloud workbench instances delete "$NB" --project="$SBX" --location="$ZONE" --quiet >/dev/null 2>&1 || true
  fi
}
trap limpiar EXIT

paso "1. El sandbox tiene presupuesto con avisos al 50, 80 y 100 %"
PRESUPUESTO=$(gcloud billing budgets list --billing-account="$(gcloud billing projects describe "$SBX" --format='value(billingAccountName)' | cut -d/ -f2)" \
  --billing-project="$LAB" --filter="displayName=aisbx-${TEAM}" \
  --format='value(amount.specifiedAmount.units,amount.specifiedAmount.currencyCode)' 2>/dev/null | head -1)
UMBRALES=$(gcloud billing budgets list --billing-account="$(gcloud billing projects describe "$SBX" --format='value(billingAccountName)' | cut -d/ -f2)" \
  --billing-project="$LAB" --filter="displayName=aisbx-${TEAM}" --format='value(thresholdRules[].thresholdPercent)' 2>/dev/null | head -1)
if [ -n "$PRESUPUESTO" ]; then ok "Presupuesto aisbx-${TEAM}: $PRESUPUESTO, avisos en $UMBRALES"; else bad "No se encontró el presupuesto aisbx-${TEAM}"; fi
MONTO=$(echo "$PRESUPUESTO" | awk '{print $1}'); MONTO=${MONTO:-1000}

paso "2. Encender un notebook de Workbench en el sandbox"
if [ "$(estado)" = "NO_EXISTE" ]; then
  gcloud workbench instances create "$NB" --project="$SBX" --location="$ZONE" \
    --machine-type=e2-standard-2 --disable-public-ip \
    --network="projects/${SBX}/global/networks/vpc-${TEAM}" \
    --subnet="projects/${SBX}/regions/${ZONE%-*}/subnetworks/snet-${TEAM}" \
    --boot-disk-size=150 --data-disk-size=100 \
    --labels="team=${TEAM},managed_by=prueba-5" --async --quiet >/dev/null
fi
E=$(esperar "ACTIVE" 900)
if [ "$E" = "ACTIVE" ]; then ok "Notebook $NB encendido (ACTIVE)"; else bad "El notebook quedó en $E"; exit 1; fi

paso "3. Aviso con el gasto al 50 % (no debe apagar)"
nota "Mensaje $(aviso "$((MONTO / 2))" "$MONTO") publicado en $TOPIC"
sleep 60
E=$(estado)
if [ "$E" = "ACTIVE" ]; then ok "Con el 50 % el notebook sigue encendido"; else bad "Con el 50 % el notebook quedó en $E"; fi

paso "4. Aviso con el gasto al 100 % (debe apagar)"
INICIO=$(date +%s)
nota "Mensaje $(aviso "$MONTO" "$MONTO") publicado en $TOPIC"
E=$(esperar "STOPPED STOPPING" 600)
if [ "$E" = "STOPPED" ] || [ "$E" = "STOPPING" ]; then
  ok "cost-guard apagó el notebook en $(( $(date +%s) - INICIO )) s ($E)"
else
  bad "El notebook sigue en $E"
fi

paso "5. Lo que registró cost-guard"
REG=$(gcloud logging read "resource.type=\"cloud_run_revision\" AND textPayload:\"Apagado completo\"" \
  --project="$SBX" --freshness=15m --limit=1 --format='value(textPayload)' 2>/dev/null || true)
if [ -n "$REG" ]; then ok "Registro: $(echo "$REG" | cut -c1-140)"; else nota "El registro puede tardar; búscalo en Logs Explorer de $SBX"; fi

paso "6. El notebook se detuvo, no se borró"
E=$(esperar "STOPPED" 300)
if [ "$E" = "STOPPED" ]; then ok "Sigue existiendo en STOPPED: discos y datos intactos"; else bad "Estado final: $E"; fi

printf '\n\033[1mResultado: %d OK, %d FALLA\033[0m\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
