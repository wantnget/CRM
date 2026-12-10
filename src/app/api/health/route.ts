import { connection, NextResponse } from "next/server";
import { prisma } from "@/lib/prisma";

/**
 * Health check para Azure App Service (Configuración → Health check).
 *
 * Además de que el servidor responda, comprueba la base: es la forma de ver
 * enseguida si la identidad administrada perdió el acceso a PostgreSQL. No
 * devuelve detalles del error, solo el estado; el detalle queda en los logs.
 */
export async function GET() {
  // Nunca se prerenderiza en el build: tiene que mirar la base en cada visita.
  await connection();
  try {
    await prisma.$queryRaw`SELECT 1`;
    return NextResponse.json({ ok: true });
  } catch (error) {
    console.error("[health] la base no responde", error);
    return NextResponse.json({ ok: false }, { status: 503 });
  }
}
