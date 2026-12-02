#!/usr/bin/env bash
# Prueba 3: los equipos solo ven datos anonimizados.
#
#   ✅ sa-analitica lee la zona curated y ve [PERSON_NAME], [EMAIL_ADDRESS]...
#   ❌ sa-analitica intenta leer la zona raw y recibe 403 (queda registrado)
#
# Uso: bash scripts/pruebas/3-datos-anonimizados.sh
source "$(dirname "$0")/comun.sh"

OBJETO="ventas/clientes.csv"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
DLP="https://dlp.googleapis.com/v2/projects/${PROJECT}/locations/${REGION}"

paso "1. Subir a raw un CSV con datos personales (ficticios)"
python3 "$ROOT/scripts/pruebas/datos/generar_clientes.py" > "$TMP/clientes.csv"
gcloud storage cp "$TMP/clientes.csv" "$RAW/$OBJETO" --quiet >/dev/null
nota "$(wc -l < "$TMP/clientes.csv" | tr -d ' ') líneas en $RAW/$OBJETO. Así se ve raw:"
head -3 "$TMP/clientes.csv" | cut -c1-150 | sed 's/^/           /'

paso "2. Anonimizar con Sensitive Data Protection (raw -> curated)"
TOKEN=$(token_operador)
TRIGGER=$(curl -s -H "Authorization: Bearer $TOKEN" -H "x-goog-user-project: $PROJECT" "$DLP/jobTriggers" \
  | jq -r '.jobTriggers[] | select(.displayName == "raw-a-curated") | .name')
[ -n "$TRIGGER" ] || { bad "No existe el trabajo raw-a-curated; despliega el lab primero."; resumen; exit 1; }
JOB=$(curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "x-goog-user-project: $PROJECT" \
  -H "Content-Type: application/json" -d '{}' "https://dlp.googleapis.com/v2/${TRIGGER}:activate" | jq -r '.name')
nota "Trabajo: $JOB"
ESTADO=""
for _ in $(seq 1 60); do
  ESTADO=$(curl -s -H "Authorization: Bearer $(token_operador)" -H "x-goog-user-project: $PROJECT" \
    "https://dlp.googleapis.com/v2/${JOB}" | jq -r '.state')
  case "$ESTADO" in DONE|FAILED|CANCELED) break ;; esac
  printf '         %s...\r' "$ESTADO"
  sleep 15
done
if [ "$ESTADO" = "DONE" ]; then ok "Anonimización terminada"; else bad "La anonimización quedó en $ESTADO"; fi

paso "3. Lo que quedó en curated"
CODE=$(leer_objeto "$(token_operador)" "${CURATED#gs://}" "$OBJETO" "$TMP/curated.csv")
if [ "$CODE" = "200" ]; then
  head -3 "$TMP/curated.csv" | cut -c1-150 | sed 's/^/           /'
  if grep -q "@gmail.com" "$TMP/curated.csv"; then bad "Quedaron correos sin anonimizar en curated"
  else ok "Ningún correo real en curated"; fi
  if grep -q "\[EMAIL_ADDRESS\]" "$TMP/curated.csv" && grep -q "\[PERSON_NAME\]" "$TMP/curated.csv"; then
    ok "Los datos personales se reemplazaron por su tipo"
  else bad "No se encontraron los marcadores [EMAIL_ADDRESS] y [PERSON_NAME]"; fi
else
  bad "No se pudo leer $CURATED/$OBJETO (HTTP $CODE)"
fi

paso "4. El equipo analitica (sa-analitica) lee curated"
TOKEN_SA=$(token_analitica) || { bad "No se puede actuar como $SA_ANALITICA"; resumen; exit 1; }
CODE=$(leer_objeto "$TOKEN_SA" "${CURATED#gs://}" "$OBJETO" "$TMP/sa-curated.csv")
if [ "$CODE" = "200" ]; then ok "curated: permitido (HTTP 200)"; else bad "curated respondió HTTP $CODE"; fi

paso "5. El equipo analitica intenta leer raw"
CODE=$(leer_objeto "$TOKEN_SA" "${RAW#gs://}" "$OBJETO" "$TMP/sa-raw.txt")
if [ "$CODE" = "403" ]; then
  ok "raw: denegado (HTTP 403)"
  nota "$(jq -r '.error.message' "$TMP/sa-raw.txt" 2>/dev/null | cut -c1-140)"
else
  bad "raw respondió HTTP $CODE; debía ser 403"
fi

paso "6. El intento quedó registrado en los audit logs"
FILTRO="protoPayload.authenticationInfo.principalEmail=\"$SA_ANALITICA\" AND protoPayload.resourceName:\"${RAW#gs://}\" AND protoPayload.status.code=7"
REGISTRO=""
for _ in $(seq 1 8); do
  REGISTRO=$(gcloud logging read "$FILTRO" --freshness=15m --limit=1 --format='value(timestamp,protoPayload.methodName)' 2>/dev/null || true)
  [ -n "$REGISTRO" ] && break
  sleep 15
done
if [ -n "$REGISTRO" ]; then ok "Registro de auditoría: $REGISTRO"
else bad "No apareció el registro en 2 minutos (puede tardar más; revisa Logs Explorer)"; fi

resumen
