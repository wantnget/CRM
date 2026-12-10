import { PrismaPg } from "@prisma/adapter-pg";
import type { PoolConfig } from "pg";
import { PrismaClient } from "@/generated/prisma/client";
import { tokenPostgresEntra } from "@/lib/token-entra";

const globalForPrisma = globalThis as unknown as {
  prisma: PrismaClient | undefined;
};

/**
 * Configuración del pool de conexiones.
 *
 * Con `DB_AUTH=entra` (Azure) la base no acepta contraseñas: cada conexión
 * nueva se autentica con un token de Microsoft Entra que se pide con la
 * identidad administrada de la web app. `pg` admite que `password` sea una
 * función async, y la llama al abrir cada conexión; así un token vencido nunca
 * se reutiliza. Las conexiones ya abiertas siguen vivas aunque el token venza:
 * Postgres solo lo valida al autenticar.
 *
 * Ojo: en ese modo no se puede pasar `connectionString`. `pg` lo parsea y, si
 * la URL no trae contraseña, deja `password: ""` encima de la función. Por eso
 * se separa la URL en sus partes.
 *
 * Sin `DB_AUTH` (local, Neon) se usa la URL tal cual, con su contraseña.
 */
function configuracionPool(): PoolConfig {
  const url = process.env.DATABASE_URL;

  if (process.env.DB_AUTH !== "entra" || !url) {
    return { connectionString: url };
  }

  const partes = new URL(url);
  return {
    host: partes.hostname,
    port: partes.port ? Number(partes.port) : 5432,
    user: decodeURIComponent(partes.username),
    database: decodeURIComponent(partes.pathname.replace(/^\//, "")),
    password: tokenPostgresEntra,
    // Azure Database for PostgreSQL exige TLS. Su certificado lo firma una CA
    // pública (DigiCert / Microsoft) que Node ya trae, así que se verifica.
    ssl: { rejectUnauthorized: true },
  };
}

const adapter = new PrismaPg(configuracionPool());

export const prisma =
  globalForPrisma.prisma ?? new PrismaClient({ adapter });

if (process.env.NODE_ENV !== "production") {
  globalForPrisma.prisma = prisma;
}
