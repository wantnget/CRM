#!/usr/bin/env bash
# =============================================================================
# Paso 3: base `crm` en pg-fodebax (servidor compartido con el motor Fodebax).
#
# pg-fodebax no tiene acceso público: solo se llega desde fodebax-vnet. Por eso
# el SQL corre dentro de vm-fodebax-admin con Run Command (sin SSH ni IP
# pública). La identidad es la de quien ejecuta: debe ser miembro de
# pg-admins-motores (administrador de Entra del servidor).
#
# Se ejecuta por bloques, desde Git Bash en la raíz del repo.
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
RG="motor-fodebax"
VM="vm-fodebax-admin"
az account set --subscription "$SUB"

# -----------------------------------------------------------------------------
# Bloque A. Encender la VM (~1-2 min). Desasignada no cobra cómputo.
# -----------------------------------------------------------------------------
az vm start -g "$RG" -n "$VM"

# -----------------------------------------------------------------------------
# Bloque B. Ejecutar el script en la VM. El token va como parámetro PROTEGIDO:
# viaja cifrado, la VM lo recibe como variable de entorno y Azure no lo
# devuelve en ninguna consulta. Dura ~1 h y solo sirve para PostgreSQL.
# -----------------------------------------------------------------------------
TOKEN=$(az account get-access-token --resource-type oss-rdbms --query accessToken -o tsv)
az vm run-command create -g "$RG" --vm-name "$VM" --name crear-base-crm -l canadacentral \
  --script @infra/azure/vm/crear-base-crm.sh \
  --protected-parameters "PGPASSWORD=$TOKEN" \
  --timeout-in-seconds 600 --async-execution false -o none
unset TOKEN

# Salida y errores del script:
az vm run-command show -g "$RG" --vm-name "$VM" --name crear-base-crm --instance-view \
  --query "instanceView.{estado:executionState, codigo:exitCode, salida:output, errores:error}" -o json

# -----------------------------------------------------------------------------
# Bloque C. Limpiar: borrar el Run Command (con él, el parámetro protegido) y
# volver a apagar la VM (deallocate = deja de cobrar cómputo).
# -----------------------------------------------------------------------------
az vm run-command delete -g "$RG" --vm-name "$VM" --name crear-base-crm --yes
az vm deallocate -g "$RG" -n "$VM"
