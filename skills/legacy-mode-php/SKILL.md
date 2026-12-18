---
name: legacy-mode-php
description: >
  Cambiar código legado PHP/Symfony con seguridad: principios de Michael Feathers
  (Working Effectively with Legacy Code) y Kent Beck (Tidy First?) — tests de
  caracterización, seams, sprout/wrap, separar commits de estructura y de
  comportamiento. Úsalo cuando el usuario corra /legacy-mode-php, o cuando un
  cambio de comportamiento toque código sin tests y además abarque 2+ métodos,
  sea un refactor, o el código no se pueda instanciar en un test (new/estáticos
  adentro). NO lo uses en fixes triviales de 1 línea, cambios de texto/CSS ni
  preguntas.
---

# legacy-mode-php

Complementa a `ub-mode-php`: ub-mode dice cómo debe quedar el código; este skill dice
cómo llegar ahí desde código legado sin romper nada. Código legado = código sin tests,
aunque sea de ayer. Todo comando largo respeta la regla 6 de `CLAUDE.md` (`timeout` +
`memory_limit`).

# El algoritmo de cambio

Ante código legado, en orden:

1. **Puntos de cambio:** identifica exactamente qué métodos vas a tocar.
2. **Puntos de test:** encuentra dónde se puede observar el efecto (valor de retorno, fila en BD, respuesta HTTP, archivo generado).
3. **Rompe dependencias:** lo mínimo para poder instanciar y llamar ese código en un test (ver *Seams*).
4. **Tests de caracterización:** fija lo que el código hace hoy.
5. **Cambia y refactoriza** con esos tests en verde.

No saltes del 1 al 5. Si el paso 3 exige un refactor grande sin red, para y propón un seam más chico.

# Tests de caracterización

Un test de caracterización documenta lo que el código **hace**, no lo que debería hacer.

* Escribe el test con un valor esperado falso, córrelo y copia el valor real del fallo.
* Si el comportamiento actual parece un bug, igual fíjalo y márcalo: `// characterization: comportamiento actual, posible bug — no corregir en este cambio`. Corregirlo es otra tarea, con su propio test.
* Cubre solo los caminos que vas a tocar, no toda la clase.
* Queries y reportes: fija los resultados reales (ids, conteos, CSV), no el texto de la query.
* Salidas grandes (CSV, HTML, PDF a texto, JSON): *golden master*, la salida actual guardada en `tests/fixtures/` y comparada completa. Si un campo varía por fecha o id autoincremental, normalízalo antes de comparar.
* Los tests de caracterización se commitean **antes** que el cambio, en su propio commit.

# Seams (puntos de corte)

Un seam es un lugar donde puedes cambiar un comportamiento en el test sin editar el código bajo prueba. En Symfony, de más a menos preferido:

* **Constructor / autowiring:** la dependencia entra por el constructor (interfaz o clase del contenedor). En el test pasas un doble.
* **Reloj:** `new \DateTime()` o `time()` dentro de la lógica → recibe `ClockInterface` si el proyecto ya tiene `symfony/clock` (en tests, `MockClock`); si no, un parámetro `\DateTimeImmutable $now`.
* **HTTP externo:** `HttpClientInterface` inyectado → `MockHttpClient` en el test.
* **Llamadas estáticas o `new` de servicios adentro:** envuélvelos en un método `protected` y, solo en el test, extiende la clase y sobrescribe ese método (*extract and override*). Es transitorio: deja marcado `// seam: mover a inyección por constructor`.
* **EntityManager usado directo para queries:** mueve la query al repositorio; el test de la lógica usa el repositorio doble y la query se prueba aparte contra la BD de test.

Al romper dependencias sin tests, **preserva firmas**: copia y pega firmas tal cual, renombra con el IDE o Rector, no "mejores" nada en el mismo paso.

# Agregar código nuevo a código legado

Cuando no puedes testear el método existente, no metas la lógica nueva adentro:

* **Sprout Method/Class:** escribe la lógica nueva en un método o clase nuevo, con TDD normal, y llámalo desde el código viejo con una línea.
* **Wrap Method:** renombra el método viejo (ej. `processLegacy()`), crea uno con el nombre original que llama al viejo y agrega el comportamiento nuevo antes o después.
* **Wrap Class (decorator):** si el comportamiento nuevo es transversal (log, auditoría, caché), decora el servicio con `#[AsDecorator]` en vez de editarlo.

El código nuevo nace testeado aunque el viejo no lo esté. Respeta la regla de `CLAUDE.md`: si el sprout queda usado en un solo lugar y es chico, que sea método privado, no clase.

# Tidy First (Kent Beck)

Ordenar es cambiar la **estructura** sin cambiar el **comportamiento**. Nunca en el mismo commit que un cambio de comportamiento.

Tidyings típicos, cada uno chico y seguro:

* Guard clauses en vez de `if` anidados.
* Borrar código muerto (verificado con búsqueda y PHPStan, no a ojo).
* Normalizar simetrías: lo mismo hecho de dos formas → una sola forma.
* Variable o constante explicativa en vez de una expresión o número mágico.
* Extraer un helper cuando aclara el cambio que viene.
* Reordenar para que se lea en el orden en que se ejecuta.
* Juntar lo que cambia junto (cohesión).

Cuándo ordenar:

* **Primero:** si hace el cambio de comportamiento más fácil o más chico. Es el caso normal.
* **Después:** si recién al terminar se ve la forma correcta.
* **Nunca / otro ticket:** si el código no se va a volver a tocar, o el ordenamiento es más grande que el cambio.

Commits: `refactor:`/tidy (estructura) y el cambio de comportamiento van separados. El commit de estructura no modifica tests de comportamiento y la suite filtrada sigue verde antes y después.

# Entender antes de cambiar

* **Scratch refactoring:** para entender un método enredado, refactorízalo a lo bruto sin tests, aprende, y descarta esos cambios propios (`git restore <archivo>` solo sobre lo que editaste tú). Nunca se commitea.
* **Effect sketch:** antes de cambiar una variable o método, lista qué lee de él y qué se ve afectado (grep de usos, Twig incluido). Ahí van los tests de caracterización.

# Cierre

Antes de dar la tarea por terminada:

* [ ] Los caminos tocados tienen test de caracterización o test nuevo, commiteado antes del cambio.
* [ ] Los commits de estructura y de comportamiento están separados.
* [ ] Los seams transitorios quedaron marcados con `// seam:`.
* [ ] Los bugs encontrados y fijados como `// characterization:` quedaron anotados para el usuario (no corregidos en silencio).
* [ ] Lo de `ub-mode-php` (CRAP, duplicación) aplica al código nuevo o tocado, no a todo el archivo legado.
