import { NextResponse } from "next/server";
import twilio from "twilio";
import { twimlLlamada } from "@/lib/twilio";
import { urlPublica, verificacionDesactivada } from "@/lib/webhooks";

const RUTA = "/api/voz/twiml";

/**
 * Webhook que Twilio invoca cuando el softphone hace `device.connect()` (la
 * TwiML Application configurada en TWILIO_TWIML_APP_SID apunta acá). No lleva
 * sesión de la app: Twilio es quien llama a esta ruta, no el navegador del
 * gestor. Por eso se verifica la cabecera X-Twilio-Signature, que Twilio firma
 * con el Auth Token sobre la URL pública y los campos del formulario.
 *
 * El número real del asociado viaja como parámetro custom de `connect()`
 * (`params: { To: ... }`), y Twilio lo reenvía acá como campo del form-urlencoded.
 */
export async function POST(request: Request) {
  const datos = await request.formData();
  const parametros: Record<string, string> = {};
  for (const [clave, valor] of datos.entries()) {
    if (typeof valor === "string") parametros[clave] = valor;
  }

  if (!firmaValida(request, parametros)) {
    console.warn("[voz/twiml] firma de Twilio inválida o ausente");
    return new NextResponse("No autorizado", { status: 403 });
  }

  const destino = parametros.To;
  if (!destino) {
    return new NextResponse("Falta el parámetro To", { status: 400 });
  }

  const twiml = twimlLlamada(destino);

  return new NextResponse(twiml, {
    headers: { "content-type": "text/xml" },
  });
}

function firmaValida(
  request: Request,
  parametros: Record<string, string>,
): boolean {
  const authToken = process.env.TWILIO_AUTH_TOKEN;
  const url = urlPublica(RUTA);

  if (!authToken || !url) {
    if (verificacionDesactivada()) return true;
    console.error("[voz/twiml] falta TWILIO_AUTH_TOKEN o BETTER_AUTH_URL");
    return false;
  }

  const firma = request.headers.get("x-twilio-signature") ?? "";
  return twilio.validateRequest(authToken, firma, url, parametros);
}
