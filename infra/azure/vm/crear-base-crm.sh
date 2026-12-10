#!/usr/bin/env bash
# =============================================================================
# Se ejecuta DENTRO de vm-fodebax-admin (vía Run Command), no en tu equipo.
#
# Crea en pg-fodebax la base `crm` y el usuario de la web app, sin tocar la
# base `motor` ni la configuración del servidor. Se puede correr más de una
# vez: lo que ya existe se salta.
#
# Recibe por variable de entorno (parámetro protegido de Run Command):
#   PGPASSWORD  token de Entra de un miembro de pg-admins-motores (~1 h)
# =============================================================================
set -euo pipefail

export PGHOST="pg-fodebax.postgres.database.azure.com"
export PGPORT=5432
export PGUSER="pg-admins-motores"   # con administrador de grupo se entra con el nombre del grupo
export PGSSLMODE=require
APP="crm-web-prod"
APP_OID="167728a4-4128-4870-addf-c0a49f68832d"   # principalId de la identidad de la web app

[[ -n "${PGPASSWORD:-}" ]] || { echo "ERROR: falta PGPASSWORD (token)"; exit 1; }

echo "== DNS: $PGHOST -> $(getent hosts "$PGHOST" | awk '{print $1}')"

if ! command -v psql >/dev/null; then
  echo "== Instalando cliente de PostgreSQL"
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq postgresql-client >/dev/null
fi
psql --version

# --- 1) Base y usuario: se crean desde la base `postgres` ---------------------
psql -d postgres -v ON_ERROR_STOP=1 -q <<SQL
SELECT 'CREATE DATABASE crm'
 WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'crm')\gexec

-- Usuario de Entra atado al objectId de la identidad (no solo al nombre).
-- Argumentos: nombre, oid, tipo, es_admin, es_mfa.
SELECT format('SELECT * FROM pgaadauth_create_principal_with_oid(%L, %L, %L, false, false)',
              '$APP', '$APP_OID', 'service')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '$APP')\gexec

-- Nadie más (p. ej. los usuarios de los motores) puede conectarse a crm.
REVOKE CONNECT, TEMPORARY ON DATABASE crm FROM PUBLIC;
GRANT  CONNECT, TEMPORARY ON DATABASE crm TO "$APP";
SQL

# --- 2) Permisos dentro de `crm`: la app crea sus tablas con las migraciones --
psql -d crm -v ON_ERROR_STOP=1 -q <<SQL
GRANT USAGE, CREATE ON SCHEMA public TO "$APP";
SQL

# --- 3) Verificación ----------------------------------------------------------
echo "== Bases"
psql -d postgres -At -c "SELECT datname FROM pg_database WHERE datname IN ('crm','motor') ORDER BY 1"
echo "== Usuario de la app (rol de Entra)"
psql -d postgres -At -c "SELECT rolname, rolcanlogin FROM pg_roles WHERE rolname = '$APP'"
echo "== Permisos sobre la base crm"
psql -d postgres -At -c "SELECT datacl FROM pg_database WHERE datname = 'crm'"
echo "== Permisos sobre el esquema public de crm"
psql -d crm -At -c "SELECT nspacl FROM pg_namespace WHERE nspname = 'public'"
echo "== LISTO"
