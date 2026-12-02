# Funciones compartidas por las pruebas del reto. Se carga con:
#   source "$(dirname "$0")/comun.sh"
#
# Requiere gcloud con sesión iniciada y el lab desplegado (labs/proyecto).

set -euo pipefail

PROJECT=${PROJECT:-$(gcloud config get-value project 2>/dev/null)}
REGION=${REGION:-us-central1}
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
SA_ANALITICA="sa-analitica@${PROJECT}.iam.gserviceaccount.com"
RAW="gs://${PROJECT}-raw"
CURATED="gs://${PROJECT}-curated"

pass=0
fail=0
paso() { printf '\n\033[1m######## %s ########\033[0m\n' "$*"; }
ok()   { printf '  \033[32mOK\033[0m     %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  \033[31mFALLA\033[0m  %s\n' "$1"; fail=$((fail + 1)); }
nota() { printf '         %s\n' "$1"; }

# Token del operador (quien corre la prueba) y de sa-analitica.
token_operador()  { gcloud auth print-access-token; }
token_analitica() { gcloud auth print-access-token --impersonate-service-account="$SA_ANALITICA" 2>/dev/null; }

# Lee un objeto de Cloud Storage con un token y devuelve el código HTTP.
# Uso: leer_objeto <token> <bucket sin gs://> <objeto> <archivo de salida>
leer_objeto() {
  local token=$1 bucket=$2 objeto=$3 salida=$4
  curl -s -o "$salida" -w '%{http_code}' \
    -H "Authorization: Bearer $token" \
    "https://storage.googleapis.com/storage/v1/b/${bucket}/o/$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$objeto")?alt=media"
}

resumen() {
  printf '\n\033[1mResultado: %d OK, %d FALLA\033[0m\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}
