#!/usr/bin/env bash
# =============================================================================
# Se ejecuta DENTRO de vm-fodebax-admin (vía Run Command), no en tu equipo.
#
# Carga en la base `crm` los datos copiados de Neon. Se puede repetir (p. ej.
# el día del corte): primero vacía las tablas y después carga, todo en UNA
# transacción; si algo falla, la base queda exactamente como estaba.
#
# Recibe por variables de entorno (parámetros protegidos de Run Command):
#   PGPASSWORD  token de Entra de un miembro de pg-admins-motores (~1 h)
#   DATOS       crm-datos.sql comprimido con gzip y en base64
# =============================================================================
set -euo pipefail

export PGHOST="pg-fodebax.postgres.database.azure.com" PGPORT=5432 PGSSLMODE=require
export PGUSER="pg-admins-motores" PGDATABASE=crm
APP="crm-web-prod"
ARCHIVO=/root/crm-datos.sql

[[ -n "${PGPASSWORD:-}" ]] || { echo "ERROR: falta PGPASSWORD (token)"; exit 1; }
[[ -n "${DATOS:-}" ]]      || { echo "ERROR: falta DATOS"; exit 1; }

command -v psql >/dev/null || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq postgresql-client >/dev/null; }

# La copia vive en disco solo mientras corre este script.
umask 077
echo "$DATOS" | base64 -d | gunzip > "$ARCHIVO"
unset DATOS
echo "== Copia recibida: $(wc -c < "$ARCHIVO") bytes"

# Las tablas son de crm-web-prod (las crearon sus migraciones), así que la
# carga se hace COMO ese rol. Para poder hacer SET ROLE, el grupo admin recibe
# su membresía solo durante la carga; al salir (bien o mal) se le quita.
quitar_membresia() {
  psql -q -c "REVOKE \"$APP\" FROM \"pg-admins-motores\"" 2>/dev/null && echo "== Membresía temporal retirada"
  shred -u "$ARCHIVO" 2>/dev/null || rm -f "$ARCHIVO"
}
trap quitar_membresia EXIT
psql -v ON_ERROR_STOP=1 -q -c "GRANT \"$APP\" TO \"pg-admins-motores\""
echo "== Membresía temporal concedida"

psql -v ON_ERROR_STOP=1 --single-transaction -q -o /dev/null <<SQL
SET ROLE "$APP";
-- Vaciar todo menos el historial de migraciones (la carga se puede repetir).
SELECT 'TRUNCATE ' || string_agg(format('public.%I', tablename), ', ') || ' CASCADE'
  FROM pg_tables WHERE schemaname = 'public' AND tablename <> '_prisma_migrations'\gexec
\i $ARCHIVO
SQL
echo "== Carga confirmada (una sola transacción)"

echo "== Filas por tabla en Azure:"
psql -At -F "|" -c "
  SELECT table_name, (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM public.%I', table_name), false, true, '')))[1]::text::bigint
    FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1"
