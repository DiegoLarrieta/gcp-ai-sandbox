#!/usr/bin/env bash
# Prueba 4: el equipo hace IA con datos anonimizados, sin ver un dato personal.
#
#   ✅ Entrena un modelo con BigQuery ML sobre la zona curated (predice si un
#      cliente vuelve a comprar) y lo usa para predecir.
#   ✅ Inferencia con un modelo administrado (Gemini) y dos abiertos (DeepSeek
#      y gpt-oss), todos de la lista permitida, servidos por Vertex AI sin GPU propia.
#   ❌ Intenta entrenar con la zona raw y BigQuery lo rechaza.
#
# Todo corre como sa-analitica. Requiere haber corrido la prueba 3.
# Uso: bash scripts/pruebas/4-entrenar-e-inferencia.sh
source "$(dirname "$0")/comun.sh"

GEMINI="gemini-3-flash-preview"
DEEPSEEK="deepseek-ai/deepseek-v4.1-flash-maas"
GPT_OSS="openai/gpt-oss-120b-maas"
BQ="https://bigquery.googleapis.com/bigquery/v2/projects/${PROJECT}"
VERTEX="https://aiplatform.googleapis.com/v1/projects/${PROJECT}/locations/global"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Corre una consulta de BigQuery con un token y espera a que termine.
# Escribe la respuesta (JSON) en $TMP/q.json y devuelve el código HTTP.
bq_query() {
  local token=$1 sql=$2 body code job
  body=$(jq -n --arg q "$sql" '{query: $q, useLegacySql: false, location: "us-central1", timeoutMs: 120000}')
  code=$(curl -s -o "$TMP/q.json" -w '%{http_code}' -X POST -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" "$BQ/queries" -d "$body")
  [ "$code" = "200" ] || { echo "$code"; return; }
  job=$(jq -r '.jobReference.jobId' "$TMP/q.json")
  while [ "$(jq -r '.jobComplete' "$TMP/q.json")" != "true" ]; do
    sleep 5
    curl -s -H "Authorization: Bearer $token" "$BQ/queries/$job?location=us-central1&timeoutMs=60000" > "$TMP/q.json"
  done
  if jq -e '.errors // .status.errorResult' "$TMP/q.json" >/dev/null 2>&1 && [ "$(jq -r '.errors[0].reason // empty' "$TMP/q.json")" != "" ]; then echo "error"; else echo "200"; fi
}

# Filas de la respuesta como objetos {columna: valor}.
filas() { jq -c '[.schema.fields[].name] as $c | .rows[]? | [.f[].v] | [$c, .] | transpose | map({(.[0]): .[1]}) | add' "$TMP/q.json"; }

paso "1. Cargar curated a BigQuery (curated.clientes)"
gcloud storage cp "$CURATED/ventas/clientes.csv" "$TMP/curated.csv" --quiet >/dev/null
bq load --quiet --project_id="$PROJECT" --location="$REGION" --replace --autodetect --skip_leading_rows=1 \
  --source_format=CSV curated.clientes "$TMP/curated.csv" >/dev/null 2>&1
FILAS=$(bq query --quiet --project_id="$PROJECT" --location="$REGION" --use_legacy_sql=false --format=csv \
  'SELECT COUNT(*) FROM curated.clientes' 2>/dev/null | tail -1)
if [ "${FILAS:-0}" -gt 0 ]; then ok "curated.clientes con $FILAS filas anonimizadas"; else bad "La tabla quedó vacía"; fi

TOKEN_SA=$(token_analitica) || { bad "No se puede actuar como $SA_ANALITICA"; resumen; exit 1; }

paso "2. Entrenar un modelo con BigQuery ML (como sa-analitica)"
SQL="CREATE OR REPLACE MODEL \`${PROJECT}.sbx_analitica.modelo_recompra\`
OPTIONS(model_type='logistic_reg', input_label_cols=['volvio'],
        data_split_method='RANDOM', data_split_eval_fraction=0.2) AS
SELECT edad, compras_12m, ticket_promedio, visitas_app, meses_cliente, volvio
FROM \`${PROJECT}.curated.clientes\`"
CODE=$(bq_query "$TOKEN_SA" "$SQL")
if [ "$CODE" = "200" ]; then ok "Modelo sbx_analitica.modelo_recompra entrenado"
else bad "El entrenamiento falló ($CODE): $(jq -r '.error.message // .errors[0].message' "$TMP/q.json" | cut -c1-160)"; fi

paso "3. Calidad del modelo (ML.EVALUATE)"
CODE=$(bq_query "$TOKEN_SA" "SELECT ROUND(accuracy, 3) AS exactitud, ROUND(roc_auc, 3) AS roc_auc FROM ML.EVALUATE(MODEL \`${PROJECT}.sbx_analitica.modelo_recompra\`)")
AUC=$(filas | jq -r '.roc_auc' | head -1)
nota "$(filas | head -1)"
if awk "BEGIN{exit !(${AUC:-0} >= 0.7)}"; then ok "El modelo aprendió (ROC AUC $AUC, mínimo 0.7)"; else bad "ROC AUC $AUC menor a 0.7"; fi

paso "4. Predecir con el modelo (ML.PREDICT) para tres clientes nuevos"
CODE=$(bq_query "$TOKEN_SA" "SELECT perfil, predicted_volvio AS volveria, ROUND((SELECT p.prob FROM UNNEST(predicted_volvio_probs) p WHERE p.label = 1), 2) AS probabilidad
FROM ML.PREDICT(MODEL \`${PROJECT}.sbx_analitica.modelo_recompra\`, (
  SELECT 'frecuente' AS perfil, 40 AS edad, 18 AS compras_12m, 900.0 AS ticket_promedio, 45 AS visitas_app, 60 AS meses_cliente UNION ALL
  SELECT 'ocasional', 33, 3, 1500.0, 8, 12 UNION ALL
  SELECT 'nuevo', 25, 0, 2500.0, 1, 1)) ORDER BY probabilidad DESC")
if [ "$CODE" = "200" ]; then filas | sed 's/^/         /'; ok "Predicciones generadas"; else bad "ML.PREDICT falló"; fi

# Resumen de 15 filas anonimizadas para los modelos generativos.
MUESTRA=$(head -16 "$TMP/curated.csv")
PROMPT="Eres analista de datos. Estos son clientes de una tienda; los datos personales ya vienen anonimizados. En 3 viñetas cortas en español, ¿qué patrones ves entre compras, visitas a la app y si el cliente volvió?

$MUESTRA"

paso "5. Inferencia con Gemini (modelo administrado)"
RESP=$(curl -s -H "Authorization: Bearer $TOKEN_SA" -H "Content-Type: application/json" \
  "$VERTEX/publishers/google/models/${GEMINI}:generateContent" \
  -d "$(jq -n --arg t "$PROMPT" '{contents: [{role: "user", parts: [{text: $t}]}], generationConfig: {maxOutputTokens: 4096, thinkingConfig: {thinkingLevel: "low"}}}')")
TEXTO=$(echo "$RESP" | jq -r '[.candidates[0].content.parts[]?.text // empty] | join("")')
if [ -n "$TEXTO" ]; then echo "$TEXTO" | sed 's/^/         /'; ok "Gemini respondió"; else bad "Gemini no respondió: $(echo "$RESP" | jq -r '.error.message' | cut -c1-160)"; fi

# Modelos abiertos: Vertex AI los sirve con la API compatible con OpenAI.
abierto() {
  local nombre=$1 modelo=$2 resp texto
  resp=$(curl -s -H "Authorization: Bearer $TOKEN_SA" -H "Content-Type: application/json" \
    "$VERTEX/endpoints/openapi/chat/completions" \
    -d "$(jq -n --arg m "$modelo" --arg t "$PROMPT" '{model: $m, max_tokens: 1500, messages: [{role: "user", content: $t}]}')")
  texto=$(echo "$resp" | jq -r 'if type == "array" then "" else (.choices[0].message.content // "") end')
  if [ -n "$texto" ]; then echo "$texto" | sed 's/^/         /'; ok "$nombre respondió"
  else bad "$nombre no respondió: $(echo "$resp" | jq -r 'if type == "array" then .[0].error.message else .error.message end' | cut -c1-160)"; fi
}

paso "6. Inferencia con DeepSeek (modelo abierto, MIT)"
abierto DeepSeek "$DEEPSEEK"

paso "7. Inferencia con gpt-oss (modelo abierto de OpenAI, Apache 2.0)"
abierto gpt-oss "$GPT_OSS"

paso "8. Intentar entrenar con la zona raw (debe rechazarse)"
CODE=$(bq_query "$TOKEN_SA" "SELECT COUNT(*) FROM \`${PROJECT}.raw.INFORMATION_SCHEMA.TABLES\`")
if [ "$CODE" = "403" ]; then
  ok "raw: acceso denegado (HTTP 403)"
  nota "$(jq -r '.error.message' "$TMP/q.json" | cut -c1-140)"
else
  bad "La consulta a raw respondió $CODE; debía ser 403"
fi

resumen
