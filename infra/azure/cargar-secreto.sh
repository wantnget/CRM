#!/usr/bin/env bash
# =============================================================================
# Carga UN secreto del CRM en el Key Vault kv-crm-wantnget.
#
# Uso (Git Bash, desde la raíz del repo):
#   bash infra/azure/cargar-secreto.sh                 -> muestra cuáles faltan
#   bash infra/azure/cargar-secreto.sh SENDGRID-API-KEY -> pide el valor y lo carga
#   bash infra/azure/cargar-secreto.sh BETTER-AUTH-SECRET -> lo genera (no pide valor)
#
# El valor se escribe a ciegas (no se ve en pantalla ni queda en el historial).
# Si el secreto ya existe, pide confirmación antes de crear una versión nueva.
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
KV="kv-crm-wantnget"
PERMITIDOS=(BETTER-AUTH-SECRET SENDGRID-API-KEY SENDGRID-INBOUND-TOKEN API-KEY-TRUORA
            TRUORA-WEBHOOK-SIGNING-KEY TWILIO-AUTH-TOKEN TWILIO-API-KEY-SECRET)

az account set --subscription "$SUB"

# Nombres (nunca valores) de los secretos que ya están en el vault.
EXISTENTES=$(az keyvault secret list --vault-name "$KV" --query "[].name" -o tsv | tr -d '\r')
existe() { grep -qx "$1" <<<"$EXISTENTES"; }

# Sin argumento: estado de cada secreto.
if [[ $# -eq 0 ]]; then
  echo "Secretos en $KV:"
  for S in "${PERMITIDOS[@]}"; do
    if existe "$S"; then echo "  [x] $S"; else echo "  [ ] $S"; fi
  done
  exit 0
fi

SECRETO="$1"
if [[ ! " ${PERMITIDOS[*]} " == *" $SECRETO "* ]]; then
  echo "Nombre no válido: $SECRETO" >&2
  echo "Válidos: ${PERMITIDOS[*]}" >&2
  exit 1
fi

if existe "$SECRETO"; then
  read -rp "$SECRETO ya existe. ¿Reemplazarlo con una versión nueva? (s/N): " RESP
  [[ "$RESP" == "s" || "$RESP" == "S" ]] || { echo "Sin cambios."; exit 0; }
fi

# BETTER-AUTH-SECRET se genera nuevo: las sesiones de Vercel no pasan a Azure.
if [[ "$SECRETO" == "BETTER-AUTH-SECRET" ]]; then
  VALOR="$(openssl rand -base64 48)"
else
  read -rsp "Valor de $SECRETO (no se verá al escribir/pegar): " VALOR; echo
  # Limpieza de lo que suele venir al copiar desde un .env: \r de Windows,
  # espacios en los extremos y comillas que envuelven el valor.
  VALOR="${VALOR//$'\r'/}"
  VALOR="${VALOR#"${VALOR%%[![:space:]]*}"}"
  VALOR="${VALOR%"${VALOR##*[![:space:]]}"}"
  if [[ ${#VALOR} -ge 2 && ( "$VALOR" == \"*\" || "$VALOR" == \'*\' ) ]]; then
    VALOR="${VALOR:1:${#VALOR}-2}"
  fi
  if [[ -z "$VALOR" && "$SECRETO" == "SENDGRID-INBOUND-TOKEN" ]]; then
    # Es un valor nuestro (va en la URL de Inbound Parse), no una credencial
    # de SendGrid: si no existe, se genera. Hex para que no haya que escaparlo.
    VALOR="$(openssl rand -hex 32)"
    echo "Generado uno nuevo. Para configurar Inbound Parse en el corte, se lee con:"
    echo "  az keyvault secret show --vault-name $KV -n $SECRETO --query value -o tsv"
  elif [[ -z "$VALOR" ]]; then
    echo "Valor vacío: no se cargó nada." >&2
    exit 1
  fi
fi

az keyvault secret set --vault-name "$KV" --name "$SECRETO" --value "$VALOR" -o none
echo "OK: $SECRETO cargado (${#VALOR} caracteres)."
unset VALOR
