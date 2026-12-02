#!/usr/bin/env bash
# Prueba 1: las reglas revisan cada solicitud de sandbox antes de desplegar.
#
#   ✅ teams/analitica.yaml (bien hecha) pasa
#   ❌ marketing.yaml (mal hecha) se rechaza con un motivo por cada falla:
#      presupuesto de 8,000 USD sin aprobación, H100, zona raw, Mistral y
#      sin fecha de expiración
#
# No necesita Google Cloud: es lo mismo que corre el CI en cada PR.
# Uso: bash scripts/pruebas/1-solicitud-mal-hecha.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
pass=0; fail=0
paso() { printf '\n\033[1m######## %s ########\033[0m\n' "$*"; }
ok()   { printf '  \033[32mOK\033[0m     %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  \033[31mFALLA\033[0m  %s\n' "$1"; fail=$((fail + 1)); }

paso "1. La solicitud bien hecha (analitica) pasa"
if conftest test stages/5-sandboxes/teams/analitica.yaml -p policies/sandbox --no-color; then ok "analitica.yaml aprobada"
else bad "analitica.yaml debía pasar"; fi

paso "2. La solicitud mal hecha (marketing) se rechaza"
SALIDA=$(conftest test stages/5-sandboxes/tests/fixtures/mal-hecha/marketing.yaml -p policies/sandbox --no-color 2>&1 || true)
echo "$SALIDA" | grep FAIL | sed 's/^/         /'
for esperado in "Un presupuesto mayor a 5000 USD requiere approved_by" \
                 "nvidia-h100 solo se asigna con solicitud aprobada" \
                 "Solo se puede leer la zona curated" \
                 "La familia de modelos 'mistral' no está en la lista permitida" \
                 "Falta el campo obligatorio 'expires'"; do
  if echo "$SALIDA" | grep -qF "$esperado"; then ok "Rechazada: $esperado"; else bad "Faltó el rechazo: $esperado"; fi
done

printf '\n\033[1mResultado: %d OK, %d FALLA\033[0m\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
