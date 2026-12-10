#!/usr/bin/env bash
# =============================================================================
# Carga UN valor de configuración (no secreto) en la web app crm-web-prod.
# Para secretos usar cargar-secreto.sh (van al Key Vault, no aquí).
#
# Uso (Git Bash, desde la raíz del repo):
#   bash infra/azure/cargar-config.sh                       -> muestra cuáles faltan
#   bash infra/azure/cargar-config.sh TRUORA_CLIENT_ID      -> pide el valor y lo carga
#
# Cada carga reinicia la app (normal en App Service).
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
RG="motor-fodebax"
APP="crm-web-prod"
PERMITIDOS=(SENDGRID_FROM_EMAIL API_OUTPUT_TRUORA API_SEND_MESSAGE_TRUORA TRUORA_CLIENT_ID
            TRUORA_OUTBOUND_ID TRUORA_OUTBOUND_ID_MENSAJE_LIBRE TWILIO_ACCOUNT_SID
            TWILIO_API_KEY_SID TWILIO_TWIML_APP_SID TWILIO_CALLER_ID)

az account set --subscription "$SUB"

EXISTENTES=$(az webapp config appsettings list -g "$RG" -n "$APP" --query "[].name" -o tsv | tr -d '\r')
existe() { grep -qx "$1" <<<"$EXISTENTES"; }

if [[ $# -eq 0 ]]; then
  echo "Configuración de $APP:"
  for V in "${PERMITIDOS[@]}"; do
    if existe "$V"; then echo "  [x] $V"; else echo "  [ ] $V"; fi
  done
  exit 0
fi

VAR="$1"
if [[ ! " ${PERMITIDOS[*]} " == *" $VAR "* ]]; then
  echo "Nombre no válido: $VAR" >&2
  echo "Válidos: ${PERMITIDOS[*]}" >&2
  exit 1
fi

if existe "$VAR"; then
  ACTUAL=$(az webapp config appsettings list -g "$RG" -n "$APP" \
    --query "[?name=='$VAR'].value | [0]" -o tsv | tr -d '\r')
  echo "Valor actual: $ACTUAL"
fi

read -rp "Valor de $VAR: " VALOR
VALOR="${VALOR//$'\r'/}"
VALOR="${VALOR#"${VALOR%%[![:space:]]*}"}"
VALOR="${VALOR%"${VALOR##*[![:space:]]}"}"
if [[ ${#VALOR} -ge 2 && ( "$VALOR" == \"*\" || "$VALOR" == \'*\' ) ]]; then
  VALOR="${VALOR:1:${#VALOR}-2}"
fi
[[ -n "$VALOR" ]] || { echo "Valor vacío: no se cargó nada." >&2; exit 1; }

az webapp config appsettings set -g "$RG" -n "$APP" -o none --settings "$VAR=$VALOR"
echo "OK: $VAR = $VALOR"
