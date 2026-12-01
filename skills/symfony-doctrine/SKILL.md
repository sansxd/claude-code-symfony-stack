---
name: symfony-doctrine
description: "Doctrine ORM/DBAL en Symfony: entidades, relaciones, repositorios, DQL/QueryBuilder, N+1, queries lentas, EXPLAIN e índices, paginación, procesos masivos, transacciones, bloqueos, migraciones y refactor de queries. Úsalo al crear o cambiar una entidad o consulta, ante 'query lenta', 'N+1', 'migración', 'índice', 'paginar', 'proceso masivo', o al refactorizar una consulta existente."
---

# Doctrine — consultas, rendimiento y datos

Skill de **cómo trabajar la persistencia**. Las reglas base (DQL con parámetros ligados, enums nativos, repositorios por intención, migraciones nunca editadas a mano) están en `rules/php/symfony.md`; aquí no se repiten. Para revisar una migración usa el checklist de `rules/php/messenger-migrations.md`.

## Primer paso — siempre

```bash
composer show doctrine/orm doctrine/dbal doctrine/doctrine-migrations-bundle | grep -E '^(name|versions)'
php bin/console doctrine:mapping:info          # entidades registradas
php bin/console doctrine:schema:validate       # mapeo vs BD: debe estar en sync antes de tocar nada
```

Confirma también el motor y su versión (`SELECT VERSION();`): `EXPLAIN ANALYZE` y varias optimizaciones dependen de ella.

## Qué cambia según la versión

| Tema | ORM 2.x | ORM 3.x |
|---|---|---|
| `EntityManager::transactional()` | deprecado desde 2.10 | usa `wrapInTransaction()` |
| `Paginator` | vigente | vigente en 3.0-3.6; **deprecado desde 3.7** a favor de `OffsetPaginator` (`Window` + `WindowPage`) |
| `PARTIAL` en DQL | permitido | no existe en 3.0-3.1; vuelve en 3.2 **solo con hidratación de arrays** |
| `getPartialReference()` | existe | eliminado |

Datos verificados contra la documentación de Doctrine ORM 3.8. No uses lo de la columna derecha en un proyecto que corre 2.x ni al revés.

## Consultas

- **Repositorio con métodos por intención** (`findActiveForUser`, `countOverdue`). El `QueryBuilder` no vive en controladores ni servicios.
- **Reportes y listados grandes: no hidrates entidades.** `getArrayResult()` o DBAL (`$connection->fetchAllAssociative()`) con solo las columnas necesarias; hidratar 50 000 entidades para mostrar tres campos es el origen típico de memoria agotada.
- **Selecciona solo lo que usas:** un DTO con `SELECT NEW App\Dto\X(...)` o campos sueltos en arrays; `PARTIAL` depende de la versión (ver tabla).
- **Parámetros ligados siempre**, también en `IN (:ids)` (`setParameter('ids', $ids)`), nunca interpolación.
- **Agregaciones** (`COUNT`, `SUM`) en la BD, no iterando entidades en PHP.

## N+1 — detectar y corregir

- **Detectar:** panel Doctrine del profiler (queries repetidas con distinto id) o, en un test funcional, contar queries antes y después de la acción.
- **Corregir:** `JOIN` explícito con `addSelect` para las relaciones que se usan en el listado:

```php
$qb = $this->createQueryBuilder('o')
    ->addSelect('c', 'i')
    ->join('o.customer', 'c')
    ->leftJoin('o.items', 'i')
    ->where('o.status = :status')
    ->setParameter('status', OrderStatus::Pending);
```

- `fetch: EAGER` solo cuando **siempre** se necesita el dato asociado; EAGER global esconde el problema en vez de resolverlo.

## Paginación

- Con un `JOIN` a colección (to-many), el `LIMIT` de la BD corta filas, no entidades: nunca `setMaxResults` directo. El paginador de Doctrine lo resuelve con una consulta de conteo, una de ids de la página y una `WHERE IN`. **Qué clase usar depende de la versión de `doctrine/orm`** (confírmala con `composer show doctrine/orm`):
  - **ORM 2.x y 3.0-3.6:** `Doctrine\ORM\Tools\Pagination\Paginator` con `fetchJoinCollection: true`. Es la API vigente; `OffsetPaginator` no existe en estas versiones, no la uses.
  - **ORM ≥ 3.7:** `Paginator` está deprecado; usa `OffsetPaginator`. El desplazamiento y el máximo se pasan juntos como un `Window` a `paginate()`, que devuelve un `WindowPage` inmutable e iterable, y `getTotalCount()` da solo el total sin traer filas. Antes de escribir el código, confirma la firma exacta en la documentación de la versión instalada.
  - En un proyecto que ya usa `Paginator` en ORM 2.x, déjalo: no lo migres.
- Si el `JOIN` es solo to-one, `fetchJoinCollection: false` o la pista `HINT_ENABLE_DISTINCT` evitan el `DISTINCT` y cuestan menos.
- El conteo con agregaciones en la query puede dar resultados erróneos con `fetchJoinCollection: true`; revísalo con datos reales.
- Para colecciones enormes prefiere paginación por cursor (`WHERE id > :last ORDER BY id LIMIT n`) sobre `OFFSET` profundo.

## Rendimiento en MySQL 8

```sql
EXPLAIN ANALYZE SELECT ...;   -- tiempo real por nodo; EXPLAIN a secas solo estima
```

- Busca `type: ALL` (escaneo completo) sobre tablas grandes y `Using filesort`/`Using temporary` en consultas frecuentes.
- **Índice compuesto en el orden del uso:** igualdad primero, luego rango, luego `ORDER BY`. Un índice por columna suelta no sustituye al compuesto.
- **No apliques funciones a la columna indexada** (`WHERE DATE(created_at) = ...`, `LOWER(col)`): rompe el índice; usa rangos (`created_at >= :from AND created_at < :to`).
- Cada índice nuevo es costo de escritura: justifícalo con la consulta que lo usa.

## Procesos masivos

- **Lectura:** `$query->toIterable()` en vez de `getResult()`. No sirve con consultas que hacen fetch-join de colecciones, y algunos clientes pueden bufferizar todo el resultado.
- **Escritura por lotes:** `persist`/`remove` y cada N (20-100) `flush()` + `clear()`; un `flush()` final después del loop. Tras `clear()` las entidades quedan desconectadas: no sigas usando las que cargaste antes.
- **Actualización masiva:** un `UPDATE`/`DELETE` DQL con `WHERE` acotado es lo más eficiente; no pasa por eventos ni por el cache de identidad.
- Todo script de datos corre con `timeout` y `memory_limit` (disciplina de shell de `CLAUDE.md`).

## Transacciones y concurrencia

- `$em->wrapInTransaction(fn () => ...)`: hace `flush()` antes del commit y cierra el `EntityManager` si falla (no sigas usándolo tras la excepción). En proyectos 2.x anteriores a 2.10, `transactional()`.
- **Bloqueo optimista** para ediciones concurrentes de un mismo registro: `#[ORM\Version]` sobre una columna `integer` o `datetime` (no sobre el `#[Id]`); captura `OptimisticLockException` y pide recargar.
- **Bloqueo pesimista** (`LockMode::PESSIMISTIC_WRITE` en `find()` o `setLockMode()`) solo para secciones críticas cortas, dentro de una transacción (cuentas, stock, contadores).

## Refactor de consultas — mismos datos

Cambiar una consulta (DQL, QueryBuilder o DBAL) se valida por **resultados**, no por el texto de la query:

1. Corre la consulta vieja sobre una BD con datos reales y guarda la salida (ids ordenados, conteos, o un CSV).
2. Aplica el cambio y corre la nueva sobre **la misma BD**.
3. Compara las salidas (`diff`, conteo de filas, suma de una columna clave). Si cambió el orden, ordénalos antes de comparar.
4. Revisa los bordes: filas con relaciones nulas, duplicados por `JOIN` a colecciones, estados poco frecuentes.

Antes de escribir en una BD, confirma cuál es y respáldala.

## Migraciones — flujo

```bash
php bin/console doctrine:migrations:diff        # genera a partir del mapeo, no a mano
# revisar el SQL generado, recorrer el checklist de messenger-migrations.md
php bin/console doctrine:migrations:migrate     # solo en local; fuera de local, con confirmación explícita
php bin/console doctrine:schema:validate        # debe quedar en sync
```

Una migración ya aplicada en cualquier entorno no se edita: se genera una nueva.

## Checklist de revisión (para `adversarial`)

1. ¿Hay `QueryBuilder` o DQL fuera de un repositorio?
2. ¿Alguna query concatena input en vez de parámetros ligados?
3. ¿Un listado o plantilla recorre una relación sin `JOIN` (N+1)?
4. ¿Se hidratan entidades completas para un reporte o export grande?
5. ¿Hay `flush()` dentro de un loop sin lote ni `clear()`?
6. ¿La consulta nueva tiene el índice que necesita, o aplica funciones a columnas indexadas?
7. ¿La paginación con `JOIN` a colección usa el paginador y no `setMaxResults` directo?
8. ¿Un refactor de query trae evidencia de **mismos resultados** sobre datos reales?
9. ¿La migración fue generada con `diff` y revisada contra el checklist?
10. ¿Se usó algo exclusivo de ORM 3.x (o 2.x) en el proyecto equivocado?
