# Notificaciones push de mensajes privados (pasos, una sola vez)

1. Supabase > SQL Editor: pega todo `todo.sql` y Run (crea la tabla de tokens).
2. Firebase > Configuración del proyecto > Cuentas de servicio > "Generar nueva clave privada". Baja un .json
   SECRETO. No lo subas a GitHub ni se lo mandes a nadie.
3. Supabase > Edge Functions > "Deploy a new function" > nómbrala `enviar-push` > pega el código de
   `supabase/functions/enviar-push/index.ts` > Deploy. Desactiva "Verify JWT" en esa función.
4. Supabase > Edge Functions > Secrets: agrega
   - `FIREBASE_SERVICE_ACCOUNT` = abre el .json con el Bloc de notas, copia TODO y pégalo.
   - `WEBHOOK_SECRETO` = una contraseña inventada (ej. 20 letras al azar).
5. Supabase > Database > Webhooks > Create: tabla `privados`, evento INSERT, tipo "Supabase Edge Functions",
   función `enviar-push`, y agrega un header `x-secreto` con el mismo valor de WEBHOOK_SECRETO.
6. Prueba: con dos cuentas, manda un privado con la app cerrada en el otro celular.
