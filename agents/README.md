# Grupo de Expertos — Roster Symfony/PHP/Twig/JS

Roster enfocado exclusivamente en el stack **Symfony 6.4/7.4/8.x · PHP 8.3/8.4 · Twig · JavaScript** — 7 agentes, todos de ámbito PHP.

**Soporte dual de versión:** `backend-expert` detecta con `composer show symfony/framework-bundle` si el proyecto corre 6.4 (LTS, PHP 8.3+), 7.4 (LTS, PHP 8.2+) u 8.x (PHP 8.4 obligatorio, deprecaciones de 7.x removidas, componentes nuevos `ObjectMapper`/`JsonStreamer`/`JsonPath`). Detalle completo en `~/.claude/rules/php/symfony.md`.

## Roster (7 expertos)

| Agente | Modelo | maxTurns | Dominio |
|---|---|---|---|
| **architect** | opus | 12 | Orquestación, descomposición en task-briefs, ruteo — nunca código |
| **backend-expert** | sonnet | 20 | Controladores, servicios, Security, Messenger, consola |
| **doctrine-expert** | sonnet | 20 | Entidades, repositorios, queries Doctrine ORM/DBAL, migraciones, rendimiento de consultas |
| **test-writer** | sonnet | 15 | Test PHPUnit en rojo separado (permisos, contrato público, refactor con mismos resultados), solo `tests/**` |
| **frontend-expert** | sonnet | 20 | Twig, Symfony UX (Stimulus/Turbo/Live Components), Webpack Encore/AssetMapper, JS, CSS |
| **adversarial** | opus | 20 | Ataque de diseño, OWASP + secretos, diagnóstico de solo lectura |
| **validate** | haiku | 8 | Gate PHPStan/PHP-CS-Fixer/PHPUnit/lint al cierre, antes del push |

## Descripciones

### architect
Orquestador del Grupo de Expertos. Descompone el trabajo en task-briefs seguros para DAG, rutea al experto correcto, nunca escribe código de implementación. Úsalo cuando la tarea toque 3+ archivos, cruce backend y frontend, o requiera decisiones de diseño.

### backend-expert
Symfony 6.4/7.4/8 · PHP 8.3/8.4 — controladores, servicios, Security (voters/firewalls), Messenger, Forms/Validator, comandos de consola. Entidades, queries y migraciones son de `doctrine-expert`.

### doctrine-expert
Persistencia Doctrine ORM/DBAL sobre MySQL 8 — entidades, repositorios, queries DQL/DBAL, migraciones, N+1, índices y procesos masivos. Usa el skill `symfony-doctrine`. Su entrega exige evidencia de validación (`schema:validate` y comparación de resultados antes/después).

### test-writer
Escribe el test PHPUnit en rojo a partir del contrato del task-brief (voters con matriz atributo × usuario, rutas con 403, handlers con mensaje repetido, repositorios), verifica que falla **por la razón correcta** y comitea solo el test. Se usa solo cuando la tarea toca permisos o seguridad, cambia un contrato público o es un refactor con mismos resultados; en el resto el implementador escribe el suyo. Nunca toca `src/`, `templates/` ni `migrations/`.

### frontend-expert
Twig, Symfony UX (Stimulus + Turbo + Live Components), Webpack Encore o AssetMapper (el que el proyecto ya use), JavaScript vanilla, CSS. Dueño de toda evidencia visual de cierre de sprint. En Live Components, la lógica de negocio se delega a `backend-expert` — el componente solo consume servicios.

### adversarial
Revisor adversarial — ataca cada decisión de diseño, corre escaneo OWASP + secretos, diagnóstico de solo lectura. Úsalo en sprints: después de que `architect` diseña, antes de codear, sobre el diff de una tarea solo si toca seguridad/migraciones o tiene dependientes, y siempre sobre el diff final de la rama. En fixes chicos, solo si tocan seguridad. También para diagnóstico de solo lectura de bugs no obvios.

### validate
Gate mecánico de validación al cierre de la tarea o sprint (antes del push, no por commit): `composer validate`, `lint:yaml`, `lint:twig`, `lint:container`, PHPStan, PHP-CS-Fixer, PHPUnit, build de assets. Bloquea en el primer fallo.

## Estructura del cartucho (8 secciones)

Cada cartucho sigue esta plantilla:

1. ROL — identidad distintiva (2-3 líneas)
2. PROTOCOLO DE HIDRATACIÓN — archivos que debe leer antes de responder
3. PATRONES DE DOMINIO — fragmentos canónicos + ejemplos positivos
4. CONTRATO DE ENTREGA — qué recibe de vuelta el controlador
5. QUÉ VERIFICA EL SIGUIENTE AGENTE — superficie de revisión
6. REGLAS PROPIAS — reglas del agente que no están ya en CLAUDE.md ni en las otras secciones (validate no la tiene)
7. ESCALAMIENTO — cuándo pasarle la tarea a otro agente
8. LO QUE NO HACES — límites explícitos de alcance

Cuándo usar cada agente va en la `description` del frontmatter (es lo único que se lee al decidir a quién llamar). El tope de turnos va solo en `maxTurns`, no en el cuerpo.

## Por qué cada agente usa su modelo

Nota para mantener el roster; los agentes no leen este archivo.

- **architect — opus.** Corre pocas veces y su diseño lo implementan todos los demás: un error ahí se propaga, así que el costo extra se justifica.
- **adversarial — opus.** Es el último filtro de seguridad: si se le escapa un hueco, nadie después lo atrapa.
- **backend-expert / frontend-expert — sonnet.** Escriben y refactorizan código en varios archivos; sonnet da buena calidad a una fracción del costo de opus.
- **validate — haiku.** Gate mecánico (corre comandos y reporta), no toma decisiones de diseño; el modelo más barato alcanza.
