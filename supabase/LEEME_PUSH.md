# Notificaciones push (pasos, una sola vez)

1. Supabase > SQL Editor: pega todo `todo.sql` y Run.
2. Firebase > Configuración del proyecto > Cuentas de servicio > "Generar nueva clave privada". Baja un .json
   SECRETO. No lo subas a GitHub ni se lo mandes a nadie.
3. Supabase > Edge Functions > función `enviar-push`: pega el código de `supabase/functions/enviar-push/index.ts`
   y Deploy. Apaga "Verify JWT".
4. Edge Functions > Secrets: `FIREBASE_SERVICE_ACCOUNT` (todo el contenido del .json) y `WEBHOOK_SECRETO` (contraseña inventada).
5. Database > Webhooks: crea DOS webhooks hacia la función `enviar-push`, ambos con el header `x-secreto`:
   - tabla `privados`, evento INSERT
   - tabla `mensajes`, evento INSERT (chat general; cada persona lo prende en Ajustes > Avisarme, viene apagado)
6. Si no llega nada: Edge Functions > enviar-push > Logs (ahí salen los errores) y Table Editor > tokens_push
   (debe haber una fila por celular).

## Aviso directo desde el celular (version 0.1.52 en adelante)
Los webhooks de la base de datos se estaban pasando de tiempo (Timeout 5000 ms). Ahora la app de quien manda el
mensaje llama directo a `enviar-push` justo despues de enviarlo (modo "celular": la funcion comprueba que quien llama
es el autor del mensaje, con su sesion). Hay que volver a pegar el codigo de `index.ts` y hacer Deploy
(con "Verify JWT" apagado). El webhook `notificar_privado` puede quedarse o borrarse: si el mensaje ya se marco
como entregado, no se manda doble.
