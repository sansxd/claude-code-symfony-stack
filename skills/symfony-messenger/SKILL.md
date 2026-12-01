---
name: symfony-messenger
description: "Symfony Messenger: crear mensajes y handlers async, idempotencia, reintentos, failed messages, workers y su operación. Úsalo al escribir o depurar un #[AsMessageHandler], un mensaje que se ejecuta dos veces, uno que no se procesa, una cola que se acumula, o al desplegar con workers. Para REVISAR un cambio de Messenger usa el checklist de rules/php/messenger-migrations.md; este skill cubre cómo construirlo y operarlo."
---

# Symfony Messenger — construir y operar

Complementa el checklist de revisión (`rules/php/messenger-migrations.md`: routing, retry, failure transport, serialización). Aquí no se repite: este skill responde **cómo se implementa** y **cómo se opera**.

## Primer paso — siempre

```bash
composer show symfony/messenger | grep versions
php bin/console debug:messenger            # mensajes, handlers y bus
cat config/packages/messenger.yaml         # transports, routing, retry, failure_transport
php bin/console messenger:stats            # mensajes pendientes por transport (si el transport lo soporta)
```

## Diseñar el mensaje y el handler

- Mensaje: `final readonly class` con **IDs y valores simples**, nunca una entidad (se serializa a la cola y llega desactualizada).
- Handler: `#[AsMessageHandler]` con `__invoke(Message $message)`. Solo traduce el mensaje a una llamada a un servicio; la lógica vive en el servicio.
- El handler vuelve a cargar la entidad y **decide qué hacer si ya no existe** (borrada entre el dispatch y el consumo): normalmente `return` o `UnrecoverableMessageHandlingException`, nunca dejar que explote con `null`.

## Idempotencia — cómo implementarla

Un mensaje puede entregarse más de una vez (reintento, worker caído, doble dispatch). Elige la técnica más simple que cubra el caso:

1. **Chequeo de estado en el dominio (preferida).** El handler pregunta "¿esto ya está hecho?" y sale si sí: `if ($order->isShipped()) { return; }`. Sin infraestructura extra.
2. **Restricción única en BD.** Una tabla de efectos (`email_sent`, `payment_processed`) con `UNIQUE(message_key)`; el handler inserta y captura `UniqueConstraintViolationException` como "ya procesado".
3. **Deduplicación por clave con `DeduplicateStamp`** (Symfony **7.3+**, requiere `symfony/lock`; **no existe en 6.4**):

```php
$bus->dispatch(new SyncProject($projectId), [
    new DeduplicateStamp('sync_project.'.$projectId, 3600), // TTL del lock en segundos (300 por defecto)
]);
```

Evita que el mismo mensaje se encole o procese varias veces mientras el lock vive; no reemplaza el chequeo de estado cuando el efecto externo no se puede repetir.

Efectos externos no repetibles (cobros, correos): guarda el resultado **antes** de confirmar y usa una clave de idempotencia hacia el tercero si la API la ofrece.

## Errores y reintentos

| Situación | Excepción |
|---|---|
| Dato inválido, entidad inexistente, no tiene sentido reintentar | `UnrecoverableMessageHandlingException` → va directo al failure transport |
| Fallo transitorio (timeout, 503 de un tercero) | cualquier excepción normal o `RecoverableMessageHandlingException` → aplica `retry_strategy` |

No captures `\Throwable` en el handler para "tragar" el error: el mensaje se marcaría como procesado. Si capturas, loguea y relanza.

## Tests

- Transport `in-memory://` en entorno `test` y `getSent()` para afirmar qué se despachó (ver `rules/php/testing.md`).
- El handler se prueba **como servicio**: se instancia con sus dependencias y se invoca con el mensaje; no hace falta levantar un worker.
- Casos mínimos por handler: camino feliz, **mensaje repetido** (segunda ejecución no duplica el efecto), entidad inexistente y error no recuperable.

## Operación

```bash
# consumir con límites: el worker se recicla solo y no crece sin control
timeout 3600 php bin/console messenger:consume async --limit=100 --memory-limit=256M --time-limit=3300 -vv

php bin/console messenger:stop-workers          # tras cada deploy: los workers cargan el código y el mapeo Doctrine viejos
php bin/console messenger:failed:show           # lista fallidos (agrega -vv para ver el error)
php bin/console messenger:failed:retry <id>     # reintenta uno; sin id, procesa los pendientes
php bin/console messenger:failed:remove <id>    # descarta uno que no tiene arreglo
php bin/console messenger:setup-transports      # crea tablas/colas de los transports que lo necesiten
```

- En producción el worker corre bajo un supervisor (Supervisor/systemd) que lo reinicia al terminar; `--limit`, `--memory-limit` y `--time-limit` hacen que termine limpio.
- Un transport nuevo exige su propio proceso consumidor en cada entorno; sin él los mensajes se acumulan sin error visible.
- Los failed messages se revisan con una frecuencia definida; un failure transport que nadie mira equivale a perder mensajes.
- En local y en pruebas con un worker en sesión: siempre con `timeout` y `--memory-limit` (disciplina de shell de `CLAUDE.md`).

## Diagnóstico rápido

| Síntoma | Primero revisa |
|---|---|
| El mensaje se ejecuta en el request, no en la cola | falta la línea en `routing:` |
| Se acumula en la cola y nadie lo procesa | no hay proceso `messenger:consume` para ese transport |
| Se ejecuta dos veces | reintento por excepción tardía, o dos workers sin idempotencia |
| Error de deserialización al consumir | cambió la firma del mensaje con mensajes viejos en la cola |
| El handler usa datos viejos tras un deploy | no se reiniciaron los workers (`messenger:stop-workers`) |
