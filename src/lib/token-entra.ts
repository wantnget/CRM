// Sin `import "server-only"` a propósito: prisma/seed.ts importa lib/prisma
// con tsx, fuera de Next, y ese paquete lanzaría ahí.
import { DefaultAzureCredential, type AccessToken } from "@azure/identity";

/**
 * Token de Microsoft Entra para Azure Database for PostgreSQL.
 *
 * En App Service, `DefaultAzureCredential` usa la identidad administrada de la
 * web app; en un equipo con `az login`, la sesión de la CLI. El token dura en
 * torno a una hora: se guarda y se renueva cinco minutos antes de que venza,
 * para no pedir uno por cada conexión del pool.
 */
const ALCANCE_POSTGRES = "https://ossrdbms-aad.database.windows.net/.default";
const MARGEN_RENOVACION_MS = 5 * 60 * 1000;

let credencial: DefaultAzureCredential | null = null;
let vigente: AccessToken | null = null;
let enCurso: Promise<AccessToken> | null = null;

async function pedirToken(): Promise<AccessToken> {
  credencial ??= new DefaultAzureCredential();
  const token = await credencial.getToken(ALCANCE_POSTGRES);
  if (!token) throw new Error("Entra no devolvió un token para PostgreSQL");
  return token;
}

export async function tokenPostgresEntra(): Promise<string> {
  if (vigente && vigente.expiresOnTimestamp - Date.now() > MARGEN_RENOVACION_MS) {
    return vigente.token;
  }

  // Si el pool abre varias conexiones a la vez, comparten una sola petición.
  enCurso ??= pedirToken().finally(() => {
    enCurso = null;
  });
  vigente = await enCurso;
  return vigente.token;
}
