#!/usr/bin/env bash
# =============================================================================
# Paso 4: conectar la web app del CRM a fodebax-vnet.
#
# Usa dos subredes de Fodebax que existían sin uso (confirmado con quien
# administra Terraform, 2026-12-10). No se modifica ninguna subred ni NSG:
#   - snet-fodebax-appsvc-int (172.16.2.0/27): salida de la app. Ya delegada a
#     App Service; su NSG deja salir 5432 a la base y 443 a internet, y el NSG
#     de la base ya acepta 5432 desde ella (regla 110).
#   - snet-fodebax-webapp-pe (172.16.1.0/27): entrada privada a la app. Su NSG
#     solo acepta 443 desde la subred del proxy (172.16.0.0/26).
#
# Lo que se crea es del CRM (etiquetado proyecto=crm). El private endpoint
# escribe dos registros A (crm-web-prod y crm-web-prod.scm) en la zona
# privatelink.azurewebsites.net de Terraform; Terraform no gestiona esos
# registros, así que no los revierte.
#
# Se ejecuta por bloques, desde Git Bash en la raíz del repo.
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
RG="motor-fodebax"
LOC="canadacentral"
TAGS=(proyecto=crm managed-by=az-cli)
APP="crm-web-prod"
VNET="fodebax-vnet"
SNET_INT="snet-fodebax-appsvc-int"
SNET_PE="snet-fodebax-webapp-pe"
PE="pe-crm-web"
az account set --subscription "$SUB"
APP_ID=$(az webapp show -g "$RG" -n "$APP" --query id -o tsv)

# -----------------------------------------------------------------------------
# Bloque 1. VNet integration (salida). Todo el tráfico saliente de la app pasa
# por la VNet: así resuelve pg-fodebax con el DNS privado y queda sujeto al NSG
# de la subred. Sin costo.
# -----------------------------------------------------------------------------
az webapp vnet-integration add -g "$RG" -n "$APP" --vnet "$VNET" --subnet "$SNET_INT"
az webapp config set -g "$RG" -n "$APP" --vnet-route-all-enabled true -o none

# -----------------------------------------------------------------------------
# Bloque 2. Private endpoint (entrada). La app sigue sin acceso público; el
# proxy llegará a ella por esta IP privada. ~7-8 USD/mes.
# -----------------------------------------------------------------------------
az network private-endpoint create -g "$RG" -n "$PE" -l "$LOC" \
  --vnet-name "$VNET" --subnet "$SNET_PE" \
  --private-connection-resource-id "$APP_ID" --group-id sites \
  --connection-name crm-web --nic-name "$PE-nic" --tags "${TAGS[@]}"

# Registra crm-web-prod.azurewebsites.net -> IP privada en la zona de la VNet.
az network private-endpoint dns-zone-group create -g "$RG" --endpoint-name "$PE" \
  -n default --private-dns-zone privatelink.azurewebsites.net \
  --zone-name privatelink-azurewebsites-net

# -----------------------------------------------------------------------------
# Bloque 3. Verificación (solo lectura).
# -----------------------------------------------------------------------------
az webapp vnet-integration list -g "$RG" -n "$APP" --query "[].vnetResourceId" -o tsv
az webapp show -g "$RG" -n "$APP" --query "{routeAll:siteConfig.vnetRouteAllEnabled, publico:publicNetworkAccess}" -o json
az network private-dns record-set a list -g "$RG" -z privatelink.azurewebsites.net \
  --query "[?starts_with(name, '$APP')].{nombre:name, ip:aRecords[0].ipv4Address}" -o table
