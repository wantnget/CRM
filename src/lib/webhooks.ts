import "server-only";
import { timingSafeEqual } from "node:crypto";

/**
 * Utilidades compartidas por los webhooks entrantes (Truora, SendGrid, Twilio).
 *
 * Los webhooks fallan cerrados: si falta el secreto con el que se verifica al
 * proveedor, se rechaza la petición. Para probar en local sin secretos hay que
 * pedirlo de forma explícita con `WEBHOOKS_SIN_FIRMA=true`, variable que nunca
 * debe existir en Azure.
 */
export function verificacionDesactivada(): boolean {
  return process.env.WEBHOOKS_SIN_FIRMA === "true";
}

/** Comparación en tiempo constante, para que la respuesta no filtre el secreto. */
export function igualesSeguro(a: string, b: string): boolean {
  const bufA = Buffer.from(a);
  const bufB = Buffer.from(b);
  return bufA.length === bufB.length && timingSafeEqual(bufA, bufB);
}

/**
 * URL pública con la que el proveedor llamó al webhook. Detrás del proxy de
 * Azure `request.url` es la interna, y la firma de Twilio se calcula sobre la
 * pública, así que se arma desde BETTER_AUTH_URL.
 */
export function urlPublica(ruta: string): string | null {
  const base = process.env.BETTER_AUTH_URL;
  return base ? new URL(ruta, base).toString() : null;
}
