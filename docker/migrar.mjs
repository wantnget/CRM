// Aplica las migraciones pendientes de Prisma antes de arrancar la app.
//
// Corre dentro del contenedor (lo llama docker/entrypoint.sh). Se hace al
// arrancar y no desde GitHub Actions porque en Azure la base solo es alcanzable
// por la red privada, y el runner de GitHub no está en ella.
//
// Con DB_AUTH=entra la base no acepta contraseñas: se pide un token de Entra
// con la identidad administrada de la web app y se pone como contraseña en la
// URL que recibe la CLI de Prisma. El token dura cerca de una hora, de sobra
// para `migrate deploy`.
//
// Si una migración falla, el proceso termina con error y el contenedor no
// arranca: es preferible a servir la app contra un esquema a medias.

import { spawnSync } from "node:child_process";

const ALCANCE_POSTGRES = "https://ossrdbms-aad.database.windows.net/.default";

async function urlConToken(url) {
  // Se importa aquí para no cargar @azure/identity cuando no hace falta (local).
  const { DefaultAzureCredential } = await import("@azure/identity");
  const token = await new DefaultAzureCredential().getToken(ALCANCE_POSTGRES);
  if (!token) throw new Error("Entra no devolvió un token para PostgreSQL");

  const partes = new URL(url);
  partes.password = token.token;
  if (!partes.searchParams.has("sslmode")) partes.searchParams.set("sslmode", "require");
  return partes.toString();
}

async function main() {
  const url = process.env.DATABASE_URL;
  if (!url) {
    console.error("[migrar] falta DATABASE_URL");
    process.exit(1);
  }

  const env = { ...process.env };
  if (process.env.DB_AUTH === "entra") {
    env.DATABASE_URL = await urlConToken(url);
    console.log("[migrar] token de Entra obtenido");
  }

  console.log("[migrar] prisma migrate deploy");
  const resultado = spawnSync(
    process.execPath,
    ["node_modules/prisma/build/index.js", "migrate", "deploy"],
    { cwd: "/app/migrador", env, stdio: "inherit" },
  );

  if (resultado.status !== 0) {
    console.error(`[migrar] falló (código ${resultado.status})`);
    process.exit(resultado.status ?? 1);
  }
  console.log("[migrar] esquema al día");
}

main().catch((error) => {
  // Solo el mensaje: el error de Entra puede traer detalles del entorno.
  console.error("[migrar] error:", error?.message ?? error);
  process.exit(1);
});
