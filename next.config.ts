import type { NextConfig } from "next";

/**
 * Cabeceras de seguridad fijas, para todas las rutas.
 *
 * El micrófono queda permitido para el propio origen: el softphone de Twilio
 * (Comunicación → Llamadas) lo necesita. Lo demás se bloquea.
 */
const cabecerasSeguridad = [
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  {
    key: "Permissions-Policy",
    value: "camera=(), microphone=(self), geolocation=(), payment=()",
  },
  // Solo tiene efecto sobre https; en local no hace nada.
  {
    key: "Strict-Transport-Security",
    value: "max-age=31536000; includeSubDomains",
  },
];

const nextConfig: NextConfig = {
  // Empaqueta solo lo que el servidor necesita (server.js + node_modules
  // podados) en .next/standalone. Es lo que copia el Dockerfile a la imagen
  // que corre en Azure App Service.
  output: "standalone",
  poweredByHeader: false,
  // Se carga con require de Node, sin empaquetar: desde 4.14 trae `open`, y
  // Turbopack intenta resolver como archivo la ruta de powershell.exe que ese
  // paquete arma y el build falla. El trazado de standalone lo sigue copiando.
  serverExternalPackages: ["@azure/identity"],
  async headers() {
    return [{ source: "/(.*)", headers: cabecerasSeguridad }];
  },
};

export default nextConfig;
