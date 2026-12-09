#!/bin/sh
# Arranque del contenedor: migraciones y luego el servidor de Next.
#
# RUN_MIGRATIONS=false salta las migraciones (por ejemplo, para arrancar la
# imagen contra una base que se administra a mano).
set -e

if [ "${RUN_MIGRATIONS:-true}" != "false" ]; then
  node /app/docker/migrar.mjs
fi

exec node /app/server.js
