#!/usr/bin/env bash
# =============================================================================
# Paso 2a: recursos propios del CRM en Azure (grupo motor-fodebax).
#
# Solo crea recursos EXCLUSIVOS del CRM. No toca nada de lo que administra el
# Terraform de los motores (VNet, NSG, proxy, pg-fodebax, Key Vault de
# Fodebax). Lo de red y la base `crm` van en pasos aparte.
#
# Todo lo que crea lleva las etiquetas proyecto=crm y managed-by=az-cli, para
# que nadie lo confunda con lo que maneja Terraform.
#
# Se ejecuta por bloques (copiar y pegar cada uno), revisando la salida antes
# de seguir. En Git Bash de Windows, MSYS_NO_PATHCONV evita que los ids de
# Azure ("/subscriptions/...") se conviertan en rutas de Windows.
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

SUB="6cd633b2-4fed-4eff-8127-5431e40d587c"
RG="motor-fodebax"
LOC="canadacentral"
TAGS=(proyecto=crm managed-by=az-cli)

ACR="crmwantngetacr"
PLAN="asp-crm-web"
APP="crm-web-prod"
KV="kv-crm-wantnget"
ID_GITHUB="id-crm-github"
LOG_WS="log-fodebax"        # Log Analytics existente de Fodebax (solo se le envían logs)
REPO="wantnget/CRM"
GH_ENV="produccion"         # environment de GitHub que usa el workflow

az account set --subscription "$SUB"

# -----------------------------------------------------------------------------
# Bloque 1. Container Registry (Basic, ~5 USD/mes). Sin usuario admin: la web
# app descarga con su identidad administrada y GitHub sube con OIDC.
# -----------------------------------------------------------------------------
az acr create -g "$RG" -n "$ACR" -l "$LOC" --sku Basic \
  --admin-enabled false --tags "${TAGS[@]}"
ACR_ID=$(az acr show -g "$RG" -n "$ACR" --query id -o tsv)

# -----------------------------------------------------------------------------
# Bloque 2. Plan de App Service Linux B1 (~13 USD/mes). El plan de Fodebax es
# Flex Consumption (solo Functions), no sirve para un contenedor.
# -----------------------------------------------------------------------------
az appservice plan create -g "$RG" -n "$PLAN" -l "$LOC" \
  --is-linux --sku B1 --tags "${TAGS[@]}"

# -----------------------------------------------------------------------------
# Bloque 3. Web app con una imagen de relleno (la real la sube el workflow) y
# SIN acceso público: solo será alcanzable por su private endpoint a través
# del proxy, cuando exista la red (paso 2b, vía Terraform).
# -----------------------------------------------------------------------------
az webapp create -g "$RG" -p "$PLAN" -n "$APP" \
  --container-image-name mcr.microsoft.com/appsvc/staticsite:latest \
  --https-only true --public-network-access Disabled --tags "${TAGS[@]}"
APP_ID=$(az webapp show -g "$RG" -n "$APP" --query id -o tsv)

# Identidad administrada del sistema. Su nombre en Entra es el de la app
# (crm-web-prod): con ese nombre se crea el usuario en PostgreSQL más adelante.
APP_PID=$(az webapp identity assign -g "$RG" -n "$APP" --query principalId -o tsv)
echo "principalId de la web app: $APP_PID"

# Descargar imágenes del ACR con la identidad (sin contraseñas).
az role assignment create --assignee-object-id "$APP_PID" \
  --assignee-principal-type ServicePrincipal --role AcrPull --scope "$ACR_ID"

az webapp config set -g "$RG" -n "$APP" \
  --always-on true --min-tls-version 1.2 --ftps-state Disabled --http20-enabled true \
  --generic-configurations '{"acrUseManagedIdentityCreds": true, "healthCheckPath": "/api/health"}'

# Sin credenciales de publicación básicas (FTP / SCM con usuario y clave).
for TIPO in scm ftp; do
  az resource update -g "$RG" --namespace Microsoft.Web \
    --resource-type basicPublishingCredentialsPolicies --parent "sites/$APP" \
    --name "$TIPO" --set properties.allow=false -o none
done

# -----------------------------------------------------------------------------
# Bloque 4. Key Vault propio del CRM (con RBAC). Cobra por operación: costo
# prácticamente nulo. Tu usuario recibe permiso para cargar secretos y la web
# app solo para leerlos.
# -----------------------------------------------------------------------------
az keyvault create -g "$RG" -n "$KV" -l "$LOC" \
  --enable-rbac-authorization true --retention-days 90 --tags "${TAGS[@]}"
KV_ID=$(az keyvault show -g "$RG" -n "$KV" --query id -o tsv)

YO=$(az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id "$YO" --assignee-principal-type User \
  --role "Key Vault Secrets Officer" --scope "$KV_ID"
az role assignment create --assignee-object-id "$APP_PID" \
  --assignee-principal-type ServicePrincipal --role "Key Vault Secrets User" --scope "$KV_ID"

# -----------------------------------------------------------------------------
# Bloque 5. Carga de secretos, de a uno, con infra/azure/cargar-secreto.sh:
#   bash infra/azure/cargar-secreto.sh             # estado: cuáles faltan
#   bash infra/azure/cargar-secreto.sh <NOMBRE>    # carga uno
# BETTER-AUTH-SECRET lo genera el script: las sesiones de Vercel no pasan a Azure.
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# Bloque 6. Configuración de la app.
#   - Secretos: referencias al Key Vault (App Service los resuelve con la
#     identidad; el valor nunca queda en la configuración).
#   - DATABASE_URL sin contraseña: usuario = identidad de la app, DB_AUTH=entra.
#   - BETTER_AUTH_URL: provisional hasta tener dominio (se cambia en el corte).
# -----------------------------------------------------------------------------
ref() { echo "@Microsoft.KeyVault(VaultName=$KV;SecretName=$1)"; }

az webapp config appsettings set -g "$RG" -n "$APP" -o none --settings \
  WEBSITES_PORT=3000 \
  WEBSITES_ENABLE_APP_SERVICE_STORAGE=false \
  DB_AUTH=entra \
  "DATABASE_URL=postgresql://$APP@pg-fodebax.postgres.database.azure.com:5432/crm?sslmode=require" \
  BETTER_AUTH_URL=https://crm-wantnget.canadacentral.cloudapp.azure.com \
  "BETTER_AUTH_SECRET=$(ref BETTER-AUTH-SECRET)" \
  "SENDGRID_API_KEY=$(ref SENDGRID-API-KEY)" \
  "SENDGRID_INBOUND_TOKEN=$(ref SENDGRID-INBOUND-TOKEN)" \
  "API_KEY_TRUORA=$(ref API-KEY-TRUORA)" \
  "TRUORA_WEBHOOK_SIGNING_KEY=$(ref TRUORA-WEBHOOK-SIGNING-KEY)" \
  "TWILIO_AUTH_TOKEN=$(ref TWILIO-AUTH-TOKEN)" \
  "TWILIO_API_KEY_SECRET=$(ref TWILIO-API-KEY-SECRET)"

# Valores que no son secretos (ids, remitentes, URLs de API): de a uno con
# infra/azure/cargar-config.sh (sin argumentos muestra cuáles faltan).
# TWILIO_WHATSAPP_FROM no se carga: el código no la usa (WhatsApp va por Truora).

# -----------------------------------------------------------------------------
# Bloque 7. Logs del contenedor a Log Analytics (el de Fodebax). Con la app
# sin acceso público no hay "log stream": aquí se ve el arranque y las
# migraciones. Solo se le agrega una fuente; el workspace no cambia.
# -----------------------------------------------------------------------------
LOG_ID=$(az monitor log-analytics workspace show -g "$RG" -n "$LOG_WS" --query id -o tsv)
az monitor diagnostic-settings create --name diag-crm-web --resource "$APP_ID" \
  --workspace "$LOG_ID" --logs '[
    {"category": "AppServiceConsoleLogs",  "enabled": true},
    {"category": "AppServiceHTTPLogs",     "enabled": true},
    {"category": "AppServicePlatformLogs", "enabled": true}
  ]'

# -----------------------------------------------------------------------------
# Bloque 8. Identidad para GitHub Actions (OIDC). Sin claves guardadas en
# GitHub: Entra confía solo en los tokens del environment "produccion" del
# repo. Permisos mínimos: subir imágenes al ACR y actualizar esta web app.
# -----------------------------------------------------------------------------
az identity create -g "$RG" -n "$ID_GITHUB" -l "$LOC" --tags "${TAGS[@]}"
GH_PID=$(az identity show -g "$RG" -n "$ID_GITHUB" --query principalId -o tsv)
GH_CLIENT=$(az identity show -g "$RG" -n "$ID_GITHUB" --query clientId -o tsv)

az identity federated-credential create -g "$RG" --identity-name "$ID_GITHUB" \
  --name github-produccion \
  --issuer https://token.actions.githubusercontent.com \
  --subject "repo:$REPO:environment:$GH_ENV" \
  --audiences api://AzureADTokenExchange

az role assignment create --assignee-object-id "$GH_PID" \
  --assignee-principal-type ServicePrincipal --role AcrPush --scope "$ACR_ID"
az role assignment create --assignee-object-id "$GH_PID" \
  --assignee-principal-type ServicePrincipal --role "Website Contributor" --scope "$APP_ID"

echo
echo "Variables para el environment '$GH_ENV' en GitHub (Settings → Environments):"
echo "  AZURE_CLIENT_ID       = $GH_CLIENT"
echo "  AZURE_TENANT_ID       = $(az account show --query tenantId -o tsv)"
echo "  AZURE_SUBSCRIPTION_ID = $SUB"
echo "  NEXT_PUBLIC_APP_URL   = https://crm-wantnget.canadacentral.cloudapp.azure.com"
