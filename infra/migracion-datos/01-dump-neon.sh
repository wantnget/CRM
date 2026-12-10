#!/usr/bin/env bash
# =============================================================================
# Paso 1 de la migración de datos: copia de SOLO LOS DATOS de Neon (CRM_WANT).
#
# El esquema no se copia: en Azure lo crean las migraciones de Prisma al
# arrancar la app (ya están aplicadas en la base `crm`).
#
# - Usa pg_dump 18 dentro de Docker (Neon es Postgres 18; pg_dump debe ser de
#   la misma versión o mayor). No hace falta instalar nada.
# - La URL de Neon se pide a ciegas: no queda en pantalla, historial ni disco.
# - La copia queda FUERA del repo, en ~/crm-migracion. Tiene datos personales
#   de asociados: no subirla a ningún lado, no adjuntarla, y borrarla al
#   terminar la migración.
#
# Uso (Git Bash, desde la raíz del repo, con Docker Desktop abierto):
#   bash infra/migracion-datos/01-dump-neon.sh
# =============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

DIR="$HOME/crm-migracion"
mkdir -p "$DIR"
DIR_WIN=$(cygpath -w "$DIR")

echo "Neon → proyecto → Connect → base CRM_WANT, conexión DIRECTA (sin '-pooler' en el host)."
read -rsp "Cadena de conexión de Neon (no se verá): " NEON_URL; echo
[[ "$NEON_URL" == postgres* ]] || { echo "No parece una URL de Postgres." >&2; exit 1; }
export NEON_URL

docker run --rm -e NEON_URL -v "$DIR_WIN:/out" postgres:18 bash -c '
  set -euo pipefail
  echo "== Versión del servidor Neon: $(psql "$NEON_URL" -Atc "show server_version")"

  # Conteo de filas por tabla, para comparar después de cargar (sin datos).
  psql "$NEON_URL" -At -F "|" -o /out/conteos-neon.txt -c "
    SELECT table_name,
           (xpath(\$\$/row/c/text()\$\$, query_to_xml(format(\$\$SELECT count(*) AS c FROM public.%I\$\$, table_name), false, true, \$\$\$\$)))[1]::text::bigint
      FROM information_schema.tables
     WHERE table_schema = \$\$public\$\$ AND table_type = \$\$BASE TABLE\$\$
     ORDER BY 1"

  # Solo datos. Se excluye:
  #  - _prisma_migrations: Azure ya tiene su propio historial de migraciones.
  #  - verification: códigos OTP temporales, no sirven en otro servidor.
  pg_dump "$NEON_URL" --data-only --no-owner --no-privileges --schema=public \
    --exclude-table-data=_prisma_migrations --exclude-table-data=verification \
    -f /out/crm-datos.sql

  # pg_dump 18 escribe un parámetro que Postgres 16 no conoce.
  sed -i "/^SET transaction_timeout/d" /out/crm-datos.sql
'
unset NEON_URL

echo
echo "== Listo, en $DIR"
ls -lh "$DIR"
echo "== Filas por tabla en Neon:"
column -t -s '|' "$DIR/conteos-neon.txt" 2>/dev/null || cat "$DIR/conteos-neon.txt"
