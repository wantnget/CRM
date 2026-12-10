#!/usr/bin/env bash
# =============================================================================
# Paso 2 de la migración de datos: cargar ~/crm-migracion/crm-datos.sql en la
# base `crm` de pg-fodebax.
#
# Como pg-fodebax solo acepta conexiones de su red, la carga corre dentro de
# vm-fodebax-admin con Run Command. Mientras dura (~2 min) se abre una regla
# TEMPORAL en nsg-fodebax-db-pe (VM -> base, 5432), mientras la regla
# permanente no esté en Terraform. Al terminar, bien o mal, se borran la
# regla y el Run Command y se apaga la VM.
#
# La copia (datos personales) y el token viajan como parámetros PROTEGIDOS:
# cifrados, Azure no los devuelve en ninguna consulta, y se borran con el
# Run Command. En tu equipo solo existe un archivo temporal, que se borra.
#
# Uso (Git Bash, raíz del repo): bash infra/migracion-datos/02-cargar-azure.sh
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
RG="motor-fodebax"; VM="vm-fodebax-admin"; NSG="nsg-fodebax-db-pe"
REGLA="105-TEMP-CRM-AdminVM-PG"; RC="cargar-datos-crm"
COPIA="$HOME/crm-migracion/crm-datos.sql"
[[ -f "$COPIA" ]] || { echo "No existe $COPIA: corre antes 01-dump-neon.sh" >&2; exit 1; }
az account set --subscription "$SUB"

# Copia comprimida en un archivo temporal (no cabe en la línea de comandos).
# az es un programa de Windows: la ruta se le pasa en formato C:/... (cygpath),
# si no, no la encuentra y envía el texto "@/tmp/..." en lugar del contenido.
TMP_DATOS=$(mktemp)
gzip -9c "$COPIA" | base64 -w0 > "$TMP_DATOS"

limpiar() {
  echo "== Limpieza"
  rm -f "$TMP_DATOS"
  az vm run-command delete -g "$RG" --vm-name "$VM" --name "$RC" --yes 2>/dev/null && echo "Run Command borrado"
  az network nsg rule delete -g "$RG" --nsg-name "$NSG" -n "$REGLA" 2>/dev/null && echo "Regla temporal borrada"
  az vm deallocate -g "$RG" -n "$VM" 2>/dev/null && echo "VM apagada"
}
trap limpiar EXIT

az vm start -g "$RG" -n "$VM" -o none && echo "== VM encendida"
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n "$REGLA" --priority 105 \
  --direction Inbound --access Allow --protocol Tcp \
  --source-address-prefixes 172.16.0.10/32 --destination-address-prefixes 172.16.5.4/32 \
  --destination-port-ranges 5432 -o none \
  --description "TEMPORAL CRM: carga de datos desde vm-fodebax-admin. Se borra al terminar."
echo "== Regla temporal creada"

TOKEN=$(az account get-access-token --resource-type oss-rdbms --query accessToken -o tsv)
az vm run-command create -g "$RG" --vm-name "$VM" --name "$RC" -l canadacentral \
  --script @infra/migracion-datos/vm/cargar-datos.sh \
  --protected-parameters "PGPASSWORD=$TOKEN" "DATOS=@$(cygpath -m "$TMP_DATOS")" \
  --timeout-in-seconds 900 --async-execution false -o none || true
unset TOKEN

az vm run-command show -g "$RG" --vm-name "$VM" --name "$RC" --instance-view \
  --query "instanceView.{estado:executionState, codigo:exitCode, salida:output, errores:error}" -o json
