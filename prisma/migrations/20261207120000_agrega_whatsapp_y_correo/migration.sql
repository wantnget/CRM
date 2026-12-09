-- CreateEnum
CREATE TYPE "EstadoMensaje" AS ENUM ('PENDIENTE', 'ENVIADO', 'ENTREGADO', 'LEIDO', 'FALLIDO');

-- AlterTable
ALTER TABLE "gestion" ADD COLUMN     "asunto" VARCHAR(200),
ADD COLUMN     "eliminado_at" TIMESTAMPTZ(6),
ADD COLUMN     "eliminado_by" UUID;

-- CreateTable
CREATE TABLE "conversacion" (
    "id" UUID NOT NULL,
    "compania_id" UUID NOT NULL,
    "asociado_id" UUID NOT NULL,
    "gestor_id" UUID NOT NULL,
    "truora_chat_id" VARCHAR(60),
    "ventana_expira_at" TIMESTAMPTZ(6),
    "ultimo_mensaje_at" TIMESTAMPTZ(6),
    "no_leidos" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_by" UUID NOT NULL,
    "updated_at" TIMESTAMPTZ(6),

    CONSTRAINT "conversacion_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "mensaje" (
    "id" UUID NOT NULL,
    "compania_id" UUID NOT NULL,
    "conversacion_id" UUID NOT NULL,
    "direccion" "DireccionComunicacion" NOT NULL,
    "cuerpo" TEXT NOT NULL,
    "estado" "EstadoMensaje" NOT NULL DEFAULT 'ENVIADO',
    "truora_message_id" VARCHAR(120),
    "gestor_id" UUID,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "mensaje_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "conversacion_truora_chat_id_key" ON "conversacion"("truora_chat_id");

-- CreateIndex
CREATE INDEX "conversacion_compania_id_gestor_id_ultimo_mensaje_at_idx" ON "conversacion"("compania_id", "gestor_id", "ultimo_mensaje_at");

-- CreateIndex
CREATE UNIQUE INDEX "conversacion_asociado_id_gestor_id_key" ON "conversacion"("asociado_id", "gestor_id");

-- CreateIndex
CREATE UNIQUE INDEX "mensaje_truora_message_id_key" ON "mensaje"("truora_message_id");

-- CreateIndex
CREATE INDEX "mensaje_conversacion_id_created_at_idx" ON "mensaje"("conversacion_id", "created_at");

-- AddForeignKey
ALTER TABLE "conversacion" ADD CONSTRAINT "conversacion_compania_id_fkey" FOREIGN KEY ("compania_id") REFERENCES "compania"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "conversacion" ADD CONSTRAINT "conversacion_asociado_id_fkey" FOREIGN KEY ("asociado_id") REFERENCES "asociado"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "conversacion" ADD CONSTRAINT "conversacion_gestor_id_fkey" FOREIGN KEY ("gestor_id") REFERENCES "usuario"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "mensaje" ADD CONSTRAINT "mensaje_compania_id_fkey" FOREIGN KEY ("compania_id") REFERENCES "compania"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "mensaje" ADD CONSTRAINT "mensaje_conversacion_id_fkey" FOREIGN KEY ("conversacion_id") REFERENCES "conversacion"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "mensaje" ADD CONSTRAINT "mensaje_gestor_id_fkey" FOREIGN KEY ("gestor_id") REFERENCES "usuario"("id") ON DELETE SET NULL ON UPDATE CASCADE;

